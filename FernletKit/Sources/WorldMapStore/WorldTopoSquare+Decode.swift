import Foundation

/// Why a topographic square or a group of them was refused (`Scripts/map-store/FWT1-Format.md`, "What a reader
/// refuses" and "FWG1"). The cases are tokens for logs and tests, never display text.
public nonisolated enum WorldTopoError: Error, Equatable, Sendable {
    /// Fewer bytes than the fixed head.
    case tooShort
    /// The first four bytes are not the format's.
    case badMagic
    /// The version is not the one this reader knows.
    case badVersion
    /// The heights come from a source this reader does not know.
    case badSource
    /// The corner is off the globe.
    case badCorner
    /// The length is not the bytes' own, or is over ``WorldTopoSquare/maxBytes``.
    case badLength
    /// The CRC-32 is wrong.
    case badChecksum
    /// A cell has a tier of 3, or no cell has a tier.
    case badTiers
    /// The routes' lengths are out of range, or one is 0 and the other is not.
    case badRoutes
    /// The list of cells is cut off, a cell's lengths are out of range, or the cells do not fill the square exactly.
    case badCells
    /// A group's side is not 1, 2, 4, 8, 16 or 32 degrees.
    case badSide
    /// A group lists no square, or more than its block holds.
    case badCount
    /// A group's list is cut off, or lists a square outside the block, out of order, twice, or out of place.
    case badList
    /// A square is not the one its group's list says is there.
    case wrongSquare
}

/// A topographic square's head and list of cells, read and checked once at opening.
nonisolated struct WorldTopoIndex: Sendable {
    /// Where one cell's two parts lie in the file.
    struct Place: Sendable {
        /// The heights' stored bytes.
        let heights: Range<Int>
        /// The map lines' stored bytes; empty when the cell has none.
        let lines: Range<Int>
        /// The bytes the map lines unpack to; 0 when the cell has none.
        let unpackedLines: Int
    }

    /// The fixed head's length.
    static let headBytes = 53
    /// One cell's line in the list.
    static let entryBytes = 12
    /// Where the checksum lies; it covers every byte but its own.
    static let checksumRange = 16..<20

    /// The corner's latitude in whole degrees.
    let south: Int
    /// The corner's longitude in whole degrees.
    let west: Int
    /// Where the heights came from.
    let source: WorldTopoSquare.HeightSource
    /// The day of the map data as stored; 0 when not recorded.
    let mapDay: Int
    /// Every cell's tier.
    let tiers: [WorldTopoSquare.Tier]
    /// The routes' stored bytes.
    let routes: Range<Int>
    /// The bytes the routes unpack to; 0 when the square has none.
    let unpackedRoutes: Int
    /// Where each cell with a tier lies, by its number.
    let places: [Int: Place]

    /// Reads and checks the head and the list of `data`.
    init(data: Data) throws {
        guard data.count >= Self.headBytes else { throw WorldTopoError.tooShort }
        let mostListed = Self.headBytes + Self.entryBytes * WorldTopoSquare.cellCount
        var reader = AtlasByteReader([UInt8](data.prefix(mostListed)), tag: "FWT1")
        guard try Array(reader.bytes(4)) == WorldTopoSquare.magic else { throw WorldTopoError.badMagic }
        guard try reader.u8() == WorldTopoSquare.version else { throw WorldTopoError.badVersion }
        guard let source = WorldTopoSquare.HeightSource(rawValue: try reader.u8()) else { throw WorldTopoError.badSource }
        let south = Int(try reader.i16()), west = Int(try reader.i16())
        guard (-90...89).contains(south), (-180...179).contains(west) else { throw WorldTopoError.badCorner }
        let mapDay = Int(try reader.u16()), length = try reader.u32(), checksum = try reader.u32()
        guard length <= UInt32(WorldTopoSquare.maxBytes), Int(length) == data.count else { throw WorldTopoError.badLength }
        guard WorldTopoChecksum.of(data, 0..<Self.checksumRange.lowerBound, Self.checksumRange.upperBound..<data.count) == checksum else {
            throw WorldTopoError.badChecksum
        }
        let tiers = try Self.tiers(Array(reader.bytes(WorldTopoSquare.cellCount / 4)))
        let routes = try Self.length(&reader, atMost: WorldTopoSquare.maxBytes, else: .badRoutes)
        let unpackedRoutes = try Self.length(&reader, atMost: WorldTopoSquare.maxRouteBytes, else: .badRoutes)
        guard (routes == 0) == (unpackedRoutes == 0) else { throw WorldTopoError.badRoutes }
        let listEnd = Self.headBytes + Self.entryBytes * tiers.reduce(0) { $0 + ($1 == .none ? 0 : 1) }
        guard listEnd + routes <= data.count else { throw WorldTopoError.badCells }
        places = try Self.places(&reader, tiers: tiers, from: listEnd + routes, end: data.count)
        (self.south, self.west, self.source, self.mapDay, self.tiers) = (south, west, source, mapDay, tiers)
        (self.routes, self.unpackedRoutes) = (listEnd..<(listEnd + routes), unpackedRoutes)
    }

    /// The cells' tiers, two bits each. Bounded: ``WorldTopoSquare/cellCount``; `packed` holds a quarter as many.
    private static func tiers(_ packed: [UInt8]) throws -> [WorldTopoSquare.Tier] {
        var tiers: [WorldTopoSquare.Tier] = []
        tiers.reserveCapacity(packed.count * 4)
        for cell in 0..<(packed.count * 4) {
            guard let tier = WorldTopoSquare.Tier(rawValue: packed[cell / 4] >> UInt8(cell % 4 * 2) & 3) else {
                throw WorldTopoError.badTiers
            }
            tiers.append(tier)
        }
        guard tiers.contains(where: { $0 != .none }) else { throw WorldTopoError.badTiers }
        return tiers
    }

    /// Where every cell with a tier lies, from the list `reader` stands at; the cells must fill the file from `start`
    /// to `end` exactly. Bounded: ``WorldTopoSquare/cellCount``.
    private static func places(_ reader: inout AtlasByteReader, tiers: [WorldTopoSquare.Tier], from start: Int,
                               end: Int) throws -> [Int: Place] {
        var places: [Int: Place] = [:], at = start
        for (cell, tier) in tiers.enumerated() where tier != .none {
            let heights = try length(&reader, atMost: WorldTopoSquare.maxBytes, else: .badCells)
            let lines = try length(&reader, atMost: WorldTopoSquare.maxBytes, else: .badCells)
            let unpacked = try length(&reader, atMost: WorldTopoSquare.maxLineBytes, else: .badCells)
            guard heights > 0, (lines == 0) == (unpacked == 0), at + heights + lines <= end else { throw WorldTopoError.badCells }
            places[cell] = Place(heights: at..<(at + heights), lines: (at + heights)..<(at + heights + lines), unpackedLines: unpacked)
            at += heights + lines
        }
        guard at == end else { throw WorldTopoError.badCells }
        return places
    }

    /// The next length, refused with `error` when it is over `most`. It is compared before it becomes an `Int`, which
    /// is 32 bits wide on some watches.
    private static func length(_ reader: inout AtlasByteReader, atMost most: Int, else error: WorldTopoError) throws -> Int {
        let value = try reader.u32()
        guard value <= UInt32(most) else { throw error }
        return Int(value)
    }
}

/// The CRC-32 the format stores (the one of zlib, gzip and xz: polynomial 0xEDB88320, reflected).
nonisolated enum WorldTopoChecksum {
    /// The change each value of a byte makes.
    private static let table: [UInt32] = (0..<256).map { (byte: UInt32) in
        (0..<8).reduce(byte) { value, _ in value & 1 == 1 ? value >> 1 ^ 0xEDB8_8320 : value >> 1 }
    }

    /// The checksum of the bytes of `ranges`, one after the other, counted from the start of `data` (which may be a
    /// slice). A range that runs past the end is cut there. Bounded: the bytes of `data`, once per range.
    static func of(_ data: Data, _ ranges: Range<Int>...) -> UInt32 {
        let bytes = data.span, steps = table.span
        var value: UInt32 = 0xFFFF_FFFF
        for range in ranges {
            for index in range.clamped(to: 0..<bytes.count) {
                value = steps[Int((value ^ UInt32(bytes[index])) & 255)] ^ value >> 8
            }
        }
        return value ^ 0xFFFF_FFFF
    }
}

/// Unpacks one stored part of a square, an xz stream as `Scripts/map-store/FWT1-Format.md` fixes it, through the
/// shore pack's seam (``WorldShoreXZ``).
///
/// Apple's decoder looks only at the packed bytes: it accepts a stream cut short in its last bytes, and one with
/// bytes after its end. The format refuses both, so ``isWhole(_:unpacking:)`` checks the stream's own frame first.
/// One thing the Python reader refuses still reads here: a wrong last byte of the packed data, which decides nothing
/// that comes out. The square's own CRC-32 covers it.
nonisolated enum WorldTopoXZ {
    /// An xz stream's first twelve bytes when it carries no check: the magic, the flags and their CRC-32.
    private static let header: [UInt8] = [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0, 0, 0, 0xFF, 0x12, 0xD9, 0x41]
    /// An xz stream's last four bytes: the same flags, then the closing magic.
    private static let closing: [UInt8] = [0, 0, 0x59, 0x5A]
    /// The length of the last part of a stream: a CRC-32, the index's size, the flags and the magic.
    private static let footerBytes = 12

    /// The bytes `stored` unpacks to, or nil unless it is one whole xz stream of exactly `length` bytes.
    static func unpack(_ stored: [UInt8], exactly length: Int) -> [UInt8]? {
        guard length > 0, isWhole(stored, unpacking: length),
              let raw = WorldShoreXZ.decode(stored, limit: length), raw.count == length else { return nil }
        return raw
    }

    /// Whether `stored` is, from its first byte to its last, one xz stream of one block that says it unpacks to
    /// `length` bytes: the header, the block, an index that gives both sizes, and the footer, with their checksums.
    static func isWhole(_ stored: [UInt8], unpacking length: Int) -> Bool {
        let footer = stored.count - footerBytes
        guard footer > header.count, Array(stored.prefix(header.count)) == header, stored.suffix(closing.count) == closing[...] else {
            return false
        }
        do {
            var reader = AtlasByteReader(Array(stored[footer...]), tag: "xz")
            let footerSum = try reader.u32(), words = try reader.u32()
            guard words < UInt32(WorldTopoSquare.maxBytes / 4), sum(stored, (footer + 4)..<(footer + 10)) == footerSum else { return false }
            let start = footer - (Int(words) + 1) * 4
            guard start > header.count, start + 4 < footer else { return false }
            reader = AtlasByteReader(Array(stored[start..<(footer - 4)]), tag: "xz")
            guard try reader.u8() == 0, try reader.u8() == 1 else { return false }
            let blockBytes = Int64(try reader.topoNumber()), unpacked = Int64(try reader.topoNumber())
            guard (blockBytes + 3) / 4 * 4 == Int64(start - header.count), unpacked == Int64(length), reader.remaining < 4,
                  try reader.bytes(reader.remaining).allSatisfy({ $0 == 0 }),
                  stored[(header.count + Int(blockBytes))..<start].allSatisfy({ $0 == 0 }) else { return false }
            reader = AtlasByteReader(Array(stored[(footer - 4)..<footer]), tag: "xz")
            return try reader.u32() == sum(stored, start..<(footer - 4))
        } catch {
            return false
        }
    }

    /// The CRC-32 of the bytes of `range`, which the caller has checked lies inside `stored`.
    private static func sum(_ stored: [UInt8], _ range: Range<Int>) -> UInt32 {
        WorldTopoChecksum.of(Data(stored[range]), 0..<range.count)
    }
}

nonisolated extension AtlasByteReader {
    /// The next little-endian `Int16`.
    mutating func i16() throws -> Int16 {
        Int16(bitPattern: try u16())
    }

    /// The next LEB128 number: at most five bytes and at most 32 bits, refusing a longer or larger one.
    mutating func topoNumber() throws -> UInt32 {
        var value: UInt64 = 0
        for shift in stride(from: UInt64(0), to: 35, by: 7) {
            let byte = try u8()
            value |= UInt64(byte & 0x7F) << shift
            guard byte & 0x80 == 0 else { continue }
            guard let number = UInt32(exactly: value) else { break }
            return number
        }
        throw WorldAtlasPackError.malformed(tag, "number")
    }

    /// The next signed number, stored as a zigzag.
    mutating func topoStep() throws -> Int64 {
        let value = Int64(try topoNumber())
        return value >> 1 ^ -(value & 1)
    }

    /// The next count, of things that each take at least `bytes` bytes: one the bytes left cannot hold, or one under
    /// `least`, is refused.
    mutating func topoCount(ofAtLeast bytes: Int, least: Int = 0) throws -> Int {
        let value = Int64(try topoNumber())
        guard value * Int64(bytes) <= Int64(remaining), value >= Int64(least) else {
            throw WorldAtlasPackError.malformed(tag, "count")
        }
        return Int(value)
    }

    /// The next length and its UTF-8 text, of `least` to 255 bytes.
    mutating func topoText(least: Int) throws -> String {
        let length = try topoCount(ofAtLeast: 1, least: least)
        guard length <= 255, let text = String(validating: try bytes(length), as: UTF8.self) else {
            throw WorldAtlasPackError.malformed(tag, "text")
        }
        return text
    }
}
