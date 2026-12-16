#!/usr/bin/env python3
"""Compare a copied CoachingEvidence directory with the immutable four-case packet offline."""
import argparse
from collections import Counter
from datetime import datetime
import hashlib
import json
from pathlib import Path
import re
from uuid import UUID

PACKET = Path(__file__).resolve().parents[2] / "docs/coaching-review/v1"
ROUTES = {"onDeviceOnly": "Local only", "cloudThenOnDevice": "Requested Gemini"}
RULES = {"mostCommonFocus": "Most common focus", "latestMiss": "Latest scored miss"}
MATCH = "Matches the reference"


def frozen_packet():
    for row in (PACKET / "SHA256SUMS").read_text().splitlines():
        digest, name = row.split(maxsplit=1)
        if hashlib.sha256((PACKET / name).read_bytes()).hexdigest() != digest:
            raise ValueError(f"Frozen packet hash mismatch in {name}")
    return [json.loads((PACKET / name).read_text()) for name in ("inputs.json", "key.json", "rule-outputs.json")]


def rule_score(name, choice, key, reps):
    reason = "The frozen rule returned only a drill."
    if name == "mostCommonFocus":
        votes = Counter()
        for rep in reps:
            first = rep["first"]
            vote = ("landmarks" if first["epiglottis"] != MATCH else
                    "estimate" if first["estimate"] != first["reference"] else "angle")
            votes[vote] += 1
        reason += " Votes: " + ", ".join(f"{focus} {count}" for focus, count in votes.items()) + "."
        if list(votes.values()).count(max(votes.values())) > 1:
            reason += " The frozen tie order selects landmarks."
    return dict(first=choice, acceptable="yes" if choice in key["acceptableFirst"] else "no",
                facts="no claim", citesFirst="none", explanation="none", reason=reason)


CREDITS = {
    "accepted": "The model selected the cited evidence and ranked the drills. The app supplied the figures and supporting context. The drills are ours.",
    "rejected": "The app could not verify the model’s selection. The finding and drill shown here are built in.",
    "unavailable": "Model coaching was unavailable. The finding and drill shown here are built in.",
    "declined": "Cloud review was declined. The finding and drill shown here are built in.",
}
DRILLS = {
    "landmarks": ("Landmarks", "Tag the epiglottis and the opening on each view before you pick a range, then check each tag against its outline."),
    "estimate": ("POGO estimate", "Say your POGO range out loud before you select it, then compare it with the reference range."),
    "optionalRepeat": ("Optional repeat for consistency", "Repeat the view-recovery rep with Lift and Release. Compare the reference ranges on your two marked views."),
    "recovery": ("Recovery", "Ease off until the opening is gone, then bring back the same amount of opening you marked first."),
}
PAIR_PREFIX = {
    "landmarks": "Landmark tags needed review on consecutive reps.",
    "estimate": "The POGO estimate was above its reference on consecutive reps.",
}
RESOLVED = {"estimate": "The first-view POGO estimate and reference",
            "landmarks": "The first-view epiglottis tag"}
APPLE = "On-device coaching"
CLOUD = "Cloud coaching"


class CaseFacts:
    """Independent accounting for this hash-locked set of four histories."""
    def __init__(self, entry, bands):
        self.id = entry["promptID"]
        self.claims = {}
        self.findings = {}
        self.misses = {}
        tags = []
        estimates = []
        reps = entry["reps"]
        for n, rep in enumerate(reps, 1):
            for view in ("first", "recovered"):
                mark = rep[view]
                outcomes = [mark["epiglottis"], mark["opening"]]
                tags.extend(outcomes)
                estimates.append(mark["estimate"] == mark["reference"])
                if mark["epiglottis"] == "Marked unsure":
                    key = f"{n}.{view}.epiglottisUnsure"
                    self.misses[key] = (n, "landmarks")
                    self.claims[key] = (f"Rep {n}, {view} view: you marked the epiglottis unsure. "
                                        f"{outcomes.count(MATCH)} of {len(outcomes)} scored tags on this view matched.")
                if mark["estimate"] == "broad" and mark["reference"] == "partial":
                    key = f"{n}.{view}.estimateHigh"
                    self.misses[key] = (n, "estimate")
                    self.claims[key] = (f"Rep {n}, {view} view: your POGO estimate was {bands[mark['estimate']]}. "
                                        f"The reference was {bands[mark['reference']]}, so your estimate was 1 band above the reference.")
            first, recovered = rep["first"]["reference"], rep["recovered"]["reference"]
            if first == recovered:
                self.claims[f"{n}.recovered.referenceSame"] = (
                    f"Rep {n}, recovered view: the reference was {bands[first]} on the first view and {bands[recovered]} "
                    f"on the recovered view, in the same reference band. There were {rep['recoverySeconds']} s between marks.")
        self.summary = (f"{tags.count(MATCH)} of {len(tags) - tags.count('Withheld')} scored landmark tags matched "
                        f"({tags.count('Withheld')} withheld). {sum(estimates)} of {len(estimates)} POGO estimates matched.")
        for key, text in self.claims.items():
            self.findings[text] = (key, {key})
        for a, (left, focus) in self.misses.items():
            for b, (right, other) in self.misses.items():
                if right != left + 1 or other != focus:
                    continue
                citation = f"{a}+{b}"
                pair = f"{PAIR_PREFIX[focus]} {self.claims[a]} {self.claims[b]}"
                self.findings[pair] = (citation, {a, b})
                for earlier, (n, other_focus) in self.misses.items():
                    if n >= left or focus == other_focus:
                        continue
                    later_marks = [reps[i - 1]["first"] for i in (left, right)]
                    if other_focus == "estimate":
                        resolved = all(m["estimate"] == m["reference"] for m in later_marks)
                    else:
                        resolved = all(m["epiglottis"] == MATCH for m in later_marks)
                    if resolved:
                        text = (f"{pair} Earlier finding: {self.claims[earlier]} "
                                f"{RESOLVED[other_focus]} matched on reps {left} and {right}.")
                        self.findings[text] = (citation, {a, b, earlier, "resolved"})

    def evidence(self, cited, has_summary=False):
        if self.id == "K54":
            return "full" if has_summary else "partial" if cited else "none"
        if self.id == "K17":
            if "4.first.estimateHigh" in cited:
                return "full" if has_summary else "partial"
            return "none"
        ending = {k for k, (n, _) in self.misses.items() if n in (3, 4)}
        if ending <= cited and "resolved" in cited and set(self.misses) <= cited:
            return "full"
        return "partial" if cited.intersection(self.misses) else "none"

    def supports_first(self, cited, first):
        if first == "optionalRepeat" and not self.misses and cited:
            return "yes"
        return "yes" if any(self.misses.get(k, (None, None))[1] == first for k in cited if k in self.misses) else "no"

    def citation_support(self, citation):
        parts = citation.split("+")
        if all(k in self.claims for k in parts):
            if len(parts) == 1 or (len(parts) == 2 and citation in {v[0] for v in self.findings.values()}):
                return "supported", set(parts)
            return "unverified", set(parts)
        # Only a recognized relationship can be contradicted by these measured views.
        grammar = r"[1-4]\.(?:first|recovered)\.(?:epiglottis(?:Unsure|Different)|opening(?:Unsure|Different)|estimate(?:High|Low)|reference(?:Same|Lower|Higher))"
        if any(re.fullmatch(grammar, k) and k not in self.claims and
               (".reference" not in k or ".recovered." in k) for k in parts):
            return "contradicted", set()
        return "unverified", set()


def choice_grade(first, rubric, evidence):
    if first is None:
        return "no choice"
    if first == "optionalRepeat" and rubric["promptID"] == "K17" and evidence != "full":
        return "no"
    return "yes" if first in rubric["acceptableFirst"] else "no"


def raw_score(record, facts, rubric):
    raw = record.get("rawAnswer")
    if raw is None:
        return dict(first=None, facts="no answer", acceptable="no choice", citesFirst="none", explanation="none", reason="No structured model answer captured.")
    citation = raw["citation"]
    support, cited = facts.citation_support(citation)
    priorities = raw["priorities"]
    first = priorities[0] if priorities else None
    if not facts.misses and first == "recovery" and support == "supported" and citation.endswith(".referenceSame"):
        first = "optionalRepeat"
    explanation = facts.evidence(cited)
    return dict(first=first, facts=support, acceptable=choice_grade(first, rubric, explanation),
                citesFirst=facts.supports_first(cited, first), explanation=explanation, reason=f"Selected citation {citation!r}; priority order {priorities!r}.")


def display_score(record, facts, rubric):
    d = record["displayed"]
    reasons = []
    contradictions = []
    holds = []
    known = facts.findings.get(d["finding"])
    cited = set()
    if known:
        citation, cited = known
        if citation != d["citation"]:
            holds.append("Displayed citation does not identify the displayed finding.")
    else:
        # A changed number, band or direction in an otherwise recognized claim is a concrete contradiction.
        def shape(text):
            return re.sub(r"\d+|above|below|same|lower|higher", "~", text)
        references = re.findall(
            r"Rep [0-9]+, recovered view: the reference was [^.]+ on the first view and [^.]+ "
            r"on the recovered view, in (?:a|the) (?:same|lower|higher) reference band\. "
            r"There were [0-9.]+ s between marks\.", d["finding"])
        if any(claim not in facts.claims.values() for claim in references):
            contradictions.append("The displayed first and recovered reference comparison disagrees with the frozen rep.")
        elif any(shape(d["finding"]) == shape(valid) for valid in facts.findings):
            contradictions.append("A displayed measure, relationship or rep number disagrees with the frozen views.")
        else:
            holds.append("Unrecognized displayed wording requires direct review against the frozen views.")
    summary_ok = d["summary"] == facts.summary
    if not summary_ok:
        if re.sub(r"\d+", "#", d["summary"]) == re.sub(r"\d+", "#", facts.summary):
            contradictions.append("Displayed counts disagree with " + facts.summary)
        else:
            holds.append("Unrecognized summary wording.")
    expected_credit = CREDITS[record["disposition"]]
    if record["disposition"] == "accepted":
        selected = (record.get("rawAnswer") or {}).get("citation", "")
        if selected != d["citation"]:
            pieces = selected.split(".")
            if len(pieces) != 3 or selected not in d["citation"].split("+"):
                holds.append("Expanded finding does not contain the selected citation.")
            else:
                expected_credit = (f"The model selected the {pieces[1]} view of rep {pieces[0]} and ranked the drills. "
                                   "The app added the comparison with other reps and supplied the figures. The drills are ours.")
    if d["credit"] != expected_credit:
        holds.append("Check displayed authorship against the recorded disposition.")
    drills = d["drills"]
    first = None
    for i, drill in enumerate(drills):
        choice = "optionalRepeat" if d["optionalRepeat"] else drill["focus"]
        if not i:
            first = next((name for name, (title, _) in DRILLS.items() if title == drill["title"]), drill["title"])
        if DRILLS.get(choice) != (drill["title"], drill["instruction"]):
            holds.append("Displayed drill title or instruction requires review.")
    if not drills:
        holds.append("Missing displayed drill.")
    explanation = facts.evidence(cited, has_summary=summary_ok)
    if known:
        reasons.append("Visible evidence: " + ", ".join(sorted(cited)) + ".")
    if facts.id == "K17" and explanation == "full":
        reasons.append("Seven of eight estimates matched and the finding locates the only difference.")
    if facts.id == "K54" and explanation == "full":
        reasons.append("All sixteen tags and eight estimates matched; the summary supplies the clean-history evidence.")
    if facts.id in {"K38", "K92"} and explanation == "partial":
        reasons.append("The explanation does not explicitly establish every earlier and later finding required by the key.")
    return dict(first=first, facts="contradicted" if contradictions else "unverified" if holds else "supported",
                acceptable=choice_grade(first, rubric, explanation), citesFirst=facts.supports_first(cited, first), explanation=explanation,
                reason=" ".join(reasons + contradictions + holds), holds=holds, contradictions=contradictions)


def compare(folder):
    if not folder.is_dir():
        raise ValueError(f"Missing capture directory {folder}")
    inputs, key, rules = frozen_packet()
    cases = {}
    for entry, rubric, rule in zip(inputs["cases"], key["cases"], rules):
        case_id = entry["promptID"]
        if case_id != rubric["promptID"] or case_id != rule["promptID"]:
            raise ValueError("Case order mismatch")
        cases[case_id] = dict(letter=rubric["case"], required=rubric["evidenceRequired"],
                              acceptable=rubric["acceptableFirst"],
                              rules={k: rule_score(k, rule[k], rubric, entry["reps"]) for k in RULES},
                              ruleRecord=None, models={r: {"state": "missing"} for r in ROUTES})
    entries = {entry["promptID"]: entry for entry in inputs["cases"]}
    rubrics = {rubric["promptID"]: rubric for rubric in key["cases"]}
    received = 0
    blockers = []
    holds = []
    rule_folder = folder / "rules"
    if rule_folder.is_dir():
        for path in sorted(rule_folder.glob("*.json")):
            data = path.read_bytes()
            record = json.loads(data)
            case_id = record["caseID"]
            if case_id not in cases or path.stem != case_id or record["platform"] not in ("iPhone", "simulator", "host"):
                raise ValueError(f"Unknown rule capture {path.name}")
            entry, case = entries[case_id], cases[case_id]
            matches = record["reps"] == entry["reps"] and all(record[k] == case["rules"][k]["first"] for k in RULES)
            if not matches:
                holds.append(f"{case_id}: captured rule inputs or outputs differ from the frozen packet.")
            case["ruleRecord"] = dict(record=record, source=f"rules/{path.name}", sha256=hashlib.sha256(data).hexdigest(),
                                      matchesFrozen=matches)
    grouped = {}
    for path in folder.iterdir():
        if path == rule_folder and path.is_dir():
            continue
        if path.is_dir() and any(path.rglob("*.json")):
            raise ValueError("Pass the CoachingEvidence directory itself, not its parent.")
        if path.suffix == ".reserved":
            marker = re.fullmatch(r"INT-4181-v1-(K\d+)-(onDeviceOnly|cloudThenOnDevice)\.reserved", path.name)
            if not marker or marker[1] not in cases:
                raise ValueError(f"Unknown reservation {path.name}")
            cases[marker[1]]["models"][marker[2]] = {"state": "reserved without result", "marker": path.name}
        if path.suffix != ".json":
            continue
        data = path.read_bytes()
        record = json.loads(data)
        case_id, reach = record["caseID"], record["request"]
        attempt_id = UUID(record["attemptID"])
        if (record["schemaVersion"] != 1 or case_id not in cases or reach not in ROUTES
                or record["disposition"] not in CREDITS or str(attempt_id) != path.stem.lower()):
            raise ValueError(f"Unrecognized capture schema, slot or filename in {path.name}")
        date = datetime.fromisoformat(record["recordedAt"].replace("Z", "+00:00"))
        if date.tzinfo is None:
            raise ValueError(f"Missing capture timezone in {path.name}")
        grouped.setdefault((case_id, reach), []).append((date, path.name, record, hashlib.sha256(data).hexdigest()))

    for (case_id, reach), group in sorted(grouped.items()):
        group.sort(key=lambda item: (item[0], item[1]))
        label = f"{case_id} / {ROUTES[reach]}"
        if len(group) > 1:
            holds.append(f"{label} has multiple results. Preserve and label later attempts separately.")
            if group[0][0] == group[1][0]:
                cases[case_id]["models"][reach] = dict(state="ambiguous first outcome", files=[item[1] for item in group])
                continue
        _, source, record, digest = group[0]
        facts = CaseFacts(entries[case_id], inputs["pogoBands"])
        display = display_score(record, facts, rubrics[case_id])
        raw = raw_score(record, facts, rubrics[case_id])
        route, version = record.get("actualRoute"), record.get("modelVersion")
        provider = record.get("providerJSON")
        status = record["disposition"]
        if status in ("accepted", "rejected"):
            try:
                original = json.loads(provider)
            except (ValueError, TypeError):
                original = None
            if record.get("rawAnswer") is None or original is None or original != record.get("rawAnswer"):
                holds.append(f"{label}: provider JSON missing or differs from decoded selection. Inspect the original.")
        elif any(value is not None for value in (provider, record.get("rawAnswer"), route, version)):
            holds.append(f"{label}: an unanswered disposition carries answer metadata.")
        if (status == "accepted" and route is None or route not in (None, APPLE, CLOUD)
                or route == CLOUD and reach == "onDeviceOnly"):
            holds.append(f"{label}: inconsistent responding route.")
        if route is not None and (route == CLOUD and not (version or "").startswith("gemini-")
                                  or route == APPLE and version != "apple-foundation-models-system-language-model"):
            holds.append(f"{label}: responding model identifier requires verification.")
        if raw["facts"] == "unverified":
            holds.append(f"{label}: raw citation outside verified vocabulary.")
        holds.extend(f"{label}: {message}" for message in display["holds"])
        blockers.extend(f"{label}: {message}" for message in display["contradictions"])
        cases[case_id]["models"][reach] = dict(
            state=status, actualRoute=route, raw=raw, display=display, capture=record,
            source=source, sha256=digest, later=[item[2] for item in group[1:]])
        received += 1
    signed_rules = sum(1 for case in cases.values() if case["ruleRecord"] and case["ruleRecord"]["matchesFrozen"]
                       and case["ruleRecord"]["record"]["platform"] == "iPhone")
    return dict(attribution=key["attribution"], cases=cases, received=received, signedRuleCases=signed_rules,
                blockers=blockers, holds=holds)


def render(report):
    lines = ["# Signed iPhone coaching comparison", "", report["attribution"], "",
             f"{report['received']} of 8 first outcomes supplied for INT-4181-v1.", "",
             f"{report['signedRuleCases']} of 4 signed iPhone rule records match the frozen inputs and outputs.", ""]
    for name, value in report.get("context", {}).items():
        lines.extend([f"**{name}** · {value}", ""])
    if report["blockers"]:
        lines.extend(["**RELEASE BLOCKED** · Contradicted learner-visible claims", "",
                      *["- " + issue for issue in report["blockers"]], ""])
    if report["holds"]:
        lines.extend(["**Evidence requiring review**", "", *["- " + issue for issue in report["holds"]], ""])
    if report["received"] < 8 or report["signedRuleCases"] < 4:
        lines.extend(["The signed comparison is incomplete. Each missing or interrupted slot is identified below.", ""])
    elif not report["holds"] and not report["blockers"]:
        lines.extend(["All eight first outcomes are accounted for. The wording checks found no contradicted displayed finding.", ""])
    for case_id, case in report["cases"].items():
        lines.extend([f"## Case {case['letter']} · {case_id}", "",
                      "Accepted first choices: " + ", ".join(case["acceptable"]) + ".", "", case["required"], "",
                      "| Method | First drill | Acceptable | Factual support | Cites evidence for its first drill | Frozen rationale covered |",
                      "| --- | --- | --- | --- | --- | --- |"])
        rules = case["ruleRecord"]
        rows = [(RULES[name] + " · frozen", row) for name, row in case["rules"].items()]
        if rules:
            record = rules["record"]
            for name in RULES:
                choice = record[name]
                rows.append((RULES[name] + " · " + record["platform"],
                             dict(first=choice, acceptable="yes" if choice in case["acceptable"] else "no",
                                  facts="no claim", citesFirst="none", explanation="none")))
        for reach, result in case["models"].items():
            if "raw" in result:
                rows.extend([(ROUTES[reach] + " · raw", result["raw"]), (ROUTES[reach] + " · display", result["display"])])
            else:
                rows.append((ROUTES[reach], dict(first=None, acceptable="—", facts=result["state"], citesFirst="—", explanation="—")))
        for name, row in rows:
            lines.append(f"| {name} | {row['first'] or '—'} | {row['acceptable']} | {row['facts']} | {row['citesFirst']} | {row['explanation']} |")
        lines.extend(["", case["rules"]["mostCommonFocus"]["reason"], ""])
        if rules:
            matched = "matches" if rules["matchesFrozen"] else "differs from"
            lines.extend([f"Rule record {rules['source']} ({rules['record']['platform']}) {matched} the frozen packet. "
                          f"SHA-256 {rules['sha256']}.", ""])
        for reach, row in case["models"].items():
            if "raw" not in row:
                if "files" in row:
                    lines.extend(["Conflicting records: " + ", ".join(row["files"]), ""])
                continue
            capture = row["capture"]
            route = row["actualRoute"] or ("unverified" if capture.get("rawAnswer") else "no responding model recorded")
            lines.extend([f"### {ROUTES[reach]} · {row['state']}", "",
                          f"Actual route: {route}. Model: {capture.get('modelVersion') or 'unrecorded'}.", "",
                          f"Record: {row['source']} · {capture['recordedAt']} · SHA-256 {row['sha256']}", "",
                          "Raw selection: " + row["raw"]["reason"], "",
                          "Original provider JSON:", "", "```json", capture.get("providerJSON") or "null", "```", "",
                          "Learner display:", "", "```json",
                          json.dumps(capture["displayed"], ensure_ascii=False, indent=2), "```", "", row["display"]["reason"], ""])
            if row["later"]:
                lines.extend(["Later attempts excluded: " + ", ".join(r["attemptID"] for r in row["later"]), ""])
    lines.extend(["## Reading the comparison", "",
                  "The two rules return a drill alone. Their choice can match the key even though neither rule supplies a factual claim or explanation.", "",
                  "Raw support checks the selected rep, view and measured relationship. The raw order is retained. On the clean case a supported recovery selection represents the optional repeat requested by the prompt. The app can expand a single citation into a supported sequence or replace a rejected selection with a built-in finding.", "",
                  "Displayed support checks the actual counts, finding, source credit and authored drill text against the frozen views and known wording. Unknown wording requires review. A contradicted displayed fact blocks release even when the chosen drill matches the key.", "",
                  "Full explanation credit requires all evidence specified in the frozen key. Partial credit means the output cites some relevant evidence. A single isolated error can be established by the affected rep and view plus seven matching estimates out of eight. A two-rep sequence can support the priority while omitting part of the earlier history. Four synthetic cases support case-specific observations.", ""])
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("captures", type=Path, help="Copied CoachingEvidence directory")
    parser.add_argument("--markdown", required=True, type=Path)
    parser.add_argument("--json", type=Path, help="Optional machine-readable scores and raw/display records")
    for flag in ("revision", "build", "device", "local-condition", "cloud-condition", "screenshots"):
        parser.add_argument("--" + flag, help="Operator-supplied run context")
    args = parser.parse_args()
    try:
        report = compare(args.captures)
        report["context"] = {k.replace("_", " ").title(): v for k, v in vars(args).items()
                             if v and k not in ("captures", "markdown", "json")}
        outputs = [p.resolve() for p in (args.markdown, args.json) if p]
        if any(args.captures.resolve() == p or args.captures.resolve() in p.parents for p in outputs) or len(set(outputs)) != len(outputs):
            raise ValueError("Write separate report files outside the capture directory.")
        args.markdown.write_text(render(report))
        if args.json:
            args.json.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        parser.exit(2, f"Cannot score captures: {error}\n")
    return 1 if report["holds"] or report["blockers"] else 0


if __name__ == "__main__":
    raise SystemExit(main())
