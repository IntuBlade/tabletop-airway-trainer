# Airway Practice review materials

[Educator reference review](educator-reference-review.pdf) · [Anonymous usability observation](anonymous-usability.pdf)

Fill a copy in a PDF reader or print it at letter size. The educator packet uses landscape pages. The observation sheet uses portrait. The repository copies are blank.

## Educator review

Give each authorized reviewer a separate copy for independent use. Ask for a reviewer code, role and relationship to the lesson, reviewed reference version, and date. Each frame has a plain view, the authored scoring regions, three independent decisions and room for corrections. A blank means the reviewer did not assess the item. The form can remain partially completed.

The packet adapts the INT-4174 frame sheet. It keeps the published frame order, landmark ellipses, withheld tag and POGO bands. The drill-selection key for INT-4181 is a separate review. For the lab milestone, retain two educators’ original judgments and reconcile item-level differences for the same reference set. This packet alone supplies no reconciliation or endorsement.

## Voluntary trainee observation

Obtain approval before contacting anyone. If an authorized trainee volunteers, use a working build with a session debrief accessible after the rep. Start at the home screen and record the build and actual starting state. Read the task verbatim. Keep notes anonymous and record only observed actions or explanations. Without a session, leave the sheet blank. Identifying footage or public attribution requires separate permission. One observation can describe usability on the tested build. It cannot establish learning or clinical transfer.

## Source and verification

Run from the repository root with Python 3, ReportLab and Pillow. The acceptance checks also use pypdf.

```sh
python3 docs/review/build_sheets.py
python3 docs/review/test_review_sheets.py
```

The source reads only [the public lesson](../../Core/Resources/GuidedAirway/ATTRIBUTION.md), using its 13 PNGs and `references.json`. The cover prints both SHA-256 digests in full. Every page shows their first 12 digits. App reference identifies the JSON bytes, matching the reference stored in a personal session. Packet identifies those bytes followed by the 13 PNGs in ascending frame order. Keep completed copies outside the public repository.
