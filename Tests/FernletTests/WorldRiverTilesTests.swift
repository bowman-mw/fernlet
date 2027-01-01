import CoreGraphics
import Foundation
import SwiftUI
import Testing
import WorldMapStore
@testable import Fernlet

/// The downloaded rivers: the region file's reader, the tiles each hex gets, and that only the picture reads them.
struct WorldRiverTilesTests {
    private static let square = MapStoreSquare(layer: .world, south: 80, west: -250, side: 10)

    private static func varint(_ value: Int) -> [UInt8] {
        var value = value, bytes: [UInt8] = []
        while value > 127 { bytes.append(UInt8(value & 127 | 128)); value >>= 7 }
        return bytes + [UInt8(value)]
    }

    private static func signed(_ value: Int) -> [UInt8] { varint(value >= 0 ? value * 2 : -value * 2 - 1) }

    /// A region file as the script writes one: points are ten-thousandths of a degree from 40 N 125 W.
    private static func file(rivers: [(km: Int, points: [(Int, Int)])], width: Int = 40, lakes: [(Int, Int, Int)] = [], extra: [UInt8] = [], roads: [UInt8] = [0],
                             shore: Data = allSea) throws -> Data {
        var body = varint(rivers.count)
        for river in rivers {
            body += varint(river.km) + varint(width) + varint(river.points.count)
            var last = (0, 0)
            for point in river.points { body += signed(point.0 - last.0) + signed(point.1 - last.1); last = point }
        }
        body += varint(lakes.count)
        var last = (0, 0)
        for lake in lakes { body += signed(lake.0 - last.0) + signed(lake.1 - last.1) + varint(lake.2); last = (lake.0, lake.1) }
        body += roads + extra
        let packed = try (Data(body) as NSData).compressed(using: .zlib) as Data
        return Data(WorldMapRegion.magic) + number(body.count) + number(packed.count) + packed + shore
    }

    /// Four bytes, little-endian.
    private static func number(_ value: Int) -> Data { Data((0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }) }

    /// Land and water with no land: 25 sea tiles, none with water of its own.
    private static let allSea = Data(count: 50)

    /// Land and water from `kinds`, `codes` and the stored tiles' bytes, coast then water.
    private static func shore(kinds: [Int: UInt8], codes: [Int: UInt8] = [:], tiles: [Data] = []) -> Data {
        Data((0..<25).map { kinds[$0] ?? 0 }) + Data((0..<25).map { codes[$0] ?? 0 })
            + tiles.reduce(Data()) { $0 + number($1.count) } + tiles.reduce(Data(), +)
    }

    private static func region(_ rivers: [(km: Int, points: [(Int, Int)])], width: Int = 40,
                               lakes: [(Int, Int, Int)] = []) throws -> WorldMapRegion {
        try #require(WorldMapRegion(data: file(rivers: rivers, width: width, lakes: lakes), square: square))
    }

    /// A finest-zoom detail (hexes about 360 m across at 45 degrees).
    private static var finest: AtlasZoomDetail { get throws { try #require(AtlasZoomDetail.all.last) } }

    @Test func readsRiversAndLakes() throws {
        let region = try Self.region([(12, [(0, 0), (20_000, 10_000), (50_000, 50_000)])], lakes: [(10_000, 30_000, 40), (9_000, 31_000, 7)])
        #expect(region.rivers.map(\.kilometres) == [12] && region.rivers.map(\.metresWide) == [40])
        #expect(region.rivers[0].points.map { [$0.latitude, $0.longitude] } == [[40, -125], [41, -123], [45, -120]])
        #expect(region.lakes.map(\.area) == [40_000, 7_000])
        #expect(abs(region.lakes[1].centre.latitude - 43.1) < 1e-9 && abs(region.lakes[1].centre.longitude + 124.1) < 1e-9)
    }

    @Test func refusesWhatIsNotARegion() throws {
        let good = try Self.file(rivers: [(1, [(0, 0), (5, 5)])])
        #expect(WorldMapRegion(data: good, square: Self.square) != nil)
        var magic = good, longer = good
        magic[0] = 0
        longer[4] += 1
        let trails = MapStoreSquare(layer: .trails, south: 80, west: -250, side: 10)
        #expect(WorldMapRegion(data: good, square: trails) == nil)
        let bad = try [Data(), magic, longer, Data(good.dropLast(2)),
                   try Self.file(rivers: [(1, [(0, 0)])]), try Self.file(rivers: [(1, [(0, 0), (50_001, 0)])]),
                   try Self.file(rivers: [(1, [(-1, 0), (5, 5)])]), try Self.file(rivers: [], extra: [0])]
            + [allSeaChanged { $0[3] = 3 }, allSeaChanged { $0[30] = 3 }, allSeaChanged { $0[3] = 2 }, allSeaChanged { $0.append(0) }]
                .map { try Self.file(rivers: [], shore: $0) }
        for (index, data) in bad.enumerated() {
            #expect(WorldMapRegion(data: data, square: Self.square) == nil, "case \(index)")
        }
    }

    private func allSeaChanged(_ change: (inout Data) -> Void) -> Data {
        var shore = Self.allSea
        change(&shore)
        return shore
    }

    /// A downloaded region answers for its own five degrees and the app's file for everywhere else, tile by tile: land,
    /// a lake in the land, and a stored coast. A tile that will not decode falls back to the app's file.
    @Test func aRegionsLandAndWaterComeFirst() throws {
        let west = WorldShoreTestPackBuilder.tileBytes(level: 128, fill: 2) { cell, _, _ in cell % 10 < 5 }
        let lake = WorldShoreTestPackBuilder.tileBytes(level: 64, states: [55: 1])
        let xz = WorldShoreTestPackBuilder.xz
        // Row 0 is 44 to 45 N, column 0 is 125 to 124 W.
        let shore = Self.shore(kinds: [0: 1, 6: 2, 7: 1, 8: 2], codes: [7: 2], tiles: [try xz(west), Data([1, 2, 3]), try xz(lake)])
        let region = try #require(WorldMapRegion(data: Self.file(rivers: [], shore: shore), square: Self.square))
        final class AllLand: WorldShoreReading {
            func isLand(at point: GeoPoint) -> Bool { true }
            func landShare(at point: GeoPoint) -> Double { 0.25 }
            func forgetTiles() {}
        }
        let drawn = WorldDrawnShore(base: AllLand(), regions: [region])
        let expected: [(Double, Double, Bool, String)] = [
            (44.5, -124.5, true, "an all-land tile"), (44.5, -123.5, false, "an all-sea tile over the app's land"),
            (43.5, -123.8, true, "stored coast, land side"), (43.5, -123.2, false, "stored coast, sea side"),
            (43.45, -122.45, false, "a lake"), (43.45, -122.65, true, "beside the lake"),
            (43.5, -121.5, true, "a tile that will not decode"), (45.5, -124.5, true, "north of the region"), (42.5, -119.5, true, "east of it")
        ]
        for (latitude, longitude, land, name) in expected {
            #expect(drawn.isLand(at: GeoPoint(latitude, longitude)) == land, "\(name)")
        }
        #expect(drawn.landShare(at: GeoPoint(43.5, -123.2)) == 0.25)
        #expect(!drawn.isLand(at: GeoPoint(.nan, 0)))
    }

    /// The passport keeps to the map in the app: its rules take a `WorldShoreMask`, and no passport source names a region.
    @Test func thePassportNeverReadsARegion() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "FernletKit/Sources/WorldMapStore")
        for name in ["PassportStore.swift", "PassportBook.swift", "WorldAtlasShore.swift", "WorldAtlasTypes.swift", "WorldAtlasNearRoad.swift"] {
            let source = try String(contentsOf: root.appending(path: name), encoding: .utf8)
            for word in ["WorldShoreReading", "WorldDrawnShore", "WorldMapRegion", "WorldDrawnRivers", "WorldDrawnRoads", "WorldLandRegion", "WorldHeightField"] { #expect(!source.contains(word), "\(name) names \(word)") }
        }
    }

    /// Both hexes of a side agree, so the tiles make unbroken rivers; no hex is listed with no side; and no three hexes
    /// round one corner are all joined.
    @Test func tilesMeetTheirNeighbours() throws {
        let wave = { (step: Int, height: Double, length: Double) -> Int in Int(height * sin(Double(step) / length)) }
        let wavy = (0...400).map { (step: Int) -> (Int, Int) in (step * 100, 20_000 + wave(step, 3_000, 9) + wave(step, 900, 2)) }
        let down = (0...300).map { (step: Int) -> (Int, Int) in (20_000 + wave(step, 2_000, 7), step * 150) }
        let region = try Self.region([(400, wavy), (300, down)])
        for detail in AtlasZoomDetail.all where WorldRiverTiles.shortestRiver(at: detail) != nil {
            let tiles = WorldRiverTiles(regions: [region], detail: detail)
            #expect(!tiles.sides.isEmpty)
            var broken = 0, rings = 0
            for (hex, sides) in tiles.sides {
                for index in 0..<6 where sides >> UInt8(index) & 1 == 1 {
                    let step = WorldRiverTiles.steps[index], next = WorldRiverTiles.steps[(index + 1) % 6]
                    let there = tiles.sides[HexCell(q: hex.q + step.q, r: hex.r + step.r)] ?? 0
                    if there >> UInt8((index + 3) % 6) & 1 == 0 { broken += 1 }
                    let beside = tiles.sides[HexCell(q: hex.q + next.q, r: hex.r + next.r)] ?? 0
                    if sides >> UInt8((index + 1) % 6) & 1 == 1, there >> UInt8((index + 2) % 6) & 1 == 1, beside != 0 { rings += 1 }
                }
            }
            #expect(broken == 0 && rings == 0, "at \(detail.halfSteps)")
        }
    }

    /// A bend that dips into the hex beside it and comes straight back leaves that hex dry.
    @Test func aDipLeavesNoMark() throws {
        let detail = try Self.finest, grid = detail.hexGrid
        let start = grid.centre(of: grid.cell(containing: GeoPoint(42, -122))), across = grid.radius * 3.0.squareRoot()
        let steps = { (east: Double, south: Double) -> (Int, Int) in
            let point = WebMercator.geo(x: start.x + east * across, y: start.y + south * across)
            return (Int(((point.longitude + 125) * 10_000).rounded()), Int(((point.latitude - 40) * 10_000).rounded()))
        }
        let straight = try Self.region([(9, [steps(0, 0), steps(2, 0)])])
        let dipping = try Self.region([(9, [steps(0, 0), steps(1.1, 0), steps(1.3, 0.75), steps(1.4, 0.75), steps(1.2, 0), steps(2, 0)])])
        let plain = WorldRiverTiles(regions: [straight], detail: detail)
        #expect(plain.sides.count == 3)
        #expect(WorldRiverTiles(regions: [dipping], detail: detail) == plain)
        #expect(Set(plain.sides.values) == [0b000001, 0b001001, 0b001000], "a spring, a straight and the other end")
    }

    /// A river cut in two at the 180-degree line is one unbroken river across it, seen from either side: every hex the map
    /// draws there agrees with its neighbours, and the river can be followed from one end to the other. Many latitudes, as
    /// the two ends' hexes lie on each other differently in each row; and either piece may be drawn towards the line.
    @Test(arguments: 0..<24) func aRiverCrossesTheLineAt180(_ place: Int) throws {
        let north = 5_000 + place * 1_637
        // From 175 E to the line, and from the line to 179 W, both from 65 N.
        let east = [(40_000, north - 1_800), (46_000, north + 1_400), (50_000, north)]
        let west = [(0, north), (5_000, north - 1_600), (10_000, north + 900)]
        let turned = place % 2 == 1
        let regions = try [(350, turned ? east.reversed() : east), (-360, turned ? west.reversed() : west)].map { edge, points in
            try #require(WorldMapRegion(data: Self.file(rivers: [(223, points)]),
                                        square: MapStoreSquare(layer: .world, south: 130, west: edge, side: 10)))
        }
        let start = WebMercator.unit(GeoPoint(65 + Double(north - 1_800) / 10_000, 179))
        for detail in AtlasZoomDetail.all where WorldRiverTiles.shortestRiver(at: detail) != nil {
            let tiles = WorldRiverTiles(regions: regions, detail: detail), grid = detail.hexGrid
            let across = grid.radius * 3.0.squareRoot(), turn = Int((1 / across).rounded())
            // What the map draws in a hex of the grid as it runs on past the line.
            let sides = { (hex: HexCell) -> UInt8 in
                let centre = grid.centre(of: hex)
                return tiles.sides[WorldViewCamera.canonical((centre.x, centre.y), in: grid)] ?? 0
            }
            // Seen from the east of the line, where the west is drawn a turn back, and from the west of it.
            for back in [turn, 0] {
                let first = grid.cell(x: start.x, y: start.y)
                var waiting = [HexCell(q: first.q - back, r: first.r)], seen = Set(waiting), broken = 0, farthest = -Double.infinity
                // Bounded: the river's hexes, each once.
                while let hex = waiting.popLast() {
                    farthest = max(farthest, Double(hex.q) + Double(hex.r) / 2 - Double(turn - back))
                    for index in 0..<6 where sides(hex) >> UInt8(index) & 1 == 1 {
                        let step = WorldRiverTiles.steps[index], next = HexCell(q: hex.q + step.q, r: hex.r + step.r)
                        if sides(next) >> UInt8((index + 3) % 6) & 1 == 0 { broken += 1 }
                        if seen.insert(next).inserted { waiting.append(next) }
                    }
                }
                #expect(broken == 0, "at \(detail.halfSteps), \(back) back")
                #expect(abs(farthest - 1 / 360 / across) < 1.5, "at \(detail.halfSteps), \(back) back: ends \(farthest) hexes past")
            }
        }
    }

    /// Far zooms draw long rivers only, and World and Country none.
    @Test func farZoomsKeepOnlyLongRivers() throws {
        let region = try Self.region([(10, [(0, 0), (9_000, 9_000)])])
        for detail in AtlasZoomDetail.all {
            let drawn = !WorldRiverTiles(regions: [region], detail: detail).sides.isEmpty
            #expect(drawn == (WorldRiverTiles.shortestRiver(at: detail).map { $0 <= 10 } ?? false), "at \(detail.halfSteps)")
        }
    }

    /// State draws the bigger rivers alone: wide ones even when short, and very long ones however they are mapped. City
    /// and closer don't look at width.
    @Test func stateKeepsOnlyBiggerRivers() throws {
        let cases: [(km: Int, width: Int, state: Bool, city: Bool)] = [
            (190, 130, true, true), (20, 90, true, true), (15, 30, true, true), (14, 90, false, false),
            (129, 0, false, true), (129, 29, false, true), (199, 0, false, true), (200, 0, true, true)
        ]
        for (km, width, state, city) in cases {
            let river = try #require(try Self.region([(km, [(0, 0), (9_000, 9_000)])], width: width).rivers.first)
            #expect(WorldRiverTiles.draws(river, at: AtlasZoomLevel.city.detail) == city, "\(km) km, \(width) m at City")
            for detail in AtlasZoomDetail.all where detail.level == .state {
                #expect(WorldRiverTiles.draws(river, at: detail) == state, "\(km) km, \(width) m at \(detail.halfSteps)")
            }
        }
    }

    /// At night a fogged river is lighter than the fog and darker than an uncovered river; everywhere else, and for every
    /// lake, the water is the map's own.
    @Test func foggedRiversShowAtNight() {
        let light = { (hex: UInt32) -> Double in
            zip([16, 8, 0], [0.2126, 0.7152, 0.0722]).reduce(0) { $0 + pow(Double(hex >> UInt32($1.0) & 255) / 255, 2.2) * $1.1 }
        }
        let river = light(WorldViewRiverTiles.ink(found: false, dark: true).river)
        #expect((river + 0.05) / (light(WorldViewInk.hex(land: true, found: false, dark: true).fill) + 0.05) > 1.7)
        #expect(river < light(WorldViewRiverTiles.ink(found: true, dark: true).river) * 0.75)
        for (found, dark) in [(false, false), (true, false), (true, true), (false, true)] {
            let ink = WorldViewRiverTiles.ink(found: found, dark: dark), water = WorldViewInk.hex(land: false, found: found, dark: dark).fill
            #expect(ink.lake == water && (ink.river == water) == (found || !dark))
        }
    }

    /// A lake shows on the zooms where it is smaller than a hex and still fills a fair share of it.
    @Test func lakesShowWhereTheyFit() throws {
        let region = try Self.region([], lakes: [(20_000, 20_000, 60)])
        let shown = AtlasZoomDetail.all.filter { !WorldRiverTiles(regions: [region], detail: $0).lakes.isEmpty }
        #expect(!shown.isEmpty)
        for detail in shown {
            let across = detail.hexGrid.groundAcrossMetres(at: 42), share = 60_000 / (across * across * 3.0.squareRoot() / 2)
            #expect(share >= WorldRiverTiles.lakeShare && share < 1)
        }
    }

    /// The land and the place a hex holds are the same with rivers and without: only the picture changes.
    @Test func riversChangeNoLandAndNoLine() throws {
        let detail = try Self.finest
        let tiles = WorldRiverTiles(regions: [try Self.region([(9, [(20_000, 20_000), (21_000, 20_500)])])], detail: detail)
        var with = WorldViewMapFacts(detail: detail, raster: nil, atlas: nil, found: [], places: [:], roads: .none, lands: [:], rivers: tiles)
        var without = WorldViewMapFacts(detail: detail, raster: nil, atlas: nil, found: [], places: [:], roads: .none, lands: [:])
        for hex in tiles.sides.keys {
            let centre = detail.hexGrid.centre(of: hex)
            #expect(with.isLand(hex, x: centre.x, y: centre.y) == without.isLand(hex, x: centre.x, y: centre.y))
            #expect(with.holdsPlace(x: centre.x, y: centre.y) == without.holdsPlace(x: centre.x, y: centre.y))
        }
    }

    /// The set's shapes: turned round, every choice of sides is one of 13, and each draws something inside its hex.
    @Test func everyTileDraws() {
        var shapes = Set<Int>()
        for sides in 1...63 {
            shapes.insert((0..<6).map { (sides << $0 | sides >> (6 - $0)) & 63 }.min() ?? 0)
            var layer = WorldViewRiverTiles.Layer(found: true)
            WorldViewRiverTiles.add(sides: UInt8(sides), lake: true, at: .zero, reach: 10, to: &layer)
            #expect(!layer.isEmpty)
            #expect(layer.rivers.boundingRect.union(layer.lakeBanks.boundingRect).insetBy(dx: 1, dy: 1).width <= 20.4)
        }
        #expect(shapes.count == 13)
    }
}
