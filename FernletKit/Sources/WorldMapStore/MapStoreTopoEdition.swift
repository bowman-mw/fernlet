import CryptoKit
import Foundation

/// One edition of the watch's topographic map: its groups (``WorldTopoGroup``) and the squares in them
/// (``WorldTopoSquare``), with a key of its own, so a new edition of the World map never makes these files be fetched
/// again, nor the other way round. Like ``MapStoreEdition`` it is meant to come through Apple, never from the map host.
///
/// Files are named, sealed and opened as the other edition's are; ``files`` does that. The list differs, because a phone
/// wants one square and fetches only the files it lies in (``Place/parts``). Each square therefore has a checksum of its
/// own, which is what makes it genuine; the group's would need every file. The list also says which squares there are,
/// so nothing is asked for where there is none.
///
/// **Refuses, never traps** (``MapStoreFormatError/badEdition``): a wrong magic, sizes that do not add up, any layer but
/// ``MapStoreSquare/Layer/topo``, a group that is not a block of the grid, a square outside its group, out of order, over
/// a square's size or listed twice, a group without squares or one they do not fill exactly, and a list whose closing code is not the one
/// its key gives. That code finds a damaged file and a key that is another edition's. It proves nothing about who
/// wrote the list: the key is in it.
///
/// The layout is at the top of `Scripts/map-store/build_edition.py`, which writes it (`--topo`).
public nonisolated struct MapStoreTopoEdition: Sendable {
    /// Where one square lies in its group's files, and what makes it genuine.
    public struct Place: Equatable, Sendable {
        /// The group that holds the square, as ``MapStoreEdition`` names it.
        public let group: MapStoreSquare
        /// The square's bytes, counted from the group's first.
        public let range: Range<Int>
        /// The group's files those bytes lie in: the only ones to fetch.
        public let parts: Range<Int>
        /// The first 16 bytes of the square's SHA-256.
        public let checksum: Data
    }

    /// A square's south-west corner, in whole degrees.
    private struct Corner: Hashable {
        let south: Int
        let west: Int
    }

    /// The file's first four bytes.
    public static let magic: [UInt8] = Array("FTE1".utf8)
    /// The most squares an edition may list: one for each square degree.
    public static let maxSquares = 64_800

    private static let headerBytes = 68
    private static let squareBytes = 24
    private static let codeBytes = 32
    /// What the closing code's message starts with. Frozen: the build script's too.
    private static let editionPurpose = "fernlet.world.map-store.topo-edition.v1"

    /// The groups, as an edition whose ``MapStoreEdition/squares`` they are: its number, folder and file size, and what
    /// names and opens a group's files.
    public let files: MapStoreEdition
    private let places: [Corner: Place]

    /// How many squares the edition has.
    public var squareCount: Int { places.count }

    /// The edition in `data`, or ``MapStoreFormatError/badEdition``.
    public init(data: Data) throws {
        let bytes = [UInt8](data)
        guard bytes.count >= Self.headerBytes + Self.codeBytes, Array(bytes[0..<4]) == Self.magic else { throw MapStoreFormatError.badEdition }
        let size = MapStoreEdition.integer(bytes, at: 8, count: 4)
        let groupCount = MapStoreEdition.integer(bytes, at: 60, count: 4), squareCount = MapStoreEdition.integer(bytes, at: 64, count: 4)
        guard (1...MapStoreEdition.maxPartBytes).contains(size), (1...Self.maxSquares).contains(squareCount),
              (1...squareCount).contains(groupCount) else { throw MapStoreFormatError.badEdition }
        let squaresStart = Self.headerBytes + groupCount * MapStoreEdition.entryBytes
        let end = squaresStart + squareCount * Self.squareBytes
        guard bytes.count == end + Self.codeBytes, Self.isWhole(bytes, end: end, purpose: Self.editionPurpose) else { throw MapStoreFormatError.badEdition }

        var groups: [MapStoreSquare: MapStoreEdition.Entry] = [:], places: [Corner: Place] = [:], offset = squaresStart
        places.reserveCapacity(squareCount)
        // Bounded: groupCount, at most maxSquares.
        for index in 0..<groupCount {
            let (group, entry) = try MapStoreEdition.entry(bytes, at: Self.headerBytes + index * MapStoreEdition.entryBytes)
            guard group.layer == .topo, entry.length <= min(size * MapStoreEdition.maxParts, WorldTopoSquare.maxBytes),
                  groups.updateValue(entry, forKey: group) == nil else { throw MapStoreFormatError.badEdition }
            offset = try Self.addSquares(of: group, length: entry.length, partBytes: size, from: bytes, at: offset, end: end, to: &places)
        }
        guard offset == end else { throw MapStoreFormatError.badEdition }
        files = MapStoreEdition(head: bytes, partBytes: size, squares: groups)
        self.places = places
    }

    /// Where the square whose south-west corner is `south`, `west` (whole degrees) lies, or nil when there is no
    /// topographic map of it.
    public func place(south: Int, west: Int) -> Place? {
        places[Corner(south: south, west: west)]
    }

    /// The names on the host of the files `place` lies in, in the order of ``Place/parts``.
    public func fileNames(of place: Place) -> [String] {
        place.parts.map { files.fileName(of: place.group, part: $0) }
    }

    /// Opens one downloaded file of `place`'s group (`part` is one of ``Place/parts``), or throws
    /// ``MapStoreFormatError/notGenuine``.
    public func open(_ sealed: Data, part: Int, of place: Place) throws -> Data {
        guard let entry = files.squares[place.group], place.parts.contains(part) else { throw MapStoreFormatError.notGenuine }
        return try files.open(sealed, as: place.group, part: part, of: files.parts(of: entry))
    }

    /// The square at `place`, cut out of its opened files (``Place/parts``, in order) and held to the edition's
    /// checksum. ``WorldTopoSquare/init(data:)`` reads it.
    public func assemble(_ parts: [Data], at place: Place) throws -> Data {
        guard parts.count == place.parts.count, parts.allSatisfy({ $0.count == files.partBytes }) else { throw MapStoreFormatError.wrongContent }
        var whole = Data(capacity: parts.count * files.partBytes)
        // Bounded: maxParts.
        for part in parts { whole.append(part) }
        let start = place.range.lowerBound - place.parts.lowerBound * files.partBytes
        guard start >= 0, start + place.range.count <= whole.count else { throw MapStoreFormatError.wrongContent }
        let square = Data(whole[start..<(start + place.range.count)])
        guard MapStoreEdition.checksum(of: square) == place.checksum else { throw MapStoreFormatError.wrongContent }
        return square
    }

    /// Adds `group`'s squares, whose rows start at `offset`, to `places`; where the next group's rows start. The rows
    /// are the group's own list, which lies before its squares, so they end where the squares fill the group's `length`.
    /// Bounded: the rows left before `end`.
    private static func addSquares(of group: MapStoreSquare, length: Int, partBytes: Int, from bytes: [UInt8], at offset: Int, end: Int,
                                   to places: inout [Corner: Place]) throws -> Int {
        // What the group is filled to: its head, a line for each square, the squares.
        var offset = offset, filled = WorldTopoGroup.headBytes, rows: [(corner: Corner, length: Int, checksum: Data)] = []
        while filled < length, offset < end {
            let south = Int(Int16(truncatingIfNeeded: MapStoreEdition.integer(bytes, at: offset, count: 2)))
            let west = Int(Int16(truncatingIfNeeded: MapStoreEdition.integer(bytes, at: offset + 2, count: 2)))
            let size = MapStoreEdition.integer(bytes, at: offset + 4, count: 4)
            guard (group.south..<(group.south + group.side)).contains(2 * south), (group.west..<(group.west + group.side)).contains(2 * west),
                  west < 180, (WorldTopoIndex.headBytes...WorldTopoSquare.maxBytes).contains(size) else { throw MapStoreFormatError.badEdition }
            if let last = rows.last?.corner, (south, west) <= (last.south, last.west) { throw MapStoreFormatError.badEdition }
            rows.append((Corner(south: south, west: west), size, Data(bytes[(offset + 8)..<(offset + squareBytes)])))
            filled += WorldTopoGroup.entryBytes + size
            offset += squareBytes
        }
        guard filled == length, !rows.isEmpty else { throw MapStoreFormatError.badEdition }
        var start = WorldTopoGroup.headBytes + WorldTopoGroup.entryBytes * rows.count
        for row in rows {
            let range = start..<(start + row.length)
            let place = Place(group: group, range: range, parts: (range.lowerBound / partBytes)..<((range.upperBound - 1) / partBytes + 1),
                              checksum: row.checksum)
            guard places.updateValue(place, forKey: row.corner) == nil else { throw MapStoreFormatError.badEdition }
            start = range.upperBound
        }
        return offset
    }

    /// Whether the code that closes the list is the one its key gives, under a purpose label, for the bytes before `end`.
    private static func isWhole(_ bytes: [UInt8], end: Int, purpose: String) -> Bool {
        let message = Data("\(purpose)|".utf8) + bytes[..<end]
        return HMAC<SHA256>.isValidAuthenticationCode(bytes[end..<(end + codeBytes)], authenticating: message,
                                                      using: SymmetricKey(data: bytes[28..<60]))
    }
}
