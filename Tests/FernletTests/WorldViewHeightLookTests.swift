import CoreGraphics
import Foundation
import SwiftUI
import Testing
import WorldMapStore
@testable import Fernlet

/// Your world's height look (heights build plan, step 4): the colours the owner approved on 2026-12-28, the hexes'
/// looks from the bundled overview, and the promises that came with them: the passport's small map and flat country
/// look as they did, found land never shares a colour with fogged land, and the look is off until a phone check.
@MainActor
struct WorldViewHeightLookTests {
    private static let phone = CGSize(width: 402, height: 874)
    private static let longsPeak = GeoPoint(40.255, -105.615)
    private static let wichita = GeoPoint(37.69, -97.40)
    private static let everyLook = (0..<UInt8(40)).map { WorldHeightHexLook(code: $0) }

    private static func overview() throws -> WorldHeightOverview {
        let url = try #require(Bundle.main.url(forResource: "WorldHeights", withExtension: "pack"))
        return try WorldHeightOverview(data: Data(contentsOf: url, options: .mappedIfSafe))
    }

    private static func camera(_ centre: GeoPoint, zoom: Double) -> WorldViewCamera {
        var camera = WorldViewCamera(level: .world, centre: centre, size: phone)
        camera.setZoom(zoom)
        camera.centre(on: centre)
        return camera
    }

    /// All land, so every hex on screen is asked for its look.
    private final class AllLand: WorldShoreReading {
        func isLand(at point: GeoPoint) -> Bool { true }
        func landShare(at point: GeoPoint) -> Double { 1 }
        func forgetTiles() {}
    }

    private static func facts(_ detail: AtlasZoomDetail, heights: WorldHeightOverview?, found: Set<HexCell> = []) -> WorldViewMapFacts {
        WorldViewMapFacts(detail: detail, raster: nil, atlas: nil, found: found, places: [:], roads: .none, lands: [:],
                          shore: AllLand(), heights: heights)
    }

    // MARK: The colours

    /// The six colours the map and the passport's small map (``WorldAtlasPreview``) have always drawn. The preview
    /// calls only this function, so pinning it pins the preview.
    @Test func todaysInksAreUnchanged() {
        #expect(WorldViewInk.hex(land: true, found: true, dark: false) == (0x9DC27A, 0x8DB46B))
        #expect(WorldViewInk.hex(land: true, found: true, dark: true) == (0x9DC27A, 0x8DB46B))
        #expect(WorldViewInk.hex(land: false, found: true, dark: false) == (0x6FA8D0, 0x629BC4))
        #expect(WorldViewInk.hex(land: true, found: false, dark: false) == (0xD9C9A2, 0xCDBD96))
        #expect(WorldViewInk.hex(land: true, found: false, dark: true) == (0x5A513E, 0x4E4636))
        #expect(WorldViewInk.hex(land: false, found: false, dark: false) == (0xC3D7E3, 0xB7CCD9))
        #expect(WorldViewInk.hex(land: false, found: false, dark: true) == (0x2B3743, 0x25303A))
    }

    /// Low, level land and all water draw exactly as with no heights, edge included, in every mode.
    @Test func lowLevelLandAndWaterDrawAsToday() {
        for found in [false, true] {
            for dark in [false, true] {
                let today = WorldViewInk.hex(land: true, found: found, dark: dark)
                for band in 0...1 {
                    #expect(WorldViewInk.hex(land: true, found: found, dark: dark, look: WorldHeightHexLook(band: band, shade: 0)) == today)
                }
                for look in Self.everyLook {
                    #expect(WorldViewInk.hex(land: false, found: found, dark: dark, look: look)
                        == WorldViewInk.hex(land: false, found: found, dark: dark))
                }
            }
        }
    }

    /// The approved tables, worked through by hand: snow, ochre, the pale share fogged land takes, light and shade.
    @Test func heightInksFollowTheApprovedTables() {
        let snow = WorldViewInk.hex(land: true, found: true, dark: false, look: WorldHeightHexLook(band: 7, shade: 0))
        #expect(snow == (0xFFFFFF, 0xEDEDED))
        #expect(WorldViewInk.hex(land: true, found: true, dark: true, look: WorldHeightHexLook(band: 3, shade: 0)).fill == 0xCBAA62)
        #expect(WorldViewInk.hex(land: true, found: false, dark: false, look: WorldHeightHexLook(band: 3, shade: 0)).fill == 0xD3BE96)
        #expect(WorldViewInk.hex(land: true, found: true, dark: false, look: WorldHeightHexLook(band: 7, shade: 2)).fill == 0xFFFDF8)
        #expect(WorldViewInk.hex(land: true, found: true, dark: false, look: WorldHeightHexLook(band: 0, shade: -2)).fill == 0x85A46F)
        #expect(WorldViewInk.heightFound.count == WorldHeightLook.bandCount)
        #expect(WorldViewInk.heightFogLight.count == WorldHeightLook.bandCount && WorldViewInk.heightFogDark.count == WorldHeightLook.bandCount)
    }

    /// Found land never shares a colour with fogged land, by day or at night, and a mode draws 80 colours at most.
    @Test func foundAndFoggedLandNeverShareAColour() {
        for dark in [false, true] {
            let found = Set(Self.everyLook.map { WorldViewInk.hex(land: true, found: true, dark: dark, look: $0).fill })
            let fogged = Set(Self.everyLook.map { WorldViewInk.hex(land: true, found: false, dark: dark, look: $0).fill })
            #expect(found.isDisjoint(with: fogged))
            #expect(found.count + fogged.count <= 80)
            #expect(found.count >= 30 && fogged.count >= 30, "the bands and steps stay apart from each other")
        }
    }

    /// A found tan upland stays apart from the sand of land not yet found, whatever its shade. The nearest the approved
    /// tables bring them is brightly lit grey-tan rock (band 4), 24 levels from the sand in every channel.
    @Test func foundUplandsStayApartFromUnfoundSand() {
        let sand = WorldViewInk.hex(land: true, found: false, dark: false).fill
        for band in 2...4 {
            for shade in WorldHeightLook.shadeSteps {
                let upland = WorldViewInk.hex(land: true, found: true, dark: false, look: WorldHeightHexLook(band: band, shade: shade)).fill
                let gaps = [16, 8, 0].map { abs(Int(upland >> $0 & 0xFF) - Int(sand >> $0 & 0xFF)) }
                #expect(gaps.max() ?? 0 >= (band == 4 ? 20 : 30), "band \(band) shade \(shade)")
            }
        }
    }

    /// The look ships on, for the owner's field trial (2026-12-30), and a test can still turn it off.
    @Test func theLookIsOnForTheFieldTrial() {
        #expect(WorldHeightsFeature.isOnInShippingBuilds)
        #expect(WorldHeightsFeature.isOn)
        WorldHeightsFeature.$testOverride.withValue(false) { #expect(!WorldHeightsFeature.isOn) }
    }

    // MARK: The looks

    /// A look survives its one-byte code, and a byte that is no code reads as flat.
    @Test func aLookSurvivesItsCode() {
        for band in 0..<WorldHeightLook.bandCount {
            for shade in WorldHeightLook.shadeSteps {
                let look = WorldHeightHexLook(band: band, shade: shade)
                #expect(WorldHeightHexLook(code: look.code) == look)
            }
        }
        for band in 0..<WorldHeightLook.bandCount {
            let park = WorldHeightHexLook(band: band, shade: 1).inPark(true)
            #expect(WorldHeightHexLook(code: park.code) == park && !park.drawsAsToday)
            #expect(park.isPark == (band <= WorldHeightHexLook.highestParkBand), "rock and snow are never green")
        }
        #expect(WorldHeightHexLook(code: 40) == .flat && WorldHeightHexLook(code: 255) == .flat)
        #expect(WorldHeightHexLook(band: 99, shade: -9) == WorldHeightHexLook(band: 7, shade: -2))
        #expect(WorldHeightHexLook.flat.drawsAsToday && WorldHeightHexLook(band: 1, shade: 0).drawsAsToday)
        #expect(!WorldHeightHexLook(band: 2, shade: 0).drawsAsToday && !WorldHeightHexLook(band: 0, shade: 1).drawsAsToday)
    }

    /// Each hex size reads the copy whose cells are closest to it: 2 degrees at World, 32 arc-minutes at Country,
    /// 8 at State, 2 from City in.
    @Test func eachZoomReadsTheCopyNearestItsHexes() throws {
        let overview = try Self.overview()
        let cells = AtlasZoomDetail.all.map { detail -> Int in
            let sampler = WorldHeightSampler(overview: overview, hexAcross: 3.0.squareRoot() * detail.hexGrid.radius)
            return sampler.map { overview.levels[$0.level].arcSeconds } ?? 0
        }
        #expect(cells == [7200, 7200, 1920, 1920, 480, 480, 120, 120, 120, 120])
    }

    /// A height is read between cells: a cell's own value at its centre, halfway between two at their shared edge,
    /// the sea as 0, and the same east or west of the antimeridian.
    @Test func theSamplerReadsBetweenCells() throws {
        let overview = try Self.overview()
        var sampler = try #require(WorldHeightSampler(overview: overview, level: 0))
        let seconds = Double(overview.levels[0].arcSeconds)
        let row = Int((90 - Self.longsPeak.latitude) * 3600 / seconds), column = Int((Self.longsPeak.longitude + 180) * 3600 / seconds)
        let latitude = 90 - (Double(row) + 0.5) * seconds / 3600
        let longitude = (Double(column) + 0.5) * seconds / 3600 - 180
        let here = try #require(overview.height(at: GeoPoint(latitude, longitude), level: 0))
        let east = try #require(overview.height(at: GeoPoint(latitude, longitude + seconds / 3600), level: 0))
        #expect(abs(sampler.height(latitude: latitude, longitude: longitude) - Double(here)) < 0.001)
        #expect(abs(sampler.height(latitude: latitude, longitude: longitude + seconds / 7200) - Double(here + east) / 2) < 0.001)
        #expect(sampler.height(latitude: 0, longitude: -140) == 0, "the open Pacific")
        #expect(sampler.height(x: 1.25, y: 0.4) == sampler.height(x: 0.25, y: 0.4))
        #expect(sampler.height(latitude: .nan, longitude: 0) == 0)
        #expect(sampler.cell(row: -5, column: 0) == sampler.cell(row: 0, column: overview.levels[0].columns))
    }

    /// Longs Peak is rock or snow at City zoom and from far away; Wichita is lowland green and level close in.
    @Test func mountainsAndPlainsGetTheirLooks() throws {
        let overview = try Self.overview()
        for zoom in [1.0, 2.0, 3.0, 4.5] {
            let grid = AtlasZoomDetail(zoom: zoom).hexGrid, across = 3.0.squareRoot() * grid.radius
            var sampler = try #require(WorldHeightSampler(overview: overview, hexAcross: across))
            let peak = WebMercator.unit(Self.longsPeak), plain = WebMercator.unit(Self.wichita)
            #expect(sampler.hexLook(x: peak.x, y: peak.y, across: across).band >= 4, "zoom \(zoom)")
            #expect(sampler.hexLook(x: plain.x, y: plain.y, across: across).band == 0, "zoom \(zoom)")
            if zoom >= 3 { #expect(sampler.hexLook(x: plain.x, y: plain.y, across: across).drawsAsToday, "zoom \(zoom)") }
        }
        var sampler = try #require(WorldHeightSampler(overview: overview, level: 0))
        #expect(sampler.hexLook(x: .nan, y: 0.4, across: 0.001) == .flat)
        #expect(sampler.hexLook(x: 0.2, y: 0.4, across: 0) == .flat)
    }

    // MARK: The drawing

    /// With no heights the drawing is today's: one fogged and one found land colour.
    @Test func withNoHeightsTheDrawingIsTodays() throws {
        let camera = Self.camera(Self.longsPeak, zoom: 3)
        let key = WorldViewMapDrawing.key(for: camera, generation: 0, dark: false)
        let centre = camera.detail.hexGrid.cell(x: camera.x, y: camera.y)
        var facts = Self.facts(camera.detail, heights: nil, found: [centre])
        let drawing = WorldViewMapDrawing.build(key, facts: &facts)
        #expect(drawing.hexes.map(\.fill) == [0xD9C9A2, 0x9DC27A])
        #expect(drawing.hexes.map(\.edge) == [0xCDBD96, 0x8DB46B])
        #expect(facts.looks.isEmpty)
    }

    /// Over the Front Range the hexes sort into a few dozen colours, fogged first, found and fogged never in one path,
    /// and the looks worked out are handed back for the model to keep.
    @Test func mountainsDrawInBandsAndShades() throws {
        let overview = try Self.overview()
        let camera = Self.camera(Self.longsPeak, zoom: 3)
        let found = camera.detail.hexGrid.uncovered(by: MercatorHexGrid.cells(around: Self.longsPeak, within: 9_000))
        for dark in [false, true] {
            let key = WorldViewMapDrawing.key(for: camera, generation: 0, dark: dark)
            var facts = Self.facts(camera.detail, heights: overview, found: found)
            let drawing = WorldViewMapDrawing.build(key, facts: &facts)
            #expect(drawing.hexes.count > 10 && drawing.hexes.count <= 80)
            #expect(drawing.hexes.map { $0.found ? 1 : 0 } == drawing.hexes.map { $0.found ? 1 : 0 }.sorted(), "fogged first")
            let foundFills = Set(drawing.hexes.filter(\.found).map(\.fill)), fogged = Set(drawing.hexes.filter { !$0.found }.map(\.fill))
            #expect(foundFills.isDisjoint(with: fogged))
            #expect(foundFills.count + fogged.count == drawing.hexes.count, "one path per found-plus-colour")
            #expect(facts.looks.count == camera.overscanned(by: WorldViewMapDrawing.margin).visibleHexes(limit: WorldViewCamera.maxDrawnHexes).count)
            var again = facts
            let second = WorldViewMapDrawing.build(key, facts: &again)
            #expect(second.hexes.map(\.fill) == drawing.hexes.map(\.fill), "the kept looks draw the same map")
        }
    }

    /// Flat country close in looks as it does today: around Wichita at City zoom and at the closest, nearly every hex
    /// keeps today's sand, and no hex leaves the lowland green band.
    @Test func flatCountryLooksAsItDoesToday() throws {
        let overview = try Self.overview()
        for zoom in [3.0, 4.8] {
            let camera = Self.camera(Self.wichita, zoom: zoom)
            let key = WorldViewMapDrawing.key(for: camera, generation: 0, dark: false)
            var facts = Self.facts(camera.detail, heights: overview)
            _ = WorldViewMapDrawing.build(key, facts: &facts)
            let looks = facts.looks.values.map { WorldHeightHexLook(code: $0) }
            let today = looks.filter(\.drawsAsToday).count
            print("YW-FLAT zoom \(zoom): \(today) of \(looks.count) hexes draw as today")
            #expect(looks.allSatisfy { $0.band == 0 })
            #expect(Double(today) >= 0.9 * Double(looks.count))
        }
    }
}
