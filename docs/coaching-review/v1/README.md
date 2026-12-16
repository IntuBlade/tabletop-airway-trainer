# First-drill comparison · INT-4181-v1

These four scripted histories are fixed inputs for comparing first-drill choices in Airway Practice. Each contains four on-screen reps, oldest first. Every marked view has two scored landmark outcomes and a POGO estimate beside its reference. UUIDs and dates are stable synthetic identifiers. The interval between marks is four seconds on every rep.

## Review packet

Give a reviewer only `blind-review.pdf`. The four pages follow the A–D order originally presented to Andrew. The opaque prompt IDs connect those pages to the evaluation records. A reviewer can accept several choices or indicate insufficient evidence and give reasons. The worksheet contains no proposed answers or method names.

`key.json` freezes the acceptable first choices and their evidence requirements. Andrew delegated selection of the key after previously seeing the original pair and the existing rule. Attribution: **Assistant-selected at Andrew’s direction; no clinician or independent educator reviewed the key.** The blank worksheet is available for a separate review.

## Frozen records

- `inputs.json` contains the four chronological arrays of `RepSummary`, the POGO band legend and the exact session facts passed to either coaching route. The Swift fixture API is `CoachingFixture.allCases` and `fixture.reps`. Individual cases are `.fourClean`, `.landmarkMissesLast`, `.singleHighLast` and `.highEstimatesLast`.
- `rule-outputs.json` retains each unmodified local choice for each prompt ID. Each rule receives the same array used to generate the session facts. The rules return a drill choice alone.
- `SHA256SUMS` identifies the input, outputs, worksheet, key and these rule definitions. Preserve this packet when testing future versions. Record device or model observations separately.

## Rule definitions

**Most common focus.** Call the app's existing `RepSummary.sessionFocus`. Each rep votes for its first applicable focus in this order: a scored landmark difference or uncertainty, a POGO estimate difference, a lower recovered reference band or an interval over 12 seconds, otherwise angle. Count one vote per rep. Ties between session counts go to Landmarks, POGO estimate, Recovery, then Angle. The raw angle choice is retained, including when the on-screen controls cannot change angle.

**Latest scored miss.** Walk the reps from newest to oldest. Select the first rep with a scored landmark difference or uncertainty, a POGO difference or a lower recovered reference band. Apply that rep's existing priority (Landmarks, POGO estimate, Recovery). Withheld tags and interval alone do not establish a scored miss. A nonempty history without a scored miss yields an optional repeat for consistency.

## Local reproduction

From the repository root on a Mac with Xcode, run `Tools/CoachingReview/check.sh`. It compiles the Swift exporter, replays both rules, compares its two JSON records byte for byte and verifies the packet hashes. Intermediate files stay under `.build/INT-4181`. Run `swift test --scratch-path .build/INT-4181/DerivedData --filter CoachingFixtureTests` for the fixture contract.

To reproduce the worksheet, use Python with ReportLab 4.4.9 and run `python3 Tools/CoachingReview/print_sheet.py docs/coaching-review/v1/inputs.json .build/INT-4181/blind-review.pdf`. The renderer takes only the input file. Each page carries its input fingerprint.
