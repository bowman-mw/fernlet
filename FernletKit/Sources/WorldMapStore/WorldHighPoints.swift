import Foundation

/// The highest named peak of each state or province, for Your world (the owner, 2026-12-31: "it should only show the highest
/// peak in a state/provence"). Bundled as `WorldHighPoints.tsv`, never fetched, the same on every phone.
///
/// A state here is a plate group of ``WorldAtlas`` (``AtlasAdmin1Group``), as on Your world's lines and plate. The atlas
/// divides every country, a small one into itself.
///
/// **Why a list, and not the land files on the phone** (``WorldLandRegion``): those cover squares, not states, so the highest
/// peak in the files here is often not the state's. And the atlas's outlines are thinned, so a summit on a border, where
/// high points often stand, can fall on the wrong side. `Scripts/map-store/build_high_points.py` works the list out from
/// the whole world's land files and leaves a state out when it can't tell, so some states have none.
///
/// Names, places and heights are OpenStreetMap's (ODbL), so a map drawing them carries the credit. **Refuses, never traps**:
/// a line without its seven fields, a number out of range, a token twice, more than ``maxEntries``.
public nonisolated struct WorldHighPoints: Sendable {
    /// The most states: the atlas has 3,784.
    public static let maxEntries = 5_000
    /// The largest file read.
    public static let maxBytes = 512_000

    /// One state's highest peak.
    public struct Entry: Equatable, Sendable {
        /// The state's frozen token (``AtlasAdmin1Group/token``).
        public let state: String
        /// The peak's name.
        public let name: WorldLandRegion.Name
        /// Its height above the sea.
        public let metres: Int
        /// Where it stands.
        public let point: GeoPoint
    }

    /// Why a file is refused.
    public enum Failure: Error, Equatable {
        /// Too large, or not text.
        case unreadable
        /// The line, counted from 1, that is not an entry.
        case line(Int)
        /// More than ``maxEntries``.
        case tooMany
    }

    /// Every entry, highest first (by token, of two as high).
    public let entries: [Entry]

    /// Reads the file: one entry a line, tab separated (state, metres, latitude, longitude, name, English, Spanish); a line
    /// that starts with "#" is a remark.
    public init(data: Data) throws {
        guard data.count <= Self.maxBytes, let text = String(data: data, encoding: .utf8) else { throw Failure.unreadable }
        var read: [Entry] = [], states = Set<String>()
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() where !line.isEmpty && !line.hasPrefix("#") {
            guard let entry = Self.entry(line), states.insert(entry.state).inserted else { throw Failure.line(index + 1) }
            guard read.count < Self.maxEntries else { throw Failure.tooMany }
            read.append(entry)
        }
        entries = read.sorted { ($1.metres, $0.state) < ($0.metres, $1.state) }
    }

    /// One line's entry, or nil when it is not one.
    private static func entry(_ line: Substring) -> Entry? {
        let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 7, AtlasAdmin1Group.isValidToken(fields[0]) || AtlasAdmin1.isValidToken(fields[0]),
              let metres = Int(fields[1]), (-500...9_000).contains(metres),
              let latitude = Double(fields[2]), let longitude = Double(fields[3]), !fields[4].isEmpty else { return nil }
        let point = GeoPoint(latitude, longitude)
        guard point.isValid else { return nil }
        let name = WorldLandRegion.Name(local: fields[4], english: fields[5].isEmpty ? nil : fields[5], spanish: fields[6].isEmpty ? nil : fields[6])
        return Entry(state: fields[0], name: name, metres: metres, point: point)
    }
}
