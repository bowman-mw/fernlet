import Foundation

/// How far a recorded line climbs and drops, from its points' heights (watch plan step 6, 2026-12-19).
///
/// A phone's height wavers by a few metres while nobody climbs, so adding up every rise would find a hill on a flat
/// road. The heights are smoothed first (a moving mean over ``window`` of them), and a rise or a drop counts only once
/// it reaches ``threshold`` metres from the last turn; from there it counts whole, so a steady hill loses nothing.
/// Pure, and one pass over the heights.
public nonisolated enum RouteClimb {
    /// The least rise or drop that counts, in metres.
    public static let threshold = 3.0
    /// How many neighbouring heights one smoothed height is the mean of (fewer at the two ends).
    static let window = 5

    /// The metres climbed and gone down along `altitudes`, one entry per point of the line, nil for a point without a
    /// height; nil when fewer than half of the points have one, or fewer than two do.
    public static func measure(_ altitudes: [Double?]) -> (up: Double, down: Double)? {
        let known = altitudes.compactMap { $0 }.filter(\.isFinite)
        guard known.count >= 2, known.count * 2 >= altitudes.count else { return nil }
        let heights = smoothed(known)
        guard var low = heights.first, var high = heights.first else { return nil }
        var up = 0.0, down = 0.0
        // Which way the line goes since its last turn; nil until it has gone ``threshold`` either way.
        var rising: Bool?
        for height in heights {
            low = min(low, height)
            high = max(high, height)
            if rising != true, height - low >= threshold {
                // The drop before this turn is over: it counts whole.
                if rising == false { down += high - low }
                rising = true
                high = height
            } else if rising != false, high - height >= threshold {
                if rising == true { up += high - low }
                rising = false
                low = height
            }
        }
        if rising == true { up += high - low }
        if rising == false { down += high - low }
        return (up, down)
    }

    /// `heights` as moving means over ``window`` of them, centred, with only the neighbours there are at the ends.
    static func smoothed(_ heights: [Double]) -> [Double] {
        let reach = window / 2
        return heights.indices.map { index in
            let near = heights[max(0, index - reach)...min(heights.count - 1, index + reach)]
            return near.reduce(0, +) / Double(near.count)
        }
    }
}
