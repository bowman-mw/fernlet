import CryptoKit
import Foundation
#if canImport(WorldMapStore)
import WorldMapStore
#endif

/// The SHA-256 of everything a topographic square decodes to, the same as `square_digest` in
/// `Scripts/map-store/read_topo_square.py` gives for the same square. It writes out the very JSON that Python writes
/// (its compact form, keys sorted as text), so both readers hash the same bytes.
///
/// `Scripts/map-store/check-maps.sh` compiles this file together with the reader's sources, so the program that checks
/// real squares and the unit tests share one digest.
nonisolated enum WorldTopoSquareDigest {
    /// The digest of `square` in lowercase hex, or nil when any part of it will not unpack.
    static func of(_ square: WorldTopoSquare) -> String? {
        guard let routes = square.routes() else { return nil }
        let head: [String] = [
            "\(square.south)", "\(square.west)", "\(square.heightSource.rawValue)", "\(square.mapDay ?? 0)",
            list(square.tiers.map { "\($0.rawValue)" }),
            list(routes.map { list([text($0.name), text($0.sign), "\($0.network.rawValue)", "\($0.colour.rawValue)"]) }),
        ]
        var whole = SHA256()
        whole.update(data: Data(list(head).utf8))
        for (cell, tier) in square.tiers.enumerated() where tier != .none {
            guard let digest = of(square, cell: cell) else { return nil }
            whole.update(data: Data(digest.utf8))
        }
        return hex(whole.finalize())
    }

    /// The digest of one cell (`digest` in the Python reader, and the `sha256` of a built square's report).
    static func of(_ square: WorldTopoSquare, cell: Int) -> String? {
        guard let heights = square.heights(inCell: cell), let lines = square.mapLines(inCell: cell) else { return nil }
        var body = [square.tier(ofCell: cell).rawValue]
        body.reserveCapacity(heights.metres.count * 2 + 1)
        for metres in heights.metres {
            body.append(UInt8(truncatingIfNeeded: metres))
            body.append(UInt8(truncatingIfNeeded: metres >> 8))
        }
        var digest = SHA256()
        digest.update(data: Data(body))
        digest.update(data: Data(json(lines).utf8))
        return hex(digest.finalize())
    }

    /// A cell's features by kind, as the Python reader writes them.
    static func json(_ lines: WorldTopoMapLines) -> String {
        var kinds: [String: [String]] = [:]
        for way in lines.ways {
            kinds["\(way.kind.rawValue)", default: []].append(list([text(way.name), list(way.routes.map { "\($0)" }), points(way.points)]))
        }
        for line in lines.lines { kinds["\(line.kind.rawValue)", default: []].append(list([text(line.name), points(line.points)])) }
        for area in lines.areas { kinds["\(area.kind.rawValue)", default: []].append(list([text(area.name), list(area.rings.map(points))])) }
        for peak in lines.peaks {
            let height = peak.metres.map { "\($0)" } ?? "null"
            kinds["13", default: []].append(list([text(peak.name), height, "\(peak.place.east)", "\(peak.place.north)"]))
        }
        return "{" + kinds.sorted { $0.key < $1.key }.map { "\"\($0.key)\":" + list($0.value) }.joined(separator: ",") + "}"
    }

    private static func points(_ points: [WorldTopoMapLines.Point]) -> String {
        list(points.map { "[\($0.east),\($0.north)]" })
    }

    private static func list(_ items: [String]) -> String {
        "[" + items.joined(separator: ",") + "]"
    }

    /// `value` quoted as Python's `json.dumps(ensure_ascii=False)` quotes it; no name is the empty one.
    private static func text(_ value: String?) -> String {
        var out = "\""
        for scalar in (value ?? "").unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{8}": out += "\\b"
            case "\u{C}": out += "\\f"
            case _ where scalar.value < 32: out += "\\u" + String(format: "%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}
