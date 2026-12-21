// LiftHeartRateEasing.swift
// FernletDomainModel
//
// When a heart rate that stays high during lifting says to take it easier (watch plan step 5, D3).

import Foundation

/// Follows the heart rate through a guided lifting session and says when to ease off.
///
/// Easing only. It can suggest a longer rest or less weight and mark the lift, so it does not step up next time
/// and a miss today is not counted; it never makes anything harder and never touches the maximum heart rate.
/// Two signs in one session are needed, because one hard set is what lifting is.
public nonisolated struct LiftHeartRateEasing: Equatable, Sendable {
    /// The share of the maximum that counts as high in a set.
    public static let highShare = 0.9
    /// How long a set must stay there, in seconds.
    public static let highSeconds: TimeInterval = 30
    /// The share of the maximum still too high when a rest ends.
    public static let restShare = 0.8
    /// Signs in one session before anything is said.
    public static let signsNeeded = 2
    /// The longest gap between readings that still counts as staying high, in seconds.
    public static let maxGap: TimeInterval = 10

    /// The lifts a sign was seen in, in order, each once.
    public private(set) var liftsSeen: [String] = []
    /// Signs so far.
    public private(set) var signs = 0
    private var highSince: Date?
    private var lastReading: (bpm: Int, at: Date)?
    private var countedThisSet = false

    public init() {}

    /// Whether the session has shown enough to suggest easing off.
    public var suggestsEasing: Bool { signs >= Self.signsNeeded }

    /// The lifts to mark (``ExerciseResult/hrHot``): none until easing is suggested.
    public var hotLifts: [String] { suggestsEasing ? liftsSeen : [] }

    /// The two heart rates the rules compare with: ``highShare`` and ``restShare`` of the maximum. The Apple Watch is
    /// given these two numbers, never the maximum itself (owner, 2026-12-20, pick A).
    public struct Lines: Equatable, Sendable {
        /// The heart rate that counts as high in a set, in beats per minute.
        public let high: Double
        /// The heart rate still too high when a rest ends, in beats per minute.
        public let restHigh: Double

        /// The lines for `maximum`.
        public init(maximum: Double) {
            high = LiftHeartRateEasing.highShare * maximum
            restHigh = LiftHeartRateEasing.restShare * maximum
        }

        /// Lines given as whole beats per minute, as the watch receives them.
        public init(high: Int, restHigh: Int) {
            self.high = Double(high)
            self.restHigh = Double(restHigh)
        }

        /// ``high`` as the lowest whole heart rate that reaches it: for a whole reading, at or above one is at or
        /// above the other, so the watch, given this, judges exactly as the iPhone does.
        public var wholeHigh: Int { Int(high.rounded(.up)) }
        /// ``restHigh`` the same way.
        public var wholeRestHigh: Int { Int(restHigh.rounded(.up)) }
    }

    /// A reading during a set of `lift`.
    public mutating func reading(_ bpm: Int, at date: Date, maximum: Double, inSetOf lift: String) {
        guard maximum > 0 else {
            _ = note(bpm, at: date)
            return
        }
        reading(bpm, at: date, lines: Lines(maximum: maximum), inSetOf: lift)
    }

    /// A reading during a set of `lift`, judged against `lines`.
    public mutating func reading(_ bpm: Int, at date: Date, lines: Lines, inSetOf lift: String) {
        guard note(bpm, at: date), lines.high > 0 else { return }
        guard Double(bpm) >= lines.high else {
            highSince = nil
            return
        }
        let since = highSince ?? date
        highSince = since
        guard !countedThisSet, date.timeIntervalSince(since) >= Self.highSeconds else { return }
        countedThisSet = true
        sign(in: lift)
    }

    /// A reading during a rest, kept for when it ends.
    public mutating func restReading(_ bpm: Int, at date: Date) {
        highSince = nil
        _ = note(bpm, at: date)
    }

    /// The set of a lift ended. The next one is judged afresh.
    public mutating func setEnded() {
        highSince = nil
        countedThisSet = false
    }

    /// The workout was paused. What was read before it is no part of the set or rest that goes on after.
    public mutating func interrupted() {
        highSince = nil
        lastReading = nil
    }

    /// The rest after a set of `lift` ran to its end at `date`. A skipped rest is the person's choice, so the
    /// caller reports only one that ran out.
    public mutating func restEnded(at date: Date, maximum: Double, afterSetOf lift: String) {
        guard maximum > 0 else { return }
        restEnded(at: date, lines: Lines(maximum: maximum), afterSetOf: lift)
    }

    /// The rest after a set of `lift` ran to its end at `date`, judged against `lines`.
    public mutating func restEnded(at date: Date, lines: Lines, afterSetOf lift: String) {
        guard lines.restHigh > 0, let last = lastReading, date.timeIntervalSince(last.at) <= Self.maxGap,
              Double(last.bpm) >= lines.restHigh else { return }
        sign(in: lift)
    }

    private mutating func sign(in lift: String) {
        signs += 1
        if !liftsSeen.contains(lift) { liftsSeen.append(lift) }
    }

    /// Keeps a plausible, in-order reading. A gap ends a stretch of high readings.
    private mutating func note(_ bpm: Int, at date: Date) -> Bool {
        guard HeartRateZones.plausibleBPM.contains(bpm) else { return false }
        if let last = lastReading {
            let gap = date.timeIntervalSince(last.at)
            guard gap > 0 else { return false }
            if gap > Self.maxGap { highSince = nil }
        }
        lastReading = (bpm, date)
        return true
    }

    public static func == (a: Self, b: Self) -> Bool {
        a.signs == b.signs && a.liftsSeen == b.liftsSeen && a.highSince == b.highSince && a.countedThisSet == b.countedThisSet
            && a.lastReading?.at == b.lastReading?.at && a.lastReading?.bpm == b.lastReading?.bpm
    }
}
