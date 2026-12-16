import json
import subprocess
import unittest
from unittest.mock import patch

import openai_coach as coach


def practice():
    view = {
        "epiglottis": "Matches the reference",
        "opening": "Matches the reference",
        "estimate": "broad",
        "reference": "partial",
    }
    return {"first": view, "recovered": view, "seconds": 9}


class CoachTests(unittest.TestCase):
    def test_only_allowlisted_simulation_fields_pass(self):
        request = {"kind": "rep", "reps": [practice()]}
        self.assertEqual(coach.validate_request(request), "rep")
        request["reps"][0]["notes"] = "unexpected free text"
        with self.assertRaises(ValueError):
            coach.validate_request(request)

    def test_evidence_must_name_a_supported_citation_and_its_drill(self):
        citation = "1.first.estimateHigh"
        choices = {citation: "estimate"}
        request = {"kind": "evidence", "reps": [practice()], "choices": choices}
        self.assertEqual(coach.validate_request(request), "evidence")
        answer = {"citation": citation, "priorities": ["estimate"]}
        self.assertEqual(coach.validate_answer("evidence", answer, choices), answer)
        with self.assertRaises(ValueError):
            coach.validate_answer("evidence", {"citation": citation, "priorities": ["landmarks"]}, choices)

    def test_api_key_login_cannot_dispatch_a_model_call(self):
        with patch.object(coach.subprocess, "run", return_value=subprocess.CompletedProcess(
                ["codex"], 0, "Logged in using API key", "")) as command:
            with self.assertRaisesRegex(RuntimeError, "ChatGPT subscription"):
                coach.infer({"kind": "rep", "reps": [practice()]}, "rep")
            self.assertEqual(command.call_count, 1)

    def test_chatgpt_exec_uses_fixed_model_and_isolated_environment(self):
        answer = {"observation": "Your estimate differed by one band.", "question": "Which reference band matched the view?"}
        outputs = [
            subprocess.CompletedProcess(["codex"], 0, "Logged in using ChatGPT", ""),
            subprocess.CompletedProcess(["codex"], 0, "\n".join(map(json.dumps, [
                {"type": "item.completed", "item": {"type": "agent_message", "text": json.dumps(answer)}},
                {"type": "turn.completed"},
            ])), ""),
        ]
        with patch.object(coach.subprocess, "run", side_effect=outputs) as command:
            self.assertEqual(coach.infer({"kind": "rep", "reps": [practice()]}, "rep"), answer)
            call = command.call_args
            self.assertIn('forced_login_method="chatgpt"', call.args[0])
            self.assertIn(coach.MODEL, call.args[0])
            self.assertNotIn("OPENAI_API_KEY", call.kwargs["env"])
            self.assertIn("--ephemeral", call.args[0])


if __name__ == "__main__":
    unittest.main()
