#!/bin/bash
#
# make-pack.sh — build the branded food pack that App Store Connect hosts (BrandedFoodPack/README.md).
#
# It downloads the published database (364,457 USDA FoodData Central branded products, the GitHub
# Release asset pinned below), checks its SHA-256, rewrites it in the compact layout with slim rows (which
# compares every row with the source), and packages it with Xcode's ba-package:
#
#   BrandedFoodPack/Foods/BrandedFoods-v2.sqlite   66 MB, gitignored; the tests and probes read it
#   BrandedFoodPack/branded-foods.aar              36 MB, gitignored; what is uploaded
#
# No build of the app needs either file. Needs Xcode 26 or newer and the system python3.
#
# A regenerated database is a NEW release asset and a NEW file name (v3, …): move the pins here, the
# manifest's selector and AppleHostedFoodPack.databasePath in the same commit. Never reuse a name:
# an app may hold the old file open while its pack is replaced.
#
# Usage: Scripts/branded-catalog/make-pack.sh [published.sqlite]
#   With a path it uses that copy of the published database instead of downloading, if its hash matches.

set -euo pipefail

TAG="branded-food-catalog-v1"
URL="https://github.com/bowman-mw/fernlet/releases/download/${TAG}/FoodCatalogBranded.sqlite.gz"
SHA256="7dc78cb95401f7a17cc1b078fbe2a54fd1493019f8fc7864218635ce49a5b5a6"
DATABASE="Foods/BrandedFoods-v2.sqlite"
PACK="branded-foods.aar"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PACK_DIR="$REPO_ROOT/BrandedFoodPack"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

SOURCE="${1:-}"
if [ -z "$SOURCE" ]; then
  SOURCE="$WORK/published.sqlite"
  echo "branded foods: downloading $TAG …"
  curl --fail --location --silent --show-error --retry 3 --retry-delay 5 --max-time 900 \
    --output "$SOURCE.gz" "$URL"
  gunzip "$SOURCE.gz"
fi

ACTUAL="$(shasum -a 256 "$SOURCE" | awk '{print $1}')"
if [ "$ACTUAL" != "$SHA256" ]; then
  echo "error: the published database's sha256 is $ACTUAL, not the pinned $SHA256; nothing was built." >&2
  exit 1
fi

mkdir -p "$PACK_DIR/Foods"
python3 "$REPO_ROOT/Scripts/food-catalog/compact_catalog.py" --slim "$SOURCE" "$PACK_DIR/$DATABASE"

cd "$PACK_DIR"
rm -f "$PACK"
xcrun ba-package Manifest.json --output-path "$PACK" --quiet
ls -l "$PACK_DIR/$DATABASE" "$PACK_DIR/$PACK"
