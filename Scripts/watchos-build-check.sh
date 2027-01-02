#!/bin/bash
#
# watchos-build-check.sh — prove Fernlet's Apple Watch app builds for watchOS 27 (watch plan step 8).
#
# WHAT IT CHECKS: the `FernletWatch` scheme, so the watch app, its widgets, the guided run's shared files and the
# `WatchReady` product (FernletFoundation, FernletDomainCore and FernletDomainWords) compile for `generic/platform=watchOS`
# with warnings as errors. The app and its tests build for iOS alone, so an API watchOS lacks compiles clean
# there and fails only here. Tests/FernletTests/WatchBoundaryTests pins this script, its self-test, the CI
# step and the pre-push leg.
#
# WHY A DEVICE BUILD: `generic/platform=watchOS` compiles every architecture a watch runs, which a
# simulator build does not. Nothing is signed, so it needs no account. Whether a signed build that holds
# the watch app passes App Store validation is a different question, and this script does not answer it.
#
# WHY ITS OWN DERIVED DATA: FERNLET_WATCHOS_DERIVED_DATA, or FernletKit/build/watchos-check (gitignored).
# It does not read FERNLET_DERIVED_DATA, so a watch build never mixes into an iOS one.
# Give the variable a folder nothing else builds into: this script empties its Build folder (below).
#
# POWER-OF-10 RULE 10: the third strict build, with the same overrides as the other two, because Xcode
# passes `-suppress-warnings` to every local-package target unless the command lifts it.
#
# WHY IT READS THE OUTPUT: those flags do not raise every warning. The watch app is in Swift 5 mode with
# SWIFT_DEFAULT_ACTOR_ISOLATION=MainActor. When nonisolated code uses something that is main-actor only by that
# default, the compiler holds the diagnostic at a warning, and neither -warnings-as-errors nor
# `-Werror ActorIsolatedCall` raises it (Swift 6.4). With @MainActor written out, or in Swift 6 mode, it is an
# error. So any `warning:` line fails this check but one: the App Intents tool saying it had nothing to do.
#
# WHY IT MAY BUILD FROM SCRATCH: xcodebuild prints a file's warnings only when it compiles that file, so a second
# run over the same derived data would print none and pass. Only a run that passed leaves the marker that lets
# the next one build on it.
#
# USAGE:  Scripts/watchos-build-check.sh
set -o pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED="${FERNLET_WATCHOS_DERIVED_DATA:-$REPO_ROOT/FernletKit/build/watchos-check}"

LOG="$DERIVED/watchos-build-check.log"
PASSED="$DERIVED/watchos-build-check.passed"
APP_INTENTS_NOTICE='appintentsmetadataprocessor\[[0-9:]+\] warning: Metadata extraction skipped, no AppIntents\.framework dependency found$'

cd "$REPO_ROOT" || exit 99
# A git hook's environment would send SwiftPM's own `git` calls to this repository (see macos-build-check.sh).
unset $(git rev-parse --local-env-vars)
# Apple's `git` also hands a hook the macOS SDK as SDKROOT, which makes link steps warn (see spm-wall-check.sh).
unset SDKROOT CPATH LIBRARY_PATH

echo "==> The Apple Watch app for watchOS 27 (FernletWatch, with WatchReady)"
echo "    derived data: $DERIVED"
echo

mkdir -p "$DERIVED" || exit 99
[ -f "$PASSED" ] || rm -rf "$DERIVED/Build"
rm -f "$PASSED"

xcodebuild build -workspace Fernlet.xcworkspace -scheme FernletWatch -destination 'generic/platform=watchOS' \
  -derivedDataPath "$DERIVED" CODE_SIGNING_ALLOWED=NO \
  DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR \
  SUPPRESS_WARNINGS=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES \
  2>&1 | tee "$LOG"
CODE=$?

echo
if [ $CODE -ne 0 ]; then
  echo "WATCHOS BUILD FAILED (exit $CODE): the Apple Watch app no longer builds."
  echo "An API watchOS lacks reached it or a file it shares with the iPhone, or a warning appeared."
  exit $CODE
fi
if [ ! -d "$DERIVED/Build/Products/Debug-watchos/FernletWatch.app" ]; then
  echo "WATCHOS BUILD FAILED: no watch app under $DERIVED/Build/Products/Debug-watchos."
  exit 1
fi
# Its widgets (watch plan step 11) are a target the app embeds: without them no face and no card, and nothing else says so.
if [ ! -d "$DERIVED/Build/Products/Debug-watchos/FernletWatch.app/PlugIns/FernletWatchWidgets.appex" ]; then
  echo "WATCHOS BUILD FAILED: the watch app holds no FernletWatchWidgets.appex."
  exit 1
fi
# The compiler draws each warning a second time under the source line ("   |   `- warning:"); one copy is enough.
WARNINGS="$(grep -a 'warning:' "$LOG" | grep -aEv "$APP_INTENTS_NOTICE" | grep -aEv '^ *\|.*- warning:' | sort -u)"
if [ -n "$WARNINGS" ]; then
  echo "WATCHOS BUILD FAILED: the build finished, but with these warnings:"
  printf '%s\n' "$WARNINGS"
  exit 1
fi
touch "$PASSED"
echo "WATCHOS BUILD PASSED — the Apple Watch app built for watchOS 27 with zero warnings."
