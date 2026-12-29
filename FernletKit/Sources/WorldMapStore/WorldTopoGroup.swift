import Foundation

/// The list at the front of a group of topographic squares: which squares it holds and where each one's bytes lie.
/// The file is format `FWG1` (`Scripts/map-store/FWT1-Format.md`, "FWG1: a group of squares").
///
/// The map store cuts a group into files of 500,000 bytes, and the list is at most 12,308 bytes, so it is always whole
/// in the first file: ``init(front:length:)`` reads it from there, before the others are fetched. A square is then
/// opened from its own bytes with ``open(_:from:)``, which checks it is the one the list names.
///
/// Opening refuses (``WorldTopoError``, never a trap) whatever the format lists. It says nothing about the squares'
/// own bytes, which the list's checksum does not cover; each square has its own.
public nonisolated struct WorldTopoGroup: Equatable, Sendable {
    /// The file's first four bytes.
    public static let magic: [UInt8] = Array("FWG1".utf8)
    /// The one format version this reader knows.
    public static let version: UInt8 = 1
    /// The sides a group may have, in degrees.
    public static let sides: Set<Int> = [1, 2, 4, 8, 16, 32]

    /// One square in the list.
    public struct Entry: Equatable, Sendable {
        /// The latitude of the square's south-west corner, in whole degrees.
        public let south: Int
        /// The longitude of the square's south-west corner, in whole degrees.
        public let west: Int
        /// Where the square's bytes lie, counted from the group's first byte.
        public let range: Range<Int>
    }

    /// The fixed head's length.
    static let headBytes = 20
    /// One square's line in the list.
    static let entryBytes = 12
    /// Where the checksum lies; it covers the head before it and the list after it.
    static let checksumStart = 16

    /// The group's side in degrees.
    public let side: Int
    /// The latitude of the group's south-west corner.
    public let south: Int
    /// The longitude of the group's south-west corner. A group's block may run past 180 degrees east; no square does.
    public let west: Int
    /// The whole group's length in bytes.
    public let length: Int
    /// The squares, south to north, then west to east, laid end to end.
    public let entries: [Entry]

    /// The list of the whole group in `data`, or the ``WorldTopoError`` it is refused with.
    public init(data: Data) throws {
        try self.init(front: data, length: data.count)
    }

    /// The list of a group of `length` bytes from `front`, its first bytes: at least the whole list. Bytes of `front`
    /// after the list are not looked at, so the first stored file will do, padding and all.
    public init(front: Data, length: Int) throws {
        guard front.count >= Self.headBytes else { throw WorldTopoError.tooShort }
        var reader = AtlasByteReader([UInt8](front.prefix(Self.headBytes)), tag: "FWG1")
        guard try Array(reader.bytes(4)) == Self.magic else { throw WorldTopoError.badMagic }
        guard try reader.u8() == Self.version else { throw WorldTopoError.badVersion }
        let side = Int(try reader.u8()), south = Int(try reader.i16()), west = Int(try reader.i16())
        guard Self.sides.contains(side) else { throw WorldTopoError.badSide }
        let count = Int(try reader.u16()), stored = try reader.u32(), checksum = try reader.u32()
        guard stored <= UInt32(WorldTopoSquare.maxBytes), Int(stored) == length else { throw WorldTopoError.badLength }
        guard (1...(side * side)).contains(count) else { throw WorldTopoError.badCount }
        let end = Self.headBytes + Self.entryBytes * count
        guard end <= length, end <= front.count else { throw WorldTopoError.badList }
        guard WorldTopoChecksum.of(front, 0..<Self.checksumStart, Self.headBytes..<end) == checksum else { throw WorldTopoError.badChecksum }
        (self.side, self.south, self.west, self.length) = (side, south, west, length)
        entries = try Self.entries([UInt8](WorldHeightIndex.slice(front, Self.headBytes..<end)), count: count, from: end, length: length,
                                   latitudes: south..<(south + side), longitudes: west..<(west + side))
    }

    /// The square whose south-west corner is `south`, `west`, or nil when the group does not hold it. Bounded: the
    /// list, at most 1,024 squares.
    public func entry(south: Int, west: Int) -> Entry? {
        entries.first { $0.south == south && $0.west == west }
    }

    /// The square of `entry` from `bytes`, which are its own bytes and nothing else (``Entry/range`` of the group).
    /// Throws a ``WorldTopoError`` when they are refused, or are not the square `entry` names.
    public func open(_ entry: Entry, from bytes: Data) throws -> WorldTopoSquare {
        guard bytes.count == entry.range.count else { throw WorldTopoError.badLength }
        let square = try WorldTopoSquare(data: bytes)
        guard square.south == entry.south, square.west == entry.west else { throw WorldTopoError.wrongSquare }
        return square
    }

    /// The list's `count` squares: inside the block, in order, and laid end to end from `start` to `length`. Bounded:
    /// `count`, at most 1,024.
    private static func entries(_ list: [UInt8], count: Int, from start: Int, length: Int, latitudes: Range<Int>,
                                longitudes: Range<Int>) throws -> [Entry] {
        var reader = AtlasByteReader(list, tag: "FWG1"), entries: [Entry] = [], at = start
        entries.reserveCapacity(count)
        for _ in 0..<count {
            let south = Int(try reader.i16()), west = Int(try reader.i16()), offset = try reader.u32(), size = try reader.u32()
            guard latitudes.contains(south), longitudes.contains(west), offset == UInt32(at), size >= UInt32(WorldTopoIndex.headBytes),
                  size <= UInt32(length - at) else { throw WorldTopoError.badList }
            if let last = entries.last, (south, west) <= (last.south, last.west) { throw WorldTopoError.badList }
            entries.append(Entry(south: south, west: west, range: at..<(at + Int(size))))
            at += Int(size)
        }
        guard at == length else { throw WorldTopoError.badList }
        return entries
    }
}
