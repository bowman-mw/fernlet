import CryptoKit
import Foundation
#if canImport(WorldMapStore)
import WorldMapStore
#endif

/// The SHA-256 of everything a land file decodes to: the "decoded sha256" of `Scripts/map-store/FWL1-Format.md`, which
/// `build_land_region.py --check` prints for the same file.
///
/// `Scripts/map-store/check-maps.sh` compiles this file together with the reader's sources, so the program that checks
/// real files and the unit tests share one digest.
nonisolated enum WorldLandRegionDigest {
    /// The digest of `region` in lowercase hex, or nil when a tile of it will not unpack.
    static func of(_ region: WorldLandRegion) -> String? {
        var whole = SHA256()
        whole.update(data: little(2 * region.south, 2) + little(2 * region.west, 2) + little(region.mapDay ?? 0, 2))
        for number in 0..<WorldLandRegion.tileCount {
            guard let kind = region.tileKind(number) else { return nil }
            whole.update(data: Data([UInt8(kind)]))
            guard kind != 0 else { continue }
            guard let tile = region.heightTile(number) else { return nil }
            whole.update(data: Data(tile.numbers.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8)] }))
            let side = WorldLandTile.side
            whole.update(data: Data((0..<WorldLandTile.cellCount).map { tile.ground(row: $0 / side, column: $0 % side).rawValue }))
        }
        whole.update(data: little(region.peaks.count, 4))
        for peak in region.peaks {
            whole.update(data: little(peak.metres, 4) + Data([peak.isHeightWorkedOut ? 1 : 0]) + bytes(peak.place) + bytes(peak.name))
        }
        whole.update(data: little(region.parks.count, 4))
        for park in region.parks { whole.update(data: bytes(park)) }
        return whole.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func bytes(_ park: WorldLandRegion.Park) -> Data {
        var out = Data([park.kind.rawValue, park.holdsLabel ? 1 : 0]) + little(park.area, 4) + bytes(park.label) + bytes(park.name)
        out += little(park.rings.count, 4)
        for ring in park.rings {
            out += little(ring.count, 4)
            for place in ring { out += bytes(place) }
        }
        return out
    }

    private static func bytes(_ place: WorldLandRegion.Place) -> Data {
        little(Int(place.east), 4) + little(Int(place.north), 4)
    }

    private static func bytes(_ name: WorldLandRegion.Name) -> Data {
        var out = Data()
        for text in [name.local, name.english ?? "", name.spanish ?? ""] {
            let utf8 = Data(text.utf8)
            out += little(utf8.count, 2) + utf8
        }
        return out
    }

    /// `value` in `count` little-endian bytes.
    private static func little(_ value: Int, _ count: Int) -> Data {
        Data((0..<count).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) })
    }
}
