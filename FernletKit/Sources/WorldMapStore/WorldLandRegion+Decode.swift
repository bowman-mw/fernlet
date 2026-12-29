import Foundation

/// Why a land file was refused (`Scripts/map-store/FWL1-Format.md`, "What a reader refuses"). The cases are tokens for
/// logs and tests, never display text.
public nonisolated enum WorldLandError: Error, Equatable, Sendable {
    /// Fewer bytes than the head.
    case tooShort
    /// The first four bytes are not the format's.
    case badMagic
    /// The version, or the step of a height, is not the one this reader knows.
    case badVersion
    /// The corner is off the globe or between two regions.
    case badCorner
    /// The length is not the bytes' own, or is over ``WorldLandRegion/maxBytes``.
    case badLength
    /// The CRC-32 is wrong.
    case badChecksum
    /// A tile's kind is over 2, no tile has land, or a tile's lengths do not fit its kind.
    case badTiles
    /// The numbers of the peaks are out of range, or the peaks do not read.
    case badPeaks
    /// The numbers of the parks are out of range, or the parks do not read.
    case badParks
    /// The stored pieces do not fill the file exactly.
    case badPieces
}

/// A land file's head, read and checked once at opening.
nonisolated struct WorldLandIndex: Sendable {
    /// One stored piece: a tile, the peaks or the parks.
    struct Piece: Sendable {
        /// How many peaks or parks it holds; 1 for a tile.
        let count: Int
        /// Its bytes in the file; empty when there is nothing.
        let stored: Range<Int>
        /// The bytes it unpacks to; 0 when there is nothing.
        let unpacked: Int
    }

    /// One piece's numbers as the head lists them, before its place is known.
    private typealias Listed = (count: Int, stored: Int, unpacked: Int)

    /// The head's length.
    static let headBytes = 269
    /// Where the checksum lies; it covers every byte but its own.
    static let checksumRange = 16..<20

    /// The corner's latitude in whole degrees.
    let south: Int
    /// The corner's longitude in whole degrees.
    let west: Int
    /// The day of the map data as stored; 0 when not recorded.
    let mapDay: Int
    /// Every tile's kind, across then down from the north-west.
    let kinds: [UInt8]
    /// Every tile's bytes, in the same order.
    let tiles: [Piece]
    /// The peaks' bytes.
    let peaks: Piece
    /// The parks' bytes.
    let parks: Piece

    /// Reads and checks the head of `data`.
    init(data: Data) throws {
        guard data.count >= Self.headBytes else { throw WorldLandError.tooShort }
        var reader = AtlasByteReader([UInt8](data.prefix(Self.headBytes)), tag: "FWL1")
        guard try Array(reader.bytes(4)) == WorldLandRegion.magic else { throw WorldLandError.badMagic }
        guard try reader.u8() == WorldLandRegion.version, try reader.u8() == UInt8(WorldLandTile.stepMetres) else {
            throw WorldLandError.badVersion
        }
        let south = Int(try reader.i16()), west = Int(try reader.i16())
        guard south % 10 == 0, west % 10 == 0, (-180...170).contains(south), (-360...350).contains(west) else {
            throw WorldLandError.badCorner
        }
        mapDay = Int(try reader.u16())
        let length = try reader.u32(), checksum = try reader.u32()
        guard length <= UInt32(WorldLandRegion.maxBytes), Int(length) == data.count else { throw WorldLandError.badLength }
        guard WorldTopoChecksum.of(data, 0..<Self.checksumRange.lowerBound, Self.checksumRange.upperBound..<data.count) == checksum else {
            throw WorldLandError.badChecksum
        }
        let peaks = try Self.list(&reader, most: WorldLandRegion.maxPeaks, else: .badPeaks)
        let parks = try Self.list(&reader, most: WorldLandRegion.maxParks, else: .badParks)
        kinds = Array(try reader.bytes(WorldLandRegion.tileCount))
        let pieces = try Self.pieces(Self.tiles(&reader, kinds: kinds) + [peaks, parks], end: data.count)
        (self.south, self.west) = (south / 2, west / 2)
        tiles = Array(pieces.prefix(WorldLandRegion.tileCount))
        (self.peaks, self.parks) = (pieces[WorldLandRegion.tileCount], pieces[WorldLandRegion.tileCount + 1])
    }

    /// The numbers of the peaks or the parks, `reader` standing at them: at most `most`, and all three 0 or none.
    private static func list(_ reader: inout AtlasByteReader, most: Int, else error: WorldLandError) throws -> Listed {
        let count = try reader.u32(), stored = try reader.u32(), unpacked = try reader.u32()
        guard count <= UInt32(most), stored <= UInt32(WorldLandRegion.maxBytes), unpacked <= UInt32(WorldLandRegion.maxPieceBytes),
              (count == 0) == (stored == 0), (count == 0) == (unpacked == 0) else { throw error }
        return (Int(count), Int(stored), Int(unpacked))
    }

    /// The tiles' numbers, `reader` standing at them. Bounded: ``WorldLandRegion/tileCount``.
    private static func tiles(_ reader: inout AtlasByteReader, kinds: [UInt8]) throws -> [Listed] {
        guard kinds.allSatisfy({ $0 <= 2 }), kinds.contains(where: { $0 != 0 }) else { throw WorldLandError.badTiles }
        var tiles: [Listed] = []
        for kind in kinds {
            let stored = try reader.u32(), unpacked = try reader.u32()
            guard stored <= UInt32(WorldLandRegion.maxBytes), unpacked <= UInt32(WorldLandTile.maxUnpackedBytes),
                  (kind == 0) == (stored == 0), (kind == 0) == (unpacked == 0) else { throw WorldLandError.badTiles }
            tiles.append((1, Int(stored), Int(unpacked)))
        }
        return tiles
    }

    /// Where every piece lies: end to end from the head to `end`, exactly. Bounded: `listed`, 27 pieces.
    private static func pieces(_ listed: [Listed], end: Int) throws -> [Piece] {
        var pieces: [Piece] = [], at = headBytes
        for piece in listed {
            guard piece.stored <= end - at else { throw WorldLandError.badPieces }
            pieces.append(Piece(count: piece.count, stored: at..<(at + piece.stored), unpacked: piece.unpacked))
            at += piece.stored
        }
        guard at == end else { throw WorldLandError.badPieces }
        return pieces
    }
}

nonisolated extension WorldLandRegion.Peak {
    /// The heights a peak may have, in metres.
    static let heights: ClosedRange<Int64> = -1_000...9_000

    /// The `count` peaks in `raw`, their unpacked bytes, or nil for any fault the format names. Bounded: `count`, at
    /// most ``WorldLandRegion/maxPeaks``.
    static func list(_ raw: [UInt8], count: Int) -> [Self]? {
        var reader = AtlasByteReader(raw, tag: "FWL1"), peaks: [Self] = [], height: Int64?
        peaks.reserveCapacity(count)
        do {
            for _ in 0..<count {
                let number = Int64(try reader.topoNumber()), step = number >> 1
                let metres = height.map { $0 - step } ?? step + heights.lowerBound
                guard heights.contains(metres) else { return nil }
                height = metres
                let place = try reader.landPlace()
                peaks.append(Self(name: try reader.landName(least: 1), metres: Int(metres), isHeightWorkedOut: number & 1 == 1, place: place))
            }
            try reader.expectEnd()
        } catch {
            return nil
        }
        return peaks
    }
}

nonisolated extension WorldLandRegion.Park {
    /// The mark of the park whose label is in this region, added to its kind.
    private static let labelMark: UInt8 = 4

    /// The `count` parks in `raw`, their unpacked bytes, or nil for any fault the format names. Bounded: `count`, at
    /// most ``WorldLandRegion/maxParks``, and ``WorldLandRegion/maxPoints`` points together.
    static func list(_ raw: [UInt8], count: Int) -> [Self]? {
        var reader = AtlasByteReader(raw, tag: "FWL1"), parks: [Self] = [], area: Int64?, points = 0
        parks.reserveCapacity(count)
        do {
            for _ in 0..<count {
                let mark = try reader.u8()
                guard mark < 2 * labelMark, let kind = WorldLandRegion.ParkKind(rawValue: mark % labelMark) else { return nil }
                let number = Int64(try reader.topoNumber()), size = area.map { $0 - number } ?? number
                guard size >= 0 else { return nil }
                area = size
                let label = try reader.landPlace(), name = try reader.landName(least: 0)
                let rings = try reader.landRings(from: label, points: &points)
                parks.append(Self(kind: kind, name: name, area: Int(clamping: size), label: label, holdsLabel: mark >= labelMark, rings: rings))
            }
            try reader.expectEnd()
        } catch {
            return nil
        }
        return parks
    }
}

nonisolated extension AtlasByteReader {
    /// The next place, refusing one outside the region.
    mutating func landPlace() throws -> WorldLandRegion.Place {
        try landPlace(east: Int64(topoNumber()), north: Int64(topoNumber()))
    }

    /// The place `east` and `north`, refusing one outside the region.
    private func landPlace(east: Int64, north: Int64) throws -> WorldLandRegion.Place {
        let range = 0...Int64(WorldLandRegion.Place.steps)
        guard range.contains(east), range.contains(north) else { throw WorldAtlasPackError.malformed(tag, "place") }
        return WorldLandRegion.Place(east: Int32(east), north: Int32(north))
    }

    /// The next three names, the first of at least `least` bytes.
    mutating func landName(least: Int) throws -> WorldLandRegion.Name {
        let local = try topoText(least: least), english = try topoText(least: 0), spanish = try topoText(least: 0)
        return WorldLandRegion.Name(local: local, english: english.isEmpty ? nil : english, spanish: spanish.isEmpty ? nil : spanish)
    }

    /// The next park's rings, each starting from `label`; `points` counts the region's points and stops them at
    /// ``WorldLandRegion/maxPoints``, which bounds both loops with the bytes there are.
    mutating func landRings(from label: WorldLandRegion.Place, points: inout Int) throws -> [[WorldLandRegion.Place]] {
        let count = try topoCount(ofAtLeast: 7, least: 1)
        var rings: [[WorldLandRegion.Place]] = []
        rings.reserveCapacity(count)
        for _ in 0..<count {
            let length = try topoCount(ofAtLeast: 2, least: 3)
            points += length
            guard points <= WorldLandRegion.maxPoints else { throw WorldAtlasPackError.malformed(tag, "points") }
            var ring: [WorldLandRegion.Place] = [], last = label
            ring.reserveCapacity(length)
            for _ in 0..<length {
                last = try landPlace(east: Int64(last.east) + topoStep(), north: Int64(last.north) + topoStep())
                ring.append(last)
            }
            rings.append(ring)
        }
        return rings
    }
}
