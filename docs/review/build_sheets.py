"""Rebuild the blank PDFs with Python, ReportLab and Pillow. No network inputs."""
import json
from hashlib import sha256
from pathlib import Path

from reportlab.lib.colors import HexColor, white
from reportlab.lib.pagesizes import landscape, letter
from reportlab.pdfgen.canvas import Canvas


HERE = Path(__file__).resolve().parent
ASSETS = HERE.parents[1] / "Core/Resources/GuidedAirway"
INK = HexColor("#19333B")
MUTED = HexColor("#435E65")
LINE = HexColor("#879A9D")
TEAL = HexColor("#0C655F")
BANDS = {"hidden": "0%", "narrow": "5-25%", "partial": "30-50%", "broad": "55-75%", "full": "80-100%"}


def text(pdf, x, y, value, size=11, *, bold=False, color=INK):
    pdf.setFont("Helvetica-Bold" if bold else "Helvetica", size)
    pdf.setFillColor(color)
    pdf.drawString(x, y, value)


def field(pdf, key, label, x, y, width, height=23, *, multiline=False):
    text(pdf, x, y + height + 6, label, 10, bold=True)
    pdf.acroForm.textfield(
        name=key, tooltip=label, x=x, y=y, width=width, height=height,
        fillColor=white, textColor=INK, borderColor=LINE, borderWidth=0.7,
        fontSize=11, maxlen=400 if multiline else 80,
        fieldFlags="multiline" if multiline else "",
    )


def packet_footer(pdf, version, app_reference):
    text(pdf, 36, 20, f"Airway Practice    /    Rendered training model    /    App reference {app_reference[:12]}    /    Packet {version[:12]}", 9, color=MUTED)
    text(pdf, 710, 20, f"{pdf.getPageNumber():02} / 14", 9, color=MUTED)


def cover(pdf, version, app_reference):
    text(pdf, 36, 570, "AIRWAY PRACTICE   /   EDUCATOR WORKSHEET", 10, bold=True, color=TEAL)
    text(pdf, 36, 527, "Review the airway references", 30, bold=True)
    text(pdf, 36, 500, "Assess the two landmark tags and the POGO range for each of the 13 modeled views.", 14)
    text(pdf, 36, 484, f"App reference (labels JSON, SHA-256)   {app_reference}", 9, color=MUTED)
    text(pdf, 36, 471, f"Packet (labels JSON and 13 images, SHA-256)   {version}", 9, color=MUTED)
    text(pdf, 36, 449, "Your review", 16, bold=True)
    field(pdf, "reviewer_role", "Reviewer role and relationship to this lesson (author or independent)", 36, 405, 370)
    field(pdf, "reviewer_code", "Reviewer code for returning this copy", 424, 405, 332)
    field(pdf, "reviewed_version", f"Packet reviewed (enter {version[:12]})", 36, 350, 370)
    field(pdf, "review_date", "Date reviewed", 424, 350, 332)
    text(pdf, 36, 311, "How to mark a frame", 16, bold=True)
    for y, line in [
        (289, "Read the plain view first. Then inspect the proposed scoring regions and POGO range. Work independently."),
        (271, "Select one decision per item. For a disputed or unscorable item, give the reason or a proposed correction."),
        (242, "Accepted"), (218, "Disputed"), (194, "Unscorable"),
        (167, "Leave unreviewed items blank. A withheld tag is an authored scoring decision you can accept or dispute."),
    ]:
        text(pdf, 36, y, line, bold=y in (242, 218, 194))
    text(pdf, 142, 242, "I would use this item as shown.")
    text(pdf, 142, 218, "I would change the region, visibility, scoring status or range.")
    text(pdf, 142, 194, "This view gives me too little information to judge the item reliably.")
    text(pdf, 36, 135, "What the range represents", 13, bold=True)
    text(pdf, 36, 116, "POGO uses visible glottic length from the anterior commissure to the interarytenoid notch. The model uses")
    text(pdf, 36, 100, "a posterior proxy at the transverse arytenoid and rounds the visible share to the nearest five percentage points.")
    text(pdf, 36, 70, "Drill selection has its own review. The lab milestone calls for two independent educators to reconcile differences.", 10)
    text(pdf, 36, 52, "BodyParts3D © The Database Center for Life Science. Posed and rendered for Airway Practice. CC BY 4.0.", 9, color=MUTED)
    pdf.linkURL("https://creativecommons.org/licenses/by/4.0/", (36, 49, 542, 64))
    packet_footer(pdf, version, app_reference)
    pdf.showPage()


def scoring_outline(pdf, region, x, y, width, height, key):
    # The lesson measures normalized coordinates from the top left of the PNG.
    cx = x + width * region["center"]["x"]
    cy = y + height * (1 - region["center"]["y"])
    rx = width * region["radiusX"]
    ry = height * region["radiusY"]
    pdf.saveState()
    if key == "renderedOpening":
        pdf.setDash(5, 3)
    for color, weight in [(INK, 3), (white, 1.25)]:
        pdf.setStrokeColor(color)
        pdf.setLineWidth(weight)
        pdf.ellipse(cx - rx, cy - ry, cx + rx, cy + ry)
    pdf.restoreState()


def frame_page(pdf, frame, version, app_reference):
    index = frame["id"]
    stem = f"frame_{index:02}"
    text(pdf, 36, 574, "AIRWAY PRACTICE   /   EDUCATOR WORKSHEET", 10, bold=True, color=TEAL)
    text(pdf, 36, 536, f"Frame {index + 1:02} of 13", 28, bold=True)
    text(pdf, 661, 540, frame["renderName"], 12, color=MUTED)
    text(pdf, 36, 509, "Plain view", 12, bold=True)
    text(pdf, 404, 509, "Authored scoring regions", 12, bold=True)
    for x in (36, 404):
        pdf.drawImage(str(ASSETS / frame["renderName"]), x, 280, width=352, height=220)
    for key in ("renderedEpiglottis", "renderedOpening"):
        if key in frame:
            scoring_outline(pdf, frame[key], 404, 280, 352, 220, key)
    opening = "Dashed outline"
    if frame.get("ambiguous") == "opening":
        opening = "Withheld from tag scoring"
    elif "renderedOpening" not in frame:
        opening = "Not visible"
    rows = [
        ("epiglottis", "Epiglottis", "Solid outline"),
        ("opening", "Glottic opening", opening),
        ("pogo", "POGO range", BANDS[frame["opening"]]),
    ]
    for x, label in [(36, "Item"), (182, "Authored reference"), (405, "Accepted"), (527, "Disputed"), (651, "Unscorable")]:
        text(pdf, x, 250, label, 11, bold=True, color=TEAL)
    for row, (key, label, authored) in enumerate(rows):
        y = 220 - 34 * row
        pdf.setStrokeColor(LINE)
        pdf.setLineWidth(.5)
        pdf.line(36, y + 18, 756, y + 18)
        text(pdf, 36, y, label, 12, bold=True)
        text(pdf, 182, y, authored, 12)
        for x, decision in [(423, "Accepted"), (544, "Disputed"), (674, "Unscorable")]:
            pdf.acroForm.radio(
                name=f"{stem}_{key}", value=decision, tooltip=f"Frame {index + 1}: {label}",
                x=x, y=y - 2, size=14, fieldFlags="radio", borderColor=MUTED,
                fillColor=white, textColor=TEAL,
            )
    field(pdf, stem + "_notes", "Item, reason and suggested correction (if any)", 36, 48, 720, 64, multiline=True)
    packet_footer(pdf, version, app_reference)
    pdf.showPage()


def educator_sheet():
    reference_data = (ASSETS / "references.json").read_bytes()
    frames = json.loads(reference_data)
    if [(f["id"], f["renderName"]) for f in frames] != [(i, f"lift-{i:02}.png") for i in range(13)]:
        raise ValueError("Expected the 13 public lesson frames, lift-00 through lift-12")
    digest = sha256(reference_data)
    app_reference = digest.hexdigest()
    for frame in frames:
        digest.update((ASSETS / frame["renderName"]).read_bytes())
    version = digest.hexdigest()
    pdf = Canvas(str(HERE / "educator-reference-review.pdf"), pagesize=landscape(letter), invariant=1)
    pdf.setTitle("Airway Practice | Independent educator reference review")
    cover(pdf, version, app_reference)
    for frame in frames:
        frame_page(pdf, frame, version, app_reference)
    pdf.save()


def usability_sheet():
    pdf = Canvas(str(HERE / "anonymous-usability.pdf"), pagesize=letter, invariant=1)
    pdf.setTitle("Airway Practice | Anonymous usability observation")
    text(pdf, 36, 753, "AIRWAY PRACTICE   /   OBSERVER WORKSHEET", 10, bold=True, color=TEAL)
    text(pdf, 36, 715, "One trainee, one practice task", 27, bold=True)
    text(pdf, 36, 687, "Use this sheet only for an authorized, voluntary observation on a working build.")
    text(pdf, 36, 670, "Ask permission to take anonymous notes. The trainee can stop at any time.")
    field(pdf, "build", "Build version or source revision", 36, 611, 225)
    field(pdf, "start_state", "Starting screen and available practice history", 277, 611, 299)
    text(pdf, 36, 575, "Read aloud once", 11, bold=True, color=TEAL)
    text(pdf, 36, 547, "“Do a rep, tell me what the feedback means,", 20, bold=True)
    text(pdf, 36, 521, "and start what you’d practise next.”", 20, bold=True)
    text(pdf, 36, 488, "Let the trainee choose where to go. Record what you see or hear. If a step is never")
    text(pdf, 36, 472, "reached, write “not observed.” If help is given, record when and what it was.")
    prompts = [
        ("completion", "Rep completion", "Did they reach the rep review? If they stopped, where?"),
        ("explanation", "Explanation of feedback", "What did the trainee say the feedback meant? Paraphrase anonymously."),
        ("next_drill", "Starting the next drill", "What did they choose? Which rep, if any, actually opened?"),
        ("hesitation", "Hesitation", "Where did they pause, backtrack or retry? Describe the action."),
        ("assistance", "Assistance", "What help did they request or receive, and at which step?"),
    ]
    for row, (key, label, prompt) in enumerate(prompts):
        y = 400 - 80 * row
        text(pdf, 36, y + 45, label, 13, bold=True)
        field(pdf, key, prompt, 36, y - 9, 540, 34, multiline=True)
    text(pdf, 36, 43, "Omit names, contacts, sites and patient details. Identifying footage and public attribution need separate permission.", 9)
    text(pdf, 36, 24, "Airway Practice    /    Anonymous usability observation", 9, color=MUTED)
    pdf.showPage()
    pdf.save()


if __name__ == "__main__":
    educator_sheet()
    usability_sheet()
