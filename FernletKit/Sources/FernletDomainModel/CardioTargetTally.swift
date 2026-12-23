// CardioTargetTally.swift
// FernletDomainModel
//
// Whether the heart rate sat above the target for most of a guided cardio workout (watch plan step 5).

import Foundation

/// Adds up the time a guided cardio workout's heart rate spent above its target, for ``Workout/cardioAboveTarget``.
///
/// Time counts between two readings at most ``maxGap`` apart, once a part has had ``settleSeconds`` to take
/// effect. It holds no reading, only seconds, and it can only ever say "ease off".
public nonisolated struct CardioTargetTally: Equatable, Sendable {
    /// How long after a part starts its readings count: a heart takes about this long to follow a change of pace.
    public static let settleSeconds: TimeInterval = 30
    /// The longest gap between two readings that still counts as time spent, in seconds.
    public static let maxGap: TimeInterval = 10
    /// The least counted time that says anything about the workout, in seconds. Six one-minute hard parts, the
    /// shortest intervals step, give about two and a half minutes once each has settled and its first reading is
    /// in; less than two could be one hard stretch.
    public static let minimumSeconds: TimeInterval = 120

    /// Seconds counted so far, and how many of them were above the target.
    public private(set) var countedSeconds: TimeInterval = 0
    public private(set) var aboveSeconds: TimeInterval = 0
    private var partSince: Date?
    private var lastReadingAt: Date?

    public init() {}

    /// Whether the heart rate was above the target for most of the counted time, and enough was counted.
    public var isAboveTarget: Bool {
        countedSeconds >= Self.minimumSeconds && aboveSeconds > countedSeconds / 2
    }

    /// A new part, with its own target, began at `date`.
    public mutating func partBegan(at date: Date) {
        partSince = date
        lastReadingAt = nil
    }

    /// The workout was paused, or left the parts that count: the time until the next reading is not counted.
    public mutating func interrupted() {
        lastReadingAt = nil
    }

    /// A reading at `date` in a part aiming for `target`.
    public mutating func reading(_ bpm: Int, at date: Date, target: ClosedRange<Int>) {
        guard HeartRateZones.plausibleBPM.contains(bpm) else { return }
        if let partSince, date.timeIntervalSince(partSince) < Self.settleSeconds { return }
        let last = lastReadingAt
        lastReadingAt = date
        guard let last else { return }
        let seconds = date.timeIntervalSince(last)
        guard seconds > 0, seconds <= Self.maxGap else { return }
        countedSeconds += seconds
        if bpm > target.upperBound { aboveSeconds += seconds }
    }
}
