"""Print one neutral worksheet per history using only the frozen input JSON."""
import hashlib
import json
from pathlib import Path
import sys

from reportlab import rl_config
from reportlab.lib.colors import HexColor
from reportlab.lib.pagesizes import letter
from reportlab.pdfgen import canvas


def print_sheet(inputs, output):
    raw = inputs.read_bytes()
    packet = json.loads(raw)
    digest = hashlib.sha256(raw).hexdigest()[:12]
    rl_config.useA85 = False
    page = canvas.Canvas(str(output), pagesize=letter, invariant=True, pageCompression=1)
    page.setTitle("Airway Practice | Next drill review")
    ink = HexColor("#152c36")
    muted = HexColor("#405660")

    def line(x, y, words, size=11, bold=False):
        page.setFillColor(ink if bold else muted)
        page.setFont("Helvetica-Bold" if bold else "Helvetica", size)
        page.drawString(x, y, words)

    tag = {
        "Matches the reference": "Match", "Review the reference": "Different",
        "Marked unsure": "Unsure", "Withheld": "Withheld",
    }
    bands = packet["pogoBands"]
    for case in packet["cases"]:
        line(42, 747, "AIRWAY PRACTICE   /   NEXT DRILL REVIEW", 10, True)
        line(42, 713, f"History {case['letter']}   /   {case['promptID']}", 25, True)
        line(42, 684, "Which first drill would you accept for the next on-screen rep?")
        line(42, 667, "Read the four simulated reps from oldest to newest. Compare each estimate to its reference.")
        line(42, 650, "Mark all defensible choices and explain each one with the relevant rep and view.")

        columns = [45, 76, 152, 236, 332, 410, 502]
        headers = ["Rep", "View", "Epiglottis", "Opening tag", "Estimate", "Reference", "Interval*"]
        for x, heading in zip(columns, headers):
            line(x, 610, heading, 10, True)
        y = 584
        for index, rep in enumerate(case["reps"], 1):
            for key in ("first", "recovered"):
                view = rep[key]
                cells = [str(index), key.capitalize(), tag[view["epiglottis"]], tag[view["opening"]],
                         bands[view["estimate"]], bands[view["reference"]],
                         f"{rep['recoverySeconds']:g} s" if key == "recovered" else ""]
                for x, cell in zip(columns, cells):
                    line(x, y, cell, 10)
                y -= 18
            page.setStrokeColor(HexColor("#b9c3c7"))
            page.line(42, y + 10, 570, y + 10)
            y -= 8
        line(42, 400, "*Time between the first and recovered marks. Withheld tags are unscored.", 9)
        line(42, 367, "Acceptable first choices", 13, True)
        options = ["Landmarks", "POGO estimate", "Recovery", "Optional repeat for consistency",
                   "Insufficient evidence for a corrective priority"]
        for i, option in enumerate(options):
            y = 343 - i * 20
            page.setStrokeColor(ink)
            page.rect(44, y - 1, 9, 9)
            line(64, y, option)
        line(42, 227, "Reason for each choice (include rep and view)", 11, True)
        for y in (204, 179, 154):
            page.line(42, y, 570, y)
        line(42, 119, "Reviewer ______________________   Role ______________________   Date __________", 10)
        line(42, 95, "Prior familiarity with these histories or comparison methods __________________________", 10)
        line(42, 42, f"{packet['version']}   /   input {digest}", 9)
        page.showPage()
    page.save()


if __name__ == "__main__":
    print_sheet(Path(sys.argv[1]), Path(sys.argv[2]))
