#!/bin/bash
# Run one opt-in test against an existing signed Release build-for-testing.
set -euo pipefail
if [[ $# != 4 ]]; then
  echo "usage: $0 {rules|local|gemini} signed.xctestrun iPhone-UDID new-result.xcresult" >&2
  exit 2
fi
case "$1" in
  rules) method=testFourProviderFreeRuleRecords ;;
  local) method=testFourLocalOnly ;;
  gemini) method=testFourRequestedGemini ;;
  *) exit 2 ;;
esac
[[ -f "$2" && -n "$3" && ! -e "$4" ]] || { echo "Check run file, device ID and new result path." >&2; exit 2; }
export TEST_RUNNER_INT4186_PHASE="$1"
exec xcodebuild test-without-building -xctestrun "$2" -destination "platform=iOS,id=$3" \
  -parallel-testing-enabled NO -resultBundlePath "$4" \
  "-only-testing:TrainerWorkflowTests/FrozenCoachingTests/$method"
