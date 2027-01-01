#!/bin/bash
#
# make-pack.sh — build the shore pack that App Store Connect hosts (ShorePack/README.md).
#
# It puts the full land and water file in place when it is missing (Scripts/fetch-world-shore.sh: the pinned GitHub
# release asset), checks its hash again, copies it with its licence notice and ShorePack/Manifest.json into a scratch
# folder, and packages that with Xcode's ba-package:
#
#   ShorePack/world-shore.aar   about 30 MB, gitignored; what is uploaded
#
# It uploads nothing. No build of the app needs the archive. Needs Xcode 26 or newer.
#
# Usage: Scripts/shore-pack/make-pack.sh

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PACK_DIR="$REPO_ROOT/ShorePack"
PACK="world-shore.aar"
FILE="$PACK_DIR/Shore/WorldShore.pack"
LICENSE="$REPO_ROOT/App/Fernlet/World/Atlas/WorldShore.LICENSE.txt"

if [ $# -ne 0 ]; then
  echo "usage: Scripts/shore-pack/make-pack.sh" >&2
  exit 2
fi

"$REPO_ROOT/Scripts/fetch-world-shore.sh"

# The hash the app's reader and the fetch script pin: one source, read from the fetch script.
PINNED="$(sed -n 's/^FULL_SHA256="\([0-9a-f]\{64\}\)"$/\1/p' "$REPO_ROOT/Scripts/fetch-world-shore.sh")"
ACTUAL="$(shasum -a 256 "$FILE" | awk '{print $1}')"
if [ -z "$PINNED" ] || [ "$ACTUAL" != "$PINNED" ]; then
  echo "error: $FILE has sha256 $ACTUAL, not the pinned ${PINNED:-(none found)}. Nothing was built." >&2
  exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/Shore"
cp "$PACK_DIR/Manifest.json" "$WORK/"
cp "$FILE" "$WORK/Shore/WorldShore.pack"
cp "$LICENSE" "$WORK/Shore/WorldShore.LICENSE.txt"

cd "$WORK"
xcrun ba-package Manifest.json --output-path "$WORK/$PACK" --quiet
mv -f "$WORK/$PACK" "$PACK_DIR/$PACK"
ls -l "$PACK_DIR/$PACK"
