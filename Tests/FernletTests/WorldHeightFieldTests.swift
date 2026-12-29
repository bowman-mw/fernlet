import Foundation
import Testing
import WorldMapStore

/// The height source both maps and the fog will share (`WorldHeightField`): the land file where there is one, the
/// overview elsewhere, a lake at its shore's height and the sea at 0 m.
@MainActor
struct WorldHeightFieldTests {
    private typealias File = WorldLandTestFile

    /// 700 m everywhere, in cells of 45 degrees.
    private func plain() throws -> WorldHeightOverview {
        let cells = [[Int?]](repeating: [Int?](repeating: 70, count: 8), count: 4)
        return try WorldHeightOverview(data: WorldHeightTestPack(copies: [.init(seconds: 162_000, cells: cells)]).build())
    }

    /// The middle of the cell at `row`, `column` of the square degree whose south-west corner is `south`, `west`.
    private func middle(_ south: Int, _ west: Int, row: Int, column: Int) -> GeoPoint {
        GeoPoint(Double(south + 1) - (Double(row) + 0.5) / 240, Double(west) + (Double(column) + 0.5) / 240)
    }

    /// Whether `height` is `metres`, but for a double's last digits.
    private func isAbout(_ height: Double?, _ metres: Double) -> Bool { height.map { abs($0 - metres) < 0.001 } ?? false }

    private func field(_ files: File..., overview: WorldHeightOverview? = nil) throws -> WorldHeightField {
        try WorldHeightField(overview: overview, regions: files.map { try WorldLandRegion(data: $0.build()) })
    }

    @Test func theLandFileAnswersWhereItLiesAndTheOverviewElsewhere() throws {
        let field = try field(File(tiles: [0: .init(raw: File.level(120))]), overview: plain())
        let inside = GeoPoint(44.5, -109.5), outside = GeoPoint(46, -109.5)
        #expect(field.height(at: inside) == 1_200 && field.hasFine(at: inside))
        #expect(field.height(at: outside) == 700 && !field.hasFine(at: outside))
        #expect(field.height(at: GeoPoint(41, -106.5)) == 0 && field.hasFine(at: GeoPoint(41, -106.5)), "a tile with no land is sea")
        #expect(field.height(at: GeoPoint(.nan, 0)) == nil && !field.hasFine(at: GeoPoint(91, 0)))
        let alone = try self.field(File())
        #expect(alone.height(at: inside) == 50 && alone.height(at: outside) == nil, "no overview, no answer")
        #expect(WorldHeightField(overview: nil, regions: []).height(at: inside) == nil)
    }

    /// Between two cells the height runs straight from one to the other, across a tile's and a region's edge too.
    @Test func heightsRunStraightBetweenCells() throws {
        let east = File.level(20), first = File(tiles: [0: .init(raw: File.level(10)), 1: .init(raw: east), 4: .init(raw: File.level(10))])
        let field = try field(first, File(west: -210, tiles: [0: .init(raw: east)]), overview: plain())
        for (west, name) in [(-109, "a tile's edge"), (-105, "a region's edge")] {
            #expect(isAbout(field.height(at: middle(44, west - 1, row: 9, column: 239)), 100), "\(name)")
            #expect(isAbout(field.height(at: middle(44, west, row: 9, column: 0)), 200), "\(name)")
            #expect(isAbout(field.height(at: GeoPoint(44.5, Double(west))), 150), "\(name)")
        }
        // The last half cell inside a file's edge runs into the overview's 700 m; there is no cliff to 0.
        let last = try #require(field.height(at: GeoPoint(44.9999999, -109.5)))
        #expect(abs(last - 400) < 0.1)
        #expect(field.height(at: GeoPoint(45.0001, -109.5)) == 700)
    }

    /// A mountain lake keeps its shore's height, so nothing drops to 0 m beside it; the sea is 0 m.
    @Test func aLakeIsAsHighAsItsShoreAndTheSeaIsZero() throws {
        let land = File.mask { row, column in column < 120 && !(100..<120).contains(row) }
        let water = File.mask { row, column in column < 120 && (100..<120).contains(row) }
        let field = try field(File(tiles: [0: File.mixed(300, land: land, water: water)]), overview: plain())
        for row in 95..<125 { #expect(isAbout(field.height(at: middle(44, -110, row: row, column: 60)), 3_000), "row \(row)") }
        #expect(isAbout(field.height(at: middle(44, -110, row: 110, column: 200)), 0))
        #expect(field.hasFine(at: middle(44, -110, row: 110, column: 200)) && field.hasFine(at: middle(44, -110, row: 110, column: 60)))
    }

    @Test func aDamagedTileCountsAsNotHere() throws {
        let field = try field(File(tiles: [0: .init(stored: Data(count: 40)), 1: .init()]), overview: plain())
        #expect(field.height(at: GeoPoint(44.5, -109.5)) == 700 && !field.hasFine(at: GeoPoint(44.5, -109.5)))
        #expect(field.meanHeight(around: GeoPoint(44.5, -109.5), radius: 1_000) == nil)
        #expect(field.hasFine(at: GeoPoint(44.5, -108.5)))
    }

    /// The average is of the land file's cells within the radius, and there is none where any of them is missing.
    @Test func theMeanIsOfTheFineCellsAlone() throws {
        // Every row 10 m lower than the one north of it, from 2,400 m: its mean is its middle row's height.
        let steps = Data([0xE0, 3]) + Data(count: 240) + Data((1..<240).flatMap { _ in [1] + [UInt8](repeating: 0, count: 239) })
        let field = try field(File(tiles: [0: .init(raw: steps)]), overview: plain())
        let point = middle(44, -110, row: 100, column: 100)
        #expect(isAbout(field.height(at: point), 1_400))
        #expect(field.meanHeight(around: point, radius: 1_000) == 1_400)
        #expect(field.meanHeight(around: point, radius: 1) == 1_400, "the cell underfoot always counts")
        let above = try #require(field.meanHeight(around: GeoPoint(point.latitude + 0.5 / 240, point.longitude), radius: 1_000))
        #expect(abs(above - 1_405) <= 5)
        #expect(field.meanHeight(around: middle(44, -110, row: 1, column: 100), radius: 1_000) == nil, "never the overview")
        #expect(field.meanHeight(around: GeoPoint(50, 0), radius: 1_000) == nil)
        for radius in [0, -1, 5_001, .infinity, .nan] { #expect(field.meanHeight(around: point, radius: radius) == nil, "\(radius)") }
    }

    /// The date line and the far north: a neighbour across 180 degrees is the next cell, and near a pole nothing traps.
    @Test func theWorldIsRoundAndHasEnds() throws {
        let field = try field(File(south: 0, west: 350, tiles: [24: .init(raw: File.level(10))]),
                              File(south: 0, west: -360, tiles: [20: .init(raw: File.level(20))]),
                              File(south: 170, west: 0, tiles: [0: .init(raw: File.level(30))]))
        #expect(isAbout(field.height(at: GeoPoint(0.5, 180)), 150) && isAbout(field.height(at: GeoPoint(0.5, -180)), 150))
        #expect(field.meanHeight(around: GeoPoint(0.5, 179.9999), radius: 2_000) != nil)
        #expect(isAbout(field.height(at: GeoPoint(90, 0.5)), 300) && field.meanHeight(around: GeoPoint(89.5, 0.5), radius: 1_000) == nil)
        #expect(field.height(at: GeoPoint(-90, 0)) == nil)
    }

    /// The tiles held stop at the bound and all go when asked.
    @Test func theTilesHeldAreBounded() throws {
        let tiles = Dictionary(uniqueKeysWithValues: (0..<25).map { ($0, File.Tile()) })
        let field = try field(File(tiles: tiles), File(west: -210, tiles: tiles), File(west: -200, tiles: tiles))
        for south in 40..<45 {
            for west in -110 ..< -95 { #expect(field.fineTile(south: south, west: west) != nil) }
        }
        #expect(field.cachedTileCount == WorldHeightField.maxCachedTiles)
        field.forgetTiles()
        #expect(field.cachedTileCount == 0 && field.fineTile(south: 44, west: -110) != nil && field.cachedTileCount == 1)
        #expect(field.fineTile(south: 90, west: 0) == nil && field.fineTile(south: 0, west: 180) == nil)
    }

    /// The field hands on heights and nothing else of a land file, which is what lets the fog hold one later.
    @Test func theFieldNamesNoPeakOrPark() throws {
        let source = try RepoRoot.source("FernletKit/Sources/WorldMapStore/WorldHeightField.swift")
        let code = source.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
        for word in ["peaks", "parks", "Peak", "Park", "WorldMapRegion", "River", "Road"] { #expect(!code.contains(word), "\(word)") }
    }
}
