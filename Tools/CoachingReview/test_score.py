"""Offline checks. No synthetic capture from these tests is included in a report."""
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from score import compare, render


class ComparisonTests(unittest.TestCase):
    def test_empty_export_preserves_all_missing_rows_and_original_rule_tie(self):
        with TemporaryDirectory() as folder:
            report = compare(Path(folder))
        self.assertEqual(len(report["cases"]), 4)
        self.assertEqual(report["received"], 0)
        case = report["cases"]["K38"]
        self.assertEqual(case["rules"]["mostCommonFocus"]["first"], "landmarks")
        self.assertEqual(case["rules"]["mostCommonFocus"]["acceptable"], "no")
        self.assertEqual(case["rules"]["latestMiss"]["acceptable"], "yes")
        self.assertIn("tie", case["rules"]["mostCommonFocus"]["reason"])
        self.assertEqual(case["models"]["onDeviceOnly"]["state"], "missing")
        self.assertIn("0 of 8", render(report))

    def test_rule_records_must_match_frozen_reps_outputs_and_device(self):
        from score import frozen_packet
        inputs, _, rules = frozen_packet()
        with TemporaryDirectory() as temp:
            folder = Path(temp)
            records = folder / "rules"
            records.mkdir()
            for case, rule in zip(inputs["cases"], rules):
                path = records / (case["promptID"] + ".json")
                row = dict(caseID=case["promptID"], platform="iPhone", reps=case["reps"],
                           latestMiss=rule["latestMiss"], mostCommonFocus=rule["mostCommonFocus"])
                path.write_text(json.dumps(row))
            report = compare(folder)
            self.assertEqual(report["signedRuleCases"], 4)
            self.assertEqual(report["received"], 0)
            self.assertFalse(report["holds"])
            row["platform"] = "simulator"
            path.write_text(json.dumps(row))
            self.assertEqual(compare(folder)["signedRuleCases"], 3)
            for key, wrong in [("reps", []), ("latestMiss", "recovery"), ("mostCommonFocus", "estimate")]:
                path.write_text(json.dumps(dict(row, **{key: wrong})))
                report = compare(folder)
                self.assertTrue(report["holds"])
                self.assertFalse(report["cases"][row["caseID"]]["ruleRecord"]["matchesFrozen"])

    def test_expanded_citation_requires_credit_for_the_original_view_and_app_context(self):
        from score import CaseFacts, frozen_packet
        inputs, _, _ = frozen_packet()
        entry = next(c for c in inputs["cases"] if c["promptID"] == "K38")
        facts = CaseFacts(entry, inputs["pogoBands"])
        raw = {"citation": "4.first.estimateHigh", "priorities": ["estimate"]}
        citation = "3.first.estimateHigh+4.first.estimateHigh"
        finding = next(text for text, (key, _) in facts.findings.items() if key == citation)
        record = self.example()
        record.update(caseID="K38", rawAnswer=raw, providerJSON=json.dumps(raw), disposition="accepted",
                      actualRoute="Cloud coaching", modelVersion="gemini-test")
        record["displayed"].update(citation=citation, finding=finding, summary=facts.summary,
                                   credit="The model selected the first view of rep 4 and ranked the drills. "
                                         "The app added the comparison with other reps and supplied the figures. The drills are ours.")
        self.assertFalse(self.run_capture(record)[0]["holds"])
        record["displayed"]["credit"] = record["displayed"]["credit"].replace("rep 4", "rep 3")
        self.assertTrue(self.run_capture(record)[0]["holds"])

    def example(self):
        return dict(schemaVersion=1, attemptID="00000000-0000-4000-8000-000000000001",
                    caseID="K17", request="cloudThenOnDevice", recordedAt="2026-11-28T17:00:00Z",
                    disposition="rejected", actualRoute="On-device coaching", modelVersion="offline-test",
                    rawAnswer={"citation": "4.recovered.referenceLower", "priorities": ["recovery"]},
                    providerJSON='{"citation":"4.recovered.referenceLower","priorities":["recovery"]}',
                    displayed=dict(summary="16 of 16 scored landmark tags matched (0 withheld). 7 of 8 POGO estimates matched.",
                                   citation="4.first.estimateHigh",
                                   finding="Rep 4, first view: your POGO estimate was 55–75%. The reference was 30–50%, so your estimate was 1 band above the reference.",
                                   credit="The app could not verify the model’s selection. The finding and drill shown here are built in.",
                                   drills=[dict(focus="estimate", title="POGO estimate",
                                                instruction="Say your POGO range out loud before you select it, then compare it with the reference range.")],
                                   optionalRepeat=False))

    def run_capture(self, record):
        with TemporaryDirectory() as temp:
            folder = Path(temp)
            (folder / (record["attemptID"] + ".json")).write_text(json.dumps(record))
            report = compare(folder)
        return report, report["cases"][record["caseID"]]["models"][record["request"]]

    def test_rejected_raw_and_supported_display_are_scored_separately(self):
        report, row = self.run_capture(self.example())
        self.assertEqual(report["received"], 1)
        self.assertEqual(row["raw"]["facts"], "contradicted")
        self.assertEqual(row["raw"]["acceptable"], "no")
        self.assertEqual(row["display"]["facts"], "supported")
        self.assertEqual(row["display"]["acceptable"], "yes")
        self.assertEqual(row["display"]["explanation"], "full")
        self.assertEqual(row["actualRoute"], "On-device coaching")
        self.assertFalse(report["blockers"])

    def test_wrong_display_blocks_release_even_when_raw_correct_or_absent(self):
        record = self.example()
        record.pop("rawAnswer")
        record.pop("providerJSON")
        record.pop("actualRoute")
        record.pop("modelVersion")
        record["disposition"] = "unavailable"
        record["displayed"]["credit"] = "Model coaching was unavailable. The finding and drill shown here are built in."
        record["displayed"]["finding"] = record["displayed"]["finding"].replace("above", "below")
        report, row = self.run_capture(record)
        self.assertEqual(row["raw"]["facts"], "no answer")
        self.assertTrue(report["blockers"])
        self.assertIn("RELEASE BLOCKED", render(report))

    def test_marker_only_is_interrupted_and_later_duplicate_is_never_scored(self):
        record = self.example()
        with TemporaryDirectory() as temp:
            folder = Path(temp)
            (folder / "INT-4181-v1-K54-onDeviceOnly.reserved").touch()
            (folder / (record["attemptID"] + ".json")).write_text(json.dumps(record))
            later = dict(record, attemptID="00000000-0000-4000-8000-000000000002", recordedAt="2026-11-28T17:05:00Z")
            (folder / (later["attemptID"] + ".json")).write_text(json.dumps(later))
            report = compare(folder)
        self.assertEqual(report["received"], 1)
        self.assertEqual(report["cases"]["K54"]["models"]["onDeviceOnly"]["state"], "reserved without result")
        row = report["cases"]["K17"]["models"]["cloudThenOnDevice"]
        self.assertEqual(row["capture"]["attemptID"], record["attemptID"])
        self.assertEqual(row["later"][0]["attemptID"], later["attemptID"])
        self.assertTrue(report["holds"])

    def test_same_time_duplicate_is_ambiguous(self):
        record = self.example()
        with TemporaryDirectory() as temp:
            folder = Path(temp)
            for suffix in ["1", "2"]:
                record["attemptID"] = record["attemptID"][:-1] + suffix
                (folder / (record["attemptID"] + ".json")).write_text(json.dumps(record))
            report = compare(folder)
        self.assertEqual(report["received"], 0)
        self.assertTrue(report["holds"])
        self.assertEqual(report["cases"]["K17"]["models"]["cloudThenOnDevice"]["state"], "ambiguous first outcome")

    def test_arbitrary_new_display_wording_requires_review_and_provider_discrepancy_is_retained(self):
        record = self.example()
        record["displayed"]["finding"] = "A new unreviewed sentence."
        record["providerJSON"] = '{"citation":"different","priorities":[]}'
        report, row = self.run_capture(record)
        self.assertEqual(row["display"]["facts"], "unverified")
        self.assertTrue(report["holds"])
        self.assertIn("provider", " ".join(report["holds"]).lower())
        self.assertIn("A new unreviewed sentence.", render(report))

    def test_keyed_recent_pair_has_partial_explanation_when_only_one_earlier_rep_is_named(self):
        from score import CaseFacts, frozen_packet
        inputs, _, _ = frozen_packet()
        cases = {c["promptID"]: CaseFacts(c, inputs["pogoBands"]) for c in inputs["cases"]}
        for case_id, ending in [("K92", "epiglottisUnsure"), ("K38", "estimateHigh")]:
            facts = cases[case_id]
            expected = f"3.first.{ending}+4.first.{ending}"
            expanded = [cited for citation, cited in facts.findings.values() if citation == expected and "resolved" in cited]
            self.assertTrue(expanded)
            self.assertEqual(facts.evidence(expanded[0], has_summary=True), "partial")

    def test_clean_actual_optional_repeat_is_credited_separately_from_the_raw_recovery_enum(self):
        record = self.example()
        record.update(caseID="K54", disposition="accepted", actualRoute="Cloud coaching", modelVersion="gemini-test")
        raw = {"citation": "4.recovered.referenceSame", "priorities": ["recovery"]}
        record.update(rawAnswer=raw, providerJSON=json.dumps(raw))
        record["displayed"] = dict(optionalRepeat=True, citation=raw["citation"],
            summary="16 of 16 scored landmark tags matched (0 withheld). 8 of 8 POGO estimates matched.",
            finding="Rep 4, recovered view: the reference was 30–50% on the first view and 30–50% on the recovered view, in the same reference band. There were 4 s between marks.",
            credit="The model selected the cited evidence and ranked the drills. The app supplied the figures and supporting context. The drills are ours.",
            drills=[dict(focus="recovery", title="Optional repeat for consistency",
                         instruction="Repeat the view-recovery rep with Lift and Release. Compare the reference ranges on your two marked views.")])
        report, row = self.run_capture(record)
        self.assertFalse(report["holds"])
        self.assertEqual(row["raw"]["first"], "optionalRepeat")
        self.assertEqual(row["raw"]["explanation"], "partial")
        self.assertEqual(row["display"]["explanation"], "full")
        self.assertEqual(row["display"]["acceptable"], "yes")

    def test_true_raw_citation_can_fail_to_support_its_own_first_drill(self):
        record = self.example()
        record["rawAnswer"]["citation"] = "4.first.estimateHigh"
        record["providerJSON"] = json.dumps(record["rawAnswer"])
        _, row = self.run_capture(record)
        self.assertEqual(row["raw"]["facts"], "supported")
        self.assertEqual(row["raw"]["citesFirst"], "no")
        self.assertEqual(row["display"]["citesFirst"], "yes")

    def test_display_choice_is_the_readable_title_even_if_capture_fields_disagree(self):
        record = self.example()
        record["displayed"]["drills"][0]["title"] = "Recovery"
        report, row = self.run_capture(record)
        self.assertEqual(row["display"]["first"], "recovery")
        self.assertEqual(row["display"]["acceptable"], "no")
        self.assertTrue(report["holds"])

    def test_learner_visible_loss_of_reference_opening_blocks_the_signed_comparison(self):
        record = self.example()
        record["displayed"]["finding"] = (
            "Rep 4, recovered view: the reference was 30–50% on the first view and 5–25% "
            "on the recovered view, in a lower reference band. There were 4 s between marks.")
        report, row = self.run_capture(record)
        self.assertEqual(row["display"]["facts"], "contradicted")
        self.assertTrue(report["blockers"])
