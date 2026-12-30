import Foundation

/// How far the fog clears round a person on foot who stands above the ground around them (heights build plan, section 7;
/// the owner's picks 7 to 9, 2026-12-28): ``usual`` metres, and a metre more for each metre they are higher than the
/// average ground within ``groundRadius``, up to ``most``.
///
/// **Level ground stays level** (the owner, 2026-12-29): a rise counts only once it is more than the height's own accuracy
/// and ``margin`` together, so a height that reads a little high, or a small swell, clears no more than ``usual``. Past that
/// the whole rise counts.
///
/// **Any doubt gives ``usual``**: no height, one its phone or watch is not sure enough of (``worstVerticalAccuracy``), or
/// no average, which is so wherever no land file covers the whole circle (``WorldHeightField/meanHeight(around:radius:)``;
/// the overview is too coarse for it). So a phone with no land files clears exactly what it did before heights.
///
/// Pure numbers: the app's fog keeper decides which readings are asked about. The numbers are the plan's first values, to be
/// checked on a real hill (step 14).
public nonisolated enum FogReach {
    /// The reach on level ground and wherever the rule can't tell, in metres: the walked circle as it has always been.
    public static let usual = 50.0
    /// The furthest reach, in metres.
    public static let most = 150.0
    /// Metres of reach for each metre above the average ground.
    public static let perMetreAbove = 1.0
    /// How far round the person the ground is averaged, in metres.
    public static let groundRadius = 1_000.0
    /// The worst vertical accuracy a height may have and still count, in metres (pick 8).
    public static let worstVerticalAccuracy = 20.0

    /// How far a rise must pass the height's own accuracy to count, in metres: half a step of the land file's 10 m heights.
    public static let margin = 5.0

    /// The reach in metres for a person at `altitude` above sea level, known to `verticalAccuracy`, over ground that
    /// averages `meanGround`: never under ``usual``, never over ``most``.
    public static func metres(altitude: Double?, verticalAccuracy: Double?, meanGround: Double?) -> Double {
        guard let altitude = trusted(altitude: altitude, verticalAccuracy: verticalAccuracy), let verticalAccuracy,
              let meanGround, meanGround.isFinite else { return usual }
        let rise = altitude - meanGround
        guard rise > verticalAccuracy + margin else { return usual }
        return min(max(usual + rise * perMetreAbove, usual), most)
    }

    /// `altitude` when it is known well enough to count, else nil. An accuracy of 0 or less is CoreLocation's "no height".
    public static func trusted(altitude: Double?, verticalAccuracy: Double?) -> Double? {
        guard let altitude, altitude.isFinite, let verticalAccuracy, verticalAccuracy > 0,
              verticalAccuracy <= worstVerticalAccuracy else { return nil }
        return altitude
    }
}
