import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// Made-up ground for the rules that ask how high the person stands: one land file, 40 to 45 N and 110 to 105 W, whose
/// square degree at 44 N, 110 W is `height`, in steps of 10 m by row (from the north) and column (from the west).
@MainActor
enum MadeUpGround {
    static let side = WorldLandTestFile.side

    /// A tile's cells as the file holds them: each height less its guess from the cells before it (`FWL1-Format.md`).
    static func raw(_ height: (_ row: Int, _ column: Int) -> Int) -> Data {
        let cells = (0..<side).map { row in (0..<side).map { height(row, $0) } }
        var data = WorldHeightTestPack.varint(zigzag: cells[0][0])
        for row in 0..<side {
            for column in 0..<side {
                let west = column > 0 ? cells[row][column - 1] : nil, north = row > 0 ? cells[row - 1][column] : nil
                let guess: Int
                if let west, let north {
                    let corner = cells[row - 1][column - 1]
                    guess = corner >= max(west, north) ? min(west, north) : corner <= min(west, north) ? max(west, north) : west + north - corner
                } else {
                    guess = west ?? north ?? cells[0][0]
                }
                data += WorldHeightTestPack.varint(zigzag: cells[row][column] - guess)
            }
        }
        return data
    }

    static func land(_ tile: WorldLandTestFile.Tile) throws -> WorldLandRegion {
        try WorldLandRegion(data: WorldLandTestFile(tiles: [0: tile]).build())
    }

    static func land(_ height: (_ row: Int, _ column: Int) -> Int) throws -> WorldLandRegion {
        try land(.init(raw: raw(height)))
    }

    /// 1,000 m everywhere.
    static func plain() throws -> WorldLandRegion { try land(.init(raw: WorldLandTestFile.level(100))) }

    /// A ridge from north to south, 1,300 m high and one cell (330 m) wide, over ground at 1,000 m.
    static func ridge() throws -> WorldLandRegion { try land { _, column in column == 120 ? 130 : 100 } }

    /// The middle of the cell at `row`, `column`.
    static func middle(row: Int = 120, column: Int = 120) -> GeoPoint {
        GeoPoint(45 - (Double(row) + 0.5) / 240, -110 + (Double(column) + 0.5) / 240)
    }
}

/// Home zooms out farther from high ground, as at an airport, and high ground clears no more fog (the owner, 2026-12-31).
@MainActor
struct HighGroundTests {
    private typealias Ground = MadeUpGround

    /// A reading `rise` metres above ground that averages 1,000 m, `north` metres up the way.
    private func read(_ ground: inout HighGround, rise: Double?, north: Double = 0, accuracy: Double? = 5, mean: Double? = 1_000) {
        ground.read(at: Ground.middle().offset(east: 0, north: north), altitude: rise.map { 1_000 + $0 }, verticalAccuracy: accuracy, meanGround: mean)
    }

    /// The numbers put to the owner.
    @Test func theNumbers() {
        #expect(HighGround.enter == 60 && HighGround.leave == 40 && HighGround.groundRadius == 1_000 && HighGround.worstVerticalAccuracy == 20)
        #expect(HighGround.enter - HighGround.leave >= HighGround.worstVerticalAccuracy, "no wobble a good height may have flicks it")
        #expect(WorldCamera.highGroundFarthest == WorldCamera.airportFarthest && WorldCamera.farthestEver == 20_000)
    }

    @Test func itBeginsAtTheThresholdAndEndsUnderTheLowerOne() {
        for (rise, high) in [(-200.0, false), (0, false), (59.9, false), (60, true), (239, true)] {
            var ground = HighGround()
            read(&ground, rise: rise)
            #expect(ground.isHigh == high, "\(rise) m")
        }
        var ground = HighGround()
        for (step, rise, high) in [(1.0, 50.0, false), (2, 61, true), (3, 50, true), (4, 40, true), (5, 39.9, false), (6, 50, false)] {
            read(&ground, rise: rise, north: step * 10)
            #expect(ground.isHigh == high, "step \(step)")
        }
    }

    /// A height that wobbles by all the doubt it may have changes the answer once.
    @Test func aWobblingHeightDoesNotFlick() {
        var ground = HighGround(), changes = 0
        for step in 0..<200 {
            let was = ground.isHigh
            read(&ground, rise: 55 + Double(step * 7 % 20) - 10, north: Double(step))
            changes += was == ground.isHigh ? 0 : 1
        }
        #expect(changes == 1 && ground.isHigh)
    }

    /// A reading that can't tell changes nothing nearby, and is no high ground farther on, nor at the start.
    @Test func aReadingThatCannotTellHoldsForAWhile() {
        let blind: [(rise: Double?, accuracy: Double?, mean: Double?)] = [
            (nil, 5, 1_000), (100, nil, 1_000), (100, 0, 1_000), (100, -1, 1_000), (100, 20.1, 1_000), (100, .nan, 1_000), (.nan, 5, 1_000),
            (100, 5, nil), (100, 5, .nan)
        ]
        for (rise, accuracy, mean) in blind {
            var ground = HighGround()
            read(&ground, rise: rise, accuracy: accuracy, mean: mean)
            #expect(!ground.isHigh, "nothing known yet")
            read(&ground, rise: 100, accuracy: 20)
            read(&ground, rise: rise, north: 250, accuracy: accuracy, mean: mean)
            #expect(ground.isHigh, "250 m on")
            read(&ground, rise: rise, north: 350, accuracy: accuracy, mean: mean)
            #expect(!ground.isHigh, "350 m on")
        }
        var ground = HighGround()
        read(&ground, rise: 100)
        ground.read(at: GeoPoint(.nan, 0), altitude: 0, verticalAccuracy: 5, meanGround: 0)
        #expect(ground.isHigh, "no place, no reading")
    }

    // MARK: Over land files

    private func weighed(_ altitude: Double, at point: GeoPoint, over field: WorldHeightField?) async -> Bool {
        let hill = WorldHillZoom()
        await hill.weigh(.init(point: point, altitude: altitude, verticalAccuracy: 5), over: field)
        return hill.isHigh
    }

    @Test func aRidgeIsHighGroundAndItsFootIsNot() async throws {
        let ridge = WorldHeightField(overview: nil, regions: [try Ground.ridge()]), plain = WorldHeightField(overview: nil, regions: [try Ground.plain()])
        #expect(await weighed(1_300, at: Ground.middle(), over: ridge))
        #expect(await !weighed(1_000, at: Ground.middle(column: 122), over: ridge))
        #expect(await !weighed(1_000, at: Ground.middle(), over: plain))
    }

    /// A real land file, north Georgia's (`Tests/TestData/Land-Georgia-Region.pack`, a test file only): its summits are
    /// high ground, a gap between them and Atlanta are not.
    @Test func theSampleSummitsAreHighGround() async throws {
        let georgia = try WorldLandRegion(data: Data(contentsOf: RepoRoot.url("Tests/TestData/Land-Georgia-Region.pack")))
        let field = WorldHeightField(overview: nil, regions: [georgia])
        #expect(await weighed(1_458, at: GeoPoint(34.8742, -83.8110), over: field), "Brasstown Bald")
        #expect(await weighed(1_358, at: GeoPoint(34.7399, -83.9369), over: field), "Blood Mountain")
        #expect(await !weighed(955, at: GeoPoint(34.7353, -83.9181), over: field), "Neels Gap")
        #expect(await !weighed(320, at: GeoPoint(33.7490, -84.3880), over: field), "Atlanta")
    }

    /// The overview is never asked, so without a land file there is no high ground.
    @Test func withoutALandFileNothingIsHighGround() async throws {
        let cells = [[Int?]](repeating: [Int?](repeating: 0, count: 8), count: 4)
        let overview = try WorldHeightOverview(data: WorldHeightTestPack(copies: [.init(seconds: 162_000, cells: cells)]).build())
        #expect(await !weighed(3_000, at: Ground.middle(), over: WorldHeightField(overview: overview, regions: [])))
        #expect(await !weighed(3_000, at: Ground.middle(), over: nil))
    }

    /// With no field (a decoy, the heights off) what was high ground stops being it at once.
    @Test func losingTheHeightsEndsIt() async throws {
        let hill = WorldHillZoom(), reading = WorldHillZoom.Reading(point: Ground.middle(), altitude: 1_300, verticalAccuracy: 5)
        let field = WorldHeightField(overview: nil, regions: [try Ground.ridge()])
        await hill.weigh(reading, over: field)
        #expect(hill.isHigh)
        await hill.weigh(reading, over: nil)
        #expect(!hill.isHigh)
        await hill.weigh(reading, over: field)
        hill.forget()
        #expect(!hill.isHigh)
    }

    /// The heights are handed over only with the feature on, a land file held, and outside a decoy.
    @Test func whichHeightsItAsks() throws {
        let store = makeTestStore()
        store.worldFog.atlas.mapLand = []
        #expect(WorldHillZoom.field(store) == nil, "no land file")
        store.worldFog.atlas.mapLand = [try Ground.ridge()]
        #expect(WorldHillZoom.field(store) != nil)
        WorldHeightsFeature.$testOverride.withValue(false) { #expect(WorldHillZoom.field(store) == nil) }
        store.duressSessionActive = true
        #expect(WorldHillZoom.field(store) == nil, "a decoy")
    }

    // MARK: The zoom

    /// Farther from high ground and nowhere else, never while flying or in a decoy; at an airport it changes nothing.
    @Test func theMapZoomsOutFartherFromHighGround() {
        func farthest(airport: String? = nil, high: Bool, flying: Bool = false, decoy: Bool = false) -> Double {
            WorldAirportZoom.farthest(currentAirport: airport, layoverAirport: nil, onHighGround: high, fogFarthest: 12_000,
                                      isFlying: flying, isDecoy: decoy)
        }
        let usual = WorldCamera.distanceRange.upperBound
        #expect(farthest(high: true) == 12_000 && farthest(high: false) == usual)
        #expect(farthest(airport: "ATL", high: true) == 12_000 && farthest(airport: "ATL", high: false) == 12_000)
        #expect(farthest(high: true, flying: true) == usual && farthest(high: true, decoy: true) == usual)
    }

    /// The owner, 2026-12-31: "While fog still draws". Wherever the person stands and however tall the map, the farthest
    /// zoom leaves the fog drawn, also on a map dragged 200 km toward the pole, unless Home's own range is already past it.
    @Test func theZoomStopsWhileTheFogStillDraws() {
        let usual = WorldCamera.distanceRange.upperBound
        for height in [667.0, 874, 956, 1_366] {
            for latitude in stride(from: -60.0, through: 60, by: 5) {
                let farthest = WorldAirportZoom.fogFarthest(latitude: latitude, mapHeight: height)
                #expect((usual...WorldCamera.farthestEver).contains(farthest))
                guard farthest > usual else { continue }
                let dragged = GeoPoint(latitude < 0 ? latitude - 1.8 : latitude + 1.8, 10)
                for centre in [GeoPoint(latitude, 10), dragged] {
                    #expect(Self.fog(at: centre, distance: farthest, mapHeight: height) != nil, "\(height) pt at \(centre.latitude)")
                }
            }
        }
    }

    /// What it comes to on an iPhone 17 Pro's screen, and that the full 20 km really loses the fog there.
    /// The same at an airport and on high ground (the owner, 2027-01-01).
    @Test func howFarTheFogGoes() {
        func kilometres(_ latitude: Double) -> Double { WorldAirportZoom.fogFarthest(latitude: latitude, mapHeight: 874) / 1_000 }
        #expect(abs(kilometres(0) - 17.2) < 0.2 && abs(kilometres(35) - 14.1) < 0.2 && abs(kilometres(48) - 11.5) < 0.2)
        #expect(kilometres(-35) == kilometres(35) && kilometres(75) == 7)
        #expect(Self.fog(at: GeoPoint(35, 10), distance: WorldCamera.highGroundFarthest, mapHeight: 874) == nil)
        #expect(WorldAirportZoom.fogFarthest(latitude: 35, mapHeight: 0) == 7_000, "not measured yet")
        #expect(WorldAirportZoom.fogFarthest(latitude: nil, mapHeight: 874) == 7_000, "no reading yet")
        #expect(WorldAirportZoom.fogFarthest(latitude: .nan, mapHeight: 874) == 7_000)
    }

    /// The scale Home's fog draws at over `centre` from `distance` metres up; nil when it is too small to draw.
    private static func fog(at centre: GeoPoint, distance: Double, mapHeight: Double) -> NatureFogScale? {
        let size = CGSize(width: 402, height: mapHeight)
        let viewport = MapViewport.around(centre, heightMetres: distance * PlainBaseMap.heightPerDistance, size: size)
        return .tiles(forScreenRadius: MercatorHexGrid.radius * viewport.pointsPerUnit(in: size))
    }

    /// The distance is worked out at the next whole degree from the equator, on high ground or not: an airport needs no land
    /// file, and losing high ground keeps the latitude.
    @Test func theHillSaysHowFar() async throws {
        let hill = WorldHillZoom(), field = WorldHeightField(overview: nil, regions: [try Ground.ridge()])
        hill.mapHeight = 874
        #expect(hill.latitude == nil && hill.fogFarthest == WorldCamera.distanceRange.upperBound)
        let reading = WorldHillZoom.Reading(point: Ground.middle(), altitude: 1_300, verticalAccuracy: 5)
        await hill.weigh(reading, over: nil)
        #expect(!hill.isHigh && hill.latitude == 45 && hill.fogFarthest == WorldAirportZoom.fogFarthest(latitude: 45, mapHeight: 874))
        await hill.weigh(reading, over: field)
        #expect(hill.isHigh && hill.latitude == 45)
        hill.forget()
        #expect(!hill.isHigh && hill.latitude == 45)
    }
}
