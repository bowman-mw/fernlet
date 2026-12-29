import Foundation
import Testing
import WorldMapStore

/// Writes small topographic squares and groups in the builder's format (`Scripts/map-store/FWT1-Format.md`), so the
/// tests can make any shape of file, sound or damaged. Everything in them is made up.
struct WorldTopoTestSquare {
    /// One cell with a tier: its heights and map lines before they are packed.
    struct Cell {
        var tier: UInt8 = 1
        var heights: Data = WorldTopoTestSquare.level(5)
        var lines = Data()
        /// Stored bytes to write for the heights as they are.
        var storedHeights: Data?
        /// Stored bytes to write for the map lines as they are.
        var storedLines: Data?
        /// The unpacked length to list for the map lines in place of their own.
        var listedLines: Int?
    }

    var south = 10
    var west = 20
    var source: UInt8 = 1
    var mapDay = 2553
    var routes = Data()
    var cells: [Int: Cell] = [0: Cell()]

    /// A cell's worth of level ground, `metres` high, before it is packed.
    static func level(_ metres: Int, side: Int = 120) -> Data {
        let step = metres >= 0 ? metres * 2 : -metres * 2 - 1
        var raw = Data(count: side * side * 2)
        raw[0] = UInt8(step & 255)
        raw[side * side] = UInt8(step >> 8)
        return raw
    }

    /// The whole square, with its length and checksum right.
    func build() throws -> Data {
        var tiers = Data(count: 25), list = Data(), body = Data()
        let storedRoutes = routes.isEmpty ? Data() : try WorldHeightTestPack.xz(routes)
        for (number, cell) in cells.sorted(by: { $0.key < $1.key }) {
            tiers[number / 4] |= cell.tier << UInt8(number % 4 * 2)
            let heights = try cell.storedHeights ?? WorldHeightTestPack.xz(cell.heights)
            let lines = try cell.storedLines ?? (cell.lines.isEmpty ? Data() : WorldHeightTestPack.xz(cell.lines))
            list += Self.little(heights.count, 4) + Self.little(lines.count, 4) + Self.little(cell.listedLines ?? cell.lines.count, 4)
            body += heights + lines
        }
        let rest = tiers + Self.little(storedRoutes.count, 4) + Self.little(routes.count, 4) + list + storedRoutes + body
        let head = Data("FWT1".utf8) + Data([1, source]) + Self.little(south, 2) + Self.little(west, 2) + Self.little(mapDay, 2)
        return Self.sealed(head + Self.little(20 + rest.count, 4) + Data(count: 4) + rest)
    }

    /// `data` with the checksum made right for what it now holds, over `covered` or everything after it.
    static func sealed(_ data: Data, covered: Range<Int>? = nil) -> Data {
        guard data.count >= 20 else { return data }
        var out = Data(data)
        out.replaceSubrange(16..<20, with: little(Int(crc32(out[..<16] + out[covered ?? 20..<out.count])), 4))
        return out
    }

    /// `data` with `bytes` written over it from `offset`, its checksum made right again.
    static func changed(_ data: Data, at offset: Int, to bytes: Data, covered: Range<Int>? = nil) -> Data {
        var out = Data(data)
        out.replaceSubrange(offset..<(offset + bytes.count), with: bytes)
        return sealed(out, covered: covered)
    }

    /// A group of `squares`, laid end to end in the order given.
    static func group(south: Int, west: Int, side: UInt8, _ squares: [(south: Int, west: Int, data: Data)]) -> Data {
        var list = Data(), body = Data()
        let end = 20 + 12 * squares.count
        for square in squares {
            list += little(square.south, 2) + little(square.west, 2) + little(end + body.count, 4) + little(square.data.count, 4)
            body += square.data
        }
        let head = Data("FWG1".utf8) + Data([1, side]) + little(south, 2) + little(west, 2) + little(squares.count, 2)
        return sealed(head + little(end + body.count, 4) + Data(count: 4) + list + body, covered: 20..<end)
    }

    /// `value` in `count` little-endian bytes.
    static func little(_ value: Int, _ count: Int) -> Data {
        WorldHeightTestPack.little(value, count)
    }

    /// The CRC-32 of zlib, worked out bit by bit: slow, and sharing nothing with the reader's.
    static func crc32(_ data: Data) -> UInt32 {
        var value: UInt32 = 0xFFFF_FFFF
        for byte in data {
            value ^= UInt32(byte)
            for _ in 0..<8 { value = value & 1 == 1 ? value >> 1 ^ 0xEDB8_8320 : value >> 1 }
        }
        return ~value
    }
}

/// The topographic square's reader (`WorldTopoSquare`, format `FWT1`): what it reads back, everything it refuses at
/// opening, and that a damaged part answers nil, once, and spoils nothing else.
@MainActor
struct WorldTopoSquareFormatTests {
    /// The refusal a square's bytes raise, or nil when they open.
    private func refusal(_ data: Data) -> WorldTopoError? {
        do {
            _ = try WorldTopoSquare(data: data)
            return nil
        } catch let error as WorldTopoError {
            return error
        } catch {
            Issue.record("unexpected error \(error)")
            return nil
        }
    }

    /// A square of one small cell with `lines` in it.
    private func square(lines: [UInt8], routes: [UInt8] = []) throws -> WorldTopoSquare {
        try WorldTopoSquare(data: WorldTopoTestSquare(routes: Data(routes), cells: [0: .init(lines: Data(lines))]).build())
    }

    /// The head, the tiers and level ground read back; a cell with no tier, or no such cell, holds nothing.
    @Test func aSquareReadsBack() throws {
        var made = WorldTopoTestSquare(south: -45, west: -180, source: 3, cells: [7: .init(), 99: .init(tier: 2, heights: WorldTopoTestSquare.level(-28, side: 360))])
        let read = try WorldTopoSquare(data: made.build())
        #expect(read.south == -45 && read.west == -180 && read.heightSource == .copernicus90 && read.mapDay == 2553)
        #expect(read.tiers.count == 100 && read.tier(ofCell: 7) == .small && read.tier(ofCell: 99) == .full)
        #expect(read.tier(ofCell: 0) == .none && read.tier(ofCell: 100) == .none && read.tier(ofCell: -1) == .none)
        let small = try #require(read.heights(inCell: 7)), full = try #require(read.heights(inCell: 99))
        #expect(small.side == 120 && small.metres == [Int16](repeating: 5, count: 14_400))
        #expect(full.side == 360 && full.metres(row: 359, column: 359) == -28)
        #expect(full.metres(row: 360, column: 0) == nil && full.metres(row: 0, column: -1) == nil)
        #expect(read.heights(inCell: 0) == nil && read.mapLines(inCell: 0) == nil && read.heights(inCell: 100) == nil)
        let none = try #require(read.mapLines(inCell: 7))
        #expect(none.ways.isEmpty && none.lines.isEmpty && none.areas.isEmpty && none.peaks.isEmpty && read.routes() == [])
        made.mapDay = 0
        #expect(try WorldTopoSquare(data: made.build()).mapDay == nil)
        #expect(refusal((Data([9, 9, 9]) + (try made.build()))[3...]) == nil, "a slice of a larger buffer opens")
    }

    /// Everything a square is refused for at opening, by name.
    @Test func aBadSquareIsRefused() throws {
        let good = try WorldTopoTestSquare().build(), little = WorldTopoTestSquare.little
        let cases: [(String, Int, Data, WorldTopoError)] = [
            ("the magic", 0, Data("FWT2".utf8), .badMagic), ("the version", 4, Data([2]), .badVersion),
            ("no source", 5, Data([0]), .badSource), ("a source not known", 5, Data([4]), .badSource),
            ("south of the pole", 6, little(-91, 2), .badCorner), ("north of the last square", 6, little(90, 2), .badCorner),
            ("west of the date line", 8, little(-181, 2), .badCorner), ("east of it", 8, little(180, 2), .badCorner),
            ("a length that lies", 12, little(good.count + 1, 4), .badLength), ("the longest length", 12, little(0xFFFF_FFFF, 4), .badLength),
            ("a tier of 3", 20, Data([3]), .badTiers), ("no cell with a tier", 20, Data([0]), .badTiers),
            ("routes with no stored bytes", 49, little(5, 4), .badRoutes), ("routes with no unpacked bytes", 45, little(5, 4), .badRoutes),
            ("routes over the limit", 45, little(5, 4) + little(1 << 20 + 1, 4), .badRoutes),
            ("the longest routes", 45, little(0xFFFF_FFFF, 4) + little(5, 4), .badRoutes),
            ("a cell with no heights", 53, little(0, 4), .badCells), ("a cell longer than the square", 53, little(good.count, 4), .badCells),
            ("the longest cell", 53, little(0xFFFF_FFFF, 4), .badCells), ("map lines with no stored bytes", 61, little(5, 4), .badCells),
            ("map lines with no unpacked bytes", 57, little(5, 4), .badCells), ("map lines over the limit", 61, little(4 << 20 + 1, 4), .badCells),
            ("a second cell the list has no room for", 20, Data([5]), .badCells),
        ]
        for (label, offset, bytes, error) in cases {
            #expect(refusal(WorldTopoTestSquare.changed(good, at: offset, to: bytes)) == error, "\(label)")
        }
        #expect(refusal(Data()) == .tooShort && refusal(good.prefix(52)) == .tooShort)
        #expect(refusal(good + Data([0])) == .badLength && refusal(good.dropLast()) == .badLength)
        let longer = WorldTopoTestSquare.changed(good + Data([0]), at: 12, to: little(good.count + 1, 4))
        #expect(refusal(longer) == .badCells, "a byte after the last cell")
        #expect(refusal(WorldTopoTestSquare.changed(Data(good.prefix(53)), at: 12, to: little(53, 4))) == .badCells, "a head and no list")
        for offset in [10, 16, 30, good.count - 1] {
            var data = good
            data[offset] ^= 1
            #expect(refusal(data) == .badChecksum, "a changed byte at \(offset)")
        }
        #expect(refusal(good) == nil && WorldTopoSquare.maxBytes == 16_000_000)
    }

    /// Everything a cell's map lines are refused for, by name. Every number here is one byte unless it says otherwise.
    @Test func badMapLinesAreNotRead() throws {
        let cases: [(String, [UInt8])] = [
            ("a point outside the cell", [0, 7, 1, 0, 2, 0x91, 0x4E, 0, 0, 0]),
            ("a step that leaves the cell", [0, 7, 1, 0, 2, 5, 5, 11, 0]),
            ("a line of one point", [0, 7, 1, 0, 1, 5, 5]), ("a line of no points", [0, 7, 1, 0, 0, 5, 5]),
            ("a ring of two points", [0, 11, 1, 0, 1, 2, 5, 5, 2, 2, 0, 0]), ("an area with no ring", [0, 11, 1, 0, 0]),
            ("a name not in the list", [0, 7, 1, 1, 2, 5, 5, 2, 2]), ("a name of no bytes", [1, 0, 7, 1, 1, 2, 5, 5, 2, 2]),
            ("a name of 256 bytes", [1, 0x80, 2] + [UInt8](repeating: 65, count: 256)),
            ("a name that is not UTF-8", [1, 2, 0xC3, 0x28, 7, 1, 1, 2, 5, 5, 2, 2]),
            ("a kind that is not known", [0, 14, 1, 0, 0, 5, 5]), ("kind 0", [0, 0, 1, 0, 2, 5, 5, 2, 2]),
            ("kinds out of order", [0, 8, 1, 0, 2, 5, 5, 2, 2, 7, 1, 0, 2, 5, 5, 2, 2]),
            ("a kind twice", [0, 7, 1, 0, 2, 5, 5, 2, 2, 7, 1, 0, 2, 5, 5, 2, 2]), ("an empty section", [0, 7, 0]),
            ("a count the bytes cannot hold", [0, 7, 100, 0, 2, 5, 5, 2, 2]), ("names and no bytes for them", [9]),
            ("a number of six bytes", [0, 7, 1, 0, 2, 0x80, 0x80, 0x80, 0x80, 0x80, 1, 5, 2, 2]),
            ("a number over 32 bits", [0, 7, 1, 0, 2, 0xFF, 0xFF, 0xFF, 0xFF, 0x7F, 5, 2, 2]),
            ("the largest count", [0, 7, 0xFF, 0xFF, 0xFF, 0xFF, 0x0F, 0, 2, 5, 5, 2, 2]),
            ("a route not in the square's list", [0, 1, 1, 0, 1, 0, 2, 5, 5, 2, 2]),
            ("a peak above the range", [0, 13, 1, 0, 0x92, 0x4E, 5, 5]), ("a peak outside the cell", [0, 13, 1, 0, 0, 0x91, 0x4E, 5]),
            ("bytes that end mid-line", [0, 7, 1, 0, 3, 5, 5, 2, 2]),
        ]
        for (label, bytes) in cases {
            let read = try square(lines: bytes)
            #expect(read.mapLines(inCell: 0) == nil && read.damagedPartCount == 1, "\(label)")
            #expect(read.heights(inCell: 0)?.metres.first == 5, "\(label): the cell's heights still read")
        }
        let route: [UInt8] = [1, 1, 65, 0, 4, 9], marked = try square(lines: [0, 1, 1, 0, 1, 0, 2, 5, 5, 2, 2], routes: route)
        #expect(marked.mapLines(inCell: 0)?.ways.first?.routes == [0], "the same mark reads when the square lists the route")
        #expect(marked.routes() == marked.routes() && marked.routes()?.first?.network == .international)
    }

    /// A damaged list of routes answers nil, and so do the map lines that number it; the ground still reads.
    @Test func badRoutesAreNotRead() throws {
        let cases: [(String, [UInt8])] = [
            ("a network of 5", [1, 1, 65, 0, 5, 0]), ("a colour of 10", [1, 1, 65, 0, 0, 10]),
            ("bytes after the routes", [1, 1, 65, 0, 0, 0, 0]), ("more routes than bytes", [3, 1, 65, 0, 0, 0]),
            ("a name that is not UTF-8", [1, 1, 0xFF, 0, 0, 0]),
        ]
        for (label, bytes) in cases {
            let read = try square(lines: [0, 7, 1, 0, 2, 5, 5, 2, 2], routes: bytes)
            #expect(read.routes() == nil && read.mapLines(inCell: 0) == nil && read.heights(inCell: 0) != nil, "\(label)")
        }
    }

    /// Damaged heights answer nil, are kept as bad once, stay so, and the next cell still reads. The streams cut short
    /// at their end, with bytes after it, or two in a row are ones Apple's decoder takes.
    @Test func damagedHeightsAreNotRead() throws {
        let level = WorldTopoTestSquare.level(5), stored = try WorldHeightTestPack.xz(level)
        var flipped = stored
        flipped[stored.count - 6] ^= 1
        let cases: [(String, Data?, Data)] = [
            ("one byte short", level.dropLast(), stored), ("one byte long", level + Data([0]), stored),
            ("a full cell's", WorldTopoTestSquare.level(5, side: 360), stored), ("not xz", nil, Data(count: 40)), ("one byte", nil, Data([1])),
            ("cut in its data", nil, stored.prefix(40)), ("cut by its last byte", nil, stored.dropLast()),
            ("cut by its last four", nil, stored.dropLast(4)), ("with a byte after", nil, stored + Data([0])),
            ("with four bytes after", nil, stored + Data(count: 4)), ("twice in a row", nil, stored + stored), ("a changed footer", nil, flipped),
            ("above the range", WorldTopoTestSquare.level(9_001), stored), ("below the range", WorldTopoTestSquare.level(-1_001), stored),
        ]
        for (label, raw, bytes) in cases {
            let bad = WorldTopoTestSquare.Cell(storedHeights: try raw.map(WorldHeightTestPack.xz) ?? bytes)
            let read = try WorldTopoSquare(data: WorldTopoTestSquare(cells: [0: bad, 1: .init()]).build())
            #expect(read.heights(inCell: 0) == nil && read.damagedPartCount == 1, "\(label)")
            read.forgetCells()
            #expect(read.heights(inCell: 0) == nil && read.damagedPartCount == 1 && read.heldPartCount == 0, "\(label): still known to be bad")
            #expect(read.heights(inCell: 1)?.metres.last == 5 && read.mapLines(inCell: 0) != nil, "\(label): the rest reads")
        }
        for metres in [9_000, -1_000] {
            let read = try WorldTopoSquare(data: WorldTopoTestSquare(cells: [0: .init(heights: WorldTopoTestSquare.level(metres))]).build())
            #expect(read.heights(inCell: 0)?.metres(row: 60, column: 60) == metres, "the end of the range reads")
        }
    }

    /// Map lines that unpack to more or fewer bytes than the square lists are not read.
    @Test func mapLinesOfAnotherLengthAreNotRead() throws {
        let lines = Data([0, 7, 1, 0, 2, 5, 5, 2, 2])
        for (listed, reads) in [(8, false), (9, true), (10, false), (4 << 20, false)] {
            let made = WorldTopoTestSquare(cells: [0: .init(lines: lines, listedLines: listed)])
            #expect((try WorldTopoSquare(data: made.build()).mapLines(inCell: 0) != nil) == reads, "\(listed) bytes listed")
        }
    }

    /// The cells held stop at the bound, the longest unread going first, and all go when asked.
    @Test func theCellsHeldAreBounded() throws {
        let cells = Dictionary(uniqueKeysWithValues: (0..<20).map { ($0, WorldTopoTestSquare.Cell(lines: Data([0, 7, 1, 0, 2, 5, 5, 2, 2]))) })
        let read = try WorldTopoSquare(data: WorldTopoTestSquare(cells: cells).build())
        for cell in 0..<20 { #expect(read.heights(inCell: cell) != nil && read.mapLines(inCell: cell) != nil) }
        #expect(read.heldPartCount == 2 * WorldTopoSquare.maxCachedCells && read.damagedPartCount == 0)
        read.forgetCells()
        #expect(read.heldPartCount == 0 && read.heights(inCell: 3) != nil && read.heldPartCount == 1)
    }

    /// Bytes changed at random, under the checksum and under the xz, never trap: each is refused or reads. Bounded:
    /// 1,500 squares, and only their short parts are unpacked.
    @Test func randomDamageNeverTraps() throws {
        var random = WorldTopoTestRandom(state: 11), refused = 0, read = 0
        let lines: [UInt8] = [2, 1, 65, 2, 66, 67, 1, 1, 1, 2, 0, 1, 2, 5, 5, 2, 2, 11, 1, 2, 1, 3, 1, 1, 50, 0, 0, 50, 13, 2, 1, 9, 7, 8, 0, 0, 9, 9]
        let routes: [UInt8] = [3, 1, 65, 0, 4, 1, 0, 1, 66, 0, 9, 1, 67, 1, 68, 2, 2]
        let sound = try WorldTopoTestSquare(routes: Data(routes), cells: [0: .init(lines: Data(lines))]).build()
        #expect(try WorldTopoSquare(data: sound).mapLines(inCell: 0)?.peaks.count == 2)
        for round in 0..<1_500 {
            var badLines = lines, badRoutes = routes, data = sound
            for _ in 0...random.next(below: 3) {
                if round % 3 == 0 { data[random.next(below: data.count)] = UInt8(random.next(below: 256)) }
                if round % 3 == 1 { badLines[random.next(below: lines.count)] = UInt8(random.next(below: 256)) }
                if round % 3 == 2 { badRoutes[random.next(below: routes.count)] = UInt8(random.next(below: 256)) }
            }
            let bytes = round % 3 == 0 ? WorldTopoTestSquare.sealed(data)
                : try WorldTopoTestSquare(routes: Data(badRoutes), cells: [0: .init(lines: Data(badLines))]).build()
            guard refusal(bytes) == nil, try WorldTopoSquare(data: bytes).mapLines(inCell: 0) != nil else {
                refused += 1
                continue
            }
            read += 1
        }
        #expect(refused > 500 && read > 50, "\(refused) refused, \(read) still read")
    }
}

/// The same numbers on every run (SplitMix64), for damage that can be made again.
struct WorldTopoTestRandom {
    /// Where the row of numbers stands.
    var state: UInt64

    /// The next number, from 0 up to `limit`.
    mutating func next(below limit: Int) -> Int {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ mixed >> 30) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ mixed >> 27) &* 0x94D0_49BB_1331_11EB
        return Int((mixed ^ mixed >> 31) % UInt64(max(1, limit)))
    }
}

/// The list of a group of squares (`WorldTopoGroup`, format `FWG1`), and the group the Python builder made
/// (`Tests/TestData/Topo-Sample-Group.pack`), which this reader must read exactly as the Python reader does.
@MainActor
struct WorldTopoGroupTests {
    /// The digests `topo_selftest.py --write-sample` prints for the sample's two squares. The three real squares are
    /// compared by `check_maps.swift topo` against `read_topo_square.py` (all equal, 2026-12-29).
    static let builderDigests = [
        "416f7481450c6a20b887dadbe90cebdf93a420374de9afb898688290449906f1",
        "c85dea88f1722995f9b2f6d7fa04ede9d27909d6815bb0938454901eb631f7ec",
    ]

    /// The refusal a group's bytes raise, or nil when they open.
    private func refusal(_ data: Data) -> WorldTopoError? {
        do {
            _ = try WorldTopoGroup(data: data)
            return nil
        } catch let error as WorldTopoError {
            return error
        } catch {
            Issue.record("unexpected error \(error)")
            return nil
        }
    }

    /// Everything in the builder's sample reads as the builder's own reader reads it: every kind of feature, both
    /// tiers, names with every awkward character, and the ends of every range.
    @Test func theBuildersSampleReadsAsTheBuilderReadsIt() throws {
        let data = try Data(contentsOf: RepoRoot.url("Tests/TestData/Topo-Sample-Group.pack"))
        let group = try WorldTopoGroup(data: data)
        #expect(group.south == -4 && group.west == -72 && group.side == 2 && group.length == data.count)
        #expect(group.entries.map(\.west) == [-72, -71] && group.entries.map(\.south) == [-3, -3])
        let squares = try group.entries.map { try group.open($0, from: data[$0.range]) }
        #expect(squares.map(WorldTopoSquareDigest.of) == Self.builderDigests)
        let first = try #require(squares.first), lines = try #require(first.mapLines(inCell: 0))
        #expect(lines.ways.count == 12 && lines.lines.count == 8 && lines.areas.count == 3 && lines.peaks.count == 4)
        #expect(Set(lines.ways.map(\.kind) + lines.lines.map(\.kind) + lines.areas.map(\.kind)).count == 12, "every kind but the peak")
        #expect(lines.ways[1].name == "Way 1" && lines.ways[1].routes == [0, 2] && lines.ways[0].name == nil)
        #expect(lines.areas[0].rings.map(\.count) == [4, 3] && lines.areas[0].kind == .woods)
        #expect(lines.peaks.map(\.metres) == [9_000, -1_000, nil, 0] && lines.peaks[0].place.north == 10_000)
        #expect(first.routes()?.map(\.sign) == ["GR 11", "", "7"] && first.routes()?.last?.colour == .purple)
        let heights = try #require(first.heights(inCell: 57))
        #expect(heights.metres(row: 2, column: 3) == -1_000 && heights.metres(row: 2, column: 4) == 9_000)
        #expect(heights.metres(row: 100, column: 200) == 1_200 + 100 / 7 - 200 / 11, "the ground as the builder made it")
    }

    /// The list alone is enough, from a first file with other bytes after it; a square is found by its corner, and
    /// bytes that are not the square the list names are refused.
    @Test func aGroupOpensFromItsFirstFile() throws {
        let south = try WorldTopoTestSquare().build(), north = try WorldTopoTestSquare(south: 11).build()
        let data = WorldTopoTestSquare.group(south: 10, west: 20, side: 2, [(10, 20, south), (11, 20, north)])
        let group = try WorldTopoGroup(front: data.prefix(44) + Data(repeating: 7, count: 9), length: data.count)
        #expect(try group == WorldTopoGroup(data: data) && group.entry(south: 10, west: 21) == nil)
        let entry = try #require(group.entry(south: 11, west: 20))
        #expect(data[entry.range] == north && entry.range.upperBound == data.count)
        #expect(try group.open(entry, from: north).south == 11)
        #expect(throws: WorldTopoError.wrongSquare) { try group.open(entry, from: south) }
        #expect(throws: WorldTopoError.badLength) { try group.open(entry, from: north + Data([0])) }
        #expect(throws: WorldTopoError.badList) { try WorldTopoGroup(front: data.prefix(43), length: data.count) }
        #expect(throws: WorldTopoError.badLength) { try WorldTopoGroup(front: data, length: data.count + 1) }
    }

    /// Everything a group's list is refused for, by name.
    @Test func aBadGroupIsRefused() throws {
        let one = try WorldTopoTestSquare().build(), little = WorldTopoTestSquare.little
        let good = WorldTopoTestSquare.group(south: 10, west: 20, side: 2, [(10, 20, one), (10, 21, one), (11, 20, one)])
        let cases: [(String, Int, Data, WorldTopoError)] = [
            ("the magic", 0, Data("FWG2".utf8), .badMagic), ("the version", 4, Data([2]), .badVersion),
            ("a side of 3", 5, Data([3]), .badSide), ("a side of 64", 5, Data([64]), .badSide), ("a side of 0", 5, Data([0]), .badSide),
            ("no squares", 10, little(0, 2), .badCount), ("more squares than the block holds", 10, little(5, 2), .badCount),
            ("a length that lies", 12, little(good.count - 1, 4), .badLength), ("the longest length", 12, little(0xFFFF_FFFF, 4), .badLength),
            ("a square north of the block", 44, little(12, 2), .badList), ("a square west of the block", 22, little(19, 2), .badList),
            ("a gap before a square", 24, little(57, 4), .badList), ("a square listed twice", 34, little(20, 2), .badList),
            ("squares out of order", 32, little(11, 2) + little(21, 2), .badList), ("a square too short to be one", 28, little(52, 4), .badList),
            ("a square past the end", 52, little(one.count + 1, 4), .badList), ("the longest square", 52, little(0xFFFF_FFFF, 4), .badList),
            ("bytes after the last square", 52, little(one.count - 1, 4), .badList),
        ]
        for (label, offset, bytes, error) in cases {
            #expect(refusal(WorldTopoTestSquare.changed(good, at: offset, to: bytes, covered: 20..<56)) == error, "\(label)")
        }
        #expect(refusal(good) == nil && refusal(Data()) == .tooShort && refusal(good.prefix(19)) == .tooShort)
        #expect(refusal(good + Data([0])) == .badLength)
        var data = good
        data[21] ^= 1
        #expect(refusal(data) == .badChecksum, "a changed list")
        data = good
        data[good.count - 1] ^= 1
        #expect(refusal(data) == nil, "a square's own bytes are the square's to check")
    }
}
