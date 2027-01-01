import CoreGraphics
import FernletDomainModel
import FernletFoundation
import Foundation
import SwiftUI
import Testing
import WorldMapStore
@testable import Fernlet

/// Your world close in, over a downloaded land file (heights build plan, step 7): the hexes' looks from its heights,
/// park green, and the promise that with the switch off, or no land file, the page draws and reads what it always has. Its
/// peaks are ``WorldViewPeakTests``'.
@MainActor
struct WorldViewLandTests {
    private typealias File = WorldLandTestFile
    private static let phone = CGSize(width: 402, height: 874)
    /// The middle of the first tile of ``File``, and of the park of the builder's sample.
    private static let inside = GeoPoint(44.5, -109.5)

    /// All land, so every hex on screen is asked for its look.
    private final class AllLand: WorldShoreReading {
        func isLand(at point: GeoPoint) -> Bool { true }
        func landShare(at point: GeoPoint) -> Double { 1 }
        func forgetTiles() {}
    }

    private static func overview() throws -> WorldHeightOverview {
        let url = try #require(Bundle.main.url(forResource: "WorldHeights", withExtension: "pack"))
        return try WorldHeightOverview(data: Data(contentsOf: url, options: .mappedIfSafe))
    }

    private static func sample() throws -> WorldLandRegion {
        try WorldLandRegion(data: Data(contentsOf: RepoRoot.url("Tests/TestData/Land-Sample-Region.pack")))
    }

    private static func files(_ regions: [WorldLandRegion], overview: WorldHeightOverview? = nil) -> WorldViewLandFiles {
        WorldViewLandFiles(regions: regions, field: WorldHeightField(overview: overview, regions: regions))
    }

    private static func land(_ regions: [WorldLandRegion], overview: WorldHeightOverview? = nil) -> WorldViewLand {
        WorldViewLand(field: WorldHeightField(overview: overview, regions: regions), parks: WorldParkIndex(regions: regions))
    }

    private static func camera(_ centre: GeoPoint, zoom: Double) -> WorldViewCamera {
        var camera = WorldViewCamera(level: .world, centre: centre, size: phone)
        camera.setZoom(zoom)
        camera.centre(on: centre)
        return camera
    }

    private static func draw(_ camera: WorldViewCamera, heights: WorldHeightOverview?, land: WorldViewLand?) -> (WorldViewMapDrawing, WorldViewMapFacts) {
        let key = WorldViewMapDrawing.key(for: camera, generation: 0, dark: false)
        var facts = WorldViewMapFacts(detail: camera.detail, raster: nil, atlas: nil, found: [], places: [:], roads: .none, lands: [:],
                                      shore: AllLand(), heights: heights, land: land)
        return (WorldViewMapDrawing.build(key, facts: &facts), facts)
    }

    private static func looks(_ facts: WorldViewMapFacts) -> [WorldHeightHexLook] { facts.looks.values.map { WorldHeightHexLook(code: $0) } }

    // MARK: The hexes

    /// At the three closest grids a hex takes the land file's height; at City, and beyond the file, the overview's.
    @Test func closeHexesReadTheLandFile() throws {
        let region = try WorldLandRegion(data: File(tiles: [0: .init(raw: File.level(800))], parks: Data(), parkCount: 0).build())
        let overview = try Self.overview(), land = Self.land([region], overview: overview)
        for zoom in [3.5, 4, 4.8] {
            let camera = Self.camera(Self.inside, zoom: zoom), (_, facts) = Self.draw(camera, heights: overview, land: land)
            let centre = try #require(facts.looks[camera.detail.hexGrid.cell(x: camera.x, y: camera.y)])
            #expect(WorldHeightHexLook(code: centre) == WorldHeightHexLook(band: 7, shade: 0), "8,000 m of level ground is snow, zoom \(zoom)")
        }
        let city = Self.camera(Self.inside, zoom: 3)
        #expect(Self.draw(city, heights: overview, land: land).1.looks == Self.draw(city, heights: overview, land: nil).1.looks, "City keeps the overview")
        let away = Self.camera(GeoPoint(37.665, -97.44), zoom: 4.8)
        #expect(Self.draw(away, heights: overview, land: land).1.looks == Self.draw(away, heights: overview, land: nil).1.looks)
    }

    /// The land file's parks turn their hexes green from City in, never farther out, and the kept looks draw the same map.
    @Test func parksTurnTheirHexesGreen() throws {
        let overview = try Self.overview(), land = Self.land([try Self.sample()], overview: overview)
        for zoom in [3, 3.5, 4.8] {
            let camera = Self.camera(GeoPoint(40.99, -109.23), zoom: zoom)
            var (drawing, facts) = Self.draw(camera, heights: overview, land: land)
            #expect(Self.looks(facts).contains { $0.isPark }, "zoom \(zoom)")
            #expect(drawing.hexes.count <= 90)
            let first = drawing.hexes.map(\.fill)
            drawing = WorldViewMapDrawing.build(drawing.key, facts: &facts)
            #expect(drawing.hexes.map(\.fill) == first)
        }
        let (_, state) = Self.draw(Self.camera(GeoPoint(40.99, -109.23), zoom: 2.4), heights: overview, land: land)
        #expect(!Self.looks(state).contains { $0.isPark } && state.land == nil)
    }

    /// Park green is the approved mix, apart from every other land colour, and found parks never look like fogged ones.
    @Test func parkGreenIsItsOwnColour() {
        for (found, dark) in [(false, false), (false, true), (true, false), (true, true)] {
            let greens = Set((-2...2).map { WorldViewInk.hex(land: true, found: found, dark: dark, look: .init(band: 0, shade: $0, isPark: true)).fill })
            #expect(greens.count == 5)
            for other in [false, true] {
                let plain = Set((0..<UInt8(40)).map { WorldViewInk.hex(land: true, found: other, dark: dark, look: .init(code: $0)).fill })
                #expect(greens.isDisjoint(with: plain))
            }
            let others = Set((-2...2).map { WorldViewInk.hex(land: true, found: !found, dark: dark, look: .init(band: 0, shade: $0, isPark: true)).fill })
            #expect(greens.isDisjoint(with: others))
            #expect(WorldViewInk.hex(land: true, found: found, dark: dark, look: .init(band: 5, shade: 1, isPark: true))
                == WorldViewInk.hex(land: true, found: found, dark: dark, look: .init(band: 5, shade: 1)), "rock keeps its colour")
        }
    }

    // MARK: The switch

    /// Off, the page is handed no land file, whatever the phone holds, and never asks for the
    /// heights; on, the files on the phone; and in a decoy, or with none downloaded, nothing.
    @Test func theSwitchDecidesWhetherLandFilesAreRead() throws {
        let atlas = WorldAtlasKeeper(vault: .ephemeral(), openAtlas: { nil })
        atlas.mapLand = [try Self.sample()]
        WorldHeightsFeature.$testOverride.withValue(false) { #expect(WorldViewLandFiles.live(atlas) == nil) }
        WorldHeightsFeature.$testOverride.withValue(true) {
            #expect(WorldViewLandFiles.live(atlas)?.regions.count == 1)
            atlas.mapLand = []
            #expect(WorldViewLandFiles.live(atlas) == nil)
        }
    }

    /// With no land the drawing is step 4's own, at every close zoom; with no heights either, the map as it always was.
    @Test func withNoLandTheDrawingIsUnchanged() throws {
        let overview = try Self.overview(), none = Self.land([], overview: overview)
        #expect(none.parks.isEmpty)
        for zoom in [3, 4.8] {
            let camera = Self.camera(Self.inside, zoom: zoom)
            let before = Self.draw(camera, heights: overview, land: nil), after = Self.draw(camera, heights: overview, land: none)
            #expect(before.1.looks == after.1.looks && before.0.hexes.map(\.fill) == after.0.hexes.map(\.fill))
            let plain = Self.draw(camera, heights: nil, land: nil)
            #expect(plain.0.hexes.map(\.fill) == [0xD9C9A2] && plain.1.looks.isEmpty)
        }
    }

    /// A land file that arrives, or goes, while the page is open redraws the close hexes and leaves the far ones' looks.
    @Test func aLandFileThatArrivesOrGoesRedrawsTheCloseHexes() async throws {
        let model = WorldViewModel()
        model.load(WorldViewContent(atlas: nil, pins: [], cityCount: 0, countryCount: 0, liftedCells: [], start: nil))
        await model.prepare()
        await model.prepareLand()
        #expect(model.land == nil && model.landVersion == 0 && !model.drawsOpenStreetMapData)
        let far = AtlasZoomDetail(zoom: 2), near = AtlasZoomDetail(zoom: 4.8), hex = HexCell(q: 1, r: 1)
        model.keepLooks([hex: 7], at: far)
        model.keepLooks([hex: 7], at: near)
        let files = Self.files([try Self.sample()])
        await model.follow(files)
        #expect(model.landVersion == 1 && model.land != nil && model.drawsOpenStreetMapData)
        #expect(model.facts(at: far).land == nil && model.facts(at: near).land != nil)
        model.keepLooks([hex: 9], at: near, version: 0)
        #expect(model.facts(at: near).looks.isEmpty, "a drawing begun before the file came is not kept")
        await model.follow(files)
        #expect(model.landVersion == 1, "the same files change nothing")
        await model.follow(nil)
        #expect(model.landVersion == 2 && model.land == nil)
    }

    /// The keeper says when its land files change.
    @Test func theKeeperCountsItsLandFilesChanging() throws {
        let atlas = WorldAtlasKeeper(vault: .ephemeral(), openAtlas: { nil }), before = atlas.mapLandChange
        atlas.mapLand = [try Self.sample()]
        atlas.mapLand = []
        #expect(atlas.mapLandChange == before + 2)
    }
}
