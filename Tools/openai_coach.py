#!/usr/bin/env python3
"""Paired localhost relay for the trainer's existing ChatGPT subscription."""

import argparse
from functools import partial
from hmac import compare_digest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import math
import os
from pathlib import Path
import re
import secrets
import subprocess
from tempfile import TemporaryDirectory
from threading import Lock

MODEL = "gpt-6.2-sol"
PROVIDER = "openai-codex-subscription"
PAIRING_FILE = Path.home() / ".config" / "intublade-trainer" / "pairing-code"
BANDS = ["hidden", "narrow", "partial", "broad", "full"]
FINDINGS = ["Matches the reference", "Review the reference", "Marked unsure", "Withheld"]
FOCUSES = ["landmarks", "estimate", "recovery", "angle"]
OUTPUTS = {
    "rep": {"observation": {"type": "string"}, "question": {"type": "string"}},
    "session": {"pattern": {"type": "string"}, "priorities": {
        "type": "array", "items": {"type": "string", "enum": FOCUSES},
    }},
}
DISABLED = ("shell_tool", "unified_exec", "apps", "multi_agent", "multi_agent_v2",
            "plugins", "hooks", "view_image", "image_generation", "shell_snapshot", "sleep_tool")
CLI_ENV = {"HOME": str(Path.home()), "PATH": os.environ.get("PATH", "/usr/bin:/bin")}
INSTRUCTIONS = """
You summarize measurements from a simulated airway exercise. There is no patient.
Use only the supplied measurements. The POGO bands in increasing order are
hidden, narrow, partial, broad, full. A difference is a count of bands.
Write concise, plain observations about matches, mismatches and recorded time.
Give no clinical advice, physical technique instructions or treatment advice.
For a rep, give one observation and one reflection question about what the learner
marked compared with the reference. For a session, give a short pattern across the
reps and rank up to three distinct existing drill codes in order of relevance.
Drill codes are landmarks, estimate, recovery and angle. Do not write new drills.
Keep each text field between 12 and 360 characters.
""".strip()


def validate_request(payload):
    if not isinstance(payload, dict):
        raise ValueError("Expected kind and reps")
    kind, reps = payload.get("kind"), payload.get("reps")
    keys = {"kind", "reps", "choices"} if kind == "evidence" else {"kind", "reps"}
    if set(payload) != keys or kind not in ("rep", "session", "evidence") or not isinstance(reps, list):
        raise ValueError("Invalid coaching request")
    if not (1 <= len(reps) <= (1 if kind == "rep" else 10)):
        raise ValueError("Invalid rep count")
    for rep in reps:
        if not isinstance(rep, dict) or set(rep) != {"first", "recovered", "seconds"}:
            raise ValueError("Invalid rep")
        seconds = rep["seconds"]
        if type(seconds) not in (int, float) or not math.isfinite(seconds) or not 0 <= seconds <= 86_400:
            raise ValueError("Invalid recovery time")
        for view in (rep["first"], rep["recovered"]):
            if (not isinstance(view, dict) or set(view) != {"epiglottis", "opening", "estimate", "reference"}
                    or view["epiglottis"] not in FINDINGS or view["opening"] not in FINDINGS
                    or view["estimate"] not in BANDS or view["reference"] not in BANDS):
                raise ValueError("Invalid marked view")
    if kind == "evidence":
        choices = payload["choices"]
        relations = r"(?:epiglottis(?:Different|Unsure)|opening(?:Different|Unsure)|estimate(?:High|Low)|reference(?:Lower|Higher|Same))"
        part = r"(?:[1-9]|10)\.(?:first|recovered)\." + relations
        if (not isinstance(choices, dict) or not 1 <= len(choices) <= 140
                or any(not re.fullmatch(part + r"(?:\+" + part + r")?", citation) or drill not in FOCUSES
                       for citation, drill in choices.items())):
            raise ValueError("Invalid evidence choices")
    return kind


def validate_answer(kind, answer, choices=None):
    if kind == "evidence":
        if not isinstance(answer, dict) or set(answer) != {"citation", "priorities"}:
            raise ValueError("Unexpected evidence fields")
        citation, priorities = answer["citation"], answer["priorities"]
        if (not isinstance(citation, str) or citation not in choices
                or not isinstance(priorities, list) or not 1 <= len(priorities) <= 3
                or any(not isinstance(item, str) or item not in choices.values() for item in priorities)
                or len(set(priorities)) != len(priorities) or priorities[0] != choices[citation]):
            raise ValueError("Unverified citation or drill")
        return answer
    if not isinstance(answer, dict) or set(answer) != set(OUTPUTS[kind]):
        raise ValueError("Unexpected response fields")
    for name, value in answer.items():
        if name == "priorities":
            if (not isinstance(value, list) or not 1 <= len(value) <= 3
                    or any(not isinstance(item, str) or item not in FOCUSES for item in value)
                    or len(set(value)) != len(value)):
                raise ValueError("Unexpected drill codes")
        elif not isinstance(value, str) or not 12 <= len(value.strip()) <= 360:
            raise ValueError("Unexpected response text")
    return answer


def infer(payload, kind):
    with TemporaryDirectory(prefix="trainer-coach-") as directory:
        login = subprocess.run(["codex", "login", "status"], env=CLI_ENV, cwd=directory,
                               capture_output=True, text=True, timeout=5)
        if login.returncode or "Logged in using ChatGPT" not in login.stdout + login.stderr:
            raise RuntimeError("ChatGPT subscription sign-in required")
        choices = payload.get("choices")
        instructions = INSTRUCTIONS
        if kind == "evidence":
            properties = {
                "citation": {"type": "string", "enum": list(choices)},
                "priorities": {"type": "array", "items": {
                    "type": "string", "enum": sorted(set(choices.values())),
                }},
            }
            instructions = (
                "Choose a measured citation and rank the supplied drill codes for this simulated exercise. "
                "The choices object maps each citation to its drill. Put the drill for the selected citation first. "
                "Use only offered choices. Read reps oldest to newest and prioritize a recent or persistent scored miss. "
                "Withheld tags were not scored, and time is only descriptive. A citation with + joins consecutive reps. "
                "Do not write findings or instructions. The app validates the answer against the actual measurements."
            )
        else:
            properties = OUTPUTS[kind]
        schema = {"type": "object", "properties": properties,
                  "required": list(properties), "additionalProperties": False}
        Path(directory, "schema.json").write_text(json.dumps(schema), encoding="utf-8")
        args = ["codex", "exec", "--model", MODEL, "--ignore-user-config", "--ignore-rules",
                "--skip-git-repo-check", "--ephemeral", "--sandbox", "read-only", "--json",
                "--output-schema", "schema.json", "-c", 'forced_login_method="chatgpt"',
                "-c", 'web_search="disabled"', "-c", "project_doc_max_bytes=0",
                "-c", 'model_reasoning_effort="low"']
        for feature in DISABLED:
            args.extend(("--disable", feature))
        result = subprocess.run(args + ["-"], env=CLI_ENV, cwd=directory,
                                input=instructions + "\n\n" + json.dumps(payload, allow_nan=False),
                                capture_output=True, text=True, timeout=35, check=True)
        events = [json.loads(line) for line in result.stdout.splitlines()]
        if (not events or events[-1].get("type") != "turn.completed"
                or any(event["item"].get("type") not in ("agent_message", "reasoning")
                       for event in events if "item" in event)):
            raise RuntimeError("Unexpected model events")
        message = next(event["item"]["text"] for event in reversed(events)
                       if event.get("type") == "item.completed" and event["item"].get("type") == "agent_message")
        return validate_answer(kind, json.loads(message), choices)


class Handler(BaseHTTPRequestHandler):
    def __init__(self, *args, token, generate, slot, **kwargs):
        self.token = token
        self.generate = generate
        self.slot = slot
        super().__init__(*args, **kwargs)

    def setup(self):
        self.request.settimeout(5)
        super().setup()

    def log_message(self, *_):
        pass

    def reply(self, status, body):
        content = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        self.wfile.write(content)

    def do_POST(self):
        if self.path != "/coach":
            return self.reply(404, {"error": "Unknown route"})
        supplied = self.headers.get("Authorization", "").encode()
        if not compare_digest(supplied, b"Bearer " + self.token.encode()):
            return self.reply(401, {"error": "Pairing code required"})
        try:
            n = int(self.headers.get("Content-Length", "0"))
            if not 1 <= n <= 12_288 or self.headers.get_content_type() != "application/json":
                return self.reply(400, {"error": "Expected a bounded JSON request"})
            payload = json.loads(self.rfile.read(n))
            kind = validate_request(payload)
        except (ValueError, OverflowError, RecursionError, TimeoutError):
            return self.reply(400, {"error": "Invalid simulated rep data"})
        if not self.slot.acquire(blocking=False):
            return self.reply(429, {"error": "OpenAI coach is busy"})
        try:
            answer = self.generate(payload, kind)
        except Exception:
            print(f"[coach] {kind} unavailable", flush=True)
            return self.reply(503, {"error": "OpenAI coach unavailable"})
        finally:
            self.slot.release()
        print(f"[coach] {kind} answered via ChatGPT subscription ({MODEL})", flush=True)
        self.reply(200, {"provider": PROVIDER, "model": MODEL, "answer": answer})


def read_pairing(path):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    try:
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "w") as new_file:
            new_file.write(secrets.token_urlsafe(32) + "\n")
    except FileExistsError:
        pass
    if path.is_symlink() or path.stat().st_mode & 0o077:
        raise ValueError("Pairing file must be a private file with permissions 0600")
    token = path.read_text(encoding="ascii").strip()
    if not re.fullmatch(r"[A-Za-z0-9_-]{43}", token):
        raise ValueError("Invalid pairing code")
    return token


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--pairing-file", type=Path, default=PAIRING_FILE)
    args = parser.parse_args()
    token = read_pairing(args.pairing_file)
    handler = partial(Handler, token=token, generate=infer, slot=Lock())
    with ThreadingHTTPServer(("127.0.0.1", args.port), handler) as server:
        print(f"Listening on http://127.0.0.1:{args.port}/coach", flush=True)
        print(f"Pairing code file {args.pairing_file}", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
