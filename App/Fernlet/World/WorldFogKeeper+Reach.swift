import Foundation
import WorldMapStore

/// Seeing farther from high ground (heights build plan, section 7, the owner's picks 7 to 9, 2026-12-28; `FogReach` holds
/// the rule and its numbers).
///
/// **The fog's one exception.** Which cells clear must not hang on what was downloaded, with this one exception (pick 7):
/// the fog keeper may read a `WorldHeightField`, so heights and nothing else. `FogReachBoundaryTests` holds both halves.
///
/// Only readings that lift the walked circle are asked about: a drive's lane, and anything faster than a car, stay as they
/// were. Every reach is worked out and dropped; what is kept is the cells, as ever, on this iPhone alone.
extension WorldFogKeeper {
    /// The heights the reach is worked out from: none with ``WorldFogReachFeature`` off, in a decoy, or with no land file in
    /// use. Land files are held in memory once opened, so a phone locked again still has them.
    private var groundHeights: WorldHeightField? {
        guard WorldFogReachFeature.isOn, !isDecoy else { return nil }
        return atlas.fogHeights
    }

    /// How far the walked circle of `fix` reaches, in metres: ``liftRadius`` inside an airport's grounds and wherever
    /// `FogReach` can't tell.
    func reach(of fix: WorldFix) -> Double {
        guard !fix.atAirport, let heights = groundHeights else { return Self.liftRadius }
        return Self.reach(at: fix.point, altitude: fix.altitude, verticalAccuracy: fix.verticalAccuracy, over: heights)
    }

    /// How far each point of a line from the Apple Watch reaches, by its place in `points` (pick 9); empty when every point
    /// reaches ``liftRadius``. The watch keeps a height only when it is good to `RouteLineRules.maxVerticalAccuracy`, which is
    /// stricter than the iPhone's own guard, and sends no accuracy with it, so that bound stands for it here: a small rise the
    /// iPhone was surer of may count there and not here, never the other way round. Bounded by the codec's own bound.
    func reaches(ofReceived points: [RoutePoint], isAtAirport: (GeoPoint) -> Bool) -> [Double] {
        guard let heights = groundHeights else { return [] }
        return points.prefix(WorldRouteCodec.maxPoints).map { point in
            let reach = Self.reach(at: point.point, altitude: point.altitude,
                                   verticalAccuracy: RouteLineRules.maxVerticalAccuracy, over: heights)
            return reach > Self.liftRadius && isAtAirport(point.point) ? Self.liftRadius : reach
        }
    }

    /// `FogReach`'s answer at `point`. The ground is averaged only for a height that counts.
    private static func reach(at point: GeoPoint, altitude: Double?, verticalAccuracy: Double?, over heights: WorldHeightField) -> Double {
        guard FogReach.trusted(altitude: altitude, verticalAccuracy: verticalAccuracy) != nil else { return liftRadius }
        return FogReach.metres(altitude: altitude, verticalAccuracy: verticalAccuracy,
                               meanGround: heights.meanHeight(around: point, radius: FogReach.groundRadius))
    }

    /// The cells a walked circle of `reach` metres round `point` lifts. The usual circle is asked for as it always was; a
    /// wider one takes the grid's wide query, since the narrow one stops at 11 rings, short of 150 m in the far north.
    static func circle(around point: GeoPoint, reach: Double) -> [HexCell] {
        guard reach > liftRadius else { return MercatorHexGrid.cells(around: point, within: liftRadius) }
        return MercatorHexGrid.disc(around: point, radius: min(reach, FogReach.most))
    }
}
