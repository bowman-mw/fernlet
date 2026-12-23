import Foundation

/// What a recorded line looks like in words (watch plan step 6, 2026-12-19), for a screen to say to someone who can't see
/// the picture of it: whether it came back to its start, and which way it set off. It holds no display strings and names
/// no place. Pure.
public nonisolated struct RouteShape: Equatable, Sendable {
    /// How a line ends.
    public enum Form: Equatable, Sendable {
        /// Back near where it started (round a block, or out and back).
        case loop
        /// Somewhere else, `endDistance` metres from the start in a straight line.
        case oneWay(endDistance: Double)
    }

    /// The farthest a loop's end may be from its start, in metres, on a short line.
    public static let loopReach = 50.0
    /// The same, as a share of a long line's length.
    public static let loopShare = 0.05
    /// The share of the line its first heading is read over, and the least of it, in metres.
    static let headingShare = 0.05
    static let headingReach = 50.0
    /// The least straight-line distance a heading may be read over, in metres (a start that circles back goes no way).
    static let minimumHeadingStep = 10.0

    /// Whether the line came back or ended elsewhere.
    public var form: Form
    /// Which way it set off; nil when its first stretch came straight back to the start.
    public var firstHeading: CompassPoint?

    /// A shape of `form` that set off towards `firstHeading`.
    public init(form: Form, firstHeading: CompassPoint?) {
        self.form = form
        self.firstHeading = firstHeading
    }

    /// The shape of `points`; nil for a line shorter than ``headingReach`` (its ends are always near each other, so it
    /// says nothing), with a point that isn't valid, or across the antimeridian.
    public static func describe(_ points: [RoutePoint]) -> RouteShape? {
        guard points.count >= 2, points.count <= Polyline.maxPoints, points.allSatisfy({ $0.point.isValid }),
              !RouteFrame.crossesAntimeridian(points) else { return nil }
        let line = Polyline(points.map(\.point))
        guard line.length >= headingReach, let first = line.points.first, let last = line.points.last,
              let early = line.point(at: max(headingReach, line.length * headingShare)) else { return nil }
        let apart = first.distance(to: last)
        let form: Form = apart <= max(loopReach, line.length * loopShare) ? .loop : .oneWay(endDistance: apart)
        return RouteShape(form: form, firstHeading: heading(from: first, to: early))
    }

    /// The compass point nearest the bearing from `start` to `point` (45° sectors centred on north, north-east, …); nil
    /// when they are too near each other for a bearing to mean anything.
    static func heading(from start: GeoPoint, to point: GeoPoint) -> CompassPoint? {
        let step = point.metres(from: start)
        guard (step.east * step.east + step.north * step.north).squareRoot() >= minimumHeadingStep else { return nil }
        let degrees = atan2(step.east, step.north) * 180 / .pi
        let sectors = CompassPoint.allCases
        let sector = Int(((degrees + 360 + 22.5) / 45).rounded(.down)) % sectors.count
        return sectors.indices.contains(sector) ? sectors[sector] : nil
    }
}
