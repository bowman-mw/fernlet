// SleepScoring.swift
// FernletScoring
//
// The richer sleep score (owner's picks 2026-12-01, "how it felt comes first"): a tracked score built
// from hours against an hours band, the deep and REM shares and the time awake, blended under the
// person's own rating. Today's formula (`FernletScoring.sleepScore`) stays in `Scoring.swift` as the
// floor, as the reading the period bridge compares across cycle phases, and as what readiness reads.

import Foundation
import FernletDomainModel

/// The hours of sleep a night is measured against: a lower and an upper edge, nothing else.
///
/// The caller picks the band (the app picks it from the person's age group) and hands over only these
/// two numbers. No age, birth date or any other fact about the person enters this module, which sits
/// below the S3 wall and is imported on both sides of it.
public struct SleepHoursBand: Equatable, Sendable {
    /// The fewest hours that count as a full night.
    public let lowerHours: Double
    /// The most hours that count as a full night.
    public let upperHours: Double

    /// Creates a band. A non-finite edge falls back to 7 and 9; the lower edge is kept inside 1...24
    /// and the upper edge is never below it, so the hours part can never divide by zero.
    public init(lowerHours: Double, upperHours: Double) {
        let lower = lowerHours.isFinite ? min(max(lowerHours, 1), 24) : 7
        let upper = upperHours.isFinite ? min(max(upperHours, lower), 24) : max(lower, 9)
        self.lowerHours = lower
        self.upperHours = upper
    }

    /// 7 to 9 hours: the band for 18 to 64 years, and the one used when the age is not known. The same
    /// ideal range today's formula uses for everyone.
    public static let adult = SleepHoursBand(lowerHours: 7, upperHours: 9)
    /// 8 to 10 hours: the band for teenagers.
    public static let teen = SleepHoursBand(lowerHours: 8, upperHours: 10)
    /// 7 to 8 hours: the band for 65 years and over.
    public static let olderAdult = SleepHoursBand(lowerHours: 7, upperHours: 8)
}

/// What the richer sleep score reads beyond the rating, Apple Health's hours and the stages.
///
/// Passing one to `computeBreakdown` turns the richer sleep score on for that call. Leaving it out
/// (the default, nil) is "no change": the sleep part is today's formula, byte for byte, and the
/// breakdown carries no extra entry.
public struct SleepScoringReading: Equatable, Sendable {
    /// The band the night's hours are measured against.
    public var hoursBand: SleepHoursBand
    /// The hours on the day's sleep log, used only when Apple Health gave no hours for the night
    /// (`sleepHours` is nil). Typed by the person, or the Health total this device wrote into the log
    /// earlier in the day.
    public var loggedHours: Double?

    /// Creates a reading. With no arguments: the 7 to 9 hour band and no logged hours.
    public init(hoursBand: SleepHoursBand = .adult, loggedHours: Double? = nil) {
        self.hoursBand = hoursBand
        self.loggedHours = loggedHours
    }
}

extension FernletScoring {
    /// Which set of formulas `computeBreakdown` uses when the app passes it every reading it has.
    /// Saved on each day's `DailyHealthScore.formulaVersion`, so a saved day says which formulas made
    /// it (saved days are kept, never rescored: owner's pick 2026-12-01).
    ///
    /// - 1 (a saved day with no number): the formulas up to 2026-12-01.
    /// - 2: the richer sleep score, ``feltFirstSleepScore(_:sleepHours:stages:reading:isSick:)``.
    /// - 3: also the richer food score, ``richerFoodScore(mealCount:reading:)``, and the richer
    ///   exercise score,
    ///   ``richerExerciseScore(workoutCount:steps:activeEnergyKilocalories:exerciseMinutes:reading:)``.
    public static let formulaVersion = 3

    /// The key of the breakdown's unweighted reading of today's sleep formula
    /// (``sleepScore(_:sleepHours:stages:)``), present whenever the richer sleep score made the
    /// `"sleep"` part. The app's period bridge reads it in place of `"sleep"`, so the cycle-phase
    /// comparison never mixes two scales; it never enters the overall score.
    public static let legacySleepComponentKey = "legacySleep"

    /// How far past 45 minutes the time awake has to run before the deduction is at its most.
    private static let awakeDeductionSpanMinutes: Double = 60
    /// Minutes awake that cost nothing.
    private static let freeAwakeMinutes: Double = 45
    /// The most the time awake can take off the tracked score.
    private static let maximumAwakeDeduction: Double = 0.05

    /// The hours part of the tracked score, 0.3 to 1: inside the band 1.0; short of it, hours ÷ the
    /// band's lower edge, never under 0.3; up to an hour over 0.9; beyond that 0.75.
    public static func sleepHoursScore(_ hours: Double, band: SleepHoursBand) -> Double {
        guard hours.isFinite, hours >= 0 else { return 0.3 }
        if hours < band.lowerHours { return max(0.3, hours / band.lowerHours) }
        if hours <= band.upperHours { return 1 }
        if hours <= band.upperHours + 1 { return 0.9 }
        return 0.75
    }

    /// What the time awake takes off the tracked score: nothing for the first 45 minutes, then a
    /// straight line up to 0.05, reached at 1 hour 45. Nothing when the minutes awake are not known.
    public static func sleepAwakeDeduction(_ stages: SleepStagesData?) -> Double {
        guard let awake = stages?.awakeMinutes, awake.isFinite, awake > freeAwakeMinutes else { return 0 }
        let fraction = (awake - freeAwakeMinutes) / awakeDeductionSpanMinutes
        return min(maximumAwakeDeduction, fraction * maximumAwakeDeduction)
    }

    /// The tracked score, 0 to 1: what the hours and stages say, with no rating in it.
    ///
    /// Without a stage breakdown it is ``sleepHoursScore(_:band:)`` alone. With one it is 70% hours,
    /// 15% deep (deep share ÷ 13%, capped at 1) and 15% REM (REM share ÷ 20%, capped at 1), less
    /// ``sleepAwakeDeduction(_:)`` when `countsTimeAwake` is true.
    ///
    /// - Parameters:
    ///   - hours: The night's hours asleep.
    ///   - band: The band the hours are measured against.
    ///   - stages: Apple Health's stage minutes, or nil.
    ///   - countsTimeAwake: Whether the time awake may take anything off.
    public static func trackedSleepScore(
        hours: Double, band: SleepHoursBand, stages: SleepStagesData?, countsTimeAwake: Bool
    ) -> Double {
        let hoursPart = sleepHoursScore(hours, band: band)
        guard let stages, stages.hasStageBreakdown,
              let total = stages.totalAsleepMinutes, total > 0 else { return hoursPart }
        let deepPart = min(max((stages.deepMinutes ?? 0) / total / 0.13, 0), 1)
        let remPart = min(max((stages.remMinutes ?? 0) / total / 0.20, 0), 1)
        let awake = countsTimeAwake ? sleepAwakeDeduction(stages) : 0
        return min(max(hoursPart * 0.70 + deepPart * 0.15 + remPart * 0.15 - awake, 0), 1)
    }

    /// The richer sleep score, 0 to 1: how the night felt comes first (owner's pick 2026-12-01).
    ///
    /// - No hours at all (`sleepHours` and `reading.loggedHours` both nil): today's score.
    /// - Hours and no rating: the tracked score alone
    ///   (``trackedSleepScore(hours:band:stages:countsTimeAwake:)``).
    /// - Hours and a rating: 60% the rating, 40% the tracked score.
    /// - The time awake takes nothing off a night rated good or great, or on a sick day.
    /// - Never below today's score for the same night, ``sleepScore(_:sleepHours:stages:)`` with the
    ///   same `quality`, `sleepHours` and `stages`. Logged hours are not part of today's formula, so
    ///   they can only lift a night.
    ///
    /// - Parameters:
    ///   - quality: The person's own rating, or nil when they gave none.
    ///   - sleepHours: Apple Health's hours for the night, or nil.
    ///   - stages: Apple Health's stage minutes, or nil.
    ///   - reading: The hours band and the hours on the sleep log.
    ///   - isSick: Whether the day is marked unwell.
    public static func feltFirstSleepScore(
        _ quality: SleepQuality?, sleepHours: Double?, stages: SleepStagesData?,
        reading: SleepScoringReading, isSick: Bool
    ) -> Double {
        let floor = sleepScore(quality, sleepHours: sleepHours, stages: stages)
        guard let hours = sleepHours ?? reading.loggedHours, hours.isFinite, hours >= 0 else { return floor }
        let feltWell = quality == .good || quality == .great
        let tracked = trackedSleepScore(hours: hours, band: reading.hoursBand, stages: stages,
                                        countsTimeAwake: !(feltWell || isSick))
        guard quality != nil else { return max(floor, tracked) }
        let blended = sleepScore(quality) * 0.6 + tracked * 0.4
        return max(floor, min(max(blended, 0), 1))
    }
}
