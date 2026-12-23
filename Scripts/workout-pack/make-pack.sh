#!/bin/bash
#
# make-pack.sh — build the workout pack that App Store Connect hosts (WorkoutPack/README.md, "Upload").
#
# It validates WorkoutPack/Workouts, copies it into a scratch folder with WorkoutPack/Manifest.json and
# packages it with Xcode's ba-package:
#
#   WorkoutPack/workout-exercises.aar   about 4 MB, gitignored; what is uploaded
#
# It refuses a packVersion that is not above every manifest in WorkoutPack/Published: phones take a pack
# only when it is newer than the copy in their app. Set the version with `convert --pack-version N`.
# No build of the app needs the archive. Needs Xcode 26 or newer and the system python3.
#
# Usage: Scripts/workout-pack/make-pack.sh [--trial N]
#   --trial N   for ba-serve only, never for upload: the pack says version N, the repo keeps its own, and
#               the archive is WorkoutPack/workout-exercises-trial.aar

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PACK_DIR="$REPO_ROOT/WorkoutPack"
PACK="workout-exercises.aar"
TRIAL=""
if [ $# -gt 0 ]; then
  if [ "$1" != "--trial" ] || ! [[ "${2:-}" =~ ^[1-9][0-9]*$ ]] || [ $# -ne 2 ]; then
    echo "usage: Scripts/workout-pack/make-pack.sh [--trial N]" >&2
    exit 2
  fi
  TRIAL="$2"
  PACK="workout-exercises-trial.aar"
fi

"$REPO_ROOT/Scripts/workout-pack/validate"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp "$PACK_DIR/Manifest.json" "$WORK/"
cp -R "$PACK_DIR/Workouts" "$WORK/Workouts"

python3 - "$WORK/Workouts/Manifest-v1.json" "$PACK_DIR/Published" "$TRIAL" <<'PY'
import glob
import json
import os
import sys

path, published, trial = sys.argv[1:]
with open(path, encoding="utf-8") as file:
    manifest = json.load(file)
if trial:
    manifest["packVersion"] = int(trial)
    with open(path, "w", encoding="utf-8") as file:
        json.dump(manifest, file, ensure_ascii=False)
else:
    versions = []
    for name in glob.glob(os.path.join(published, "Manifest-*.json")):
        with open(name, encoding="utf-8") as file:
            versions.append(json.load(file)["packVersion"])
    # Version 1 is what the first app builds with a bundled pack carry, so no phone would take it.
    newest = max(versions + [1])
    if manifest["packVersion"] <= newest:
        sys.exit(f"error: packVersion {manifest['packVersion']} is not above {newest}, so phones would ignore it; "
                 f"run Scripts/workout-pack/convert --pack-version {newest + 1}. Nothing was built.")
print(f"workout pack: version {manifest['packVersion']}, {manifest['exerciseCount']} exercises")
PY

cd "$WORK"
xcrun ba-package Manifest.json --output-path "$WORK/$PACK" --quiet
mv -f "$WORK/$PACK" "$PACK_DIR/$PACK"
ls -l "$PACK_DIR/$PACK"
