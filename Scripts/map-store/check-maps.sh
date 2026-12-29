#!/bin/bash
#
# check-maps.sh - compile the app's own map readers for this Mac, with check_maps.swift, into one program.
#
# Usage: Scripts/map-store/check-maps.sh TOOL
#        writes the program to TOOL; check_maps.swift says how to run it.
#        KIT=<folder> reads the sources from another FernletKit/Sources.

set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KIT="${KIT:-$HERE/../../FernletKit/Sources}"
WORK="$(mktemp -d)"
trap 'rm -r "$WORK"' EXIT
swift=(xcrun swiftc -swift-version 6 -O -wmo -suppress-warnings -target arm64-apple-macosx26.0
  -package-name fernletkit -parse-as-library)
# What the package's build makes for a target with resources.
echo 'import Foundation
extension Bundle { nonisolated static var module: Bundle { .main } }' > "$WORK/Module.swift"

"${swift[@]}" -default-isolation MainActor -emit-library -static -emit-module -module-name FernletFoundation \
  -emit-module-path "$WORK/FernletFoundation.swiftmodule" -o "$WORK/libFernletFoundation.a" "$WORK/Module.swift" "$KIT"/FernletFoundation/*.swift & foundation=$!
"${swift[@]}" -default-isolation MainActor -emit-library -static -emit-module -module-name FernletCrypto \
  -emit-module-path "$WORK/FernletCrypto.swiftmodule" -o "$WORK/libFernletCrypto.a" "$KIT"/FernletCrypto/*.swift
wait "$foundation"
"${swift[@]}" -module-name CheckMaps -I "$WORK" -L "$WORK" -lFernletFoundation -lFernletCrypto \
  -o "$1" "$HERE/check_maps.swift" "$HERE/../../Tests/FernletTests/WorldTopoSquareDigest.swift" \
  "$HERE/../../Tests/FernletTests/WorldLandRegionDigest.swift" "$KIT"/WorldMapStore/*.swift
