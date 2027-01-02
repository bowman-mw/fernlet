import CoreGraphics
import Foundation
import MapKit
import SwiftUI
import Testing
import WorldMapStore
@testable import Fernlet

/// Home's map at the 180-degree line (N114): a view over the line shows the ground on both sides of it, whichever
/// side it is centred on, and nothing away from the line moves.
///
/// The place is Taveuni, which the line crosses: `west` and `east` stand about 50 m either side of it, so a Home
/// view centred on either (some 350 m across) shows both.
@MainActor
struct HomeDateLineTests {
    static let west = GeoPoint(-16.85, 179.9995), east = GeoPoint(-16.85, -179.9995)
    static let size = CGSize(width: 402, height: 874)
    /// Home's usual height of view, in metres.
    static let height = 760.0

    /// The view centred on `point` as MapKit's two corners give it: the right corner's own longitude, so over the
    /// line it lies a whole world to the left of the left corner.
    static func appleViewport(around point: GeoPoint) -> MapViewport {
        let plain = MapViewport.around(point, heightMetres: height, size: size), world = MKMapSize.world
        let left = plain.minX - plain.minX.rounded(.down), rightEdge = plain.minX + plain.width
        let right = rightEdge - rightEdge.rounded(.down)
        return AppleMapGeometry.viewport(of: MKMapRect(x: left * world.width, y: plain.minY * world.height,
                                                       width: (right - left) * world.width, height: plain.height * world.height))
    }

    /// The views a test reads: centred west and east of the line, as plain arithmetic gives them (past the world's
    /// end, or before its start) and as MapKit's corners do.
    static var views: [(name: String, viewport: MapViewport, centre: GeoPoint)] {
        [("west, arithmetic", MapViewport.around(west, heightMetres: height, size: size), west),
         ("east, arithmetic", MapViewport.around(east, heightMetres: height, size: size), east),
         ("west, MapKit", appleViewport(around: west), west),
         ("east, MapKit", appleViewport(around: east), east)]
    }

    /// Screen points across one thousandth of a degree of longitude at this latitude, in a Home view.
    static var pointsPerMilliDegree: Double {
        let viewport = MapViewport.around(west, heightMetres: height, size: size)
        return 0.001 / 360 / viewport.width * Double(size.width)
    }

    /// A shore where Taveuni is a strip of land two tenths of a degree wide over the line, and the rest is sea.
    private final class LineIsland: WorldShoreReading {
        func isLand(at point: GeoPoint) -> Bool { surface(at: point) == .land }
        func landShare(at point: GeoPoint) -> Double { isLand(at: point) ? 1 : 0 }
        func surface(at point: GeoPoint) -> WorldShoreSurface {
            point.longitude >= 179.9 && point.longitude <= 180 || point.longitude >= -180 && point.longitude <= -179.9 ? .land : .sea
        }
        func inlandSquare(at point: GeoPoint) -> Double? { nil }
        func forgetTiles() {}
    }

    // MARK: The viewport

    @Test func aViewOverTheLineIsUsableFromEitherSide() {
        for view in Self.views {
            #expect(view.viewport.isUsable, "\(view.name): \(view.viewport)")
            #expect(abs(view.viewport.width - Self.views[0].viewport.width) < 1e-12, "\(view.name) is as wide as any other")
            #expect(view.viewport.center.distance(to: view.centre) < 1, "\(view.name) is centred on \(view.viewport.center)")
        }
    }

    // MARK: Places, Sprout, trails: screen points

    @Test func bothSidesOfTheLineFallOnScreenWhereTheGroundIs() {
        for view in Self.views {
            let middle = view.viewport.screenPoint(for: view.centre, in: Self.size)
            #expect(abs(middle.x - Self.size.width / 2) < 0.5, "\(view.name): the centre is at \(middle)")
            let westAt = view.viewport.screenPoint(for: Self.west, in: Self.size)
            let eastAt = view.viewport.screenPoint(for: Self.east, in: Self.size)
            // 0.001 degrees apart, the east point to the right, both on screen.
            #expect(abs((eastAt.x - westAt.x) - Self.pointsPerMilliDegree) < 0.5, "\(view.name): west \(westAt), east \(eastAt)")
            #expect(CGRect(origin: .zero, size: Self.size).contains(westAt) && CGRect(origin: .zero, size: Self.size).contains(eastAt),
                    "\(view.name): west \(westAt), east \(eastAt)")
        }
    }

    @Test func aScreenPointReadsBackAsAPlaceOnTheWorld() {
        for view in Self.views {
            for spot in [Self.west, Self.east] {
                let at = view.viewport.screenPoint(for: spot, in: Self.size)
                let back = view.viewport.geo(at: at, in: Self.size)
                #expect(back.longitude >= -180 && back.longitude <= 180, "\(view.name): \(back)")
                #expect(back.distance(to: spot) < 1, "\(view.name): \(spot) read back as \(back)")
            }
            let corner = view.viewport.geo(at: CGPoint(x: Self.size.width, y: 0), in: Self.size)
            let first = view.viewport.geo(at: .zero, in: Self.size)
            #expect(abs(corner.longitude) <= 180 && abs(first.longitude) <= 180, "\(view.name): corners \(first), \(corner)")
        }
    }

    // MARK: The shore

    @Test func theGroundPastTheLineIsLandWhereTheShoreSaysSo() {
        let shore = LineIsland()
        for view in Self.views {
            let cells = MercatorHexGrid.cells(in: view.viewport)
            #expect(cells.count > 100, "\(view.name) draws \(cells.count) cells")
            let wet = cells.filter { NatureFogWater.isWater(MercatorHexGrid.centreGeo(of: $0), shore: shore, rivers: nil) }
            #expect(wet.isEmpty, "\(view.name): \(wet.count) of \(cells.count) cells drew as sea on an island")
        }
    }

    @Test func aCellNumberedPastTheEndOfTheWorldHasAPlaceOnIt() {
        let unit = WebMercator.unit(Self.east)
        for turn in [-1.0, 1.0] {
            let cell = MercatorHexGrid.cell(x: unit.x + turn, y: unit.y)
            let place = MercatorHexGrid.centreGeo(of: cell)
            #expect(abs(place.longitude) <= 180, "\(place)")
            #expect(place.distance(to: Self.east) < 40, "\(place)")
        }
    }

    // MARK: The fog

    /// The cells a view draws that show the map, with `lifted` lifted.
    private static func clearCells(in viewport: MapViewport, lifted: [HexCell]) -> [HexCell] {
        let clearing = NatureFogClearing(lifted: Set(lifted))
        return MercatorHexGrid.cells(in: viewport).filter(clearing.isClear)
    }

    @Test func groundUncoveredOnOneSideShowsInAViewFromEitherSide() {
        for (spot, name) in [(Self.west, "west"), (Self.east, "east")] {
            // As a fix there lifts them: numbered from that side's end of the world.
            let lifted = MercatorHexGrid.cells(around: spot, within: 60)
            #expect(lifted.count > 5)
            for view in Self.views {
                let clear = Self.clearCells(in: view.viewport, lifted: lifted)
                #expect(clear.count == lifted.count,
                        "ground uncovered \(name) of the line, view \(view.name): \(clear.count) clear cells of \(lifted.count)")
                // Each is within the circle, give or take the half cell between a cell and its twin; measured the short
                // way round, in Mercator.
                let middle = WebMercator.unit(spot), perMetre = WebMercator.unitsPerMetre(at: spot.latitude)
                for cell in clear {
                    let centre = MercatorHexGrid.centre(of: cell)
                    let across = (centre.x - middle.x) - (centre.x - middle.x).rounded(), down = centre.y - middle.y
                    let metres = (across * across + down * down).squareRoot() / perMetre
                    #expect(metres < 60 + MercatorHexGrid.groundRadius(at: spot.latitude) + 0.01,
                            "view \(view.name): clear cell \(cell) is \(metres) m from the fix \(name) of the line")
                }
            }
        }
    }

    @Test func aCircleLiftedOverTheLineIsWholeInAViewThatStopsAtIt() {
        // A fix 50 m west lifts 150 m round it: the east of the circle is stored under numbers past the world's end.
        let lifted = MercatorHexGrid.cells(around: Self.west, within: 150)
        let clearing = NatureFogClearing(lifted: Set(lifted))
        // 30 m east of the line, inside the circle, under the number the east end gives that ground.
        let spot = GeoPoint(Self.west.latitude, -179.9997)
        #expect(clearing.isClear(MercatorHexGrid.cell(containing: spot)))
        // And the other way: a fix east of the line, the ground 30 m west of it.
        let fromEast = NatureFogClearing(lifted: Set(MercatorHexGrid.cells(around: Self.east, within: 150)))
        #expect(fromEast.isClear(MercatorHexGrid.cell(containing: GeoPoint(Self.east.latitude, 179.9997))))
    }

    // MARK: Nothing else moves

    @Test func awayFromTheLineNothingChanges() {
        var generator = SystemRandomNumberGenerator()
        for place in WorldMapGeometryTests.places + [GeoPoint(-16.85, 179.9), GeoPoint(-16.85, -179.9), GeoPoint(66, 179.5)] {
            let viewport = MapViewport.around(place, heightMetres: Self.height, size: Self.size)
            #expect(viewport.minX >= 0 && viewport.minX + viewport.width <= 1)
            for _ in 0..<200 {
                let x = Double.random(in: -0.5...1.5, using: &generator), y = Double.random(in: 0...1, using: &generator)
                let plain = CGPoint(x: (x - viewport.minX) / viewport.width * Double(Self.size.width),
                                    y: (y - viewport.minY) / viewport.height * Double(Self.size.height))
                #expect(viewport.screenPoint(x: x, y: y, in: Self.size) == plain)
                let at = CGPoint(x: Double.random(in: 0...402, using: &generator), y: Double.random(in: 0...874, using: &generator))
                let there = WebMercator.geo(x: viewport.minX + Double(at.x / Self.size.width) * viewport.width,
                                            y: viewport.minY + Double(at.y / Self.size.height) * viewport.height)
                #expect(viewport.geo(at: at, in: Self.size) == there)
            }
            // The fog: a cell is clear exactly when it is lifted under its own number.
            let cells = MercatorHexGrid.cells(in: viewport)
            let lifted = Set(cells.filter { _ in Bool.random(using: &generator) })
            let clearing = NatureFogClearing(lifted: lifted)
            #expect(cells.allSatisfy { clearing.isClear($0) == lifted.contains($0) }, "\(place)")
            #expect(cells.allSatisfy { MercatorHexGrid.centreGeo(of: $0) == { let c = MercatorHexGrid.centre(of: $0); return WebMercator.geo(x: c.x, y: c.y) }($0) })
            let rect = MKMapRect(x: viewport.minX * MKMapSize.world.width, y: viewport.minY * MKMapSize.world.height,
                                 width: viewport.width * MKMapSize.world.width, height: viewport.height * MKMapSize.world.height)
            let again = AppleMapGeometry.viewport(of: rect)
            #expect(again.minX == rect.origin.x / MKMapSize.world.width && again.width == rect.size.width / MKMapSize.world.width)
        }
    }

    // MARK: The pieces of the fix

    @Test func aViewKnowsWhetherItCrossesTheLine() {
        for view in Self.views {
            #expect(view.viewport.crossesTheLine, "\(view.name)")
        }
        // MapKit's corners always give a view that starts on the world and runs past its end.
        for view in Self.views where view.name.hasSuffix("MapKit") {
            #expect(view.viewport.minX >= 0 && view.viewport.minX < 1 && view.viewport.minX + view.viewport.width > 1, "\(view.name)")
        }
        for place in WorldMapGeometryTests.places {
            let viewport = MapViewport.around(place, heightMetres: Self.height, size: Self.size)
            #expect(!viewport.crossesTheLine && viewport.turn(forX: 0.001) == 0 && viewport.turn(forX: 0.999) == 0)
        }
        // A whole-world view is never "over the line": there is no far side to bring round.
        #expect(!MapViewport(minX: -0.2, minY: 0, width: 1.4, height: 1).crossesTheLine)
    }

    @Test func twinsPairOffOneToOneAndOnlyByTheLine() {
        for spot in [Self.west, Self.east, GeoPoint(66, 179.9999), GeoPoint(66, -179.9999)] {
            for cell in MercatorHexGrid.cells(around: spot, within: 300) {
                let twin = MercatorHexGrid.twinAcrossTheLine(of: cell)
                #expect(twin != nil && twin != cell, "\(cell) by the line has a twin")
                #expect(twin.flatMap(MercatorHexGrid.twinAcrossTheLine) == cell, "\(cell)'s twin's twin is itself")
                if let twin {
                    let gap = MercatorHexGrid.centreGeo(of: cell).distance(to: MercatorHexGrid.centreGeo(of: twin))
                    #expect(gap <= MercatorHexGrid.groundRadius(at: spot.latitude) + 0.01, "\(cell) and its twin are \(gap) m apart")
                }
            }
        }
        // Ten kilometres from the line and everywhere else, no cell has one.
        for spot in WorldMapGeometryTests.places + [GeoPoint(-16.85, 179.9), GeoPoint(-16.85, -179.9), GeoPoint(0, 179.9), GeoPoint(0, -179.9)] {
            #expect(MercatorHexGrid.cells(around: spot, within: 300).allSatisfy { MercatorHexGrid.twinAcrossTheLine(of: $0) == nil }, "\(spot)")
        }
    }

    /// A short worn path or road running north through `point`, as the screens hold one.
    private static func piece(through point: GeoPoint) -> WorldRoadPiece {
        let unit = WebMercator.unit(point), reach = 100 * WebMercator.unitsPerMetre(at: point.latitude)
        return WorldRoadPiece(kind: .mainRoad, xs: [unit.x, unit.x], ys: [unit.y - reach, unit.y + reach],
                              minX: unit.x, minY: unit.y - reach, maxX: unit.x, maxY: unit.y + reach)
    }

    @Test func aWornPathOnTheFarSideIsDrawnWhereTheViewShowsIt() {
        for view in Self.views {
            let projection = WorldRoadPainter.Projection.home(view.viewport, in: Self.size)
            for spot in [Self.west, Self.east] {
                let piece = Self.piece(through: spot), at = view.viewport.screenPoint(for: spot, in: Self.size)
                let drawnX = (piece.xs[0] + projection.shift(piece) - projection.originX) * projection.scale
                #expect(abs(drawnX - at.x) < 0.5 && at.x > 0 && at.x < Self.size.width,
                        "\(view.name): the path through \(spot) is drawn at x \(drawnX), its ground is at \(at)")
                let box = WorldRoadPainter.path([piece], size: Self.size, projection: projection).cgPath.boundingBoxOfPath
                #expect(abs(box.midX - at.x) < 0.5 && abs(box.midY - at.y) < 0.5, "\(view.name): the path through \(spot) is at \(box)")
            }
        }
        // Anywhere else no piece is shifted, whatever its place.
        for place in WorldMapGeometryTests.places {
            let viewport = MapViewport.around(place, heightMetres: Self.height, size: Self.size)
            let projection = WorldRoadPainter.Projection.home(viewport, in: Self.size)
            #expect(projection.originX == viewport.minX && projection.originY == viewport.minY)
            #expect([Self.west, Self.east, place].allSatisfy { projection.shift(Self.piece(through: $0)) == 0 })
        }
    }
}
