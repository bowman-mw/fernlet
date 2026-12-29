import Foundation
import Testing
@testable import WorldMapStore

/// The 460 m heights and the parks as Your world's closest zooms read them (heights build plan, step 7).
@MainActor
struct WorldFineHeightSamplerTests {
    private typealias File = WorldLandTestFile

    /// An overview that is `metres` high all over the world.
    private func plain(_ steps: Int = 14) throws -> WorldHeightOverview {
        let cells: [[Int?]] = Array(repeating: Array(repeating: steps, count: 8), count: 4)
        return try WorldHeightOverview(data: WorldHeightTestPack(copies: [.init(seconds: 162_000, cells: cells)]).build())
    }

    private func field(_ file: File, overview: WorldHeightOverview? = nil) throws -> WorldHeightField {
        try WorldHeightField(overview: overview, regions: [WorldLandRegion(data: file.build())])
    }

    /// A tile whose cell heights, in steps of 10 m, are what `level` says.
    private func ground(_ level: (_ row: Int, _ column: Int) -> Int) -> Data {
        var raw = Data(), above = [Int](repeating: 0, count: File.side)
        raw.reserveCapacity(File.cells * 2 + 5)
        raw += WorldHeightTestPack.varint(zigzag: level(0, 0))
        for row in 0..<File.side {
            var west = 0, corner = 0
            for column in 0..<File.side {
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

    private func across(_ zoom: Double) -> Double { 3.0.squareRoot() * AtlasZoomDetail(zoom: zoom).hexGrid.radius }

    /// The hexes of zoom 3.5, 4 and 4.5 read 4 x 4, 2 x 2 and single cells.
    @Test func eachCloseGridReadsBlocksNoWiderThanItsHexes() {
        #expect([3.5, 4, 4.5].map { WorldFineHeightSampler.cellsPerBlock(hexAcross: across($0)) } == [4, 2, 1])
        #expect(WorldFineHeightSampler.cellsPerBlock(hexAcross: 0) == 1)
    }

    /// Level ground reads its own height; outside the land file there is no answer, and the map asks the overview.
    @Test func itAnswersWhereALandFileLiesAndNowhereElse() throws {
        let field = try field(File(tiles: [0: .init(raw: File.level(120))]), overview: plain())
        for zoom in [3.5, 4, 4.5] {
            var sampler = WorldFineHeightSampler(field: field, overview: try plain(), hexAcross: across(zoom))
            let inside = WebMercator.unit(GeoPoint(44.5, -109.5)), outside = WebMercator.unit(GeoPoint(46, -109.5))
            #expect(abs((sampler.height(x: inside.x, y: inside.y) ?? 0) - 1_200) < 0.01)
            #expect(sampler.hexLook(x: inside.x, y: inside.y, across: across(zoom)) == WorldHeightHexLook(band: WorldHeightHexLook(x: inside.x, y: inside.y, across: across(zoom), height: 1_200, east: 1_200, west: 1_200, north: 1_200, south: 1_200).band, shade: 0))
            #expect(sampler.height(x: outside.x, y: outside.y) == nil)
            #expect(sampler.hexLook(x: outside.x, y: outside.y, across: across(zoom)) == nil)
            #expect(sampler.height(x: inside.x + 1, y: inside.y) == sampler.height(x: inside.x, y: inside.y), "any turn round the world")
            #expect(sampler.hexLook(x: .nan, y: 0.4, across: 0.001) == nil && sampler.height(x: 0.2, y: .infinity) == nil)
        }
    }

    /// A slope facing the light and one facing away get opposite shades, from the 460 m cells.
    @Test func slopesTakeLightAndShade() throws {
        let ridge = ground { _, column in 100 + 6 * min(column, File.side - 1 - column) }
        let field = try field(File(tiles: [0: .init(raw: ridge)]))
        let wide = across(4.5)
        var sampler = WorldFineHeightSampler(field: field, overview: nil, hexAcross: wide)
        let west = WebMercator.unit(GeoPoint(44.5, -109.75)), east = WebMercator.unit(GeoPoint(44.5, -109.25))
        let lit = sampler.hexLook(x: west.x, y: west.y, across: wide), shaded = sampler.hexLook(x: east.x, y: east.y, across: wide)
        let rising = try #require(lit)
        let falling = try #require(shaded)
        #expect(rising.shade > 0 && falling.shade < 0, "the light comes from the north-west")
    }

    /// A hex on the shore of a mountain lake is as level as its neighbours: the lake counts at the height the file holds.
    @Test func aLakeDrawsNoCliffRoundIt() throws {
        let water = File.mask { row, column in (100..<140).contains(row) && (100..<140).contains(column) }
        let land = File.mask { row, column in !((100..<140).contains(row) && (100..<140).contains(column)) }
        let field = try field(File(tiles: [0: File.mixed(290, land: land, water: water)]))
        let wide = across(4.5), shore = WebMercator.unit(GeoPoint(45 - 120.0 / 240, -110 + 99.5 / 240))
        var sampler = WorldFineHeightSampler(field: field, overview: nil, hexAcross: wide)
        #expect(abs((sampler.height(x: shore.x, y: shore.y) ?? 0) - 2_900) < 0.01)
        #expect(sampler.hexLook(x: shore.x, y: shore.y, across: wide)?.shade == 0)
    }

    /// Beside a coast the sea is 0 m, and takes no part in a block that holds land.
    @Test func theSeaTakesNoPartInABlockWithLand() throws {
        let field = try field(File(tiles: [0: File.mixed(50, land: File.mask { _, column in column < 122 })]))
        var sampler = WorldFineHeightSampler(field: field, overview: nil, hexAcross: across(3.5))
        let block = WebMercator.unit(GeoPoint(44.5, -110 + 122.0 / 240)), sea = WebMercator.unit(GeoPoint(44.5, -109.2))
        #expect((sampler.height(x: block.x, y: block.y) ?? 0) > 400)
        #expect(sampler.height(x: sea.x, y: sea.y) == 0)
    }

    /// A block leans toward its top, and the tiles kept stay within the caches the plan names.
    @Test func blocksLeanToTheTopAndTheCachesStaySmall() throws {
        #expect(abs(WorldFineHeightSampler.leaningToTop(mean: 100, highest: 200) - 155) < 0.001)
        #expect(WorldFineHeightSampler.maxHeldTiles == 32 && WorldHeightField.maxCachedTiles == 64)
        let field = try field(File(tiles: [0: .init(raw: File.level(120))]), overview: plain())
        var sampler = WorldFineHeightSampler(field: field, overview: try plain(), hexAcross: across(4.5))
        // Far more square degrees than the sampler holds: it starts afresh and still answers right.
        for step in 0..<90 {
            let away = WebMercator.unit(GeoPoint(44.5, Double(step) - 60))
            #expect(sampler.height(x: away.x, y: away.y) == nil)
        }
        let inside = WebMercator.unit(GeoPoint(44.5, -109.5))
        #expect(abs((sampler.height(x: inside.x, y: inside.y) ?? 0) - 1_200) < 0.01)
    }

    // MARK: Parks

    private func sample() throws -> WorldLandRegion {
        try WorldLandRegion(data: Data(contentsOf: RepoRoot.url("Tests/TestData/Land-Sample-Region.pack")))
    }

    /// Reading the parks along rows gives the same answer as asking each park about each place.
    @Test func theRowsAgreeWithEveryPark() throws {
        let region = try sample(), index = WorldParkIndex(regions: [region])
        #expect(!index.isEmpty && WorldParkIndex(regions: []).isEmpty)
        let latitudes = (0..<97).map { 45.02 - Double($0) * 0.0531 }
        let rows = index.rows(latitudes: latitudes, west: -111, east: -104)
        var inside = 0
        for (row, latitude) in latitudes.enumerated() {
            for step in 0..<120 {
                let longitude = -110.507 + Double(step) * 0.0517
                let place = region.place(of: GeoPoint(latitude, longitude))
                let expected = place.map { place in region.parks.contains { $0.contains(place) } } ?? false
                #expect(rows.contains(row: row, longitude: longitude) == expected, "\(latitude), \(longitude)")
                inside += expected ? 1 : 0
            }
        }
        #expect(inside > 100)
        #expect(!rows.contains(row: -1, longitude: -109) && !rows.contains(row: 97, longitude: -109) && !rows.contains(row: 3, longitude: .nan))
        #expect(index.rows(latitudes: latitudes, west: 10, east: 20).isEmpty, "a screen elsewhere sees none")
        #expect(index.rows(latitudes: latitudes, west: 250, east: 256).rows == rows.rows, "a turn round the world later")
    }

    /// The ground is called by a national park before any other, never by a park with no name, and not by one too small.
    @Test func theNamedParkIsTheNationalOne() throws {
        let region = try sample(), index = WorldParkIndex(regions: [region])
        let centre = try #require(index.namedPark(at: GeoPoint(40.99, -109.23)))
        #expect(centre.park.kind == .national && !centre.park.name.local.isEmpty)
        #expect(index.namedPark(at: GeoPoint(40.99, -109.23), minimumArea: .max) == nil)
        #expect(index.namedPark(at: GeoPoint(10, 10)) == nil)
    }

    @Test func spansThatMeetAreJoined() {
        let joined = WorldParkRows.merged([.init(west: 5, east: 6), .init(west: 1, east: 3), .init(west: 2, east: 4), .init(west: 4, east: 4.5)])
        #expect(joined == [.init(west: 1, east: 4.5), .init(west: 5, east: 6)])
    }
}
