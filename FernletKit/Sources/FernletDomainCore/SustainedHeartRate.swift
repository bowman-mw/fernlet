// SustainedHeartRate.swift
// FernletDomainCore
//
// The highest heart rate held through a cardio part (watch plan step 5). What a held rate may teach about the maximum
// stays in FernletDomainModel (`MaxHeartRateLearning.swift`).

import Foundation

/// The highest heart rate held through a cardio part, followed one reading at a time.
///
/// Keeps only the last ``HeartRateLimits/sustainedSeconds`` of readings. A gap longer than ``maxGap``
/// starts over, so two separate peaks are never read as one held effort.
public nonisolated struct SustainedHeartRate: Equatable, Sendable {
    /// The longest gap between readings that still counts as held, in seconds.
    public static let maxGap: TimeInterval = 10

    /// One heart rate reading and when it was taken.
    private struct Reading: Equatable { var bpm: Int; var at: Date }
    private var recent: [Reading] = []
    /// The highest rate held so far; nil until one was held long enough.
    public private(set) var highest: Int?

    public init() {}

    /// Takes one reading. Implausible or out-of-order ones are ignored.
    public mutating func add(bpm: Int, at date: Date) {
        guard HeartRateLimits.plausibleBPM.contains(bpm) else { return }
        if let last = recent.last {
            let gap = date.timeIntervalSince(last.at)
            guard gap > 0 else { return }
            if gap > Self.maxGap { recent.removeAll() }
        }
        recent.append(Reading(bpm: bpm, at: date))
        let needed = TimeInterval(HeartRateLimits.sustainedSeconds)
        // The oldest reading kept is the last one at or before the window's start. R3: bounds the array.
        let opening = date.addingTimeInterval(-needed)
        if let first = recent.lastIndex(where: { $0.at <= opening }) {
            recent.removeFirst(first)
            let held = recent.map(\.bpm).min() ?? 0
            highest = max(highest ?? 0, held)
        }
    }
}
