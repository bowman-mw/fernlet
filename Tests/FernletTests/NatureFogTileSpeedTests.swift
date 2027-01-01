import CryptoKit
import Foundation
import Testing
import UIKit
import WorldMapStore
@testable import Fernlet

/// How long Home's fog tiles take to paint, on this machine, printed as `FOG-SPEED` lines (heights build plan, section 9):
/// the same places and zooms each run, so a figure from before a change can be set beside the one after, with a digest of
/// the pictures, so "draws as before" can be checked across two builds. A Mac's or a simulator's figures are a hint only;
/// the proof is a Release build on a phone. The test fails only when a tile comes out empty.
@MainActor
struct NatureFogTileSpeedTests {
    private static let scenes: [(name: String, centre: GeoPoint)] = [
        ("longs", GeoPoint(40.2655, -105.6135)), ("la-crosse", GeoPoint(43.8212, -91.2010)), ("wichita", GeoPoint(37.6520, -97.4510)),
        ("chattahoochee", GeoPoint(33.8723, -84.4519)),
    ]

    /// The shore asked for land alone, as the fog asked it before lakes were rounded (2026-12-30).
    private final class PlainShore: WorldShoreReading {
        let base: WorldShoreMask
        init(_ base: WorldShoreMask) { self.base = base }
        func isLand(at point: GeoPoint) -> Bool { base.isLand(at: point) }
        func landShare(at point: GeoPoint) -> Double { base.landShare(at: point) }
        func forgetTiles() { base.forgetTiles() }
    }
    /// The fog's scales with the camera 300, 1,700 and 7,000 m up.
    private static let zooms: [(name: String, radius: Double)] = [("300m", 107.48), ("1700m", 19), ("7000m", 4.75)]
    private static let runs = 3

    private static func pack(_ name: String) throws -> Data {
        try Data(contentsOf: #require(Bundle.main.url(forResource: name, withExtension: "pack")), options: .mappedIfSafe)
    }

    /// The terrains to time: the land by its climate, by the heights in the app, and by the sample land files when this Mac
    /// has them (`FERNLET_LAND_SAMPLES`); the land with its lakes square, and with the rivers of a World region (`FERNLET_RIVER_SAMPLE`,
    /// the finished file for 30 to 35 N, 85 to 80 W).
    private static func terrains() throws -> [(label: String, terrain: NatureFogTerrain)] {
        let atlas = try WorldAtlas(data: pack("WorldAtlas")), shore = try WorldShoreMask(data: WorldShoreTestFiles.full())
        let day = Date(timeIntervalSince1970: 1_784_000_000), calendar = Calendar(identifier: .gregorian)
        var made = [("no heights", NatureFogTerrain(atlas: atlas, shore: shore, date: day, calendar: calendar))]
        made.append(("square lakes", NatureFogTerrain(atlas: atlas, shore: PlainShore(shore), date: day, calendar: calendar)))
        if let path = ProcessInfo.processInfo.environment["FERNLET_RIVER_SAMPLE"] {
            let square = MapStoreSquare(layer: .world, south: 60, west: -170, side: 10)
            let region = try #require(WorldMapRegion(data: Data(contentsOf: URL(filePath: path)), square: square))
            let rivers = WorldDrawnRivers(regions: [region]), clock = ContinuousClock(), start = clock.now
            _ = rivers.nearest(to: GeoPoint(33.8723, -84.4519))
            print(String(format: "FOG-SPEED rivers sorted in %.1f ms", milliseconds(clock.now - start)))
            made.append(("rivers", NatureFogTerrain(atlas: atlas, shore: WorldDrawnShore(base: shore, regions: [region]), rivers: rivers, date: day, calendar: calendar)))
        }
        // HEIGHTS-BEGIN
        let overview = try WorldHeightOverview(data: pack("WorldHeights"))
        var sets: [(String, [WorldLandRegion])] = [("overview", [])]
        if let folder = ProcessInfo.processInfo.environment["FERNLET_LAND_SAMPLES"] {
            let names = try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0.hasSuffix(".pack") }.sorted()
            sets.append(("land files", try names.map { try WorldLandRegion(data: Data(contentsOf: URL(filePath: folder).appending(path: $0))) }))
        }
        for (label, regions) in sets {
            let heights = NatureFogHeights(field: WorldHeightField(overview: overview, regions: regions), overview: overview, regions: regions)
            made.append((label, NatureFogTerrain(atlas: atlas, shore: shore, heights: heights, date: day, calendar: calendar)))
        }
        // HEIGHTS-END
        return made
    }

    private static func milliseconds(_ took: Duration) -> Double {
        Double(took.components.seconds) * 1000 + Double(took.components.attoseconds) / 1e15
    }

    private static func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }

    /// Nine tiles round `centre`, painted by one painter: milliseconds a tile, and the pictures.
    private static func paint(_ centre: GeoPoint, radius: Double, dark: Bool, terrain: NatureFogTerrain,
                              memo: NatureTerrainMemo) async -> (Double, [NatureFogTile]) {
        let scale = NatureFogScale(radius: radius, reduced: radius < NatureFogScale.detailFloor)
        let palette = NatureFogPalette(dark: dark, highContrast: false)
        let middle = NatureFogTileBook.key(at: scale.centre(of: MercatorHexGrid.cell(containing: centre)))
        let painter = NatureFogTilePainter(palette: palette), clock = ContinuousClock()
        var tiles: [NatureFogTile] = []
        let start = clock.now
        for spot in 0..<9 {
            let key = NatureTileKey(x: middle.x + spot % 3 - 1, y: middle.y + spot / 3 - 1)
            tiles.append(await painter.paint(NatureFogTileOrder(key: key, scale: scale, palette: palette, clearing: NatureFogClearing(),
                                                                generation: 0, pixelScale: 2, terrain: terrain, memo: memo)))
        }
        return (milliseconds(clock.now - start) / 9, tiles)
    }

    private static func digest(_ tiles: [NatureFogTile]) -> String {
        var hash = SHA256()
        for tile in tiles { hash.update(data: tile.ground.flatMap { UIImage(cgImage: $0).pngData() } ?? Data()) }
        return hash.finalize().prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    @Test func printsTilePaintTimes() async throws {
        let terrains = try Self.terrains()
        for scene in Self.scenes {
            for zoom in Self.zooms {
                for dark in [false, true] {
                    for (label, terrain) in terrains {
                        var first: [Double] = [], later: [Double] = [], tiles: [NatureFogTile] = []
                        for _ in 0..<Self.runs {
                            let memo = NatureTerrainMemo(terrain: terrain)
                            first.append(await Self.paint(scene.centre, radius: zoom.radius, dark: dark, terrain: terrain, memo: memo).0)
                            let again = await Self.paint(scene.centre, radius: zoom.radius, dark: dark, terrain: terrain, memo: memo)
                            later.append(again.0)
                            tiles = again.1
                        }
                        #expect(tiles.allSatisfy { $0.ground != nil })
                        print(String(format: "FOG-SPEED %@ %@ %@ %@ first %.2f later %.2f ms a tile, pictures %@", scene.name, zoom.name,
                                     dark ? "dark" : "light", label, Self.median(first), Self.median(later), Self.digest(tiles)))
                    }
                }
            }
        }
    }
}
