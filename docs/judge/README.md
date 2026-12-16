# Try the coaching follow-up

Airway Practice lets you mark a rendered airway view, lose it, recover it and compare your answers with authored references. You can try the complete exercise on an iPhone simulator. The two example histories and their explanations are bundled with the app.

This page records historical Firebase results. The current reviewed build uses the [paired OpenAI coach](../../README.md#pair-openai).

## Source and build

The app and UI tests in this check come from commit `320ca339c33cb28dcfa3a525c3754ab06d801191`. This evidence page is a later commit. The public project is `TabletopTrainer.xcodeproj`, scheme **TabletopTrainer**. The operator’s Firebase-enabled signed Release uses the same sources, version **0.3 (10)** and a separately registered Firebase configuration. Build number alone cannot distinguish revisions.

```sh
git clone https://github.com/IntuBlade/tabletop-airway-trainer.git
cd tabletop-airway-trainer
git checkout --detach 320ca339c33cb28dcfa3a525c3754ab06d801191
git rev-parse HEAD
open TabletopTrainer.xcodeproj
```

Choose an iPhone simulator running iOS 26 or later. In Xcode, choose **Product → Scheme → Edit Scheme → Run → Build Configuration → Release**, then Run. The checked-in public project runs without credentials, package setup or a model.

## Try it yourself

1. From home, choose **Explore two example sessions**. Open **High POGO estimates last**, then **Landmark misses last**. Each history has 14 of 16 scored landmark tags matched and 6 of 8 POGO estimates matched. Expand Rep 4 to inspect what happened. The app labels the explanation **Prewritten explanation** and names the built-in drill.
2. Choose **Start personal practice**. An abandoned rep adds nothing. Completing the first personal rep establishes a baseline. Returning to an example leaves your personal results intact.
3. Complete two guided personal reps, then start another from home. Mark both views and submit your own landmark tags and POGO ranges before the reveal. To reproduce the estimate comparison, choose 80–100% on the first marked view when its reference is 30–50%.
4. From the review, open **Debrief 3 guided reps**, read the verified finding and choose **Practice this next**. Complete that focused rep. The comparison shows both current marked images and uses the most recent compatible, completed personal rep. The automated example shows “Same band” for the current first view and “2 bands above” for the previous first view.

## Repeat the Release checks

The operator can keep the existing installation and personal history on the phone. Each selected workflow launches with `--empty-practice-history`, which clears only a dedicated workflow preferences suite. An ordinary launch uses personal history. Keep the existing installation for the separate frozen-case evaluation as well, since its first-attempt records live in Documents.

For a local simulator, use its UDID from `xcrun simctl list devices available`. These commands build the public project and run six checks against that build. Choose a new result path each time.

```sh
xcodebuild build-for-testing -project TabletopTrainer.xcodeproj -scheme TabletopTrainer \
  -configuration Release -destination "platform=iOS Simulator,id=$simulator_udid" \
  -derivedDataPath .build/judge
runfile=$(find .build/judge/Build/Products -maxdepth 1 -name '*.xctestrun')
Tools/CoachingReview/run-acceptance.sh simulator "$runfile" "$simulator_udid" judge.xcresult
```

For the signed iPhone build, the operator first builds for testing using the Firebase project and the existing signing setup. Run the following once with that Release test bundle. For the offline check, put the phone in Airplane Mode with Wi-Fi off and record those settings. Only the operator can attest to the radio state.

```sh
Tools/CoachingReview/run-acceptance.sh iphone "$signed_runfile" "$iphone_udid" signed-acceptance.xcresult
```

The four iPhone tests share the prefix `TrainerWorkflowTests/TrainerWorkflowTests/`.

| Exact method | What to inspect |
| --- | --- |
| `testPersonalDebriefStartsTheAssignedRepAndComparesTheLatestCompletedPractice` | Start with two completed reps, complete a third, open the debrief, abandon the assigned rep once, finish it on the next attempt and compare against rep three. |
| `testOfflineExamplesShowTheScriptedOrderAndBuiltInChoice` | Both named examples, their reversed order, prewritten provenance, built-in drills and empty personal history after inspection. |
| `testExampleRetriesEstablishThenUseOnlyPersonalPractice` | Start from both examples, establish a personal baseline, use it on the second rep, and revisit both examples. The personal debrief still contains two reps. |
| `testUnavailableCoachAndDeclinedConsentKeepThePersonalDrill` | Exercise the local-unavailable result on both a rep and a session, cancel both disclosures, check the retained drill and finding, then reopen session consent. |

The simulator adds `testEmptyHistoryLaunchDoesNotSaveIntoNormalPractice` and `testPublicBuildExplainsSetupAndOffersAnOptionalRepeatForACleanRep`. The first crosses ordinary and isolated launches. The second checks the genuine public configuration message after a clean rep.

The missing-model and example tests use an explicit isolated launch with `--no-model-requests`. This disables local inference. A cloud-allowed coaching request reaching the provider boundary fails that run before Firebase setup or a fetch. The public simulator test exposes the production consent controls with this switch. The Firebase-enabled build also requires a bundled configuration to expose those controls. The tests exercise cancellation and fallback, without measuring radio traffic or provider quality.

## Evidence

On November 28, 2026, the six public-project Release tests passed on an iPhone 17 Pro simulator running iOS 26.5 (23F77), with zero skips. The local result bundle `public-acceptance.xcresult` retains nine 1206 × 2622 screenshot attachments. The personal workflow completed four reps and compared the fourth with the third. In the isolation regression, an ordinary relaunch retained its original history after an isolated test rep.

A separate anonymous GitHub clone checked out the exact app/test SHA above. A fresh simulator installed the public Release project and passed the two-example walkthrough (`anonymous-install.xcresult`, one pass, zero skips). The checkout needed no Firebase plist. The offline Swift suite passed 58 tests, the scorer passed 11 tests, and both rules reproduced the frozen outputs with all five packet hashes matching.

The operator build compiled with Xcode 27.2 (27B52). The app, UI test runner and UI test bundle passed code-signature verification. The app identifier is `com.intublade.tabletoptrainer`, the signing team is `U7FYRC56QD`, and the app CDHash is `de09066de24d6c980777ed3493bd0bf2bd3dc4ee`. The signed run file is `TabletopTrainer_iphoneos27.2-arm64.xctestrun`, SHA-256 `e0ead44745ddaa29abd98d6b8693d7cf7ad40deaabc28b6dda9544c9ec8355f3`. The generated signed build and Firebase configuration stay with the operator. The UI test bundle CDHash is `51b560341a00c2ea62a9529ce7e2a631d9b2c2c9`. The app/test revision includes integration tip `b458a71`. Scorer preflight `5544696` changes only the comparison document. The separate INT-4186 runner targets only the four frozen cases per phase. The four personal acceptance selectors reserve no case slots.

The configured Release consent test passed on an iPhone 17 Pro simulator with iOS 26.5. The local result bundle `firebase-consent.xcresult` contains both disclosures. On this runtime, tapping outside the compact popover dismissed the request, retained the built-in drill and showed the declined status on the session. No model request was issued.

**Physical acceptance is pending.** The signed build is staged. A device result bundle and matching follow-up phone recording have yet to be supplied for this revision. Judge access for this revision uses the source checkout above. Availability of a matching TestFlight install has not been verified. The [scorer’s preflight and first-outcome table](../coaching-review/evaluation/comparison.md) tracks the separate eight model evaluations.

Open the matching result bundle in Xcode and select a test’s attachments. The personal workflow keeps **First marked view before reveal**, **Personal session debrief**, **Start assigned POGO estimate rep**, **Focused rep review** and **Previous personal rep comparison**. The example test keeps one screen for each named history. The consent test keeps **Rep cloud consent** and **Personal session cloud consent**. They contain scripted practice.

The provisional film’s final debrief and assigned-rep shots came from simulator revision `74149a8`. Its shot list identifies each earlier source. [Filmed revisions](silent-film.md). Signed build 9 is historical footage with older coaching output. Use the signed acceptance result for the tested app SHA when identifying physical-device shots for the follow-up film. A simulator screenshot establishes the displayed UI on that simulator. Physical model responses, actual routes and first-attempt scoring are recorded separately. [Frozen comparison](../coaching-review/evaluation/README.md). [Historical build log](../../BUILD-LOG.md).
