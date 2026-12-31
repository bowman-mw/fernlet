import CoreGraphics
import Foundation
import Testing
import UIKit
import WorldMapStore
@testable import Fernlet

/// Home's fog over the heights and the downloaded land files (heights build plan, step 8): rock and snow by height, light
/// and shade by slope, no town inside a park, small caches, and the promise that with the switch off Home reads nothing
/// new and paints what it always has.
@MainActor
struct NatureFogHeightTests {
    private typealias File = WorldLandTestFile
    private static let light = NatureFogPalette(dark: false, highContrast: false)
    /// The middle of the first tile of ``File``.
    private static let inside = GeoPoint(44.5, -109.5)
    /// Longs Peak, which no fixture covers.
    private static let longs = GeoPoint(40.255, -105.615)

    private static func pack(_ name: String) throws -> Data {
        try Data(contentsOf: #require(Bundle.main.url(forResource: name, withExtension: "pack")), options: .mappedIfSafe)
    }

    private static func overview() throws -> WorldHeightOverview { try WorldHeightOverview(data: pack("WorldHeights")) }

    private static func sample() throws -> WorldLandRegion {
        try WorldLandRegion(data: Data(contentsOf: RepoRoot.url("Tests/TestData/Land-Sample-Region.pack")))
    }

    /// A land file whose first tile is `raw`, with no park.
    private static func region(_ raw: Data) throws -> WorldLandRegion {
        try WorldLandRegion(data: File(tiles: [0: .init(raw: raw)], parks: Data(), parkCount: 0).build())
    }

    private static func heights(_ regions: [WorldLandRegion], overview: WorldHeightOverview? = nil) -> NatureFogHeights {
        NatureFogHeights(field: WorldHeightField(overview: overview, regions: regions), overview: overview, regions: regions)
    }

    /// The bundled atlas's terrain on one summer day, so two are equal but for their heights.
    private static func terrain(_ heights: NatureFogHeights?) throws -> NatureFogTerrain {
        try NatureFogTerrain(atlas: WorldAtlas(data: pack("WorldAtlas")), heights: heights, date: Date(timeIntervalSince1970: 1_784_000_000),
                             calendar: Calendar(identifier: .gregorian))
    }

    private static func cell(_ point: GeoPoint) -> HexCell { MercatorHexGrid.cell(containing: point) }

    private static func order(_ point: GeoPoint, radius: Double, terrain: NatureFogTerrain, memo: NatureTerrainMemo) -> NatureFogTileOrder {
        let scale = NatureFogScale(radius: radius, reduced: radius < NatureFogScale.detailFloor)
        return NatureFogTileOrder(key: NatureFogTileBook.key(at: scale.centre(of: cell(point))), scale: scale, palette: light,
                                  clearing: NatureFogClearing(), generation: 0, pixelScale: 1, terrain: terrain, memo: memo)
    }

    private static func layout(_ order: NatureFogTileOrder) -> NatureFogLayout {
        NatureFogGrower(scale: order.scale, clearing: order.clearing, atlas: NatureFogAtlas(palette: order.palette), terrain: order.memo)
            .layout(in: NatureFogTileBook.area(of: order.key))
    }

    private static func png(_ order: NatureFogTileOrder) async -> Data? {
        await NatureFogTilePainter(palette: order.palette).paint(order).ground.flatMap { UIImage(cgImage: $0).pngData() }
    }

    // MARK: Kind

    /// Rock starts 120 m below the trees' line and snow 380 m above it, from a land file; the overview stops at rock, and a
    /// flat coast in the far north stays as its climate has it.
    @Test func theThresholdsAreThePlans() {
        func kind(_ height: Double, _ line: Double, fine: Bool = true) -> WorldHeightLook.FogGround {
            WorldHeightLook.fogGround(height: height, treeLine: line, isFine: fine)
        }
        #expect(kind(3_280, 3_400) == .asClimate && kind(3_281, 3_400) == .rock)
        #expect(kind(3_780, 3_400) == .rock && kind(3_781, 3_400) == .snow)
        #expect(kind(5_000, 3_400, fine: false) == .rock, "the overview never says snow")
        #expect(kind(20, 0) == .asClimate && kind(200, 0) == .rock && kind(500, 0) == .snow)
        #expect(kind(.nan, 3_400) == .asClimate && kind(9_000, .infinity) == .asClimate)
        #expect([-0.9, -0.44, -0.1, -0.04, 0, 0.04, 0.1, 0.3, 0.7].map(WorldHeightLook.fogShadeStep) == [-2, -2, -1, -1, 0, 0, 1, 1, 2])
        #expect(WorldHeightLook.fogShadeStep(.nan) == 0)
    }

    /// A hex over a land file takes its set from the ground's height; low ground keeps its climate's, level ground no shade.
    @Test func aHexTakesItsKindFromTheLandFile() throws {
        let line = WorldHeightLook.treeLine(at: Self.inside), cell = Self.cell(Self.inside)
        let plain = NatureTerrainMemo(terrain: try Self.terrain(nil)).hex(cell)
        for (metres, set) in [(line - 1_000, plain.set), (line + 100, .mountain), (line + 600, .ice)] {
            let region = try Self.region(File.level(Int(metres / 10)))
            let hex = NatureTerrainMemo(terrain: try Self.terrain(Self.heights([region]))).hex(cell)
            #expect(hex.set == set && hex.shade == 0, "\(metres) m")
        }
    }

    /// With the overview alone Longs Peak is rock, never snow, and nothing is shaded; the Greenland ice stays ice, and the
    /// sea stays the sea.
    @Test func theOverviewGivesRockAndNoShade() throws {
        let memo = NatureTerrainMemo(terrain: try Self.terrain(Self.heights([], overview: Self.overview())))
        let peak = memo.hex(Self.cell(Self.longs)), ice = GeoPoint(72, -40), sea = GeoPoint(0, -150)
        #expect(peak.set == .mountain && peak.shade == 0)
        #expect(memo.hex(Self.cell(ice)).set == .ice && memo.hex(Self.cell(sea)).set == .water)
        let plain = NatureTerrainMemo(terrain: try Self.terrain(nil)), wichita = Self.cell(GeoPoint(37.6, -97.7))
        #expect(memo.hex(wichita) == plain.hex(wichita), "the plains draw as ever")
    }

    // MARK: Shade

    /// A west-facing slope is lit and an east-facing one shaded, at full and at reduced detail.
    @Test func slopesAreLitAndShaded() throws {
        let ridge = File.ground { _, column in 100 + 6 * min(column, File.side - 1 - column) }
        let terrain = try Self.terrain(Self.heights([Self.region(ridge)])), memo = NatureTerrainMemo(terrain: terrain)
        for radius in [19, 4.75] {
            let lit = Self.layout(Self.order(GeoPoint(44.15, -109.75), radius: radius, terrain: terrain, memo: memo))
            let dark = Self.layout(Self.order(GeoPoint(44.15, -109.25), radius: radius, terrain: terrain, memo: memo))
            #expect(!lit.hexes.isEmpty && lit.hexes.allSatisfy { $0.shade > 0 })
            #expect(!dark.hexes.isEmpty && dark.hexes.allSatisfy { $0.shade < 0 })
        }
    }

    /// Every step lays the approved strength of its colour over the ground, by day and at night; level ground adds nothing.
    @Test func eachStepPaintsTheApprovedMix() throws {
        let scale = NatureFogScale(radius: 19, reduced: false)
        for dark in [false, true] {
            let palette = NatureFogPalette(dark: dark, highContrast: false)
            let ground = palette.rgb(.grassA)
            for step in -2...2 {
                var layout = NatureFogLayout()
                layout.hexes = [(CGPoint(x: 20, y: 20), .grassA, .approved, step)]
                let drawn = try #require(Self.pixel(layout, scale: scale, palette: palette))
                let tone = step > 0 ? NatureFogShade.light : NatureFogShade.shadow
                let expected = NatureFogPalette.mix(ground, toward: dark ? tone.night : tone.day, by: Double(NatureFogShade.strengths[step + 2]))
                for shift in [16, 8, 0] as [UInt32] {
                    #expect(abs(Int(drawn >> shift & 0xFF) - Int(expected >> shift & 0xFF)) <= 1, "step \(step), dark \(dark)")
                }
            }
        }
        #expect(NatureFogShade.color(ofStep: 0, dark: false) == nil && NatureFogShade.color(ofStep: 3, dark: false) == nil)
    }

    /// The colour at (20, 20) of `layout`'s ground.
    private static func pixel(_ layout: NatureFogLayout, scale: NatureFogScale, palette: NatureFogPalette) -> UInt32? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 160, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NatureFogDrawer.drawGround(layout, scale: scale, palette: palette, in: context, origin: .zero)
        guard let data = context.makeImage()?.dataProvider?.data as Data? else { return nil }
        let at = 20 * 160 + 20 * 4
        return UInt32(data[at]) << 16 | UInt32(data[at + 1]) << 8 | UInt32(data[at + 2])
    }

    // MARK: Parks

    /// Inside a downloaded park no hex is town, whatever the atlas says; it takes its climate's kind. Outside, the town stays.
    @Test func noTownInsideAPark() throws {
        let region = try Self.sample(), heights = Self.heights([region]), reader = NatureFogHeightReader(heights)
        let terrain = try Self.terrain(heights)
        var inPark = 0, outside = 0
        for row in 0..<60 {
            for column in 0..<60 {
                let cell = Self.cell(GeoPoint(40.8 + Double(row) * 0.0061, -109.5 + Double(column) * 0.0083))
                let point = MercatorHexGrid.centreGeo(of: cell)
                let expected = region.place(of: point).map { place in region.parks.contains { $0.clearsTowns && $0.contains(place) } } ?? false
                #expect(reader.isPark(cell, at: point) == expected, "\(point)")
                let hex = terrain.classify(cell, reader: reader) { _ in true }
                #expect(hex.set == .water || (hex.set == .urban) == !expected, "\(point)")
                if expected { inPark += 1 } else { outside += 1 }
            }
        }
        #expect(inPark > 50 && outside > 50)
        let away = GeoPoint(37.69, -97.34)
        #expect(!reader.isPark(Self.cell(away), at: away))
    }

    /// A protected area over 100 km² leaves the towns inside it their fog, as at Saint Paul; one of 100 km², a national park and
    /// any other park of whatever size clear it. A small park inside the large area still clears its own ground.
    @Test func aLargeProtectedAreaLeavesItsTowns() throws {
        func varint(_ value: Int) -> [UInt8] {
            var left = value, out: [UInt8] = []
            for _ in 0..<5 {
                out.append(UInt8(left & 0x7F) | (left > 0x7F ? 0x80 : 0))
                left >>= 7
                if left == 0 { break }
            }
            return out
        }
        // A triangle 0.4 degrees wide from the file's south-west corner.
        func park(_ kind: WorldLandRegion.ParkKind, _ area: Int) -> [UInt8] {
            [kind.rawValue | 4] + varint(area) + [5, 5, 1, 65, 0, 0, 1, 3, 1, 1] + varint(40_000) + [0, 0] + varint(40_000)
        }
        let point = GeoPoint(40.1, -109.7), cell = Self.cell(point)
        func set(_ parks: [[UInt8]]) throws -> TerrainSet {
            let region = try WorldLandRegion(data: File(parks: Data(parks.flatMap { $0 }), parkCount: parks.count).build())
            #expect(region.parks.count == parks.count && region.place(of: point).map { place in region.parks.allSatisfy { $0.contains(place) } } == true)
            let heights = Self.heights([region])
            return try Self.terrain(heights).classify(cell, reader: NatureFogHeightReader(heights)) { _ in true }.set
        }
        let limit = WorldLandRegion.Park.largestProtectedClearingTowns
        #expect(limit == 100_000)
        #expect(try set([park(.protected, limit + 1)]) == .urban && set([park(.protected, 217_800)]) == .urban)
        #expect(try set([park(.protected, limit)]) != .urban)
        #expect(try set([park(.national, 1_000_000)]) != .urban && set([park(.other, 217_800)]) != .urban)
        #expect(try set([park(.protected, 217_800), park(.other, 700)]) != .urban)
    }

    // MARK: Memory

    /// However far the map goes, the height tiles and the park answers stay within their limits, and go when asked.
    @Test func theCachesStaySmall() throws {
        let heights = Self.heights([try Self.sample()]), reader = NatureFogHeightReader(heights)
        for step in 0..<400 {
            let cell = Self.cell(GeoPoint(40.02 + Double(step % 20) * 0.24, -109.98 + Double(step / 20) * 0.24))
            let point = MercatorHexGrid.centreGeo(of: cell)
            _ = reader.ground(cell, at: point)
            _ = reader.isPark(cell, at: point)
            #expect(reader.parkBlockCount <= NatureFogHeightReader.blockLimit)
            #expect(heights.field.cachedTileCount <= WorldHeightField.maxCachedTiles)
        }
        #expect(reader.parkBlockCount > 0 && heights.field.cachedTileCount > 0)
        reader.forgetTiles()
        #expect(reader.parkBlockCount == 0 && heights.field.cachedTileCount == 0)
        let cell = Self.cell(GeoPoint(40.99, -109.23)), point = MercatorHexGrid.centreGeo(of: cell)
        #expect(reader.isPark(cell, at: point), "asked again, it reads again")
    }

    // MARK: The switch

    /// Off, Home is handed nothing and the heights file is never opened, whatever the phone
    /// holds; on, the files on the phone; in a decoy the overview alone.
    @Test func theSwitchDecidesWhetherHomeReadsHeights() throws {
        let atlas = WorldAtlasKeeper(vault: .ephemeral(), openAtlas: { nil })
        let opened = Counter()
        atlas.openHeights = { opened.add(); return nil }
        atlas.mapLand = [try Self.sample()]
        WorldHeightsFeature.$testOverride.withValue(false) {
            #expect(NatureFogHeights.live(atlas) == nil && opened.count == 0)
        }
        try WorldHeightsFeature.$testOverride.withValue(true) {
            let live = try #require(NatureFogHeights.live(atlas))
            #expect(live.regions.count == 1 && live == NatureFogHeights.live(atlas) && opened.count == 1)
            atlas.mapLand = []
            #expect(NatureFogHeights.live(atlas) == nil)
        }
    }

    /// Terrain with other heights is other terrain, so the tiles are drawn again when a land file arrives or goes.
    @Test func aLandFileThatArrivesIsNewTerrain() throws {
        let region = try Self.sample(), first = Self.heights([region])
        #expect(try Self.terrain(nil) == Self.terrain(nil) && Self.terrain(first) == Self.terrain(first))
        #expect(try Self.terrain(nil) != Self.terrain(first) && Self.terrain(first) != Self.terrain(Self.heights([region])))
    }

    /// Low, level ground outside every park paints the very same picture with the heights as without them.
    @Test func levelGroundPaintsTheSamePicture() async throws {
        let bare = try Self.terrain(nil), flat = try Self.terrain(Self.heights([Self.region(File.level(100))]))
        for radius in [19, 4.75] {
            let without = await Self.png(Self.order(Self.inside, radius: radius, terrain: bare, memo: NatureTerrainMemo(terrain: bare)))
            let with = await Self.png(Self.order(Self.inside, radius: radius, terrain: flat, memo: NatureTerrainMemo(terrain: flat)))
            #expect(without != nil && without == with)
        }
    }

    /// Counts openings from any actor.
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func add() { lock.withLock { value += 1 } }
        var count: Int { lock.withLock { value } }
    }
}
