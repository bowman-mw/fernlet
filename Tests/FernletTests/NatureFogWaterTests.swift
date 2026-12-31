import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// Home's water (owner, 2026-12-30): a downloaded river is one unbroken line of hexes, a narrow river's loose squares go,
/// lakes keep theirs with the corners rounded, and the sea is left alone.
struct NatureFogWaterTests {
    /// A shore of water squares, 64 to a tenth of a degree as in the real one, wet or sea where `inland` and `sea` say.
    private final class Squares: WorldShoreReading {
        static let side = 1.0 / 640
        let inland: @Sendable (Int, Int) -> Bool
        let sea: @Sendable (GeoPoint) -> Bool
        init(sea: @escaping @Sendable (GeoPoint) -> Bool = { _ in false }, inland: @escaping @Sendable (Int, Int) -> Bool) {
            self.inland = inland
            self.sea = sea
        }
        func isLand(at point: GeoPoint) -> Bool { surface(at: point) == .land }
        func landShare(at point: GeoPoint) -> Double { 1 }
        func surface(at point: GeoPoint) -> WorldShoreSurface {
            if sea(point) { return .sea }
            let row = Int((point.latitude / Self.side).rounded(.down)), column = Int((point.longitude / Self.side).rounded(.down))
            return inland(row, column) ? .inland : .land
        }
        func inlandSquare(at point: GeoPoint) -> Double? { Self.side }
        func forgetTiles() {}
        /// The middle of a square.
        static func middle(_ row: Int, _ column: Int) -> GeoPoint { GeoPoint((Double(row) + 0.5) * side, (Double(column) + 0.5) * side) }
    }

    private static let square = MapStoreSquare(layer: .world, south: 60, west: -170, side: 10)
    /// A row and a column of water squares well inside ``square``.
    private static let row = 34 * 640, column = -84 * 640

    private static func varint(_ value: Int) -> [UInt8] {
        var value = value, bytes: [UInt8] = []
        while value > 127 { bytes.append(UInt8(value & 127 | 128)); value >>= 7 }
        return bytes + [UInt8(value)]
    }

    private static func signed(_ value: Int) -> [UInt8] { varint(value >= 0 ? value * 2 : -value * 2 - 1) }

    private static func number(_ value: Int) -> Data { Data((0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }) }

    /// A region 30 to 35 N, 85 to 80 W with one river along `course` and `lakes` (middle, square metres in thousands).
    private static func region(_ course: [GeoPoint], width: Int, lakes: [(GeoPoint, Int)] = []) throws -> WorldMapRegion {
        // Longitude first, as the file has them.
        let steps = { (point: GeoPoint) in (Int(((point.longitude + 85) * 1e4).rounded()), Int(((point.latitude - 30) * 1e4).rounded())) }
        var body = varint(1) + varint(50) + varint(width) + varint(course.count), last = (0, 0)
        for point in course.map(steps) { body += signed(point.0 - last.0) + signed(point.1 - last.1); last = point }
        body += varint(lakes.count)
        last = (0, 0)
        for (point, area) in lakes.map({ (steps($0.0), $0.1) }) {
            body += signed(point.0 - last.0) + signed(point.1 - last.1) + varint(area)
            last = point
        }
        body += [0]
        let packed = try (Data(body) as NSData).compressed(using: .zlib) as Data
        let data = Data(WorldMapRegion.magic) + number(body.count) + number(packed.count) + packed + Data(count: 50)
        return try #require(WorldMapRegion(data: data, square: square))
    }

    /// The hexes within `metres` of `point` that draw as water.
    private static func wet(round point: GeoPoint, within metres: Double, shore: any WorldShoreReading, rivers: WorldDrawnRivers?) -> Set<HexCell> {
        Set(MercatorHexGrid.disc(around: point, radius: metres)
            .filter { NatureFogWater.isWater(MercatorHexGrid.centreGeo(of: $0), shore: shore, rivers: rivers) })
    }

    /// How many pieces `cells` fall into, neighbour by neighbour. Bounded: each hex once.
    private static func pieces(_ cells: Set<HexCell>) -> Int {
        var left = cells, count = 0
        while let first = left.first {
            count += 1
            left.remove(first)
            var edge = [first]
            while let cell = edge.popLast() {
                for next in MercatorHexGrid.neighbours(of: cell) where left.remove(next) != nil { edge.append(next) }
            }
        }
        return count
    }

    /// A winding course through the middle of the test's ground.
    private static let course = (0...60).map { step in
        GeoPoint(33.98 + Double(step) * 0.0007, -83.98 + 0.006 * sin(Double(step) / 5) + 0.002 * sin(Double(step) * 1.7))
    }

    @Test(arguments: [0, 8, 44, 120]) func aRiverIsOneUnbrokenLine(width: Int) throws {
        let rivers = WorldDrawnRivers(regions: [try Self.region(Self.course, width: width)])
        let dry = Squares { _, _ in false }
        let wet = Self.wet(round: GeoPoint(34, -83.98), within: 1_600, shore: dry, rivers: rivers)
        #expect(wet.count > 60 && Self.pieces(wet) == 1)
        #expect(Self.wet(round: GeoPoint(34, -83.98), within: 1_600, shore: dry, rivers: nil).isEmpty)
    }

    @Test func aWiderRiverIsWider() throws {
        let dry = Squares { _, _ in false }
        let count = { (width: Int) in
            Self.wet(round: GeoPoint(34, -83.98), within: 1_600, shore: dry, rivers: WorldDrawnRivers(regions: [try Self.region(Self.course, width: width)])).count
        }
        let line = try count(0), narrow = try count(20), wide = try count(200)
        #expect(line == narrow && wide > 3 * narrow)
    }

    @Test func aNarrowRiversLooseSquareGoesAndALakeStays() throws {
        let here = Squares.middle(Self.row, Self.column), beside = GeoPoint(here.latitude + 0.0005, here.longitude)
        let line = [GeoPoint(here.latitude, here.longitude - 0.01), GeoPoint(here.latitude, here.longitude + 0.01)]
        let row = Self.row, column = Self.column
        let one = Squares { $0 == row && $1 == column }
        let block = Squares { ($0 == row || $0 == row + 1) && ($1 == column || $1 == column + 1) }
        let narrow = WorldDrawnRivers(regions: [try Self.region(line, width: 30)])
        #expect(NatureFogWater.isWater(beside, shore: one, rivers: nil), "no download: as the shore has it")
        #expect(!NatureFogWater.isWater(beside, shore: one, rivers: narrow), "the loose square goes")
        #expect(NatureFogWater.isWater(here, shore: one, rivers: narrow), "the river stays")
        #expect(NatureFogWater.isWater(beside, shore: block, rivers: narrow), "two squares by two are a lake")
        let lake = WorldDrawnRivers(regions: [try Self.region(line, width: 30, lakes: [(here, 20)])])
        #expect(NatureFogWater.isWater(beside, shore: one, rivers: lake), "a listed lake stays")
        let wide = WorldDrawnRivers(regions: [try Self.region(line, width: 160)])
        #expect(NatureFogWater.isWater(beside, shore: one, rivers: wide))
    }

    @Test func aLakesCornersAreRoundedAndItsSidesKept() {
        let row = Self.row, column = Self.column
        let lake = Squares { (row..<row + 6).contains($0) && (column..<column + 6).contains($1) }
        let at = { (up: Double, along: Double) in GeoPoint((Double(row) + up) * Squares.side, (Double(column) + along) * Squares.side) }
        #expect(!NatureFogWater.isWater(at(0.05, 0.05), shore: lake, rivers: nil), "the outer corner")
        #expect(NatureFogWater.isWater(at(3, 0.05), shore: lake, rivers: nil) && !NatureFogWater.isWater(at(3, -0.05), shore: lake, rivers: nil))
        #expect(NatureFogWater.isWater(at(3, 3), shore: lake, rivers: nil))
    }

    /// Beside the sea nothing is rounded, so the coast is as it was.
    @Test func theCoastIsLeftAlone() {
        let row = Self.row, column = Self.column, coast = (Double(column) + 1.02) * Squares.side
        let shore = Squares(sea: { $0.longitude > coast }, inland: { $0 == row && $1 == column })
        for step in 0..<40 {
            let point = GeoPoint((Double(row) + 0.5) * Squares.side, (Double(column) - 0.2 + Double(step) * 0.05) * Squares.side)
            let wasWater = !shore.isLand(at: point)
            if point.longitude > (Double(column) + 0.5) * Squares.side {
                #expect(NatureFogWater.isWater(point, shore: shore, rivers: nil) == wasWater, "step \(step)")
            }
        }
    }

    /// What Home, the watch's map and the placeholder ask agrees, and a shore that keeps no lakes is read as before.
    @Test func theTerrainAsksTheSameRule() throws {
        let url = try #require(Bundle.main.url(forResource: "WorldAtlas", withExtension: "pack"))
        let atlas = try WorldAtlas(data: Data(contentsOf: url, options: .mappedIfSafe)), dry = Squares { _, _ in false }
        let rivers = WorldDrawnRivers(regions: [try Self.region(Self.course, width: 44)])
        let with = NatureFogTerrain(atlas: atlas, shore: dry, rivers: rivers), without = NatureFogTerrain(atlas: atlas, shore: dry)
        #expect(with != without)
        var water = 0
        for cell in MercatorHexGrid.cells(around: Self.course[30], within: 300) {
            let middle = MercatorHexGrid.centreGeo(of: cell), isWater = with.isWater(at: middle)
            #expect(with.classify(cell) { _ in false }.set.isWater == isWater && !without.isWater(at: middle))
            water += isWater ? 1 : 0
        }
        #expect(water > 10)
    }

    /// The real shore: what the rounding reads agrees with `isLand`, which the passport reads.
    @Test func theSurfaceIsLandExactlyWhereTheShoreSaysSo() throws {
        let url = try #require(Bundle.main.url(forResource: "WorldShore", withExtension: "pack"))
        let shore = try WorldShoreMask(data: Data(contentsOf: url, options: .mappedIfSafe))
        var seen: Set<String> = []
        for (south, west) in [(34.1, -84.1), (47.5, -122.5), (45.9, 9.0)] {
            for step in 0..<3_600 {
                let point = GeoPoint(south + Double(step / 60) * 0.004, west + Double(step % 60) * 0.004), surface = shore.surface(at: point)
                #expect((surface == .land) == shore.isLand(at: point))
                if surface == .inland { #expect(shore.inlandSquare(at: point) != nil) }
                seen.insert("\(surface)")
            }
        }
        #expect(seen.count == 3)
    }

    @Test func outsideTheRegionsThereIsNoRiver() throws {
        let rivers = WorldDrawnRivers(regions: [try Self.region(Self.course, width: 44)])
        #expect(rivers.nearest(to: Self.course[30]) != nil)
        rivers.forget()
        #expect(rivers.nearest(to: Self.course[30]) != nil)
        #expect(rivers.nearest(to: GeoPoint(40, -83.98)) == nil && rivers.nearest(to: GeoPoint(.nan, 0)) == nil)
    }
}
