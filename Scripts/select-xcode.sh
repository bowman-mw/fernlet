#!/bin/bash
# select-xcode.sh — pick the Xcode a hosted macOS runner builds and tests Fernlet with.
#
# WHAT IT PICKS: the newest RELEASED Xcode 27 or later (never a beta or a release candidate: the shipped
# builds use a released one) that has an iPhone 17 simulator running its own SDK's iOS. A floor, not a
# pin: a pinned minor version is how S3 Wall once fell back to Xcode 16.4 and failed on every run.
#   * Xcode 27, because iOS 27 is the app's minimum (since 2026-12-18) and a deployment target above the
#     SDK is a hard build error.
#   * Its own simulator, because an image can carry an Xcode before its simulators (20261216.0451 had
#     27.3 with iOS 27.0 to 27.2). A newer Xcode without one is passed over with a warning.
# With no such pair it fails, in seconds, naming what is missing. Never a silent fallback.
#
# WHAT IT EXPORTS, to $GITHUB_ENV: DEVELOPER_DIR.
#
# WHO CALLS IT: s3-wall.yml and every job of scheduled-report.yml. xcode-27.yml keeps a step of its own,
# which also exports that simulator's id.
#
# USAGE:  Scripts/select-xcode.sh      (prints the pick; off GitHub it exports nothing)
set -euo pipefail
shopt -s nullglob nocasematch

candidates=""
# R2: bounded by the Xcodes on the machine.
for app in /Applications/Xcode*.app; do
  case "$app" in *beta*|*release_candidate*|*_rc*) continue ;; esac
  version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
    "$app/Contents/Info.plist" 2>/dev/null)" || continue
  major="${version%%.*}"
  case "$major" in ''|*[!0-9]*) continue ;; esac
  [ "$major" -ge 27 ] || continue
  candidates="$candidates$version $app/Contents/Developer"$'\n'
done
if [ -z "$candidates" ]; then
  echo "::error::No released Xcode 27 or newer on this runner. Fernlet's minimum is iOS 27, so it needs the iOS 27 SDK."
  ls -d /Applications/Xcode*.app || true
  exit 1
fi

picked=""
# R2: bounded by the candidates, newest first.
while read -r version dir; do
  [ -n "$dir" ] || continue
  sdk="$(DEVELOPER_DIR="$dir" xcodebuild -version -sdk iphonesimulator SDKVersion </dev/null | head -1)"
  case "${sdk%%.*}" in ''|*[!0-9]*) continue ;; esac
  [ "${sdk%%.*}" -ge 27 ] || continue
  found="$(DEVELOPER_DIR="$dir" xcrun simctl list -j devices available </dev/null | python3 -c '
import json, sys
# Runtime ids read "...SimRuntime.iOS-27-2", some with a device suffix ("-iPhone19-4").
want = ["iOS", *sys.argv[1].split(".")[:2]]
print(any(d["name"] == "iPhone 17"
          for runtime, devices in json.load(sys.stdin)["devices"].items()
          if runtime.rsplit(".", 1)[-1].split("-")[:3] == want
          for d in devices))
' "$sdk")"
  if [ "$found" = "True" ]; then picked="$dir"; break; fi
  echo "::warning::Passed over Xcode $version: this runner has no iPhone 17 simulator on its iOS $sdk."
done < <(printf '%s' "$candidates" | sort -rV)
if [ -z "$picked" ]; then
  echo "::error::No Xcode 27 or newer here has an iPhone 17 simulator on its own iOS. Do not substitute another device or iOS."
  xcrun simctl list devices available || true
  exit 1
fi

echo "Selected Xcode $version ($picked), iOS SDK $sdk"
if [ -n "${GITHUB_ENV:-}" ]; then echo "DEVELOPER_DIR=$picked" >> "$GITHUB_ENV"; fi
DEVELOPER_DIR="$picked" xcodebuild -version
DEVELOPER_DIR="$picked" swift --version
