#!/bin/bash
#
# watchos-build-check.sh — prove Fernlet's Apple Watch app builds for watchOS 27 (watch plan step 8).
#
# WHAT IT CHECKS: the `FernletWatch` scheme, so the watch app, the guided run's shared files and the
# `WatchReady` product (FernletFoundation and FernletDomainModel) compile for `generic/platform=watchOS`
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
#
# POWER-OF-10 RULE 10: the third strict build, with the same overrides as the other two, because Xcode
# passes `-suppress-warnings` to every local-package target unless the command lifts it.
#
# USAGE:  Scripts/watchos-build-check.sh
set -o pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED="${FERNLET_WATCHOS_DERIVED_DATA:-$REPO_ROOT/FernletKit/build/watchos-check}"

cd "$REPO_ROOT" || exit 99
# A git hook's environment would send SwiftPM's own `git` calls to this repository (see macos-build-check.sh).
unset $(git rev-parse --local-env-vars)

echo "==> The Apple Watch app for watchOS 27 (FernletWatch, with WatchReady)"
echo "    derived data: $DERIVED"
echo

xcodebuild build -workspace Fernlet.xcworkspace -scheme FernletWatch -destination 'generic/platform=watchOS' \
  -derivedDataPath "$DERIVED" CODE_SIGNING_ALLOWED=NO \
  DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR \
  SUPPRESS_WARNINGS=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES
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
echo "WATCHOS BUILD PASSED — the Apple Watch app built for watchOS 27 with zero warnings."
