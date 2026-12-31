import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// Made-up ground for the reach: one land file, 40 to 45 N and 110 to 105 W, whose square degree at 44 N, 110 W is
/// `height`, in steps of 10 m by row (from the north) and column (from the west).
@MainActor
enum FogReachGround {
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

/// How far the fog clears, by itself: the rule's numbers, its guard and made-up ground (heights build plan, section 7).
@MainActor
struct FogReachTests {
    private typealias Ground = FogReachGround

    /// The reach at `point` for a good height of `altitude` over `land`.
    private func reach(_ altitude: Double, over land: [WorldLandRegion], at place: GeoPoint? = nil) -> Double {
        let point = place ?? Ground.middle()
        let mean = WorldHeightField(overview: nil, regions: land).meanHeight(around: point, radius: FogReach.groundRadius)
        return FogReach.metres(altitude: altitude, verticalAccuracy: 5, meanGround: mean)
    }

    @Test func aMetreFartherForEachMetreAbove() {
        let cases: [(altitude: Double, reach: Double)] = [
            (900, 50), (1_000, 50), (1_010, 50), (1_011, 61), (1_084, 134), (1_100, 150), (1_101, 150), (8_000, 150), (-400, 50)
        ]
        for (altitude, reach) in cases {
            #expect(FogReach.metres(altitude: altitude, verticalAccuracy: 5, meanGround: 1_000) == reach, "\(altitude) m")
        }
    }

    /// A rise counts once it is more than the height's own accuracy and 5 m, and then all of it does.
    @Test func aRiseWithinTheHeightsDoubtIsLevelGround() {
        for (accuracy, rise) in [(1.0, 6.0), (5, 10), (15, 20), (20, 25)] {
            #expect(FogReach.metres(altitude: 1_000 + rise, verticalAccuracy: accuracy, meanGround: 1_000) == 50)
            #expect(FogReach.metres(altitude: 1_000.5 + rise, verticalAccuracy: accuracy, meanGround: 1_000) == 50.5 + rise)
        }
    }

    /// Anything not known well enough gives the usual circle, never a wider one.
    @Test func anyDoubtGivesTheUsualReach() {
        let good = 1_500.0, ground = 1_000.0
        #expect(FogReach.metres(altitude: good, verticalAccuracy: 20, meanGround: ground) == 150, "20 m still counts (pick 8)")
        let accuracies: [Double?] = [20.1, 0, -1, .nan, .infinity, nil]
        for accuracy in accuracies {
            #expect(FogReach.metres(altitude: good, verticalAccuracy: accuracy, meanGround: ground) == 50, "accuracy \(String(describing: accuracy))")
        }
        let altitudes: [Double?] = [nil, .nan, .infinity]
        for altitude in altitudes { #expect(FogReach.metres(altitude: altitude, verticalAccuracy: 5, meanGround: ground) == 50) }
        let grounds: [Double?] = [nil, .nan, -.infinity]
        for mean in grounds { #expect(FogReach.metres(altitude: good, verticalAccuracy: 5, meanGround: mean) == 50) }
    }

    @Test func aRidgeSeesFarAndAValleyDoesNot() throws {
        let ridge = try Ground.ridge()
        #expect(reach(1_300, over: [ridge]) == 150)
        #expect((51..<150).contains(reach(1_120, over: [ridge])), "partway up")
        #expect(reach(1_000, over: [ridge], at: Ground.middle(column: 122)) == 50, "at the ridge's foot the ground averages higher")
        let valley = try Ground.land { _, column in column == 120 ? 70 : 100 }
        #expect(reach(700, over: [valley]) == 50)
        let plain = try Ground.plain()
        #expect(reach(1_000, over: [plain]) == 50)
    }

    /// A lake counts at its shore's height, so walking its shore is walking level ground; the sea is 0 m.
    @Test func aLakeShoreIsLevelAndACliffOverTheSeaIsNot() throws {
        typealias File = WorldLandTestFile
        let west = File.mask { _, column in column < 120 }, east = File.mask { _, column in column >= 120 }
        let lake = try Ground.land(File.mixed(100, land: west, water: east))
        #expect(reach(1_000, over: [lake], at: Ground.middle(column: 119)) == 50)
        let cliff = try Ground.land(File.mixed(10, land: west))
        #expect((80..<130).contains(reach(100, over: [cliff], at: Ground.middle(column: 119))), "100 m over ground that averages about half")
        let sea = GeoPoint(42.5, -107.5)
        #expect(reach(0, over: [cliff], at: sea) == 50, "on the sea")
    }

    /// Never from the overview, nor where the circle runs off the land files.
    @Test func withoutLandFilesAllRoundTheReachIsUsual() throws {
        let cells = [[Int?]](repeating: [Int?](repeating: 0, count: 8), count: 4)
        let overview = try WorldHeightOverview(data: WorldHeightTestPack(copies: [.init(seconds: 162_000, cells: cells)]).build())
        let field = WorldHeightField(overview: overview, regions: [try Ground.plain()])
        for point in [GeoPoint(47, -109.5), Ground.middle(row: 0)] {
            #expect(field.height(at: point) != nil && field.meanHeight(around: point, radius: FogReach.groundRadius) == nil)
        }
        #expect(reach(3_000, over: []) == 50)
    }

    /// The wide circle is a whole one as far north as land files go; the usual one asks as it always did.
    @Test func theWideCircleIsWhole() {
        for latitude in [0.0, 45, 60, 72, 78, -54] {
            let point = GeoPoint(latitude, 15), radius = MercatorHexGrid.radius / WebMercator.unitsPerMetre(at: latitude)
            let cells = WorldFogKeeper.circle(around: point, reach: 150)
            let share = Double(cells.count) * radius * radius * 1.5 * 3.0.squareRoot() / (.pi * 150 * 150)
            #expect((0.9...1.1).contains(share), "\(latitude): \(cells.count) cells, \(share) of the circle")
            #expect(WorldFogKeeper.circle(around: point, reach: 50) == MercatorHexGrid.cells(around: point, within: 50))
            #expect(WorldFogKeeper.circle(around: point, reach: 9_999).count == cells.count, "never past the cap")
        }
    }
}

/// The fog keeper from high ground: the wide circle where the rule allows it, and exactly the cells it always lifted
/// everywhere else.
@MainActor
struct FogReachKeeperTests {
    private typealias Ground = FogReachGround
    private static let now = Date(timeIntervalSince1970: 2_000_000_000)

    /// Whether the phone is unlocked, as the test turns it.
    private final class Lock { var isOpen = true }

    /// A keeper with its own vault and settings, holding `land`; `body` runs with the fog's switch as `reach` says (nil: as it ships).
    private func with<Result>(_ land: [WorldLandRegion], reach: Bool? = true, lock: Lock? = nil, vault given: WorldMapVault? = nil,
                              _ body: (WorldFogKeeper) throws -> Result) throws -> Result {
        let vault = given ?? .ephemeral(), lock = lock ?? Lock()
        defer { _ = vault.clearAll() }
        let defaults = try #require(UserDefaults(suiteName: "FogReachKeeperTests.\(UUID().uuidString)"))
        return try WorldFogReachFeature.$testOverride.withValue(reach) {
            let keeper = WorldFogKeeper(vault: vault, defaults: defaults, isProtectedDataAvailable: { lock.isOpen })
            keeper.atlas.mapLand = land
            keeper.load()
            return try body(keeper)
        }
    }

    private func fix(_ point: GeoPoint, _ altitude: Double?, accuracy: Double? = 5, step: Int = 0) -> WorldFix {
        WorldFix(point: point, accuracy: 8, at: Self.now.addingTimeInterval(Double(step) * 10), isPrecise: true,
                 altitude: altitude, verticalAccuracy: accuracy)
    }

    /// The cells `fixes` lift on a keeper of their own.
    private func lifted(_ fixes: [WorldFix], over land: [WorldLandRegion], reach: Bool? = true, thinLine: Bool = false) throws -> Set<HexCell> {
        try with(land, reach: reach) { keeper in
            for fix in fixes { keeper.handle(fix, thinLine: thinLine) }
            return keeper.visibleCells
        }
    }

    private func usual(_ point: GeoPoint) -> Set<HexCell> { Set(MercatorHexGrid.cells(around: point, within: 50)) }

    /// `count` readings `spacing` metres apart along the ridge, their heights from `altitude`.
    private func walk(_ count: Int, spacing: Double = 12, altitude: (Int) -> Double) -> [WorldFix] {
        (0..<count).map { fix(Ground.middle().offset(east: 0, north: Double($0) * spacing), altitude($0), step: $0) }
    }

    @Test func aRidgeClearsTheWideCircle() throws {
        let point = Ground.middle(), wide = Set(MercatorHexGrid.disc(around: point, radius: 150))
        let cells = try lifted([fix(point, 1_300)], over: [Ground.ridge()])
        #expect(cells == wide && cells.count > 7 * usual(point).count)
        // Stored as ever, a plain set of cells, and walked, never driven.
        let vault = WorldMapVault.ephemeral()
        try with([Ground.ridge()], vault: vault) { keeper in
            keeper.handle(fix(point, 1_300))
            keeper.flush()
            #expect(keeper.drivenCells.isEmpty)
            let stored = try #require(try vault.read(.fog))
            #expect(FogCellCodec.decode(stored, limit: FogCellStore.maxCells) == wide)
        }
    }

    /// The switch off, no land file, and level ground: cell for cell what it was before heights.
    @Test func otherwiseTheCellsAreAsBefore() throws {
        let climb = walk(40) { 1_000 + Double($0) * 10 }, level = walk(40) { _ in 1_000 }
        let before = climb.reduce(into: Set<HexCell>()) { $0.formUnion(usual($1.point)) }
        let gaps = Set(FogGapCloser.closing(around: before.sorted(), in: before))
        #expect(try lifted(climb, over: [Ground.ridge()], reach: false) == before.union(gaps), "the switch off")
        #expect(try lifted(climb, over: []) == before.union(gaps), "no land file")
        #expect(try lifted(level, over: [Ground.plain()]) == before.union(gaps), "level ground")
        let wandering = walk(40) { 1_000 + Double($0 % 21) - 10 }
        #expect(try lifted(wandering, over: [Ground.plain()]) == before.union(gaps), "level ground, the height 10 m out either way")
        #expect(try lifted(climb, over: [Ground.ridge()]).isStrictSuperset(of: before))
    }

    /// As it ships, with the height look on: high ground clears exactly the cells it always did, over made-up land and over
    /// the bundled files of the field trial, from the iPhone and from the watch's line.
    @Test func asShippedHighGroundClearsNoFarther() throws {
        #expect(WorldHeightsFeature.isOn && !WorldFogReachFeature.isOnInShippingBuilds && !WorldFogReachFeature.isOn)
        let climb = walk(40) { 1_000 + Double($0) * 10 }
        let before = climb.reduce(into: Set<HexCell>()) { $0.formUnion(usual($1.point)) }
        let gaps = Set(FogGapCloser.closing(around: before.sorted(), in: before))
        #expect(try lifted(climb, over: [Ground.ridge()], reach: nil) == before.union(gaps))
        let bloodMountain = GeoPoint(34.7399, -83.9369), top = [fix(bloodMountain, 1_358)], trial = WorldTrialLand.bundled()
        #expect(try lifted(top, over: trial, reach: nil) == usual(bloodMountain))
        #expect(try lifted(top, over: trial).count > usual(bloodMountain).count, "the rule would have cleared more there")
        try with([Ground.ridge()], reach: nil) { keeper in
            #expect(keeper.reaches(ofReceived: [RoutePoint(Ground.middle(), altitude: 1_300)], isAtAirport: { _ in false }).isEmpty)
        }
    }

    /// Everything the rule leaves alone, on the very ridge that clears wide.
    @Test func theRuleHoldsEverywhereElse() throws {
        let point = Ground.middle(), ridge = [try Ground.ridge()]
        var airport = fix(point, 1_300), ferry = fix(point, 1_300)
        airport.atAirport = true
        ferry.speed = 12
        let vague = [fix(point, 1_300, accuracy: 20.5), fix(point, 1_300, accuracy: nil), fix(point, nil), airport]
        for fix in vague { #expect(try lifted([fix], over: ridge) == usual(point)) }
        let lane = Set(WorldFogKeeper.lane(from: nil, to: point))
        #expect(try lifted([ferry], over: ridge) == lane, "faster than a car")
        #expect(try lifted([fix(point, 1_300)], over: ridge, thinLine: true) == lane, "a drive")
        var rough = fix(point, 1_300)
        rough = WorldFix(point: point, accuracy: 66, at: rough.at, isPrecise: true, altitude: 1_300, verticalAccuracy: 5)
        #expect(try lifted([rough], over: ridge).isEmpty, "a reading that lifts nothing still lifts nothing")
    }

    /// The same readings, from the iPhone and as the watch's line, clear the same cells. The watch sends no accuracy, so
    /// its line counts as good to 15 m; an iPhone surer than that sees a small rise sooner, and is never behind.
    @Test func aWatchWalkClearsWhatAPhoneWalkDoes() throws {
        let sure = walk(60) { 1_000 + Double($0) * 5 }
        let climb = sure.enumerated().map { fix($1.point, $1.altitude, accuracy: RouteLineRules.maxVerticalAccuracy, step: $0) }
        let ridge = [try Ground.ridge()]
        let phone = try lifted(climb, over: ridge)
        let line = climb.map { RoutePoint($0.point, altitude: $0.altitude) }
        let watch = try with(ridge) { keeper in
            let reaches = keeper.reaches(ofReceived: line, isAtAirport: { _ in false })
            #expect(reaches == climb.map { keeper.reach(of: $0) } && reaches.last == 150 && reaches.first == 50)
            keeper.liftReceivedWalk(line.map(\.point), fast: [], reaches: reaches)
            return keeper.visibleCells
        }
        #expect(watch == phone)
        #expect(try lifted(sure, over: ridge).isSuperset(of: watch))
        try with(ridge) { keeper in
            #expect(keeper.reaches(ofReceived: line, isAtAirport: { _ in true }).allSatisfy { $0 == 50 }, "an airport's grounds")
            #expect(keeper.reaches(ofReceived: line.map { RoutePoint($0.point) }, isAtAirport: { _ in false }).allSatisfy { $0 == 50 }, "no heights")
        }
        try with(ridge, reach: false) { #expect($0.reaches(ofReceived: line, isAtAirport: { _ in false }).isEmpty) }
    }

    /// Between two points of a line the smaller reach counts, each point keeps its own, and a stretch faster than a car is
    /// the drive's lane however high it is.
    @Test func aJoinTakesTheSmallerReach() {
        let low = Ground.middle(), high = low.offset(east: 0, north: 900), points = [low, high]
        let cells = Set(WorldFogKeeper.receivedWalk(points, fast: [], reaches: [50, 150]).walked)
        #expect(cells == Set(WorldFogKeeper.receivedWalk(points, fast: []).walked).union(MercatorHexGrid.disc(around: high, radius: 150)))
        let both = Set(WorldFogKeeper.receivedWalk(points, fast: [], reaches: [120, 150]).walked)
        #expect(both.contains(MercatorHexGrid.cell(containing: low.offset(east: 100, north: 450))))
        let fast = WorldFogKeeper.receivedWalk(points, fast: [1], reaches: [50, 150])
        #expect(fast.walked == WorldFogKeeper.receivedWalk(points, fast: [1]).walked && fast.driven == WorldFogKeeper.receivedWalk(points, fast: [1]).driven)
    }

    /// Locked after the first unlock the land files are still in memory, so the wide circle waits in the buffer.
    @Test func aLockedPhoneStillSeesFar() throws {
        let lock = Lock(), point = Ground.middle()
        try with([Ground.ridge()], lock: lock) { keeper in
            lock.isOpen = false
            #expect(keeper.handle(fix(point, 1_300), saveNow: true) == 0 && keeper.visibleCells.isEmpty)
            lock.isOpen = true
            keeper.load()
            #expect(keeper.visibleCells == Set(MercatorHexGrid.disc(around: point, radius: 150)))
        }
    }

    /// A decoy clears the usual circle, even were a land file still held, and leaves nothing behind.
    @Test func aDecoyShowsAndKeepsNothingNew() throws {
        let point = Ground.middle(), away = point.offset(east: 0, north: 2_000)
        try with([Ground.ridge()]) { keeper in
            keeper.handle(fix(point, 1_300))
            let history = keeper.visibleCells
            keeper.setDecoy(true)
            #expect(!keeper.atlas.mapLand.isEmpty)
            keeper.handle(fix(away, 1_300))
            #expect(keeper.visibleCells == usual(away))
            let line = [RoutePoint(away, altitude: 1_300)]
            #expect(keeper.reaches(ofReceived: line, isAtAirport: { _ in false }).isEmpty)
            keeper.setDecoy(false)
            #expect(keeper.visibleCells == history)
        }
    }

    /// A long high walk clears about three times a level one's ground, and at the limit it stops: nothing old goes.
    @Test func theCellLimitHoldsUnderALongHighWalk() throws {
        let high = walk(400, spacing: 25) { _ in 1_300 }
        let wide = try lifted(high, over: [Ground.ridge()]), narrow = try lifted(high, over: [Ground.ridge()], reach: false)
        let times = Double(wide.count) / Double(narrow.count)
        // Three times the width, give or take: a line due north lies along the grid, so a narrow one takes fewer cells.
        #expect((2.5...3.5).contains(times), "\(wide.count) cells for 10 km high up, \(narrow.count) on level ground")

        let old = Set((0..<(FogCellStore.maxCells - 300)).map { HexCell(q: $0 % 500, r: $0 / 500) })
        let vault = WorldMapVault.ephemeral()
        try vault.write(FogCellCodec.encode(old), to: .fog)
        try with([Ground.ridge()], vault: vault) { keeper in
            #expect(keeper.uncoveredCellCount == old.count)
            for fix in high.prefix(60) { keeper.handle(fix) }
            #expect(keeper.uncoveredCellCount == FogCellStore.maxCells && keeper.store.refusedCount > 0)
            #expect(old.isSubset(of: keeper.visibleCells))
        }
    }
}

/// Which cells clear must not hang on what was downloaded, but for heights (the owner's pick 7, 2026-12-28): the fog keeper
/// alone may hold a `WorldHeightField`, in one file, and nothing of the fog names any other downloaded thing.
struct FogReachBoundaryTests {
    /// The code of `path`, comments left out.
    private static func code(_ path: String) throws -> String {
        try RepoRoot.source(path).split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
    }

    /// The Swift files in `folder` whose names begin with one of `names`.
    private static func files(_ folder: String, _ names: [String]) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: RepoRoot.url(folder).path)
            .filter { file in file.hasSuffix(".swift") && names.contains { file.hasPrefix($0) } }.map { "\(folder)/\($0)" }
    }

    @Test func theFogReadsHeightsAndNothingElseDownloaded() throws {
        let keeper = try Self.files("App/Fernlet/World", ["WorldFogKeeper"])
        let rules = try Self.files("FernletKit/Sources/WorldMapStore", ["Fog", "DrivenFog", "WornWay", "MercatorHexGrid"])
        #expect(keeper.count >= 4 && rules.count >= 5)
        let reach = "App/Fernlet/World/WorldFogKeeper+Reach.swift"
        #expect(keeper.contains(reach))
        for file in keeper + rules {
            let code = try Self.code(file)
            for word in ["WorldMapRegion", "WorldLandRegion", "WorldDrawnShore", "WorldDrawnRoads", "WorldTopo", "MapStoreKeeper", "MapStoreShelf",
                         "mapRegions", "mapLand", "drawnShore", "drawnRoads", "drawnRivers", "WorldHeightOverview", "heightField"] {
                #expect(!code.contains(word), "\(file) names \(word)")
            }
            if file != reach { #expect(!code.contains("WorldHeightField") && !code.contains("fogHeights"), "\(file) reads heights") }
        }
        #expect(try Self.code(reach).contains("WorldFogReachFeature.isOn, !isDecoy"))
    }
}
