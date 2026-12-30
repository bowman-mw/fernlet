import CoreGraphics
import FernletDomainModel
import FernletFoundation
import Foundation
import SwiftUI
import Testing
import WorldMapStore
@testable import Fernlet

/// Your world close in, over a downloaded land file (heights build plan, step 7): the hexes' looks from its heights,
/// park green, which peaks and park names stand at each zoom, whose name they carry, and the promise that with the
/// switch off, or no land file, the page draws and reads what it always has.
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
        WorldViewLand(field: WorldHeightField(overview: overview, regions: regions), parks: WorldParkIndex(regions: regions),
                      plans: WorldViewLandPlan.all(regions: regions, cities: [:], flights: .none))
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
        #expect(none.plans.isEmpty && none.parks.isEmpty)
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

    // MARK: Peaks and parks

    private static func mark(_ name: String, _ kind: WorldViewLandMark.Kind = .peak, east: Double, south: Double, step: Int) -> WorldViewLandMark {
        let scale = AtlasZoomLevel.pointsPerMercatorUnit(atZoom: Double(step) / 4)
        return WorldViewLandMark(id: name, kind: kind, name: name, x: 0.2 + east / scale, y: 0.4 + south / scale, drop: 0, variant: 0)
    }

    /// Peaks come highest first and parks national first, then largest; a park with no name, or whose label is in another
    /// file, is never named.
    @Test func peaksAndParksComeInTheirOrder() throws {
        let region = try Self.sample()
        let peaks = WorldViewLandMarks.peaks(of: [region], language: .english), parks = WorldViewLandMarks.parks(of: [region], language: .english)
        #expect(peaks.count == 4 && peaks.first?.name == "High Peak")
        #expect(parks.count <= region.parks.filter { $0.holdsLabel && !$0.name.local.isEmpty }.count && parks.first?.mark.name == region.parks[0].name.english ?? region.parks[0].name.local)
        #expect(Set(peaks.map(\.id) + parks.map(\.mark.id)).count == peaks.count + parks.count)
    }

    /// The higher of two peaks too near each other stays; zooming in brings the lower one back.
    @Test func theHigherPeakStaysAndZoomingInBringsTheOther() {
        let step = 16, high = Self.mark("High", east: 0, south: 0, step: step)
        let near = Self.mark("Near", east: 70, south: 30, step: step), far = Self.mark("Far", east: 140, south: 0, step: step)
        let plan = { (step: Int) in Set(WorldViewLandPlan(step: step, peaks: [high, near, far], parks: [], cities: nil, flights: .none).marks.map(\.name)) }
        #expect(plan(16) == ["High", "Far"])
        #expect(plan(19) == ["High", "Near", "Far"])
        #expect(!WorldViewLandPlan.showsNames(at: 13) && WorldViewLandPlan.showsNames(at: 14))
        #expect(WorldViewLandPlan.step(of: 3.49) == 13 && WorldViewLandPlan.step(of: 4.8) == WorldViewLandPlan.steps.upperBound)
    }

    /// A park too small on the map has no name, one that covers enough hexes has, and a peak under its plate gives way.
    @Test func aParkIsNamedOnceItIsLargeEnough() {
        let step = 19, detail = AtlasZoomDetail(zoom: 4.75), hex = WorldViewLandPlan.hexArea(of: detail, at: 0.4)
        let park = Self.mark("Park", .park, east: 0, south: 0, step: step), peak = Self.mark("Peak", east: 4, south: 4, step: step)
        let plan = { (hexes: Double) in
            WorldViewLandPlan(step: step, peaks: [peak], parks: [.init(mark: park, squareMetres: hexes * hex)], cities: nil, flights: .none).marks.map(\.name)
        }
        #expect(plan(7) == ["Peak"] && plan(9) == ["Park"])
    }

    /// At City, where mountains carry no names, a range as full of peaks as the Rockies shows about ten to a screen.
    @Test func cityShowsAFewMountainsOnly() {
        let step = 12, camera = Self.camera(WebMercator.geo(x: 0.2, y: 0.4), zoom: 3), screen = CGRect(origin: .zero, size: Self.phone)
        // Bounded: a peak every 20 points over two screens, in a scattered order of height.
        let peaks = (0..<3_600).map { number -> WorldViewLandMark in
            let place = number * 1_777 % 3_600
            return Self.mark("\(place)", east: Double(place % 40) * 20 - 400, south: Double(place / 40) * 20 - 900, step: step)
        }
        let plan = WorldViewLandPlan(step: step, peaks: peaks, parks: [], cities: nil, flights: .none)
        let onScreen = plan.marks.filter { screen.contains(camera.screenPoint(x: $0.x, y: $0.y)) }.count
        #expect((8...32).contains(onScreen), "\(onScreen) mountains")
    }

    /// Every mark the plan has on a screen is drawn, however many stand just outside it.
    @Test func everyMarkOnTheScreenIsDrawn() {
        let step = 12, camera = Self.camera(WebMercator.geo(x: 0.2, y: 0.4), zoom: 3)
        // Bounded: a field of mountains nine screens large, each clear of the next.
        let peaks = (-9...9).flatMap { column in
            (-19...19).map { row in Self.mark("\(column).\(row)", east: Double(column) * 100, south: Double(row) * 88, step: step) }
        }
        let plan = WorldViewLandPlan(step: step, peaks: peaks, parks: [], cities: nil, flights: .none)
        let shown = Set(plan.marks(on: camera).map(\.id)), screen = CGRect(origin: .zero, size: Self.phone)
        let onScreen = plan.marks.filter { screen.contains(camera.screenPoint(x: $0.x, y: $0.y)) }
        #expect(plan.marks.count == peaks.count && onScreen.count > 30)
        #expect(onScreen.allSatisfy { shown.contains($0.id) })
    }

    /// Every mark on every step keeps clear of the others.
    @Test func noTwoMarksCoverEachOther() throws {
        for (step, plan) in WorldViewLandPlan.all(regions: [try Self.sample()], cities: [:], flights: .none) {
            let scale = AtlasZoomLevel.pointsPerMercatorUnit(atZoom: Double(step) / 4), marks = plan.marks
            let rects = marks.map { mark in
                let point = CGPoint(x: mark.x * scale, y: mark.y * scale)
                return mark.kind == .park ? WorldViewLandMarks.parkRect(mark.name, at: point, drop: mark.drop)
                    : WorldViewLandMarks.peakRect(mark.name, at: point, named: WorldViewLandPlan.showsNames(at: step))
            }
            for one in rects.indices {
                for other in rects.indices where other > one { #expect(!rects[one].intersects(rects[other]), "step \(step)") }
            }
        }
    }

    /// The English or Spanish name where the file has it and the phone's language asks for it, else the local one.
    @Test func namesFollowTheLanguage() throws {
        let fuji = try Self.sample().peaks[1].name
        #expect(WorldViewNames.pick(fuji, in: .spanish) == "Monte Fuji")
        #expect(WorldViewNames.pick(fuji, in: .english) == "富士山")
        #expect(WorldViewCopy.peakSpoken("Longs Peak") == "Longs Peak, mountain")
        #expect(WorldViewCopy.parkSpoken("Hixon Forest") == "Hixon Forest, park")
    }

    /// A long park name takes as many even lines as it needs, whole; a short one stays on one; one no plate can hold is cut.
    @Test func longParkNamesTakeMoreLines() {
        #expect(WorldViewLandMarks.parkLines("Hixon Forest") == ["Hixon Forest"])
        #expect(WorldViewLandMarks.parkLines("Rocky Mountain National Park") == ["Rocky Mountain", "National Park"])
        let refuge = "Upper Mississippi River National Wildlife and Fish Refuge", lines = WorldViewLandMarks.parkLines(refuge)
        #expect(lines.count > 2 && lines.count <= WorldViewLandMarks.maxParkLines && lines.joined(separator: " ") == refuge)
        let endless = WorldViewLandMarks.parkLines(Array(repeating: "Wilderness", count: 25).joined(separator: " "))
        #expect(endless.count == WorldViewLandMarks.maxParkLines && endless.last?.hasSuffix("…") == true)
        #expect(WorldViewLandMarks.parkLines(String(repeating: "a", count: 90)).first?.hasSuffix("…") == true)
        #expect(WorldViewLandMarks.parkLines("").count == 1)
    }

    /// In a park whose name stands off screen, the name comes onto the screen and nothing lies under it.
    @Test func theParkRoundTheMiddleKeepsItsNameOnScreen() throws {
        let region = try Self.sample(), model = WorldViewModel()
        let camera = Self.camera(GeoPoint(40.75, -109.4), zoom: 4.8), files = Self.files([region])
        let land = WorldViewLand(field: files.field, parks: WorldParkIndex(regions: [region]), plans: [:])
        let found = try #require(land.parks.namedPark(at: camera.centre))
        let mark = WorldViewLandMarks.mark(.park, 0, found.park.name, at: found.park.label, in: region, variant: 0, .english)
        let insets = EdgeInsets(top: 116, leading: 14, bottom: 220, trailing: 14)
        let plan = try #require(WorldViewLandPlan.all(regions: [region], cities: [:], flights: .none)[19])
        let shown = WorldViewLandShown(plan: plan, camera: camera, centrePark: mark, insets: insets)
        let plate = try #require(shown.parks.first { $0.id == mark.id })
        #expect(CGRect(origin: .zero, size: Self.phone).contains(plate.point))
        model.readCentrePark(camera)
        #expect(model.centrePark == nil, "no land, no park")
    }

    /// The four mountains are drawn.
    @Test func everyMountainHasItsArt() {
        #expect(WorldViewMountainArt.images.count == WorldViewLandMarks.variants)
    }
}
