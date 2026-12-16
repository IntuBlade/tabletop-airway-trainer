#!/bin/sh
# Re-run both Swift rules locally, then compare the records to the frozen packet.
set -eu
cd "$(dirname "$0")/../.."
build=.build/INT-4181/replay
frozen=docs/coaching-review/v1
mkdir -p "$build/module-cache"
swiftc -module-cache-path "$build/module-cache" Core/*.swift Tools/CoachingReview/main.swift -o "$build/replay"
"$build/replay" "$build"
cmp "$build/inputs.json" "$frozen/inputs.json"
cmp "$build/rule-outputs.json" "$frozen/rule-outputs.json"
(cd "$frozen" && shasum -a 256 -c SHA256SUMS)
