import Foundation

/// Whether the person stands on high ground, so Home may zoom out farther, as at an airport (the owner, 2026-12-31: "Being
/// up higher shouldn't unlock more tiles. It should [just allow] for a further zoom out, like the airport").
///
/// High ground is ``enter`` metres above the average ground within ``groundRadius``. It stays high ground until the person is
/// less than ``leave`` metres above it, so a height that wobbles near the line does not flick the map in and out. The gap
/// is the worst accuracy a height may have (``worstVerticalAccuracy``).
///
/// **A reading that can't tell changes nothing** while the person is within ``holdRadius`` of the last one that could: no
/// height, one its phone is not sure enough of, or no average, which is so wherever no land file covers the circle
/// (``WorldHeightField/meanHeight(around:radius:)``; the overview is too coarse for it). Farther than that it is not
/// high ground. So with no land file nothing is.
///
/// Pure numbers, held in memory alone. It decides how far a map may zoom and nothing else: the fog never reads it.
public nonisolated struct HighGround: Equatable, Sendable {
    /// How far above the average ground high ground begins, in metres.
    public static let enter = 60.0
    /// How far above the average ground it ends, in metres.
    public static let leave = enter - worstVerticalAccuracy
    /// How far round the person the ground is averaged, in metres.
    public static let groundRadius = 1_000.0
    /// The worst vertical accuracy a height may have and still count, in metres.
    public static let worstVerticalAccuracy = 20.0
    /// How far from the last reading that could tell one that can't still changes nothing, in metres.
    public static let holdRadius = 300.0

    /// Whether the person stands on high ground.
    public private(set) var isHigh = false
    /// Where the last reading that could tell was.
    private var knownAt: GeoPoint?

    /// Nothing read yet: not high ground.
    public init() {}

    /// Takes a reading at `point`, `altitude` metres above the sea and known to `verticalAccuracy`, over ground that
    /// averages `meanGround`.
    public mutating func read(at point: GeoPoint, altitude: Double?, verticalAccuracy: Double?, meanGround: Double?) {
        guard point.isValid else { return }
        guard let altitude = Self.trusted(altitude: altitude, verticalAccuracy: verticalAccuracy), let meanGround, meanGround.isFinite else {
            if let knownAt, knownAt.distance(to: point) <= Self.holdRadius { return }
            self = HighGround()
            return
        }
        isHigh = altitude - meanGround >= (isHigh ? Self.leave : Self.enter)
        knownAt = point
    }

    /// `altitude` when it is known well enough to count, else nil. An accuracy of 0 or less is CoreLocation's "no height".
    public static func trusted(altitude: Double?, verticalAccuracy: Double?) -> Double? {
        guard let altitude, altitude.isFinite, let verticalAccuracy, verticalAccuracy > 0,
              verticalAccuracy <= worstVerticalAccuracy else { return nil }
        return altitude
    }
}
