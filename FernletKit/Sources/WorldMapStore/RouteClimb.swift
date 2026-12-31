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

    /// The rises and drops of smoothed heights taken one at a time: ``measure(_:)``'s own pass, as a value that can stop
    /// and go on.
    nonisolated struct Legs: Sendable, Equatable {
        /// The lowest and highest height since the last turn; nil before the first height.
        private var low: Double?
        private var high: Double?
        /// The rises and drops that are over.
        private var up = 0.0
        private var down = 0.0
        /// Which way the line goes since its last turn; nil until it has gone ``RouteClimb/threshold`` either way.
        private var rising: Bool?

        /// Takes the next smoothed height.
        mutating func take(_ height: Double) {
            let floor = min(low ?? height, height)
            let top = max(high ?? height, height)
            low = floor
            high = top
            if rising != true, height - floor >= RouteClimb.threshold {
                if rising == false { down += top - floor }
                rising = true
                high = height
            } else if rising != false, top - height >= RouteClimb.threshold {
                if rising == true { up += top - floor }
                rising = false
                low = height
            }
        }

        /// The metres climbed and gone down so far, the rise or drop still under way counted as far as it has gone.
        var sum: (up: Double, down: Double) {
            let open = (high ?? 0) - (low ?? 0)
            return (up + (rising == true ? open : 0), down + (rising == false ? open : 0))
        }
    }

    /// A line's climb counted as its heights come, one at a time (hike Live Activity step 1, 2026-12-30): what
    /// ``measure(_:)`` would say of the heights so far (``total``), and the part of it that later heights can no longer
    /// take back (``settled``), for a number shown live that never goes down.
    ///
    /// A smoothed height is the mean of its two neighbours on each side, so it is final once two later heights are
    /// known; ``settled`` counts only those, and ``total`` adds the last two as ``measure(_:)`` smooths a line's end.
    /// Bounded (Power of 10): ``add(_:)`` is constant work, and the tally holds the last ``RouteClimb/window`` (5)
    /// heights and seven numbers however long the line is (a line stops at `WorldRouteCodec.maxPoints`, 50,000).
    public nonisolated struct Tally: Sendable, Equatable {
        /// How many heights were added, with or without a value.
        public private(set) var count = 0
        /// How many of them had a value.
        public private(set) var known = 0
        /// The last known heights, oldest first; at most ``RouteClimb/window``.
        private var recent: [Double] = []
        /// The pass over the smoothed heights that are final.
        private var legs = Legs()

        /// An empty tally.
        public init() {}

        /// Adds the next point's height, nil (or not a number) for a point without one.
        public mutating func add(_ altitude: Double?) {
            count += 1
            guard let altitude, altitude.isFinite else { return }
            known += 1
            recent.append(altitude)
            if recent.count > RouteClimb.window { recent.removeFirst() }
            // The height two back now has both its later neighbours: its smoothed value is final.
            guard known > RouteClimb.reach else { return }
            legs.take(Self.mean(recent))
        }

        /// The climb and descent over the heights whose smoothed value is final; nil under ``measure(_:)``'s rule (fewer
        /// than two known heights, or fewer than half of the points with one). Neither number ever goes down as heights
        /// are added.
        public var settled: (up: Double, down: Double)? {
            guard isMeasurable else { return nil }
            return legs.sum
        }

        /// What ``measure(_:)`` returns for every height added so far.
        public var total: (up: Double, down: Double)? {
            guard isMeasurable else { return nil }
            var all = legs
            // The line's last two heights, smoothed over the neighbours there are, as `smoothed(_:)` does at an end.
            let open = min(known, RouteClimb.reach)
            for back in stride(from: open, through: 1, by: -1) {
                all.take(Self.mean(recent.suffix(back + RouteClimb.reach)))
            }
            return all.sum
        }

        /// ``measure(_:)``'s own rule for saying anything.
        private var isMeasurable: Bool { known >= 2 && known * 2 >= count }

        /// The mean of `heights`, added in order as `smoothed(_:)` adds them.
        private static func mean(_ heights: some Collection<Double>) -> Double {
            heights.reduce(0, +) / Double(max(heights.count, 1))
        }
    }

    /// How many neighbours on each side one smoothed height is the mean of.
    static let reach = window / 2
}
