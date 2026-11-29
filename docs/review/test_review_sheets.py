"""Acceptance checks on the blank PDFs a reviewer receives. Run with unittest."""
import hashlib
import unittest
from pathlib import Path

from PIL import Image, ImageChops
from pypdf import PdfReader


HERE = Path(__file__).resolve().parent


class ReviewSheets(unittest.TestCase):
    def test_each_public_frame_has_three_independent_blank_decisions(self):
        packet = PdfReader(HERE / "educator-reference-review.pdf")
        fields = packet.get_fields()
        self.assertTrue({"reviewer_code", "reviewer_role", "reviewed_version"} <= fields.keys())
        self.assertTrue(all(field.get("/V") in (None, "", "/Off") for field in fields.values()))
        assets = HERE.parents[1] / "Core/Resources/GuidedAirway"
        files = [assets / "references.json", *sorted(assets.glob("lift-*.png"))]
        version = hashlib.sha256(b"".join(path.read_bytes() for path in files)).hexdigest()[:12]
        self.assertEqual(len(packet.pages), 14)
        app_reference = hashlib.sha256(files[0].read_bytes()).hexdigest()
        self.assertIn(app_reference, packet.pages[0].extract_text())
        self.assertIn(hashlib.sha256(b"".join(path.read_bytes() for path in files)).hexdigest(), packet.pages[0].extract_text())
        for page in packet.pages:
            self.assertIn("App reference " + app_reference[:12], page.extract_text())
            self.assertIn("Packet " + version, page.extract_text())
        for index, page in enumerate(packet.pages[1:]):
            with self.subTest(frame=index):
                self.assertIn(f"lift-{index:02}.png", page.extract_text())
                self.assertEqual(len(page.images), 1)
                asset = assets / f"lift-{index:02}.png"
                with Image.open(asset) as original:
                    difference = ImageChops.difference(original.convert("RGB"), page.images[0].image.convert("RGB"))
                self.assertIsNone(difference.getbbox(), "PDF frame differs from the public PNG")
                for item in ("epiglottis", "opening", "pogo"):
                    field = fields[f"frame_{index:02}_{item}"]
                    self.assertIn(field.get("/V"), (None, "/Off"))
                    options = set()
                    for child in field["/Kids"]:
                        widget = child.get_object()
                        self.assertEqual(widget["/P"], page)
                        self.assertEqual(widget["/AS"], "/Off")
                        options.update(widget["/AP"]["/N"])
                    self.assertEqual(options, {"/Off", "/Accepted", "/Disputed", "/Unscorable"})
        self.assertIn("Not visible", packet.pages[3].extract_text())
        self.assertIn("Withheld", packet.pages[4].extract_text())
        self.assertIn("5-25%", packet.pages[4].extract_text())

    def test_observer_can_record_the_neutral_task_anonymously(self):
        sheet = PdfReader(HERE / "anonymous-usability.pdf")
        self.assertEqual(len(sheet.pages), 1)
        task = "Do a rep, tell me what the feedback means, and start what you’d practise next."
        self.assertIn(task, " ".join(sheet.pages[0].extract_text().split()))
        fields = sheet.get_fields()
        self.assertEqual(set(fields), {
            "build", "start_state", "completion", "explanation", "next_drill", "hesitation", "assistance",
        })
        self.assertTrue(all(field.get("/V") == "" for field in fields.values()))


if __name__ == "__main__":
    unittest.main()
