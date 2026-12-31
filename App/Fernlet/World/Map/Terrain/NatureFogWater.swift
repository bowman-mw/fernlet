import Foundation
import WorldMapStore

/// Which hexes of Home's map are water (owner, 2026-12-30, page "Rivers on Home's map", picks 1 and 2).
///
/// The shore keeps lakes and rivers in squares of about 150 m, and a hex is about 35 m across. Asked by its middle alone, a
/// hex drew those squares as they are: a lake with square steps, and a river narrower than a square as loose blocks.
/// - **Lakes:** the four squares nearest a hex are weighed together, so a corner is rounded. The shore is no more exact.
/// - **Rivers:** where a region is downloaded, a hex is water along the river's own line, as wide as the river and at
///   least one hex, so the line never breaks; and the loose squares of a narrow river go. Elsewhere there is no line to
///   follow, and a river stays as the shore has it.
///
/// The sea's coast, which is finer, is left as it is. Only the picture asks: the passport reads the shore itself, so a
/// stamp never changes with this.
nonisolated enum NatureFogWater {
    /// From a hex's middle to its side, in Mercator units. A river's line passes over a hex without coming this near its
    /// middle only by clipping a corner, and the two hexes either side of that corner touch, so the river stays joined.
    static let reach = MercatorHexGrid.radius * 3.0.squareRoot() / 2
    /// A river this wide or wider, in metres, shows whole on the shore's squares, which stay.
    static let wideRiver = 150.0
    /// How far from a listed lake a square is still the lake's, in metres.
    static let lakeMargin = 110.0

    /// Whether the hex centred at `point` is water.
    static func isWater(_ point: GeoPoint, shore: any WorldShoreReading, rivers: WorldDrawnRivers?) -> Bool {
        let surface = shore.surface(at: point)
        guard surface != .sea else { return true }
        let side = shore.inlandSquare(at: point)
        let isLake = side.flatMap { rounded(point, side: $0, isInland: surface == .inland, shore: shore) } ?? (surface == .inland)
        guard let rivers, let river = rivers.nearest(to: point) else { return isLake }
        if river.distance <= max(river.halfWidth, reach) { return true }
        guard isLake, let side else { return isLake }
        return !isLooseSquare(point, side: side, river: river, shore: shore, rivers: rivers)
    }

    /// Whether `point` is in a lake whose corners are rounded: the four squares nearest it, each weighed by how near it
    /// is, are at least half water. Nil beside the sea, which keeps its own finer coast. `isInland` is what `point`'s own square
    /// is: where that one outweighs the other three together, it alone answers, which spares most hexes the reading.
    private static func rounded(_ point: GeoPoint, side: Double, isInland: Bool, shore: any WorldShoreReading) -> Bool? {
        let row = point.latitude / side - 0.5, column = point.longitude / side - 0.5
        let south = row.rounded(.down), west = column.rounded(.down)
        let north = row - south, east = column - west
        guard max(north, 1 - north) * max(east, 1 - east) <= 0.5 else { return isInland }
        let corners = [(0.0, 0.0, (1 - north) * (1 - east)), (0, 1, (1 - north) * east), (1, 0, north * (1 - east)), (1, 1, north * east)]
        var water = 0.0
        for (up, along, weight) in corners {
            let middle = GeoPoint((south + up + 0.5) * side, (west + along + 0.5) * side)
            guard middle.isValid else { return nil }
            switch shore.surface(at: middle) {
            case .sea: return nil
            case .inland: water += weight
            case .land: break
            }
        }
        return water >= 0.5
    }

    /// Whether the shore's water at `point` is only a narrow river's own square, which its line now draws: near the river,
    /// by no listed lake, and in no block of two squares by two.
    private static func isLooseSquare(_ point: GeoPoint, side: Double, river: WorldDrawnRivers.Near, shore: any WorldShoreReading,
                                      rivers: WorldDrawnRivers) -> Bool {
        let metre = WebMercator.unitsPerMetre(at: point.latitude)
        guard river.halfWidth < wideRiver / 2 * metre, river.toBank < WorldDrawnRivers.sight * metre,
              !rivers.isByLake(point, within: lakeMargin) else { return false }
        let isWet = { (up: Double, along: Double) in
            shore.surface(at: GeoPoint(point.latitude + up * side, point.longitude + along * side)) != .land
        }
        for up in [-1.0, 1] {
            for along in [-1.0, 1] where isWet(up, 0) && isWet(0, along) && isWet(up, along) { return false }
        }
        return true
    }
}
