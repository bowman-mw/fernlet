#!/bin/bash
#
# watchos-build-selftest.sh — prove Scripts/watchos-build-check.sh is LOAD-BEARING. It plants a throwaway
# file holding `import ActivityKit` inside FernletFoundation, runs the check and asserts it FAILS on that
# import: iOS has ActivityKit and watchOS does not, so only a real watchOS build of the shared modules can
# fail there. Then it plants a main-actor slip in the watch app that the compiler reports as a warning whatever
# the flags say, and asserts the check fails on that warning although the build itself succeeds. Last, it
# removes the probe and asserts the clean tree passes. The probes are always cleaned up.
#
# USAGE:  Scripts/watchos-build-selftest.sh
set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT" || exit 99

PROBE="FernletKit/Sources/FernletFoundation/__WatchOSBuildSelfTestProbe.swift"
SLIP="App/FernletWatch/__WatchOSBuildSelfTestSlip.swift"
cleanup() { rm -f "$PROBE" "$SLIP"; }
trap cleanup EXIT

echo "==> watchOS build self-test (NEGATIVE): planting \`import ActivityKit\` into FernletFoundation"
cat > "$PROBE" <<'SWIFT'
// TEMPORARY probe written by Scripts/watchos-build-selftest.sh. Must never be committed.
import ActivityKit
SWIFT

OUT="$(Scripts/watchos-build-check.sh 2>&1)"
CODE=$?
echo "$OUT" | tail -6

if [ "$CODE" -eq 0 ]; then
  echo
  echo "WATCHOS SELF-TEST FAILED: the check built FernletFoundation with \`import ActivityKit\`."
  exit 1
fi
# grep without -q reads all of the output, so printf never writes into a closed pipe.
UNRESOLVED="$(printf '%s\n' "$OUT" | grep -i "unable to resolve module dependency: 'ActivityKit'")"
if [ -z "$UNRESOLVED" ]; then
  echo
  echo "WATCHOS SELF-TEST INCONCLUSIVE: the build failed (exit $CODE) but not on the probe's import."
  exit 1
fi
echo "WATCHOS SELF-TEST PASSED (negative): the planted import failed the watchOS build (exit $CODE)."

cleanup
echo
echo "==> watchOS build self-test (WARNING): planting a main-actor slip into the watch app"
cat > "$SLIP" <<'SWIFT'
// TEMPORARY probe written by Scripts/watchos-build-selftest.sh. Must never be committed.
enum WatchOSBuildSelfTestHome { static func number() -> Int { 1 } }
nonisolated func watchOSBuildSelfTestSlip() -> Int { WatchOSBuildSelfTestHome.number() }
SWIFT

OUT="$(Scripts/watchos-build-check.sh 2>&1)"
CODE=$?
echo "$OUT" | tail -3

if [ "$CODE" -eq 0 ]; then
  echo
  echo "WATCHOS SELF-TEST FAILED: the check passed a build that printed a warning."
  exit 1
fi
# What the check says after its own verdict: the slip has to be named there, not only in the build's output.
NAMED="$(printf '%s\n' "$OUT" | sed -n '/^WATCHOS BUILD FAILED: the build finished, but with these warnings:$/,$p' \
  | grep '__WatchOSBuildSelfTestSlip.swift:.* warning: call to main actor-isolated')"
if [ -z "$NAMED" ]; then
  echo
  echo "WATCHOS SELF-TEST INCONCLUSIVE: the check failed (exit $CODE) but did not name the slip's warning."
  echo "If the compiler now reports the slip as an error, plant something it still reports as a warning."
  exit 1
fi
echo "WATCHOS SELF-TEST PASSED (warning): the check failed on the slip's warning (exit $CODE)."

cleanup
trap - EXIT
echo
echo "==> watchOS build self-test (POSITIVE): re-running the check on the clean tree (expect pass)"
Scripts/watchos-build-check.sh
CLEAN=$?
if [ "$CLEAN" -ne 0 ]; then
  echo "WATCHOS SELF-TEST FAILED: the clean tree did not pass the watchOS build check (exit $CLEAN)."
  exit "$CLEAN"
fi
echo
echo "WATCHOS BUILD SELF-TEST PASSED — the check is a watchOS build, a warning fails it, and the clean tree passes it."
