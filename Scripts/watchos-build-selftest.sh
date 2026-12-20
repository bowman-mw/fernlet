#!/bin/bash
#
# watchos-build-selftest.sh — prove Scripts/watchos-build-check.sh is LOAD-BEARING. It plants a throwaway
# file holding `import ActivityKit` inside FernletFoundation, runs the check and asserts it FAILS on that
# import: iOS has ActivityKit and watchOS does not, so only a real watchOS build of the shared modules can
# fail there. It then removes the probe and asserts the clean tree passes. The probe is always cleaned up.
#
# USAGE:  Scripts/watchos-build-selftest.sh
set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT" || exit 99

PROBE="FernletKit/Sources/FernletFoundation/__WatchOSBuildSelfTestProbe.swift"
cleanup() { rm -f "$PROBE"; }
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
echo "WATCHOS BUILD SELF-TEST PASSED — the check is a watchOS build and the clean tree passes it."
