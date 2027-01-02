import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// Being higher up clears no more of the fog (the owner, 2026-12-31): the same 50 m circle, cell for cell, whatever land
/// files are on the phone and whatever height a reading or the watch's line carries.
@MainActor
struct FogHeightTests {
    private typealias Ground = MadeUpGround
    private static let now = Date(timeIntervalSince1970: 2_000_000_000)

    /// What a keeper of its own, holding `land`, has cleared after `body`.
    private func lifted(over land: [WorldLandRegion], _ body: (WorldFogKeeper) -> Void) throws -> Set<HexCell> {
        let vault = WorldMapVault.ephemeral()
        defer { _ = vault.clearAll() }
        let defaults = try #require(UserDefaults(suiteName: "FogHeightTests.\(UUID().uuidString)"))
        let keeper = WorldFogKeeper(vault: vault, defaults: defaults, isProtectedDataAvailable: { true })
        keeper.atlas.mapLand = land
        keeper.load()
        body(keeper)
        return keeper.visibleCells
    }

    private func fix(_ point: GeoPoint, _ altitude: Double?, step: Int = 0) -> WorldFix {
        WorldFix(point: point, accuracy: 8, at: Self.now.addingTimeInterval(Double(step) * 10), isPrecise: true, altitude: altitude, verticalAccuracy: 5)
    }

    private func usual(_ point: GeoPoint) -> Set<HexCell> { Set(MercatorHexGrid.cells(around: point, within: WorldFogKeeper.liftRadius)) }

    /// Forty readings up a ridge, from its foot to 300 m above it.
    private func climb(_ altitude: (Int) -> Double?) -> [WorldFix] {
        (0..<40).map { fix(Ground.middle().offset(east: 0, north: Double($0) * 12), altitude($0), step: $0) }
    }

    @Test func aSummitClearsTheUsualCircle() throws {
        let point = Ground.middle(), blood = GeoPoint(34.7399, -83.9369)
        #expect(try lifted(over: [Ground.ridge()]) { $0.handle(fix(point, 1_300)) } == usual(point))
        let georgia = try WorldLandRegion(data: Data(contentsOf: RepoRoot.url("Tests/TestData/Land-Georgia-Region.pack")))
        #expect(try lifted(over: [georgia]) { $0.handle(fix(blood, 1_358)) } == usual(blood), "Blood Mountain, over a real land file")
    }

    /// A walk up a ridge clears the same cells with a land file, without one, and with no heights at all.
    @Test func aClimbClearsTheSameCellsWhateverIsKnownOfTheHeights() throws {
        let high = climb { 1_000 + Double($0) * 8 }, flat = climb { _ in nil }
        let circles = high.reduce(into: Set<HexCell>()) { $0.formUnion(usual($1.point)) }
        let expected = circles.union(FogGapCloser.closing(around: circles.sorted(), in: circles))
        for land in [[], [try Ground.ridge()], [try Ground.plain()]] {
            for walk in [high, flat] {
                #expect(try lifted(over: land) { keeper in for fix in walk { keeper.handle(fix) } } == expected)
            }
        }
    }

    /// The watch's line too.
    @Test func aReceivedLineClearsTheSameCells() throws {
        let points = climb { _ in 1_300 }.map(\.point)
        let bare = try lifted(over: []) { $0.liftReceivedWalk(points, fast: []) }
        #expect(try lifted(over: [Ground.ridge()]) { $0.liftReceivedWalk(points, fast: []) } == bare && !bare.isEmpty)
    }
}

/// Which cells clear must not hang on anything downloaded, with no exception (the owner, 2026-12-31): nothing that clears
/// the fog names a height or any other downloaded thing.
struct FogHeightBoundaryTests {
    /// The code of `path`, comments left out.
    private static func code(_ path: String) throws -> String {
        try RepoRoot.source(path).split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
    }

    /// The Swift files in `folder` whose names begin with one of `names`.
    private static func files(_ folder: String, _ names: [String]) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: RepoRoot.url(folder).path)
            .filter { file in file.hasSuffix(".swift") && names.contains { file.hasPrefix($0) } }.map { "\(folder)/\($0)" }
    }

    @Test func whatClearsTheFogReadsNothingDownloaded() throws {
        let keeper = try Self.files("App/Fernlet/World", ["WorldFogKeeper"])
        let rules = try Self.files("FernletKit/Sources/WorldMapStore", ["Fog", "DrivenFog", "WornWay", "MercatorHexGrid"])
        #expect(keeper.count >= 3 && rules.count >= 4)
        for file in keeper + rules {
            let code = try Self.code(file)
            for word in ["WorldMapRegion", "WorldLandRegion", "WorldDrawnShore", "WorldDrawnRoads", "WorldTopo", "MapStoreKeeper", "MapStoreShelf",
                         "mapRegions", "mapLand", "drawnShore", "drawnRoads", "drawnRivers", "WorldHeightOverview", "WorldHeightField", "heightField",
                         "HighGround", "WorldHillZoom", "WorldHeightsFeature", "altitude"] {
                #expect(!code.contains(word), "\(file) names \(word)")
            }
        }
    }

    /// The farther zoom reads the fog no more than the fog reads it.
    @Test func theHillZoomClearsNothing() throws {
        for file in ["App/Fernlet/World/Home/WorldHillZoom.swift", "FernletKit/Sources/WorldMapStore/HighGround.swift"] {
            let code = try Self.code(file)
            for word in ["lift", "visibleCells", "HexCell", "UserDefaults", "WorldMapVault", "FernletAuditLog", "URLSession"] {
                #expect(!code.contains(word), "\(file) names \(word)")
            }
        }
    }
}
