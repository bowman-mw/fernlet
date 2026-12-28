import Foundation
import Testing
@testable import WorldMapStore
@testable import Fernlet

/// A downloaded region's highways and main roads (N114): the file's reader, the atlas's lines cut at the region's edge,
/// and one road staying one road across it, so crossing any part turns the whole of it amber.
@MainActor
struct WorldDrawnRoadsTests {
    /// 10 to 15 N, 100 to 105 E: the test pack's roads 4 (100.2 E, 10.0 to 10.3 N) and 9 (10.25 N, 100.0 to 100.6 E).
    private nonisolated static let here = MapStoreSquare(layer: .world, south: 20, west: 200, side: 10)
    /// The square south of it.
    private nonisolated static let below = MapStoreSquare(layer: .world, south: 10, west: 200, side: 10)

    /// One road to write: points in degrees.
    struct Road {
        var kind = 1
        var mark = 7
        var replaces: [Int] = []
        var lines: [[(lon: Double, lat: Double)]]
    }

    private static func varint(_ value: Int) -> [UInt8] {
        var value = value, bytes: [UInt8] = []
        while value > 127 { bytes.append(UInt8(value & 127 | 128)); value >>= 7 }
        return bytes + [UInt8(value)]
    }

    private static func signed(_ value: Int) -> [UInt8] { varint(value >= 0 ? value * 2 : -value * 2 - 1) }

    /// A region file with no river, no lake, no land and `roads`, as the script writes one.
    private static func file(_ roads: [Road], in square: MapStoreSquare) throws -> Data {
        var body: [UInt8] = [0, 0] + varint(roads.count), last = (0, 0)
        for road in roads {
            body += varint(road.kind) + varint(road.mark) + varint(road.replaces.count)
            for (before, number) in zip([0] + road.replaces, road.replaces) { body += varint(number - before) }
            body += varint(road.lines.count)
            for line in road.lines {
                body += varint(line.count)
                for point in line {
                    let next = (Int(((point.lon - Double(square.west) / 2) / 2e-5).rounded()),
                                Int(((point.lat - Double(square.south) / 2) / 2e-5).rounded()))
                    body += signed(next.0 - last.0) + signed(next.1 - last.1)
                    last = next
                }
            }
        }
        let packed = try (Data(body) as NSData).compressed(using: .zlib) as Data
        let number = { (value: Int) in Data((0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }) }
        return Data(WorldMapRegion.magic) + number(body.count) + number(packed.count) + packed + Data(count: 50)
    }

    private static func region(_ roads: [Road], in square: MapStoreSquare = here) throws -> WorldMapRegion {
        try #require(WorldMapRegion(data: file(roads, in: square), square: square))
    }

    private static func atlas() throws -> WorldAtlas { try WorldAtlas(data: try WorldAtlasTestPackBuilder.standardWorld().build()) }

    private static func cell(_ latitude: Double, _ longitude: Double) -> HexCell {
        MercatorHexGrid.cell(containing: GeoPoint(latitude, longitude))
    }

    @Test func readsRoads() throws {
        let region = try Self.region([Road(kind: 1, mark: 4_000_000_000, replaces: [4, 9], lines: [[(100, 10), (100.2, 10.5)], [(105, 15), (104, 14)]]),
                                      Road(kind: 2, mark: 0, lines: [[(101, 11), (101.00002, 11)]])])
        #expect(region.roads.map(\.line.kind) == [.highway, .mainRoad] && region.roads.map(\.mark) == [4_000_000_000, 0])
        #expect(region.roads.map(\.replaces) == [[4, 9], []] && region.roads.map(\.line.lineCount) == [2, 1])
        #expect(region.roads[0].line.line(1).map { [$0.latitude, $0.longitude] } == [[15, 105], [14, 104]])
        #expect(region.roads[1].line.lons == [10_100_000, 10_100_002])
    }

    @Test func refusesBadRoads() throws {
        let line: [(lon: Double, lat: Double)] = [(101, 11), (102, 12)]
        let bad = [Road(kind: 0, lines: [line]), Road(kind: 3, lines: [line]), Road(lines: []), Road(lines: [[(101, 11)]]),
                   Road(lines: [[(101, 11), (105.00002, 12)]]), Road(lines: [[(101, 11), (102, 9.9)]]),
                   Road(replaces: [4, 4], lines: [line]), Road(mark: 5_000_000_000, lines: [line])]
        for (index, road) in bad.enumerated() {
            #expect(WorldMapRegion(data: try Self.file([road], in: Self.here), square: Self.here) == nil, "case \(index)")
        }
        #expect(WorldMapRegion(data: try Self.file([Road(lines: [line])], in: Self.here), square: Self.here) != nil)
    }

    /// Without a region the roads are the atlas's own, each its own whole.
    @Test func standardMapsAreUnchanged() throws {
        let atlas = try Self.atlas(), table = WorldDrawnRoads(atlas: atlas).table
        #expect(table.roads == atlas.roads && table.whole == [0, 1] && table.parts.isEmpty)
    }

    /// The atlas's lines end at a region's edge and start again past it; a road wholly inside keeps no line.
    @Test func theAtlasIsCutAtTheEdge() throws {
        let road = AtlasRoad(token: "ne:road:1", kind: .highway, lons: [9_900_000, 10_600_000, 10_600_000, 10_100_000],
                             lats: [1_100_000, 1_100_000, 1_200_000, 1_200_000], lineEnds: [4])
        let cut = road.outside([RoadSquare(Self.here)])
        #expect(cut.lineEnds == [2, 6] && cut.token == road.token && cut.kind == road.kind)
        #expect(cut.lons == [9_900_000, 10_000_000, 10_500_000, 10_600_000, 10_600_000, 10_500_000])
        #expect(!cut.lons.contains { $0 > 10_000_000 && $0 < 10_500_000 }, "nothing of it is left inside")
        let inside = AtlasRoad(token: "ne:road:2", kind: .mainRoad, lons: [10_100_000, 10_200_000], lats: [1_100_000, 1_100_000], lineEnds: [2])
        #expect(inside.outside([RoadSquare(Self.here)]).lineCount == 0)
        let table = try WorldDrawnRoads(atlas: Self.atlas(), regions: [Self.region([])]).table
        #expect(table.roads.allSatisfy { $0.lineCount == 0 } && table.grid.cells.isEmpty)
    }

    /// The index worked out from the atlas's is the one worked out afresh.
    @Test func theIndexMatchesAFreshOne() throws {
        let atlas = try WorldExploreTests.shippedAtlas()
        let oregon = MapStoreSquare(layer: .world, south: 80, west: -250, side: 10)
        let region = try Self.region([Road(lines: [[(-124, 41), (-123, 42), (-121, 44)]])], in: oregon)
        let table = WorldDrawnRoads(atlas: atlas, regions: [region]).table
        let fresh = try AtlasRoadIndex(roads: table.roads)
        #expect(table.grid.cells.mapValues(Set.init) == fresh.cells.mapValues(Set.init))
        #expect(atlas.roads.count + 1 == table.roads.count)
    }

    /// A region's road and the atlas's road it replaces are one: a cell on either side of the edge crosses both, and
    /// they count once. The atlas's own line inside the region counts nothing any more.
    @Test func crossingEitherPartTurnsTheWholeRoadAmber() throws {
        var world = WorldAtlasTestPackBuilder.standardWorld()
        world.roads = [.init(number: 4, kind: 1, lines: [[(102, 9.0), (102, 10.5)]])]
        let atlas = try WorldAtlas(data: try world.build())
        let region = try Self.region([Road(replaces: [4], lines: [[(102.01, 10), (102.01, 10.5)]])])
        let roads = WorldDrawnRoads(atlas: atlas, regions: [region])
        for (place, latitude, longitude) in [("the atlas's part", 9.5, 102.0), ("the region's part", 10.2, 102.01)] {
            let crossed = AtlasRoadCrossings(cells: [Self.cell(latitude, longitude)], roads: roads)
            #expect(crossed.count == 1 && crossed.roads.count == 2, "\(place)")
            #expect(crossed.tokens.contains("ne:road:4"))
        }
        #expect(AtlasRoadCrossings(cells: [Self.cell(10.2, 102)], roads: roads).isEmpty, "the old line inside the region")
    }

    /// Two regions' roads with one mark that end at one place on their shared edge are one; another mark, or another
    /// place, is another road.
    @Test func aRoadGoesOnIntoTheNextRegion() throws {
        let north = try Self.region([Road(mark: 7, lines: [[(102, 10), (102, 11)]]), Road(mark: 8, lines: [[(103, 10), (103, 11)]]),
                                     Road(mark: 7, lines: [[(104, 10), (104, 11)]])])
        let south = try Self.region([Road(mark: 7, lines: [[(102.0005, 10), (102, 9)]]), Road(mark: 9, lines: [[(103, 10), (103, 9)]])], in: Self.below)
        let roads = WorldDrawnRoads(atlas: try Self.atlas(), regions: [north, south])
        #expect(AtlasRoadCrossings(cells: [Self.cell(9.0, 102)], roads: roads).roads.count == 2)
        #expect(AtlasRoadCrossings(cells: [Self.cell(10.5, 103)], roads: roads).roads.count == 1)
        #expect(AtlasRoadCrossings(cells: [Self.cell(10.5, 104)], roads: roads).roads.count == 1)
    }

    /// A road along a whole degree counts for cells centred on either side of it.
    @Test func aRoadOnADegreeLineCountsFromBothSides() throws {
        let roads = WorldDrawnRoads(atlas: try Self.atlas(), regions: [try Self.region([Road(lines: [[(103, 10.5), (103, 11.5)]])])])
        let reach = MercatorHexGrid.groundRadius(at: 11) * 0.95
        let near = stride(from: 10.6, to: 11.4, by: 0.05).flatMap { MercatorHexGrid.cells(around: GeoPoint($0, 103), within: 60) }
        let east = near.map { ($0, (MercatorHexGrid.centreGeo(of: $0).longitude - 103) * GeoPoint(11, 103).metresPerDegreeLongitude) }
        for (side, cells) in [("west", east.filter { $0.1 < -1 && $0.1 > -reach }), ("east", east.filter { $0.1 > 1 && $0.1 < reach })] {
            #expect(!cells.isEmpty && cells.allSatisfy { AtlasRoadCrossings(cells: [$0.0], roads: roads).count == 1 }, "\(side)")
        }
    }

    /// A region arriving or leaving gives new answers for the same lifted cells: Home's drawing and the city card's memo.
    @Test func aRegionArrivingChangesTheAnswer() async throws {
        let atlas = try WorldExploreTests.shippedAtlas()
        let portland = try #require(atlas.city(at: WorldExploreTests.portland))
        let north = MapStoreSquare(layer: .world, south: 90, west: -250, side: 10), cells = WorldRoadTestScenes.cells
        let plain = WorldDrawnRoads(atlas: atlas), empty = WorldDrawnRoads(atlas: atlas, regions: [try Self.region([], in: north)])
        var crossings = AtlasRoadCrossings(cells: cells, roads: plain)
        #expect(crossings.count >= 2 && crossings.isAbout(plain))
        crossings.update(cells: cells, roads: empty)
        #expect(crossings.isEmpty && crossings.isAbout(empty))
        let cache = WorldCityUncoveredCache()
        #expect(await cache.roadsCrossed(in: portland, atlas: atlas, among: plain, lifted: cells) >= 1)
        #expect(await cache.roadsCrossed(in: portland, atlas: atlas, among: empty, lifted: cells) == 0)
        let model = WorldCrossedRoadsModel()
        model.update(cells: cells, roads: plain)
        try await WorldRoadCrossingTests.wait { model.drawing.roadCount >= 1 }
        model.update(cells: cells, roads: empty)
        try await WorldRoadCrossingTests.wait { model.drawing.roadCount == 0 }
    }
}
