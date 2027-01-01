#!/bin/sh
#
# Xcode Cloud post-clone hook. It puts the gitignored World shore pack in place before the build, so a Release archive ships
# the map with its land and water (Scripts/fetch-world-shore.sh, Docs/World-Shore-Pack.md). The branded food catalog
# is not part of a build: Apple hosts it as an asset pack (BrandedFoodPack/README.md). There is one of these beside the project (App/ci_scripts) and one beside the workspace
# (ci_scripts), because Xcode Cloud reads the folder next to whichever container the workflow builds. Both call the same
# scripts.

set -e
ROOT="${CI_PRIMARY_REPOSITORY_PATH:?not running under Xcode Cloud}"
"$ROOT/Scripts/fetch-world-shore.sh" --basic-only
