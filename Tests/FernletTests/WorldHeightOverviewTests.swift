import CryptoKit
import Foundation
import Testing
import WorldMapStore

/// Writes small heights packs in the builder's format (`Scripts/map-store/build_heights_overview.py`, "The file"),
/// so the tests can make any shape of file, sound or damaged. Every height here is made up.
struct WorldHeightTestPack {
    /// One copy of the world: its cell size and every cell's height in steps, nil for sea, rows from the north.
    struct Copy {
        var seconds: Int
        var cells: [[Int?]]
    }

    var step = 10
    var side = 3
    var copies: [Copy]
    /// Unpacked bytes to store for a tile in place of its own, by the tile's place among all tiles.
    var rawOverride: [Int: Data] = [:]
    /// Stored bytes to write for a tile as they are, by the tile's place among all tiles.
    var storedOverride: [Int: Data] = [:]

    /// A world of 45° cells (8 by 4, in tiles of 3) and one of 90° cells: tile 0 is all land, tile 1 all sea, the
    /// others mixed, with land below the sea and a step of every sign.
    static func standard() -> WorldHeightTestPack {
        let fine = (0..<4).map { row in
            (0..<8).map { column -> Int? in
                if row < 3, (3..<6).contains(column) { return nil }
                if row < 3, column < 3 { return 100 + row * 40 - column * 25 }
                return (row + column) % 3 == 0 ? nil : (row * 8 + column) * 31 % 200 - 45
            }
        }
        let coarse: [[Int?]] = [[120, nil, 7, 808], [-30, 55, nil, 2]]
        return WorldHeightTestPack(copies: [Copy(seconds: 162_000, cells: fine), Copy(seconds: 324_000, cells: coarse)])
    }

    /// Where the kinds start in the file.
    var kindsStart: Int { 20 + 12 * copies.count }

    /// The whole file.
    func build() throws -> Data {
        var kinds = Data(), lengths = Data(), bodies = Data(), key = 0
        for copy in copies {
            let rows = copy.cells.count, columns = copy.cells.first?.count ?? 0
            for top in stride(from: 0, to: rows, by: side) {
                for left in stride(from: 0, to: columns, by: side) {
                    let tile = copy.cells[top..<min(top + side, rows)].map { Array($0[left..<min(left + side, columns)]) }
                    let (kind, raw) = Self.unpacked(tile)
                    kinds.append(kind)
                    if kind != 0 {
                        let stored = try storedOverride[key] ?? Self.xz(rawOverride[key] ?? raw)
                        lengths.append(Self.little(stored.count, 4))
                        bodies.append(stored)
                    }
                    key += 1
                }
            }
        }
        let meta = Data(#"{"source":"tests"}"#.utf8)
        var table = Data()
        for copy in copies {
            table += Self.little(copy.seconds, 4) + Self.little(copy.cells.first?.count ?? 0, 4) + Self.little(copy.cells.count, 4)
        }
        table += kinds + lengths
        return Data("FWH1".utf8) + Self.little(1, 2) + Self.little(copies.count, 2) + Self.little(step, 2) + Self.little(side, 2)
            + Self.little(table.count, 4) + Self.little(meta.count, 4) + table + meta + bodies
    }

    /// A tile's kind and unpacked bytes: land bits when it has sea, then each cell's step from its guess.
    static func unpacked(_ tile: [[Int?]]) -> (kind: UInt8, raw: Data) {
        let cells = tile.flatMap { $0 }, columns = tile.first?.count ?? 1
        guard cells.contains(where: { $0 != nil }) else { return (0, Data()) }
        let mixed = cells.contains { $0 == nil }
        var bits = [UInt8](repeating: 0, count: mixed ? (cells.count + 7) / 8 : 0), body = Data(), held = [Int]()
        for (index, cell) in cells.enumerated() {
            let guess = index % columns != 0 ? held[index - 1] : index > 0 ? held[index - columns] : 0
            held.append(cell ?? guess)
            if mixed, cell != nil { bits[index >> 3] |= 1 << UInt8(index & 7) }
            body.append(varint(zigzag: (cell ?? guess) - guess))
        }
        return (mixed ? 2 : 1, Data(bits) + body)
    }

    /// `value` as a zigzag LEB128 varint.
    static func varint(zigzag value: Int) -> Data {
        var rest = UInt64(bitPattern: Int64(value >= 0 ? value * 2 : -value * 2 - 1)), out = Data()
        repeat {
            out.append(UInt8(rest & 127) | (rest > 127 ? 128 : 0))
            rest >>= 7
        } while rest > 0
        return out
    }

    /// `raw` as an xz stream.
    static func xz(_ raw: Data) throws -> Data {
        try (raw as NSData).compressed(using: .lzma) as Data
    }

    /// `value` in `count` little-endian bytes.
    static func little(_ value: Int, _ count: Int) -> Data {
        Data((0..<count).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) })
    }
}

/// The heights overview's reader (`WorldHeightOverview`, format `FWH1`): what it reads back, everything it refuses
/// at opening, and that a damaged tile never traps.
@MainActor
struct WorldHeightOverviewFormatTests {
    /// The refusal a pack's bytes raise, or nil when they open.
    private func refusal(_ data: Data) -> WorldHeightOverviewError? {
        do {
            _ = try WorldHeightOverview(data: data)
            return nil
        } catch let error as WorldHeightOverviewError {
            return error
        } catch {
            Issue.record("unexpected error \(error)")
            return nil
        }
    }

    /// The middle of the cell at `row`, `column` of a copy with cells `seconds` wide.
    private func centre(row: Int, column: Int, seconds: Int) -> GeoPoint {
        let degrees = Double(seconds) / 3600
        return GeoPoint(90 - (Double(row) + 0.5) * degrees, -180 + (Double(column) + 0.5) * degrees)
    }

    /// Every cell of every level reads back as written, in metres, with nil at sea: full tiles, the narrower tiles
    /// on the east edge, the shorter ones on the south edge, all-land, all-sea and mixed tiles.
    @Test func everyCellReadsBackAsWritten() throws {
        let pack = WorldHeightTestPack.standard()
        let overview = try WorldHeightOverview(data: pack.build())
        #expect(overview.levels.map(\.arcSeconds) == [162_000, 324_000])
        #expect(overview.levels.map(\.tileCount) == [6, 2] && overview.stepMetres == 10 && overview.tileSide == 3)
        #expect(overview.metaJSON == #"{"source":"tests"}"#)
        #expect((0..<6).map { overview.tileKind($0, level: 0) } == [1, 0, 2, 2, 2, 2])
        for (level, copy) in pack.copies.enumerated() {
            for (row, cells) in copy.cells.enumerated() {
                for (column, cell) in cells.enumerated() {
                    let read = overview.height(at: centre(row: row, column: column, seconds: copy.seconds), level: level)
                    #expect(read == cell.map { $0 * 10 }, "level \(level), row \(row), column \(column)")
                }
            }
        }
    }

    /// The edges of the world: 180° E is 180° W, the poles are the first and last rows, and a point off the globe
    /// or a level the file does not hold has no height.
    @Test func theEdgesOfTheWorldRead() throws {
        let pack = WorldHeightTestPack.standard(), overview = try WorldHeightOverview(data: pack.build())
        #expect(overview.height(at: GeoPoint(80, 180), level: 0) == overview.height(at: GeoPoint(80, -180), level: 0))
        #expect(overview.height(at: GeoPoint(90, -170), level: 0) == pack.copies[0].cells[0][0].map { $0 * 10 })
        #expect(overview.height(at: GeoPoint(-90, 170), level: 0) == pack.copies[0].cells[3][7].map { $0 * 10 })
        #expect(overview.height(at: GeoPoint(-90, 170), level: 1) == 20)
        #expect(overview.height(at: GeoPoint(91, 0), level: 0) == nil && overview.height(at: GeoPoint(.nan, 0), level: 0) == nil)
        #expect(overview.height(at: GeoPoint(10, 10), level: 2) == nil && overview.height(at: GeoPoint(10, 10), level: -1) == nil)
        #expect(overview.tile(6, level: 0) == nil && overview.tile(-1, level: 0) == nil && overview.tileKind(2, level: 1) == nil)
    }

    /// The level closest in size to what is asked for, by ratio.
    @Test func theNearestLevelIsByRatio() throws {
        let overview = try WorldHeightOverview(data: WorldHeightTestPack.standard().build())
        #expect(overview.level(nearestArcSeconds: 1) == 0 && overview.level(nearestArcSeconds: 200_000) == 0)
        #expect(overview.level(nearestArcSeconds: 250_000) == 1 && overview.level(nearestArcSeconds: 9e9) == 1)
        #expect(overview.level(nearestArcSeconds: 0) == 0 && overview.level(nearestArcSeconds: .nan) == 0)
    }

    /// A wrong magic or version, a header cut short or with a count out of range, and a file over the cap.
    @Test func aBadHeaderIsRefused() throws {
        let good = try WorldHeightTestPack.standard().build()
        var data = good
        data[0] = 0x58
        #expect(refusal(data) == .badMagic)
        data = good
        data[4] = 2
        #expect(refusal(data) == .badVersion)
        #expect(refusal(Data()) == .badHeader && refusal(good.prefix(19)) == .badHeader)
        // Levels, step and tile side: none may be zero; the side and the levels have a cap.
        for (offset, value) in [(6, 0), (6, 9), (8, 0), (8, 101), (10, 0), (10, 257)] {
            data = good
            data.replaceSubrange(offset..<(offset + 2), with: WorldHeightTestPack.little(value, 2))
            #expect(refusal(data) == .badHeader, "offset \(offset) = \(value)")
        }
        data = good
        data.replaceSubrange(12..<16, with: WorldHeightTestPack.little(good.count, 4))
        #expect(refusal(data) == .badHeader, "a table longer than the file")
        data = good
        data.replaceSubrange(16..<20, with: WorldHeightTestPack.little(good.count, 4))
        #expect(refusal(data) == .badHeader, "a meta longer than the file")
        #expect(refusal(Data(count: WorldHeightOverview.maxPackBytes + 1)) == .tooLarge)
        #expect(WorldHeightOverview.maxPackBytes == 12_582_912)
        #expect(WorldHeightOverview.decode(Data("FWH".utf8)) == nil)
    }

    /// A level whose shape is not what its cell size gives, levels out of order, and too many tiles.
    @Test func aBadLevelIsRefused() throws {
        let good = try WorldHeightTestPack.standard().build()
        var data = good
        data.replaceSubrange(24..<28, with: WorldHeightTestPack.little(9, 4))
        #expect(refusal(data) == .badLevel, "nine columns of 45° cells")
        data = good
        data.replaceSubrange(28..<32, with: WorldHeightTestPack.little(5, 4))
        #expect(refusal(data) == .badLevel, "five rows of 45° cells")
        data = good
        data.replaceSubrange(20..<24, with: WorldHeightTestPack.little(0, 4))
        #expect(refusal(data) == .badLevel, "cells of no size")
        data = good
        data.replaceSubrange(20..<24, with: WorldHeightTestPack.little(7, 4))
        #expect(refusal(data) == .badLevel, "a cell size that does not divide the world")
        var pack = WorldHeightTestPack.standard()
        pack.copies.reverse()
        #expect(refusal(try pack.build()) == .badLevel, "coarsest first")
        // One-arc-second cells in tiles of 3: far more tiles than any file may hold.
        data = good
        data.replaceSubrange(20..<32, with: WorldHeightTestPack.little(1, 4) + WorldHeightTestPack.little(1_296_000, 4)
            + WorldHeightTestPack.little(648_000, 4))
        #expect(refusal(data) == .badLevel)
    }

    /// A kind over 2, a table that is not as long as its tiles need, and lengths that do not fill the file.
    @Test func aBadTableIsRefused() throws {
        let pack = WorldHeightTestPack.standard(), good = try pack.build()
        var data = good
        data[pack.kindsStart] = 3
        #expect(refusal(data) == .badKind)
        data = good
        data[pack.kindsStart + 1] = 1
        #expect(refusal(data) == .badTable, "a sea tile called land: one more stored tile than there are lengths")
        data = good
        data.replaceSubrange(12..<16, with: WorldHeightTestPack.little(12 * 2 + 4, 4))
        #expect(refusal(data) == .badTable, "a table too short for its kinds")
        #expect(refusal(good + Data([0])) == .badLengths && refusal(good.dropLast()) == .badLengths)
        // The first stored tile's length set to zero, then to more than the file holds.
        let lengths = pack.kindsStart + 8
        data = good
        data.replaceSubrange(lengths..<(lengths + 4), with: WorldHeightTestPack.little(0, 4))
        #expect(refusal(data) == .badLengths)
        data = good
        data.replaceSubrange(lengths..<(lengths + 4), with: WorldHeightTestPack.little(good.count, 4))
        #expect(refusal(data) == .badLengths)
        // A slice of a larger buffer opens as the file it holds.
        let padded = Data([9, 9, 9]) + good
        #expect(refusal(padded[3...]) == nil)
    }

    /// A damaged tile answers nil and never traps; the other tiles still read; the bad one is decoded once.
    @Test func aDamagedTileHasNoHeights() throws {
        let sound = WorldHeightTestPack.standard(), cells = sound.copies[0].cells
        let tile = [cells[0], cells[1], cells[2]].map { Array($0[0..<3]) }
        let raw = WorldHeightTestPack.unpacked(tile).raw
        let mixed = WorldHeightTestPack.unpacked([cells[0], cells[1], cells[2]].map { Array($0[6..<8]) }).raw
        var stepAtSea = mixed
        stepAtSea[1] = 2
        let damaged: [(String, Int, Data?, Data?)] = [
            ("not an xz stream", 0, nil, Data([1, 2, 3, 4, 5, 6, 7, 8])),
            ("bytes left over", 0, raw + Data([0]), nil),
            ("cut short", 0, raw.dropLast(), nil),
            ("far too short", 0, Data([0]), nil),
            ("a varint with no end", 0, Data(repeating: 0xFF, count: 27), nil),
            ("a height past 16 bits", 0, WorldHeightTestPack.varint(zigzag: 40_000) + Data(count: 8), nil),
            ("a step past 16 bits", 0, WorldHeightTestPack.varint(zigzag: 1 << 40) + Data(count: 8), nil),
            ("unpacks to far more than a tile", 0, Data(count: 1_000_000), nil),
            ("a step on a cell that is not land", 2, stepAtSea, nil),
        ]
        #expect(mixed[0] & 1 == 0, "the mixed tile's first cell is sea, so its step must be 0")
        for (label, key, unpacked, stored) in damaged {
            var pack = sound
            if let unpacked { pack.rawOverride[key] = unpacked }
            if let stored { pack.storedOverride[key] = stored }
            let overview = try WorldHeightOverview(data: pack.build())
            let column = key == 0 ? 1 : 7
            #expect(overview.height(at: centre(row: 1, column: column, seconds: 162_000), level: 0) == nil, "\(label)")
            #expect(overview.tile(key, level: 0) == nil && overview.cachedTileCount == 1, "\(label): kept as bad, once")
            #expect(overview.height(at: centre(row: 3, column: 1, seconds: 162_000), level: 0) == cells[3][1].map { $0 * 10 })
        }
    }
}

/// The shipped `WorldHeights.pack`: under its 12 MiB cap, the very file `WorldHeightOverview.expectedSHA256` pins,
/// and read by the app exactly as the builder's own reader reads it.
@MainActor
struct WorldHeightOverviewPackTests {
    /// The bundled pack's bytes.
    private static func shippedPack() throws -> Data {
        let url = try #require(Bundle.main.url(forResource: "WorldHeights", withExtension: "pack"))
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }

    /// What the builder's reference reader gets out of the shipped pack, every tile: the line
    /// `build_heights_overview.py --check` prints for it, and `check_maps.swift heights` prints the same from the
    /// app's reader (compared 2026-12-28). Rebuilding the pack changes it, with the pin.
    static let builderDecodedSHA256 = "0eac93a7b9c948f654a73363c9c864a817ec54bfe2d6f8d49c447cdea5f0ad3c"
    /// The same with `--every 8`: every tile of the three coarser levels and every eighth of the finest, which is
    /// what a debug build has time to decode in a unit test.
    static let builderSampledSHA256 = "65dbd5bde34ba256882056e5560b8ff68a7cd0ebc6b82141dff02b16ad2cff86"
    /// How many tiles of the finest level the unit test skips between two it reads.
    static let sampleEvery = 8

    /// The bundled pack's size and checksum, its four levels, and where its land came from.
    @Test func theShippedPackIsCappedAndPinned() throws {
        let data = try Self.shippedPack()
        #expect(data.count <= WorldHeightOverview.maxPackBytes)
        #expect(WorldAtlasPack.sha256Hex(data) == WorldHeightOverview.expectedSHA256)
        let overview = try WorldHeightOverview(data: data)
        #expect(overview.levels.map(\.arcSeconds) == [120, 480, 1920, 7200])
        #expect(overview.levels.map(\.columns) == [10_800, 2_700, 675, 180] && overview.levels.map(\.rows) == [5_400, 1_350, 338, 90])
        #expect(overview.stepMetres == 10 && overview.tileSide == 150)
        let meta = try #require(overview.metaJSON)
        #expect(meta.contains("CC0-1.0") && meta.contains("ETOPO 2022") && meta.contains(WorldShoreMask.expectedSHA256),
                "the pack says its source, its licence and the shore pack its land came from")
    }

    /// The app's reader and the builder's reader agree byte for byte: each cell's height and whether it is land,
    /// hashed the way the builder's `--check --every 8` hashes them, over every tile of the coarser levels and every
    /// eighth of the finest. The whole file is compared by `check_maps.swift heights` (``builderDecodedSHA256``).
    /// Bounded: 508 tiles.
    @Test func tilesReadAsTheBuilderReadsThem() throws {
        let overview = try WorldHeightOverview(data: Self.shippedPack())
        var digest = SHA256(), stored = 0
        for (level, copy) in overview.levels.enumerated() {
            for number in stride(from: 0, to: copy.tileCount, by: level == 0 ? Self.sampleEvery : 1) {
                let kind = try #require(overview.tileKind(number, level: level))
                digest.update(data: Data([UInt8(kind)]))
                guard kind != 0 else { continue }
                let tile = try #require(overview.tile(number, level: level), "level \(level), tile \(number) decodes")
                var bytes = Data(capacity: tile.steps.count * 3)
                for step in tile.steps { bytes.append(contentsOf: [UInt8(truncatingIfNeeded: step), UInt8(truncatingIfNeeded: step >> 8)]) }
                for cell in 0..<tile.steps.count { bytes.append(tile.isLand(row: cell / tile.columns, column: cell % tile.columns) ? 1 : 0) }
                digest.update(data: bytes)
                stored += 1
            }
        }
        #expect(stored == 348)
        #expect(digest.finalize().map { String(format: "%02x", $0) }.joined() == Self.builderSampledSHA256)
        #expect(Self.builderDecodedSHA256.count == 64)
        #expect(overview.cachedTileCount == WorldHeightOverview.maxCachedTiles, "the cache stops at its bound")
        overview.forgetTiles()
        #expect(overview.cachedTileCount == 0)
    }

    /// Heights at places, in every level, as the builder's reader gives them (metres; nil at sea). The values lean
    /// toward each cell's highest point, so a coarse cell reads high in mountains. Points on a cell's edge and a
    /// hair either side of it land in the same cells as in the builder.
    @Test func placesReadAsTheBuilderReadsThem() throws {
        let overview = try WorldHeightOverview(data: Self.shippedPack())
        let places: [(String, Double, Double, [Int?])] = [
            ("Everest", 27.9881, 86.925, [8080, 7190, 7010, 5380]),
            ("Longs Peak", 40.2549, -105.6151, [3970, 3840, 3570, 3160]),
            ("Wichita", 37.6872, -97.3301, [400, 420, 410, 430]),
            ("Mont Blanc", 45.8326, 6.8652, [4080, 3860, 3430, 3260]),
            ("Kilimanjaro", -3.0674, 37.3556, [5470, 4870, 4170, 3770]),
            ("Aoraki", -43.595, 170.142, [3170, 2830, 2540, 2320]),
            ("the Pacific", 0, -140, [nil, nil, nil, nil]),
            ("the Dead Sea", 31.5, 35.5, [nil, 180, 790, 1150]),
            ("the south pole", -90, 0, [2830, 2830, 2820, 2790]),
            ("the north pole", 90, 0, [nil, nil, nil, nil]),
            ("180° E", 66, 180, [280, 290, 260, 330]),
            ("180° W", 66, -180, [280, 290, 260, 330]),
            ("Greenwich", 51.4779, 0, [40, 70, 180, 170]),
            ("a cell's corner", 40, -105, [1590, 1660, 2190, 3340]),
            ("a hair west of it", 40, -105 - 1e-9, [1640, 1660, 2190, 3340]),
            ("a hair north of it", 40 + 1e-9, -105, [1590, 1580, 2190, 3160]),
            ("thirtieths of a degree", 46 + 1.0 / 30, 7 + 1.0 / 30, [2870, 2620, 3430, 2800]),
            ("tenths of a degree", 46.1, 7.3, [3060, 2710, 3340, 2800]),
        ]
        for (name, latitude, longitude, expected) in places {
            let read = (0..<4).map { overview.height(at: GeoPoint(latitude, longitude), level: $0) }
            #expect(read == expected, "\(name)")
        }
        #expect(overview.level(nearestArcSeconds: 7200) == 3 && overview.level(nearestArcSeconds: 900) == 1)
    }
}
