import Foundation
import Testing
import WorldMapStore

/// Writes small land files in the builder's format (`Scripts/map-store/FWL1-Format.md`), so the tests can make any shape
/// of file, sound or damaged. Everything in them is made up.
struct WorldLandTestFile {
    /// One tile: its kind and its bytes before they are packed.
    struct Tile {
        var kind: UInt8 = 1
        var raw = WorldLandTestFile.level(5)
        /// Stored bytes to write as they are.
        var stored: Data?
    }

    static let side = 240
    static let cells = side * side
    /// A peak 1,048 m high, 5 steps east and 6 north, named A.
    static let peak: [UInt8] = [0x80, 0x20, 5, 6, 1, 65, 0, 0]
    /// A national park of 9,000 m2 named A with its label at 5, 5 and one ring: (4, 4), (8, 4), (8, 8).
    static let park: [UInt8] = [5, 9, 5, 5, 1, 65, 0, 0, 1, 3, 1, 1, 8, 0, 0, 8]

    /// The corner in half degrees, as the file has it.
    var south = 80
    var west = -220
    var mapDay = 7
    var tiles: [Int: Tile] = [0: Tile()]
    var peaks = Data(WorldLandTestFile.peak)
    var peakCount = 1
    var parks = Data(WorldLandTestFile.park)
    var parkCount = 1
    /// Stored bytes to write for the peaks as they are.
    var storedPeaks: Data?

    /// A tile of level land, `number` steps of 10 m high.
    static func level(_ number: Int) -> Data { WorldHeightTestPack.varint(zigzag: number) + Data(count: cells) }

    /// A tile whose cell heights, in steps of 10 m, are what `level` says.
    static func ground(_ level: (_ row: Int, _ column: Int) -> Int) -> Data {
        var raw = Data(), above = [Int](repeating: 0, count: side)
        raw.reserveCapacity(cells * 2 + 5)
        raw += WorldHeightTestPack.varint(zigzag: level(0, 0))
        for row in 0..<side {
            var west = 0, corner = 0
            for column in 0..<side {
                let value = level(row, column), north = above[column]
                let low = min(west, north), high = max(west, north)
                let middle = corner >= high ? low : corner <= low ? high : west + north - corner
                let guess = row == 0 ? (column == 0 ? value : west) : column == 0 ? north : middle
                raw += WorldHeightTestPack.varint(zigzag: value - guess)
                (west, corner) = (value, north)
                above[column] = value
            }
        }
        return raw
    }

    /// A bit per cell, set where `isOn` says so.
    static func mask(_ isOn: (_ row: Int, _ column: Int) -> Bool) -> Data {
        var bits = [UInt8](repeating: 0, count: cells / 8)
        for cell in 0..<cells where isOn(cell / side, cell % side) { bits[cell >> 3] |= 1 << UInt8(cell & 7) }
        return Data(bits)
    }

    /// The first `count` cells of a tile, row by row.
    static func first(_ count: Int) -> Data { mask { $0 * side + $1 < count } }

    /// Level ground where `land` is, a lake where `water` is, and the sea elsewhere.
    static func mixed(_ number: Int, land: Data, water: Data = Data(count: cells / 8)) -> Tile {
        Tile(kind: 2, raw: land + water + level(number))
    }

    /// The whole file, with its length and checksum right.
    func build() throws -> Data {
        var kinds = Data(count: 25), lengths = Data(), bodies = Data()
        for number in 0..<25 {
            let tile = tiles[number], stored = try tile.map { try $0.stored ?? WorldHeightTestPack.xz($0.raw) } ?? Data()
            kinds[number] = tile?.kind ?? 0
            lengths += Self.little(stored.count, 4) + Self.little(tile?.raw.count ?? 0, 4)
            bodies += stored
        }
        let pieces = try [storedPeaks ?? Self.packed(peaks), Self.packed(parks)]
        let numbers = [peakCount, pieces[0].count, peaks.count, parkCount, pieces[1].count, parks.count]
        var rest = Data(numbers.flatMap { Self.little($0, 4) })
        for part in [kinds, lengths, bodies, pieces[0], pieces[1]] { rest += part }
        var head = Data("FWL1".utf8) + Data([1, 10])
        for number in [south, west, mapDay] { head += Self.little(number, 2) }
        return WorldTopoTestSquare.sealed(head + Self.little(20 + rest.count, 4) + Data(count: 4) + rest)
    }

    private static func packed(_ raw: Data) throws -> Data { raw.isEmpty ? Data() : try WorldHeightTestPack.xz(raw) }

    /// `value` in `count` little-endian bytes.
    static func little(_ value: Int, _ count: Int) -> Data { WorldHeightTestPack.little(value, count) }
}

/// The land file's reader (`WorldLandRegion`, format `FWL1`): the file the Python builder made reads as its own reader
/// reads it, everything the format names is refused, and nothing traps.
@MainActor
struct WorldLandRegionTests {
    private typealias File = WorldLandTestFile

    /// The digest `land_selftest.py --write-sample` prints for `Tests/TestData/Land-Sample-Region.pack`. The three real
    /// regions are compared by `check_maps.swift land` against `build_land_region.py --check` (all equal, 2026-12-29).
    private static let builderDigest = "4bb4b1d892172b36421189cec5db4fb2bfa3d36199503a2676939ec5dce4b5ff"

    /// The refusal a file's bytes raise, or nil when they open.
    private func refusal(_ data: Data) -> WorldLandError? {
        do {
            _ = try WorldLandRegion(data: data)
            return nil
        } catch let error as WorldLandError {
            return error
        } catch {
            Issue.record("unexpected error \(error)")
            return nil
        }
    }

    private func sample() throws -> WorldLandRegion {
        try WorldLandRegion(data: Data(contentsOf: RepoRoot.url("Tests/TestData/Land-Sample-Region.pack")))
    }

    // MARK: Reading

    @Test func theBuildersSampleReadsAsTheBuilderReadsIt() throws {
        let region = try sample()
        #expect(WorldLandRegionDigest.of(region) == Self.builderDigest)
        #expect(region.south == 40 && region.west == -110 && region.mapDay == 2553)
        #expect(region.square == MapStoreSquare(layer: .land, south: 80, west: -220, side: 10))
        #expect((0..<25).map(region.tileKind) == (0..<25).map { [0: 1, 6: 2][$0] ?? 0 })
        #expect(region.tileKind(25) == nil && region.heightTile(1) == nil && region.heightTile(-1) == nil)
        #expect(region.tileNumber(south: 44, west: -110) == 0 && region.tileNumber(south: 43, west: -109) == 6)
        #expect(region.tileNumber(south: 40, west: -106) == 24 && region.tileNumber(south: 45, west: -110) == nil)
        #expect(region.tileNumber(south: 44, west: -105) == nil && region.tileNumber(south: 39, west: -110) == nil)
    }

    @Test func aTileTellsLandALakeAndTheSeaApart() throws {
        let region = try sample(), all = try #require(region.heightTile(0)), mixed = try #require(region.heightTile(6))
        #expect(all.metres(row: 3, column: 4) == -450 && all.metres(row: 3, column: 5) == 9_000)
        #expect(all.metres(row: 20, column: 30) == 10 * (150 + 20 / 9 - 30 / 13))
        #expect(all.metres(row: 240, column: 0) == nil && all.metres(row: 0, column: -1) == nil && all.ground(row: -1, column: 0) == .sea)
        #expect(mixed.ground(row: 10, column: 199) == .land && mixed.ground(row: 10, column: 200) == .sea)
        #expect(mixed.ground(row: 110, column: 60) == .water && mixed.metres(row: 110, column: 60) == nil)
        #expect(mixed.level(row: 10, column: 230) == 0, "the sea is 0 m, whatever number its cell holds")
        let shore = try #require(mixed.metres(row: 110, column: 49))
        #expect(abs(mixed.level(row: 110, column: 60) - shore) <= 30, "a lake is about as high as its shore")
    }

    @Test func peaksAndParksReadBack() throws {
        let region = try sample()
        #expect(region.peaks.map(\.metres) == [9_000, 1_200, 1_200, -1_000] && region.peaks.map(\.isHeightWorkedOut) == [false, true, false, false])
        #expect(region.peaks[0].name.english == "High Peak")
        let fuji = region.peaks[1].name
        #expect(fuji.local == "富士山" && fuji.english == nil && fuji.spanish == "Monte Fuji")
        #expect(region.point(of: region.peaks[0].place) == GeoPoint(45, -110) && region.peaks[2].name.local.utf8.count == 255)
        #expect(region.parks.map(\.kind) == [.national, .protected, .other, .other] && region.parks.map(\.holdsLabel) == [true, false, true, true])
        #expect(region.parks.map(\.area) == [4_000_000_000, 700, 700, 0] && region.parks[1].name.local.isEmpty)
        #expect(region.parks.map { $0.rings.count } == [2, 2, 1, 1])
        // The second park's label is its outermost corner, the largest place there is, and an edge is neither in nor out.
        #expect([0, 2, 3].allSatisfy { region.parks[$0].contains(region.parks[$0].label) }, "a label is inside its park")
        let ring = region.parks[0]
        #expect(ring.contains(.init(east: 39_000, north: 50_000)) && !ring.contains(.init(east: 50_000, north: 50_001)), "a hole is outside")
        #expect(!ring.contains(.init(east: 100_001, north: 50_000)) && !ring.contains(.init(east: .min, north: .max)))
        let here = try #require(region.place(of: GeoPoint(41.0, -109.0)))
        #expect(here == .init(east: 50_000, north: 50_000) && region.parks.last { $0.contains(here) }?.kind == .other, "the smallest park there")
        #expect(region.place(of: GeoPoint(39.9, -109)) == nil && region.place(of: GeoPoint(.nan, 0)) == nil)
    }

    /// A slice of a larger buffer opens; so does a file with no peak and no park; another square's file does not.
    @Test func onlyTheSquareAskedForOpens() throws {
        let data = try File().build(), square = MapStoreSquare(layer: .land, south: 80, west: -220, side: 10)
        #expect(refusal((Data([9, 9, 9]) + data)[3...]) == nil)
        #expect(WorldLandRegion(data: data, square: square) != nil && WorldLandRegion(data: data.dropLast(), square: square) == nil)
        for other in [MapStoreSquare(layer: .world, south: 80, west: -220, side: 10), .init(layer: .land, south: 80, west: -210, side: 10)] {
            #expect(WorldLandRegion(data: data, square: other) == nil)
        }
        let bare = try WorldLandRegion(data: File(south: -180, west: 350, mapDay: 0, peaks: Data(), peakCount: 0, parks: Data(), parkCount: 0).build())
        #expect(bare.peaks.isEmpty && bare.parks.isEmpty && bare.mapDay == nil && bare.south == -90 && bare.west == 175)
    }

    // MARK: Refusing

    @Test func aBadHeadIsRefused() throws {
        let good = try File().build(), little = File.little
        let cases: [(String, Int, Data, WorldLandError)] = [
            ("the magic", 0, Data("FWL2".utf8), .badMagic), ("the version", 4, Data([2]), .badVersion), ("the step", 5, Data([20]), .badVersion),
            ("south of the pole", 6, little(-190, 2), .badCorner), ("north of the last region", 6, little(180, 2), .badCorner),
            ("a corner between regions", 6, little(81, 2), .badCorner), ("east of the date line", 8, little(360, 2), .badCorner),
            ("west of it", 8, little(-370, 2), .badCorner), ("a length that lies", 12, little(good.count + 1, 4), .badLength),
            ("the longest length", 12, little(0xFFFF_FFFF, 4), .badLength),
            ("a tile of kind 3", 44, Data([3]), .badTiles), ("no tile with land", 44, Data([0]), .badTiles),
            ("a kind without its tile", 45, Data([1]), .badTiles), ("a tile without its kind", 77, little(5, 4), .badTiles),
            ("a tile too long", 73, little(187_206, 4), .badTiles), ("the longest tile", 69, little(0xFFFF_FFFF, 4), .badTiles),
            ("a tile longer than the file", 69, little(good.count, 4), .badPieces), ("a tile one byte short", 69, little(1, 4), .badPieces),
            ("peaks without a count", 20, little(0, 4), .badPeaks), ("too many peaks", 20, little(60_001, 4), .badPeaks),
            ("peaks over 8 MiB", 28, little(8 << 20 + 1, 4), .badPeaks), ("peaks with no stored bytes", 24, little(0, 4), .badPeaks),
            ("too many parks", 32, little(40_001, 4), .badParks), ("parks with no length", 40, little(0, 4), .badParks),
        ]
        for (label, offset, bytes, error) in cases {
            #expect(refusal(WorldTopoTestSquare.changed(good, at: offset, to: bytes)) == error, "\(label)")
        }
        #expect(refusal(Data()) == .tooShort && refusal(good.prefix(268)) == .tooShort && refusal(good.dropLast()) == .badLength)
        let longer = WorldTopoTestSquare.changed(good + Data([0]), at: 12, to: little(good.count + 1, 4))
        #expect(refusal(longer) == .badPieces, "a byte after the last piece")
        for offset in [10, 16, 30, 100, good.count - 1] {
            var data = good
            data[offset] ^= 1
            #expect(refusal(data) == .badChecksum, "a changed byte at \(offset)")
        }
        #expect(refusal(good) == nil && WorldLandRegion.maxBytes == 16_000_000)
    }

    /// As many peaks as the format allows open, and a piece that claims rings by the hundred thousand is refused at the
    /// point limit, not after them.
    @Test func theFullestFileOpens() throws {
        let same: [UInt8] = [0, 5, 6, 1, 65, 0, 0]
        let peaks = File.peak + (1..<WorldLandRegion.maxPeaks).flatMap { _ in same }
        let full = try WorldLandRegion(data: File(peaks: Data(peaks), peakCount: WorldLandRegion.maxPeaks).build())
        #expect(full.peaks.count == 60_000 && Set(full.peaks.map(\.metres)).count == 1)
        let ring: [UInt8] = [3, 0, 0, 2, 0, 0, 2], rings = WorldLandRegion.maxPoints / 3
        let count = [UInt8(rings & 127 | 128), UInt8(rings >> 7 & 127 | 128), UInt8(rings >> 14)]
        let park: [UInt8] = [5, 9, 5, 5, 1, 65, 0, 0] + count + (0..<rings).flatMap { _ in ring }
        #expect(try WorldLandRegion(data: File(parks: Data(park), parkCount: 1).build()).parks[0].rings.count == rings)
    }

    @Test func badPeaksAreRefused() throws {
        let peak = File.peak
        let cases: [(String, [UInt8], Int)] = [
            ("a height above the range", [0xA2, 0x9C, 1, 5, 6, 1, 65, 0, 0], 1), ("a place outside", [2, 0x91, 0xA1, 15, 6, 1, 65, 0, 0], 1),
            ("no name", [2, 5, 6, 0, 0, 0], 1), ("a name that is not UTF-8", [2, 5, 6, 2, 0xC3, 0x28, 0, 0], 1),
            ("a name past the end", [2, 5, 6, 9, 65, 0, 0], 1), ("a name of 256 bytes", [2, 5, 6, 0x80, 2] + [UInt8](repeating: 65, count: 256) + [0, 0], 1),
            ("bytes left over", peak + [0], 1), ("a number of six bytes", [0x80, 0x80, 0x80, 0x80, 0x80, 1, 5, 6, 1, 65, 0, 0], 1),
            ("a number over 32 bits", [0xFF, 0xFF, 0xFF, 0xFF, 0x7F, 5, 6, 1, 65, 0, 0], 1), ("fewer than the count", peak, 2),
            ("a height below the range", peak + peak + peak, 3), ("the largest step down", peak + [0xFF, 0xFF, 0xFF, 0xFF, 0x0F, 5, 6, 1, 65, 0, 0], 2),
        ]
        for (label, bytes, count) in cases {
            #expect(refusal(try File(peaks: Data(bytes), peakCount: count).build()) == .badPeaks, "\(label)")
        }
        #expect(refusal(try File(peaks: Data(peak), peakCount: 1).build()) == nil)
    }

    @Test func badParksAreRefused() throws {
        let park = File.park, head = Array(park[..<8])
        let cases: [(String, [UInt8], Int)] = [
            ("kind 0", [4] + park[1...], 1), ("an unknown mark", [9] + park[1...], 1), ("no ring", head + [0], 1),
            ("a ring of two", head + [1, 2, 1, 1, 8, 0], 1), ("more rings than bytes", head + [99] + park[9...], 1),
            ("more points than bytes", head + [1, 99] + park[10...], 1), ("a point outside", head + [1, 3, 11, 1, 8, 0, 0, 8], 1),
            ("the largest step", head + [1, 3, 0xFE, 0xFF, 0xFF, 0xFF, 0x0F, 1, 8, 0, 0, 8], 1), ("bytes left over", park + [0], 1),
            ("a label outside", [5, 9, 0x91, 0xA1, 15] + park[3...], 1), ("an area under 0", park + [5, 10] + park[2...], 2),
            ("too many points", head + [1, 0xC1, 0x84, 0x3D] + [UInt8](repeating: 0, count: 2_000_002), 1),
        ]
        for (label, bytes, count) in cases {
            #expect(refusal(try File(parks: Data(bytes), parkCount: count).build()) == .badParks, "\(label)")
        }
    }

    /// A damaged tile answers nil, and the peaks, the parks and the other tiles still read.
    @Test func aDamagedTileSpoilsNothingElse() throws {
        let level = File.level(5), cells = File.cells
        let none = Data(count: cells / 8), nine = File.first(9), numbers = Data([10]) + Data(count: cells - 1)
        let cases: [(String, UInt8, Data)] = [
            ("a cell short", 1, level.dropLast()), ("a cell too many", 1, level + Data([0])), ("both land and water", 2, nine + File.first(3) + level),
            ("mixed and all land", 2, File.first(cells) + none + level), ("mixed with no land", 2, none + nine + level),
            ("a step on a sea cell", 2, nine + none + numbers + Data([2])), ("too high", 1, File.level(901)), ("too low", 1, File.level(-46)),
            ("a step out of range", 1, numbers + Data([0x7F])), ("a mask cut short", 2, nine),
        ]
        for (label, kind, raw) in cases {
            let region = try WorldLandRegion(data: File(tiles: [0: .init(kind: kind, raw: raw), 24: .init()]).build())
            #expect(region.heightTile(0) == nil && region.heightTile(24)?.metres(row: 0, column: 0) == 50, "\(label)")
            #expect(region.peaks.count == 1 && region.parks.count == 1, "\(label)")
        }
        for number in [900, -45] {
            let region = try WorldLandRegion(data: File(tiles: [0: .init(raw: File.level(number))]).build())
            #expect(region.heightTile(0)?.metres(row: 239, column: 239) == number * 10, "the end of the range reads")
        }
    }

    /// Streams cut short at their end, with bytes after it, or two in a row are ones Apple's decoder takes.
    @Test func aStreamThatIsNotWholeIsRefused() throws {
        let tile = try WorldHeightTestPack.xz(File.level(5)), peak = try WorldHeightTestPack.xz(Data(File.peak))
        let spoilt = { (whole: Data) -> [(String, Data)] in
            var footer = whole
            footer[whole.count - 6] ^= 1
            return [("not xz", Data(count: 40)), ("cut by its last byte", whole.dropLast()), ("cut by its last four", whole.dropLast(4)),
                    ("with a byte after", whole + Data([0])), ("with four bytes after", whole + Data(count: 4)), ("twice in a row", whole + whole),
                    ("a changed footer", footer)]
        }
        for (label, stored) in spoilt(tile) {
            #expect(try WorldLandRegion(data: File(tiles: [0: .init(stored: stored)]).build()).heightTile(0) == nil, "\(label)")
        }
        for (label, stored) in spoilt(peak) {
            #expect(refusal(try File(storedPeaks: stored).build()) == .badPeaks, "\(label)")
        }
    }

    /// Bytes changed at random, under the checksum and under the xz, never trap: each is refused or reads.
    @Test func randomDamageNeverTraps() throws {
        var random = WorldTopoTestRandom(state: 5), refused = 0, read = 0
        let sound = try Data(contentsOf: RepoRoot.url("Tests/TestData/Land-Sample-Region.pack"))
        let peaks = File.peak + [2, 9, 9, 2, 66, 67, 1, 68, 0], parks = File.park + [3, 2, 9, 9, 0, 0, 0, 1, 4, 3, 3, 8, 0, 0, 8, 7, 0]
        #expect(refusal(try File(peaks: Data(peaks), peakCount: 2, parks: Data(parks), parkCount: 2).build()) == nil)
        for round in 0..<1_500 {
            var data = sound, badPeaks = peaks, badParks = parks
            for _ in 0...random.next(below: 3) {
                if round % 3 == 0 { data[random.next(below: data.count)] = UInt8(random.next(below: 256)) }
                if round % 3 == 1 { badPeaks[random.next(below: peaks.count)] = UInt8(random.next(below: 256)) }
                if round % 3 == 2 { badParks[random.next(below: parks.count)] = UInt8(random.next(below: 256)) }
            }
            let bytes = round % 3 == 0 ? WorldTopoTestSquare.sealed(data)
                : try File(tiles: [0: .init(raw: Data([10]))], peaks: Data(badPeaks), peakCount: 2, parks: Data(badParks), parkCount: 2).build()
            guard refusal(bytes) == nil else {
                refused += 1
                continue
            }
            let region = try WorldLandRegion(data: bytes)
            #expect(region.heightTile(0) == nil || round % 3 == 0)
            read += 1
        }
        #expect(refused > 500 && read > 50, "\(refused) refused, \(read) still read")
    }
}
