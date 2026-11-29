#!/bin/bash
# Run the non-inference acceptance checks against one built Release app.
set -euo pipefail
if [[ $# != 4 ]]; then
  echo "usage: $0 {iphone|simulator} Release.xctestrun destination-UDID new.xcresult" >&2
  exit 2
fi
tests=(
  testPersonalDebriefStartsTheAssignedRepAndComparesTheLatestCompletedPractice
  testOfflineExamplesShowTheScriptedOrderAndBuiltInChoice
  testExampleRetriesEstablishThenUseOnlyPersonalPractice
  testUnavailableCoachAndDeclinedConsentKeepThePersonalDrill
)
case "$1" in
  iphone) platform=iOS; products=Release-iphoneos ;;
  simulator)
    platform='iOS Simulator'
    products=Release-iphonesimulator
    tests+=(testEmptyHistoryLaunchDoesNotSaveIntoNormalPractice
            testPublicBuildExplainsSetupAndOffersAnOptionalRepeatForACleanRep)
    ;;
  *) exit 2 ;;
esac
[[ -f "$2" && -n "$3" && ! -e "$4" ]] || { echo "Check run file, destination ID and new result path." >&2; exit 2; }
run_contents=$(plutil -convert xml1 -o - "$2")
[[ "$run_contents" == *"/$products/TrainerWorkflowTests-Runner.app"* ]] || {
  echo "Expected a trainer UI test runner built in $products." >&2
  exit 2
}
selection=()
for method in "${tests[@]}"; do
  selection+=("-only-testing:TrainerWorkflowTests/TrainerWorkflowTests/$method")
done
exec xcodebuild test-without-building -xctestrun "$2" -destination "platform=$platform,id=$3" \
  -parallel-testing-enabled NO -test-iterations 1 -resultBundlePath "$4" "${selection[@]}"
