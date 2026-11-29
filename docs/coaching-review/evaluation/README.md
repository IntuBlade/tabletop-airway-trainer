# Running the signed four-case comparison

INT-4186 compares two rules run on the signed phone against their frozen outputs and eight first model-request outcomes from one installation of the standalone Airway Practice trainer. The rubric was assistant-selected at Andrew’s direction. No clinician or independent educator reviewed it. See [the frozen packet](../v1/README.md) and [the comparison](comparison.md).

## Operator handoff

The phone operator controls connectivity, the separate rules, local and Gemini invocations and the export. Keep the same installation and its Documents directory throughout. Record the actual build, source revision, physical device and observed network settings for each phase. The app cannot verify Airplane Mode from its own UI.

1. Integrate the harness and regenerate the local Firebase Xcode project to register the new UI test file. From the trainer repo use `TRAINER_FIREBASE=1 /usr/bin/ruby generate.rb` with the standalone trainer’s registered GoogleService-Info.plist. Build the TabletopTrainer scheme for testing in Release with the existing signing identity. The shared package checkout on this Mac is `/private/tmp/intublade-trainer-firebase/SourcePackages`. Xcode accepts `-clonedSourcePackagesDirPath` with that path and `-disableAutomaticPackageResolution`. Use the resulting signed Release `.xctestrun` for all three phases.
2. Run the rules phase once on the signed build. It records both rules per case without touching model slots or requesting inference. It can run independently, including after model evaluation.
3. With the iPhone in Airplane Mode and Wi-Fi off, run the local phase. After that phase finishes, restore connectivity and run the Gemini phase. Each invocation selects one test, one device, one iteration, with parallel tests off. Keep its result bundle even if the test fails.

```sh
Tools/CoachingReview/run-device.sh rules "$runfile" "$udid" "$output/rules.xcresult"
Tools/CoachingReview/run-device.sh local "$runfile" "$udid" "$output/local.xcresult"
Tools/CoachingReview/run-device.sh gemini "$runfile" "$udid" "$output/gemini.xcresult"
```

| Phase | Exact Xcode test identifier | Runner environment |
| --- | --- | --- |
| Rules only | `TrainerWorkflowTests/FrozenCoachingTests/testFourProviderFreeRuleRecords` | `TEST_RUNNER_INT4186_PHASE=rules` |
| Offline | `TrainerWorkflowTests/FrozenCoachingTests/testFourLocalOnly` | `TEST_RUNNER_INT4186_PHASE=local` |
| Online | `TrainerWorkflowTests/FrozenCoachingTests/testFourRequestedGemini` | `TEST_RUNNER_INT4186_PHASE=gemini` |

Xcode strips `TEST_RUNNER_` in the test process. Ordinary test runs and simulators skip these two tests. Each test visits K54, K92, K17 and K38 in order. The app argument is `--coaching-evaluation-case=K54` (substitute the case ID). The test also supplies `-AppleLanguages "(en)" -AppleLocale en_US` to make the display text reproducible. This Release entry opens only a named synthetic session. It exposes the normal debrief controls. The local test taps **Debrief on this iPhone**. The online test taps **Debrief with Gemini** and **Send 4 reps** for each case. A Gemini request can receive an iPhone response through the existing hybrid route.

The local action reserves the slot before dispatch. Showing the cloud consent prompt leaves the slot open until the learner confirms or declines. After admission, the synthetic attempt owns its result and saves it even when the learner navigates away. An existing reservation or an older completed capture for that pair prevents another evaluation request. A declined consent is retained. A reservation without a JSON result means the slot was claimed and the terminal outcome is unknown. It does not prove that a provider received the request. Keep that slot spent. Resuming a phase on the same installation skips used slots. Preserve all markers, JSON files and result bundles. Reinstalling or deleting the container invalidates this budget.

## Exporting the actual evidence

The app saves its own data under `Documents/CoachingEvidence` in the `com.intublade.tabletoptrainer` app container. Copy this directory, including the empty `.reserved` files. Each completed model slot has a UUID-named JSON. The rules phase writes `rules/<caseID>.json` with the actual platform, four chronological inputs and both observed choices. The scorer checks these against the frozen packet and reports signed iPhone and simulator evidence separately. The UI tests attach a screenshot for the finding and first drill of each observed result, and one consent screenshot in the Gemini phase. Attachments stay in the corresponding result bundle. The export can be scored with either or both phases present.

```sh
xcrun devicectl device copy from --device "$udid" --domain-type appDataContainer \
  --domain-identifier com.intublade.tabletoptrainer --source Documents/CoachingEvidence \
  --destination "$output/CoachingEvidence"
xcrun xcresulttool export attachments --path "$output/local.xcresult" --output-path "$output/local-screens"
xcrun xcresulttool export attachments --path "$output/gemini.xcresult" --output-path "$output/gemini-screens"
```

| JSON field | What the capture records |
| --- | --- |
| `schemaVersion`, `attemptID`, `recordedAt` | Integer 1, UUID matching the filename, ISO 8601 time |
| `caseID`, `request` | Frozen case ID and either `onDeviceOnly` or `cloudThenOnDevice` |
| `inputReps` | Exact chronological input of this synthetic case, used to match a saved response to an offline example |
| `actualRoute`, `modelVersion` | Responding route label and SDK model identifier when available |
| `disposition` | `accepted`, `rejected`, `unavailable` or `declined` |
| `providerJSON`, `rawAnswer` | Original structured response as a string, and decoded citation plus ordered priorities. Absent when no answer was returned |
| `displayed` | Summary, citation, finding, credit, ordered drills (focus, title, instruction), optional-repeat flag |

The reservation filename is `INT-4181-v1-<caseID>-<request>.reserved`. Screenshot attachment names start with `local-<caseID>` or `gemini-<caseID>`. Supply the copied folder and the two result bundles or exported screenshots to the report owner.

## Saved responses in the offline examples

The examples read completed synthetic captures on the device. To include an existing response in a fresh build, place its original UUID-named JSON in `Core/Resources/GuidedAirway/SavedCoachingResponses/`. The app checks the four recorded reps, case, original provider JSON, route and model version. A local match takes precedence for the same requested route. Without a matching capture, the example says so and shows the prewritten explanation. A saved selection is labeled with its original route and whether the app accepted it.

## Scoring without a provider

```sh
python3 Tools/CoachingReview/score.py "$output/CoachingEvidence" \
  --markdown "$output/comparison.md" --json "$output/comparison.json" \
  --revision "$tested_revision" --build "$tested_build" --device "$tested_device" \
  --local-condition "$observed_local_condition" --cloud-condition "$observed_cloud_condition" \
  --screenshots "$screenshot_locations"
```

The script verifies the frozen packet hashes, then joins each capture by case and requested route. The report preserves the actual responding route, fallback, raw and displayed answers, source file, timestamp and digest. Its JSON also retains the decoded model selection and any later attempts. With duplicate records, the earliest distinct timestamp wins and the duplicates trigger review. A tied earliest timestamp leaves the slot unresolved. An unrecognized display requires direct review. A contradicted displayed fact blocks release. Missing rows remain open, including when only reservations arrive.

The process exits 2 for unreadable input, 1 for a review hold or release blocker, and 0 for successful processing. Read the reported count to establish completeness. Cross-check actual screenshots and connectivity with the operator before making a signed-device claim. Offline regression data stays in temporary test directories.

```sh
Tools/CoachingReview/check.sh
swift test --filter CoachingEvaluationTests
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s Tools/CoachingReview -p test_score.py
```
