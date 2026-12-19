// MaxHeartRateLearning.swift
// FernletDomainModel
//
// The one maximum heart rate Fernlet works from, and how hard cardio may raise it (watch plan step 5).

import Foundation

/// What one cardio part showed about the person's highest heart rate: a summary, never the readings.
///
/// Read from Apple Health or the watch, so it stays on this device and never syncs.
public nonisolated struct CardioHeartRateEvidence: Codable, Equatable, Sendable {
    /// Where the readings came from. Both count the same; kept to explain a candidate.
    public enum Source: String, Codable, Sendable {
        case phone, watch
    }

    /// When the part was done.
    public var date: Date
    /// The highest rate held for at least ``MaxHeartRateLearning/sustainedSeconds``, in beats per minute.
    public var highestSustainedBPM: Int
    /// How long it was held, in seconds.
    public var sustainedSeconds: Int
    /// The maximum Fernlet worked from at the time.
    public var effectiveMaximum: Int
    public var source: Source

    public init(date: Date, highestSustainedBPM: Int, sustainedSeconds: Int, effectiveMaximum: Int, source: Source) {
        self.date = date
        self.highestSustainedBPM = highestSustainedBPM
        self.sustainedSeconds = sustainedSeconds
        self.effectiveMaximum = effectiveMaximum
        self.source = source
    }
}

/// Decides when hard cardio has shown a higher maximum heart rate than the estimate.
///
/// Cardio only: a lift's readings never reach this. It takes three separate days above the maximum, two of them
/// within ``agreement`` beats, and gives the lower of those two, so one odd reading never counts. It only raises
/// an estimate. A maximum the person typed is theirs: a higher one is suggested, never taken.
public nonisolated enum MaxHeartRateLearning {
    /// How long a rate must be held to count, in seconds.
    public static let sustainedSeconds = 15
    /// The highest rate believed, the top of what a person may type.
    public static let highestBelieved = HeartRateZones.ownMaximumRange.upperBound
    /// Separate days needed above the maximum.
    public static let daysNeeded = 3
    /// How close two days must be to agree, in beats per minute.
    public static let agreement = 8
    /// Days an observation counts for.
    public static let windowDays = 180
    /// Observations kept at most (R3): the newest.
    public static let maxKept = 60

    /// The higher maximum the evidence supports, or nil.
    ///
    /// - Parameters:
    ///   - evidence: This device's observations, in any order.
    ///   - current: The maximum in use now. The answer is always above it.
    ///   - after: Observations up to this moment are not counted: when the person last chose Undo or Reset.
    public static func candidate(
        from evidence: [CardioHeartRateEvidence], current: Int, after: Date? = nil,
        now: Date, calendar: Calendar = .current
    ) -> Int? {
        guard let oldest = calendar.date(byAdding: .day, value: -windowDays, to: now) else { return nil }
        var best: [Date: Int] = [:]
        for seen in evidence where qualifies(seen) && seen.date >= oldest && seen.date <= now && seen.date > (after ?? .distantPast) {
            let day = calendar.startOfDay(for: seen.date)
            best[day] = max(best[day] ?? 0, seen.highestSustainedBPM)
        }
        let days = best.values.filter { $0 > current }.sorted(by: >)
        guard days.count >= daysNeeded else { return nil }
        // Highest first, so the first neighbours that agree are the pair whose lower value is highest.
        return zip(days, days.dropFirst()).first { $0 - $1 <= agreement }?.1
    }

    /// `evidence` with `new` added, newest first, without what has expired or never counted.
    public static func keeping(
        _ evidence: [CardioHeartRateEvidence], adding new: CardioHeartRateEvidence, now: Date, calendar: Calendar = .current
    ) -> [CardioHeartRateEvidence] {
        let oldest = calendar.date(byAdding: .day, value: -windowDays, to: now) ?? .distantPast
        let kept = (evidence + [new]).filter { qualifies($0) && $0.date >= oldest }.sorted { $0.date > $1.date }
        return Array(kept.prefix(maxKept))
    }

    /// Whether an observation can count at all: held long enough, above the maximum then, and believable.
    static func qualifies(_ seen: CardioHeartRateEvidence) -> Bool {
        seen.sustainedSeconds >= sustainedSeconds && seen.highestSustainedBPM > seen.effectiveMaximum
            && seen.highestSustainedBPM <= highestBelieved
    }
}

/// The highest heart rate held through a cardio part, followed one reading at a time.
///
/// Keeps only the last ``MaxHeartRateLearning/sustainedSeconds`` of readings. A gap longer than ``maxGap``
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
        guard HeartRateZones.plausibleBPM.contains(bpm) else { return }
        if let last = recent.last {
            let gap = date.timeIntervalSince(last.at)
            guard gap > 0 else { return }
            if gap > Self.maxGap { recent.removeAll() }
        }
        recent.append(Reading(bpm: bpm, at: date))
        let needed = TimeInterval(MaxHeartRateLearning.sustainedSeconds)
        // The oldest reading kept is the last one at or before the window's start. R3: bounds the array.
        let opening = date.addingTimeInterval(-needed)
        if let first = recent.lastIndex(where: { $0.at <= opening }) {
            recent.removeFirst(first)
            let held = recent.map(\.bpm).min() ?? 0
            highest = max(highest ?? 0, held)
        }
    }
}
