import Foundation

/// The map view that shows a whole recorded line (watch plan step 6, 2026-12-19): the line with a margin round it, shaped
/// to the picture it is drawn in. Pure; a screen hands the answer to the map as any other ``MapViewport``.
public nonisolated enum RouteFrame {
    /// The margin on each side, as a share of the line's own width and height.
    public static let padding = 0.12
    /// The least ground the picture's shorter side shows, in metres, so a short line isn't blown up to fill it.
    public static let minimumSpan = 200.0

    /// The viewport round `points` for a picture `aspect` times as wide as it is tall; nil for an empty line, one with a
    /// point that isn't valid or that crosses the antimeridian (``crossesAntimeridian(_:)``), or an aspect that is no shape.
    public static func viewport(around points: [RoutePoint], aspect: Double) -> MapViewport? {
        guard aspect.isFinite, aspect > 0, let first = points.first,
              points.allSatisfy({ $0.point.isValid }), !crossesAntimeridian(points) else { return nil }
        let start = WebMercator.unit(first.point)
        var minX = start.x, maxX = start.x, minY = start.y, maxY = start.y
        for point in points {
            let unit = WebMercator.unit(point.point)
            minX = min(minX, unit.x)
            maxX = max(maxX, unit.x)
            minY = min(minY, unit.y)
            maxY = max(maxY, unit.y)
        }
        let midX = (minX + maxX) / 2, midY = (minY + maxY) / 2
        let least = minimumSpan * WebMercator.unitsPerMetre(at: WebMercator.geo(x: midX, y: midY).latitude)
        var width = max((maxX - minX) * (1 + 2 * padding), least)
        var height = max((maxY - minY) * (1 + 2 * padding), least)
        // Only ever widened to the picture's shape, so the whole line stays in view.
        if width < height * aspect { width = height * aspect } else { height = width / aspect }
        let viewport = MapViewport(minX: midX - width / 2, minY: midY - height / 2, width: width, height: height)
        return viewport.isUsable ? viewport : nil
    }

    /// Whether a line's longitudes lie more than half the world apart: it crosses the antimeridian, where plain
    /// longitudes jump from one edge of the map to the other.
    static func crossesAntimeridian(_ points: [RoutePoint]) -> Bool {
        guard let first = points.first else { return false }
        var west = first.point.longitude, east = west
        for point in points {
            west = min(west, point.point.longitude)
            east = max(east, point.point.longitude)
        }
        return east - west > 180
    }
}
