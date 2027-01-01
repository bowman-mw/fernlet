#!/bin/bash
#
# fetch-world-shore.sh — put the World map's two land and water packs in place (Docs/World-Shore-Pack.md).
#
#   App/Fernlet/World/Atlas/WorldShoreBasic.pack   7 MB, ships in the app
#   ShorePack/Shore/WorldShore.pack                30 MB, the full pack: it goes into the Apple-hosted pack
#                                                  (Scripts/shore-pack/make-pack.sh), and the tests read it
#
# Both are OpenStreetMap data under the ODbL, gitignored and kept out of the repository's history, so a fresh clone
# has neither. A Debug build goes on without the basic pack and the map falls back to the atlas's coarser land, while
# the Fernlet target's "Ensure world shore pack" phase fails any other build rather than ship the app without it.
# Xcode Cloud clones fresh for every build, so its post-clone hooks run this. Runnable by hand from any checkout.
#
# It downloads each pinned GitHub Release asset, checks its SHA-256 against the pin, and only then moves it into
# place. A pack already there with the pinned hash is left alone. A different one is refused unless `--force`.
# A checkout from before the full pack left the app has it at App/Fernlet/World/Atlas/WorldShore.pack: it is moved
# to its new place, not downloaded again. When the basic pack's release can't be reached, and the full pack and
# numpy are here, the basic pack is made from the full one and kept only if it has the pinned hash.
#
# Moving to a regenerated pack: publish a NEW release (`world-shore-v2`, …), and move the tag and hash below and
# `WorldShoreMask.expectedSHA256` (or `basicExpectedSHA256`) in the same commit. A published asset is never replaced
# in place, so an old commit still builds the pack it was tested with, and the ODbL's public copy of each shipped pack
# stays available.
#
# Usage: Scripts/fetch-world-shore.sh [--force] [--basic-only]
#   --basic-only   only the pack the app ships with (what an app build needs; Xcode Cloud passes it)

set -euo pipefail

FULL_TAG="world-shore-v1"
FULL_URL="https://github.com/bowman-mw/fernlet/releases/download/${FULL_TAG}/WorldShore.pack"
FULL_SHA256="1b6bbe3954541ab9c3169e02eb5005c4d4ebc18035f65f1ccf0bddb42c0e4a60"
BASIC_TAG="world-shore-basic-v1"
BASIC_URL="https://github.com/bowman-mw/fernlet/releases/download/${BASIC_TAG}/WorldShoreBasic.pack"
BASIC_SHA256="6aef6e394f557bd37087046508586dd58383ecb34c5577c6cb8eb5fe7956e6c5"

FORCE=0
BASIC_ONLY=0
for ARG in "$@"; do
  case "$ARG" in
    --force) FORCE=1 ;;
    --basic-only) BASIC_ONLY=1 ;;
    *) echo "usage: Scripts/fetch-world-shore.sh [--force] [--basic-only]" >&2; exit 2 ;;
  esac
done

REPO_ROOT="${CI_PRIMARY_REPOSITORY_PATH:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
FULL_DEST="$REPO_ROOT/ShorePack/Shore/WorldShore.pack"
FULL_OLD="$REPO_ROOT/App/Fernlet/World/Atlas/WorldShore.pack"
BASIC_DEST="$REPO_ROOT/App/Fernlet/World/Atlas/WorldShoreBasic.pack"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

sha256_of() {
  shasum -a 256 "$1" | awk '{print $1}'
}

# in_place DEST SHA TAG: 0 when DEST already holds the pinned pack; exits when it holds another and --force is off.
in_place() {
  [ -s "$1" ] || return 1
  if [ "$(sha256_of "$1")" = "$2" ]; then
    echo "world shore: $3 already in place."
    return 0
  fi
  if [ "$FORCE" -ne 1 ]; then
    echo "error: $1 holds a different pack than $3; pass --force to replace it." >&2
    exit 1
  fi
  return 1
}

# download URL SHA DEST TAG: fetches, checks, installs; 1 when the download or the check fails.
download() {
  local name
  name="$(basename "$3")"
  echo "world shore: downloading $4 …"
  if ! curl --fail --location --silent --show-error --retry 3 --retry-delay 5 --max-time 600 \
    --output "$WORK/$name" "$1"; then
    return 1
  fi
  local actual
  actual="$(sha256_of "$WORK/$name")"
  if [ "$actual" != "$2" ]; then
    echo "error: the downloaded $name's sha256 is $actual, not the pinned $2; nothing was installed." >&2
    return 1
  fi
  mkdir -p "$(dirname "$3")"
  mv -f "$WORK/$name" "$3"
  echo "world shore: $4 installed at ${3#"$REPO_ROOT"/}."
}

# The full pack's old home is inside the app's folder, where it must not stay.
if [ -s "$FULL_OLD" ]; then
  if [ ! -s "$FULL_DEST" ] && [ "$(sha256_of "$FULL_OLD")" = "$FULL_SHA256" ]; then
    mkdir -p "$(dirname "$FULL_DEST")"
    mv -f "$FULL_OLD" "$FULL_DEST"
    echo "world shore: moved the full pack from the app's folder to ShorePack/Shore/."
  else
    rm -f "$FULL_OLD"
    echo "world shore: removed the full pack left in the app's folder."
  fi
fi

if [ "$BASIC_ONLY" -ne 1 ] && ! in_place "$FULL_DEST" "$FULL_SHA256" "$FULL_TAG"; then
  download "$FULL_URL" "$FULL_SHA256" "$FULL_DEST" "$FULL_TAG" || exit 1
fi

if ! in_place "$BASIC_DEST" "$BASIC_SHA256" "$BASIC_TAG"; then
  if ! download "$BASIC_URL" "$BASIC_SHA256" "$BASIC_DEST" "$BASIC_TAG"; then
    if [ -s "$FULL_DEST" ] && python3 -c 'import numpy' 2>/dev/null; then
      echo "world shore: making the basic pack from the full one …"
      python3 "$REPO_ROOT/Scripts/world-atlas/build_world_shore_basic.py" --full "$FULL_DEST" --out "$WORK/WorldShoreBasic.pack"
      ACTUAL="$(sha256_of "$WORK/WorldShoreBasic.pack")"
      if [ "$ACTUAL" != "$BASIC_SHA256" ]; then
        echo "error: the basic pack made here has sha256 $ACTUAL, not the pinned $BASIC_SHA256; nothing was installed." >&2
        exit 1
      fi
      mv -f "$WORK/WorldShoreBasic.pack" "$BASIC_DEST"
      echo "world shore: $BASIC_TAG made and installed at App/Fernlet/World/Atlas/WorldShoreBasic.pack."
    else
      echo "error: $BASIC_TAG could not be downloaded, and it can't be made here (needs the full pack and numpy)." >&2
      exit 1
    fi
  fi
fi
