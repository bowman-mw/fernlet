import CoreGraphics
import Foundation
import SwiftUI
import Testing
import WorldMapStore
@testable import Fernlet

/// How long Your world takes to build and to paint, on this machine, printed as `YW-SPEED` lines (heights build
/// plan, section 9): the same places and zooms each run, so a figure from before a change can be set beside the one
/// after. A Mac's or a simulator's figures are a hint only; the proof is a Release build on a phone. The test fails
/// only when a drawing comes out empty.
@MainActor
struct WorldViewMapSpeedTests {
    private static let phone = CGSize(width: 402, height: 874)
    /// The places of the approved pictures (mountains, flat land) and the zooms they were drawn at.
    private static let scenes: [(name: String, centre: GeoPoint, zoom: Double)] = [
        ("world", GeoPoint(22, -96), 0), ("country", GeoPoint(40, -106), 1),
        ("estes-state", GeoPoint(40.30, -105.60), 2), ("estes-city", GeoPoint(40.30, -105.60), 3),
        ("estes-close", GeoPoint(40.285, -105.585), 4.8),
        ("wichita-state", GeoPoint(37.69, -97.40), 2), ("wichita-city", GeoPoint(37.69, -97.40), 3),
        ("wichita-close", GeoPoint(37.665, -97.44), 4.8),
    ]
    private static let runs = 7

    private struct Packs {
        let atlas: WorldAtlas
        let shore: WorldShoreMask
        let heights: WorldHeightOverview
        /// The sample land files, when this Mac has them (`FERNLET_LAND_SAMPLES`); none on another machine.
        let land: WorldViewLand?
    }

    /// The land files in the folder `FERNLET_LAND_SAMPLES` names, as the page reads them. Without it the land lines are
    /// left out, so the test never needs a file that is not in the repository.
    private static func land(_ heights: WorldHeightOverview) throws -> WorldViewLand? {
        guard let folder = ProcessInfo.processInfo.environment["FERNLET_LAND_SAMPLES"] else { return nil }
        let names = try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0.hasSuffix(".pack") }.sorted()
        let regions = try names.map { try WorldLandRegion(data: Data(contentsOf: URL(filePath: folder).appending(path: $0))) }
        var land: WorldViewLand?
        let took = milliseconds {
            land = WorldViewLand(field: WorldHeightField(overview: heights, regions: regions), parks: WorldParkIndex(regions: regions),
                                 plans: WorldViewLandPlan.all(regions: regions, cities: [:], flights: .none))
        }
        print(String(format: "YW-SPEED land files %d prepared off the main actor in %.1f ms", regions.count, took))
        return land
    }

    private static func packs() throws -> Packs {
        let atlasURL = try #require(Bundle.main.url(forResource: "WorldAtlas", withExtension: "pack"))
        let shoreURL = try #require(Bundle.main.url(forResource: "WorldShore", withExtension: "pack"))
        let heightsURL = try #require(Bundle.main.url(forResource: "WorldHeights", withExtension: "pack"))
        let heights = try WorldHeightOverview(data: Data(contentsOf: heightsURL, options: .mappedIfSafe))
        return Packs(atlas: try WorldAtlas(data: Data(contentsOf: atlasURL, options: .mappedIfSafe)),
                     shore: try WorldShoreMask(data: Data(contentsOf: shoreURL, options: .mappedIfSafe)),
                     heights: heights, land: try land(heights))
    }

    private static func camera(_ centre: GeoPoint, zoom: Double) -> WorldViewCamera {
        var camera = WorldViewCamera(level: .world, centre: centre, size: phone)
        camera.setZoom(zoom)
        camera.centre(on: centre)
        return camera
    }

    private static func milliseconds(_ work: () -> Void) -> Double {
        let clock = ContinuousClock(), start = clock.now
        work()
        let took = clock.now - start
        return Double(took.components.seconds) * 1000 + Double(took.components.attoseconds) / 1e15
    }

    private static func median(_ values: [Double]) -> Double {
        values.sorted()[values.count / 2]
    }

    /// Fills and strokes every hex path into a bitmap three pixels to the point, as the canvas does each frame.
    private static func paint(_ drawing: WorldViewMapDrawing) -> Double {
        let size = drawing.key.camera.size
        guard let context = CGContext(data: nil, width: Int(size.width * 3), height: Int(size.height * 3), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        context.scaleBy(x: 3, y: 3)
        return milliseconds {
            for hexes in drawing.hexes {
                let colour = CGColor(red: Double(hexes.fill >> 16 & 0xFF) / 255, green: Double(hexes.fill >> 8 & 0xFF) / 255,
                                     blue: Double(hexes.fill & 0xFF) / 255, alpha: 1)
                context.setFillColor(colour)
                context.addPath(hexes.path.cgPath)
                context.fillPath()
                context.setStrokeColor(colour)
                context.setLineWidth(WorldViewInk.hexEdgeWidth)
                context.addPath(hexes.path.cgPath)
                context.strokePath()
            }
        }
    }

    /// One scene's figures: a first build (nothing cached, height tiles decoded afresh), a later build (the model's
    /// caches warm) and a frame's paint.
    private static func measure(_ name: String, _ label: String, key: WorldViewMapDrawing.Key,
                                facts: () -> WorldViewMapFacts) -> WorldViewMapDrawing {
        var cold: [Double] = [], warm: [Double] = [], painted: [Double] = []
        var first = facts()
        var last = WorldViewMapDrawing.build(key, facts: &first)
        for _ in 0..<runs {
            var fresh = facts()
            cold.append(milliseconds { last = WorldViewMapDrawing.build(key, facts: &fresh) })
            warm.append(milliseconds { last = WorldViewMapDrawing.build(key, facts: &fresh) })
            painted.append(paint(last))
        }
        let hexes = key.camera.visibleHexes(limit: WorldViewCamera.maxDrawnHexes).count
        print(String(format: "YW-SPEED %@ %@ hexes %d fills %d first-build %.1f ms later-build %.1f ms paint %.1f ms",
                     name, label, hexes, last.hexes.count, median(cold), median(warm), median(painted)))
        return last
    }

    @Test func printsBuildAndPaintTimes() throws {
        let packs = try Self.packs()
        let raster = WorldViewLandRaster(atlas: packs.atlas, shore: packs.shore)
        for scene in Self.scenes {
            let camera = Self.camera(scene.centre, zoom: scene.zoom), detail = camera.detail
            let found = detail.hexGrid.uncovered(by: MercatorHexGrid.cells(around: scene.centre, within: 9_000))
            for dark in [false, true] {
                let key = WorldViewMapDrawing.key(for: camera, generation: 0, dark: dark)
                // Without heights (the map as it was), then with them; the tiles are let go so each first build decodes.
                for heights in [nil, packs.heights] {
                    let label = (dark ? "dark" : "light") + (heights == nil ? "" : " heights")
                    let drawing = Self.measure(scene.name, label, key: key) {
                        packs.heights.forgetTiles()
                        return WorldViewMapFacts(detail: detail, raster: raster, atlas: packs.atlas, found: found, places: [:],
                                                 roads: .none, lands: [:], shore: packs.shore, heights: heights)
                    }
                    #expect(!drawing.hexes.isEmpty)
                }
                guard let land = packs.land, scene.zoom >= 3 else { continue }
                let drawing = Self.measure(scene.name, (dark ? "dark" : "light") + " land files", key: key) {
                    packs.heights.forgetTiles()
                    land.field.forgetTiles()
                    return WorldViewMapFacts(detail: detail, raster: raster, atlas: packs.atlas, found: found, places: [:],
                                             roads: .none, lands: [:], shore: packs.shore, heights: packs.heights, land: land)
                }
                #expect(!drawing.hexes.isEmpty)
            }
        }
    }
}
