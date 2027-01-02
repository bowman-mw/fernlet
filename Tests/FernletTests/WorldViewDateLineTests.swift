import CoreGraphics
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// The world view at the 180-degree line (Taveuni in Fiji sits on it): a hex there has two numbers, one a turn of
/// the world from the other, and the view asks for one from the west and the other from the east. Ground uncovered
/// on either side of the line must never draw as fog, whichever side the view is centred on.
@MainActor
struct WorldViewDateLineTests {
    private static let phone = CGSize(width: 402, height: 874)
    private static let taveuni = GeoPoint(-16.85, 180)

    /// Where the views are centred: west of the line, on it, and east of it.
    private static let centres = [GeoPoint(-16.85, 179.98), GeoPoint(-16.85, 180), GeoPoint(-16.85, -179.98)]

    /// A camera drawing `detail`'s hexes, centred on `centre`.
    private static func camera(_ detail: AtlasZoomDetail, centre: GeoPoint) -> WorldViewCamera {
        var camera = WorldViewCamera(level: detail.level, centre: centre, size: phone)
        camera.setZoom(detail.zoom)
        camera.centre(on: centre)
        return camera
    }

    /// The Mercator `y` of the middle of the hex row through Taveuni, so a walk along it stays in one row.
    private static func rowY(_ grid: WorldViewHexGrid) -> Double {
        1.5 * grid.radius * Double(grid.cell(containing: taveuni).r)
    }

    /// A walk along Taveuni's row from `from` to `to` hexes east of the line (negative is west), a point every eighth
    /// of a hex: its Mercator points, each `x` in `0..<1`, and the fog cells under them.
    private static func walk(_ grid: WorldViewHexGrid, from: Double, to: Double) -> (points: [Double], fog: [HexCell], y: Double) {
        let across = 3.0.squareRoot() * grid.radius, y = rowY(grid)
        let steps = Int(((to - from) * 8).rounded())
        let points = (0...max(steps, 1)).map { WorldViewCamera.wrap((from + Double($0) / 8) * across) }
        return (points, points.map { MercatorHexGrid.cell(x: $0, y: y) }, y)
    }

    /// The number the view gives the hex it draws under the Mercator point (`x`, `y`): that of the drawn hex whose
    /// centre is nearest the point's copy on screen, read from the camera's own list (`drawn`).
    private static func drawnNumber(x: Double, y: Double, camera: WorldViewCamera, drawn: [WorldViewVisibleHex]) -> HexCell? {
        let view = camera.viewport, middle = view.minX + view.width / 2
        let drawnX = middle + WorldViewCamera.wrappedDelta(x - middle)
        return drawn.min { lhs, rhs in
            let left = (lhs.x - drawnX) * (lhs.x - drawnX) + (lhs.y - y) * (lhs.y - y)
            let right = (rhs.x - drawnX) * (rhs.x - drawnX) + (rhs.y - y) * (rhs.y - y)
            return left < right
        }?.cell
    }

    /// How many of the walk's points stand on a hex drawn as fog, over every detail and every centre.
    private static func foggedPoints(from: Double, to: Double) -> [String] {
        var fogged: [String] = []
        for detail in AtlasZoomDetail.all {
            let grid = detail.hexGrid, walk = walk(grid, from: from, to: to), across = 3.0.squareRoot() * grid.radius
            let found = grid.uncovered(by: walk.fog)
            for centre in centres {
                let camera = camera(detail, centre: centre), drawn = camera.visibleHexes()
                // The view's hexes a turn away lie up to half a hex off, so the walk's far ends are left out.
                for x in walk.points where min(x, 1 - x) <= 2 * across {
                    guard let number = drawnNumber(x: x, y: walk.y, camera: camera, drawn: drawn) else { continue }
                    if !found.contains(number) { fogged.append("detail \(detail.halfSteps), centre \(centre.longitude), x \(x)") }
                }
            }
        }
        return fogged
    }

    /// A walk that comes from the west and stops just short of the line leaves no fog on it, seen from either side.
    @Test func groundWestOfTheLineIsUncoveredFromBothSides() {
        let fogged = Self.foggedPoints(from: -3, to: -0.01)
        #expect(fogged.isEmpty, "\(fogged.prefix(6))")
    }

    /// A walk that starts just east of the line and goes east leaves no fog on it, seen from either side.
    @Test func groundEastOfTheLineIsUncoveredFromBothSides() {
        let fogged = Self.foggedPoints(from: 0.01, to: 3)
        #expect(fogged.isEmpty, "\(fogged.prefix(6))")
    }

    /// A walk that crosses the line is uncovered without a break, so a road crossed there is not cut (the roads are
    /// clipped to the uncovered hexes).
    @Test func aWalkAcrossTheLineHasNoBreak() {
        let fogged = Self.foggedPoints(from: -3, to: 3)
        #expect(fogged.isEmpty, "\(fogged.prefix(6))")
    }

    /// A fog cell whose own centre lies just past either end of the world uncovers the hex on the line, not one a
    /// turn away that the view never asks for.
    @Test func aFogCellPastTheEndOfTheWorldIsReadATurnBack() {
        for detail in AtlasZoomDetail.all {
            let grid = detail.hexGrid, y = Self.rowY(grid)
            let across = 3.0.squareRoot() * grid.radius
            let east = MercatorHexGrid.cell(x: 1 + MercatorHexGrid.radius, y: y)
            let west = MercatorHexGrid.cell(x: -MercatorHexGrid.radius, y: y)
            #expect(grid.uncovered(by: [east]).contains { abs(grid.centre(of: $0).x) <= across }, "detail \(detail.halfSteps)")
            #expect(grid.uncovered(by: [west]).contains { abs(grid.centre(of: $0).x - 1) <= across }, "detail \(detail.halfSteps)")
        }
    }

    /// Away from the line nothing changes: a fog cell uncovers only the hex that holds it.
    @Test func awayFromTheLineAFogCellUncoversOneHex() {
        let places = [GeoPoint(45.52, -122.68), GeoPoint(48.8566, 2.3522), GeoPoint(-33.87, 151.21), GeoPoint(-16.85, 170),
                      GeoPoint(-16.85, -170), GeoPoint(66, -169), GeoPoint(0, 0)]
        for detail in AtlasZoomDetail.all where detail.level >= .country {
            let grid = detail.hexGrid
            for place in places {
                let fog = MercatorHexGrid.cell(containing: place), centre = MercatorHexGrid.centre(of: fog)
                #expect(grid.uncovered(by: [fog]) == [grid.cell(x: centre.x, y: centre.y)], "detail \(detail.halfSteps), \(place.longitude)")
            }
        }
    }

    /// By the line a fog cell uncovers its hex under each number the view can ask for: at most four, all in its own
    /// row and within a hex and a half of the line, so nothing farther off changes.
    @Test func byTheLineAFogCellUncoversOnlyTheHexesOnIt() {
        for detail in AtlasZoomDetail.all {
            let grid = detail.hexGrid, across = 3.0.squareRoot() * grid.radius, y = Self.rowY(grid)
            for step in -8...8 {
                let fog = MercatorHexGrid.cell(x: WorldViewCamera.wrap(Double(step) / 8 * across), y: y)
                let found = grid.uncovered(by: [fog])
                #expect((1...4).contains(found.count), "detail \(detail.halfSteps)")
                for hex in found {
                    let x = grid.centre(of: hex).x
                    #expect(min(abs(x), abs(x - 1)) <= 1.5 * across && hex.r == grid.cell(x: 0.5, y: y).r, "detail \(detail.halfSteps), step \(step)")
                }
            }
        }
    }
}
