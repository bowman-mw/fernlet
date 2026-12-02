// ExerciseScoring.swift
// FernletScoring
//
// The richer exercise score (owner's picks 2026-12-01, "a full goal-by-level table" and "rest counts
// only when earned"): what a full day is depends on the goal family and on what the day called for,
// a rest day after training counts, and a session under 15 minutes reads as movement. The earlier
// formula (`FernletScoring.exerciseIntensityScore`) stays in `Scoring.swift` as the score of a
// workout whose level or length is not known, and as the reading the period bridge compares.

import Foundation
import FernletDomainModel

/// What the day called for, as the app's readiness line reads it.
///
/// A frozen English token, never drawn. The caller works it out (`DiaryStore`, from the readiness
/// signal and the bodybuilding deload weeks) and hands over only this. No cycle phase goes into it:
/// the period adjustment stays the only path cycle data takes into a score.
public enum ExerciseDayCall: String, Sendable, Equatable, CaseIterable {
    /// The day called for light BECAUSE OF TRAINING (two hard sessions or a heavy load in the last
    /// three days) or because resting heart rate and HRV say recover. Resting on this day counts.
    case earnedRest
    /// The day called for light for another reason (low energy, a deload week). A session should be
    /// light, but a day with no session is not a rest day.
    case light
    /// The day called for a moderate session.
    case moderate
    /// The day called for a hard session.
    case hard

    /// The session level that fits this day: light for ``earnedRest`` and ``light``.
    public var level: WorkoutIntensity {
        switch self {
        case .earnedRest, .light: .light
        case .moderate: .moderate
        case .hard: .hard
        }
    }
}

/// How a goal reads a full exercise day (owner's answer 2026-12-01, "by goal family").
///
/// A frozen English token, never drawn.
public enum ExerciseGoalFamily: String, Sendable, Equatable, CaseIterable {
    /// Strength, sports prep and bodybuilding: a session at the level the day called for.
    case training
    /// Wellness, exploring, mental health and weight management: any session of 15 minutes or more,
    /// or a very active day.
    case general
    /// The recovery goal: any gentle movement.
    case recovery

    /// The family a goal belongs to.
    public init(goal: GoalType) {
        switch goal {
        case .strength, .sportsPrep, .bodybuilding: self = .training
        case .wellness, .exploring, .mentalHealth, .weightManagement: self = .general
        case .recovery: self = .recovery
        }
    }
}

/// One logged session as the exercise score reads it: how hard and how long, nothing else.
public struct ExerciseSessionReading: Equatable, Sendable {
    /// The session's level, nil when it is not known. A workout imported from Apple Health is always
    /// stamped "moderate" by the import, so the caller passes nil for it.
    public var level: WorkoutIntensity?
    /// The session's length in minutes, nil when it is not known.
    public var minutes: Double?

    /// Creates a session reading.
    public init(level: WorkoutIntensity?, minutes: Double?) {
        self.level = level
        self.minutes = minutes
    }
}

/// What the richer exercise score reads beyond the workout count and the day's activity.
///
/// Passing one to `computeBreakdown` turns the richer exercise score on for that call. Leaving it out
/// (the default, nil) is "no change": the exercise part is the earlier formula, byte for byte, and
/// the breakdown carries no extra entry.
public struct ExerciseScoringReading: Equatable, Sendable {
    /// What the day called for, nil when nothing is known about it (no recent days to read). A
    /// training goal's session then scores as it did under the earlier formula, and no day with an
    /// unknown call is a rest day.
    public var dayCall: ExerciseDayCall?
    /// The goal's family.
    public var goalFamily: ExerciseGoalFamily
    /// The day's logged sessions. A workout with no entry here counts as one whose level and length
    /// are unknown.
    public var sessions: [ExerciseSessionReading]

    /// Creates a reading.
    public init(dayCall: ExerciseDayCall?, goalFamily: ExerciseGoalFamily, sessions: [ExerciseSessionReading] = []) {
        self.dayCall = dayCall
        self.goalFamily = goalFamily
        self.sessions = sessions
    }
}

extension FernletScoring {
    /// The key of the breakdown's unweighted reading of the earlier exercise formula
    /// (``exerciseIntensityScore(workoutCount:steps:activeEnergyKilocalories:exerciseMinutes:)``),
    /// present whenever the richer exercise score made the `"workout"` part. The app's period bridge
    /// reads it in place of `"workout"`, so the cycle-phase comparison never mixes two scales; it
    /// never enters the overall score.
    public static let legacyWorkoutComponentKey = "legacyWorkout"

    /// A session shorter than this many minutes reads as movement, not a session.
    public static let fullSessionMinutes: Double = 15
    /// What a session under ``fullSessionMinutes`` scores, unless the day's activity scores higher.
    public static let shortSessionScore: Double = 0.60
    /// No session on an earned rest day.
    public static let earnedRestScore: Double = 0.85
    /// No session on an earned rest day with a walk-level day or better.
    public static let earnedRestWithWalkScore: Double = 0.95
    /// The most sessions one day's score reads (a day's workouts arrive from synced storage).
    public static let maximumScoredSessions = 32

    /// How active the day was, from Apple Health: 2 for a very active day (10,000 steps, 500 active
    /// kcal or 30 exercise minutes), 1 for a walk-level day (6,000 steps, 250 active kcal or 15
    /// exercise minutes), else 0. The same two tiers the earlier formula's bonus uses.
    public static func activityTier(steps: Int?, activeEnergyKilocalories: Double?, exerciseMinutes: Double?) -> Int {
        let steps = steps ?? 0
        let energy = activeEnergyKilocalories ?? 0
        let exercise = exerciseMinutes ?? 0
        if steps >= 10_000 || energy >= 500 || exercise >= 30 { return 2 }
        if steps >= 6_000 || energy >= 250 || exercise >= 15 { return 1 }
        return 0
    }

    /// The richer exercise score, 0 to 1 (owner's picks 2026-12-01).
    ///
    /// - No session: 0.85 on an earned rest day, 0.95 with a walk-level day. Otherwise the earlier
    ///   score (0.45 plus the activity bonus), except that a very active day is 0.85 for the general
    ///   goals and a walk-level day is 0.90 for the recovery goal.
    /// - A session whose level or length is unknown: the earlier score, activity bonus included. The
    ///   same for a training goal's session on a day whose call is unknown. One exception: under the
    ///   general goals a session of 15 minutes or more counts in full whatever its level, known or not.
    /// - A session under 15 minutes: 0.60, or the day's activity score when that is higher.
    /// - Otherwise by goal family, see ``fullSessionExerciseScore(level:reading:)``.
    /// - With several sessions the best one counts, so one more session never lowers the day.
    ///
    /// - Parameters:
    ///   - workoutCount: Workouts logged on the day.
    ///   - steps: Apple Health's steps for the day, or nil.
    ///   - activeEnergyKilocalories: Apple Health's active energy for the day, or nil.
    ///   - exerciseMinutes: Apple Health's exercise minutes for the day, or nil.
    ///   - reading: What the day called for, the goal family and the sessions.
    public static func richerExerciseScore(
        workoutCount: Int, steps: Int?, activeEnergyKilocalories: Double?, exerciseMinutes: Double?,
        reading: ExerciseScoringReading
    ) -> Double {
        let moved = exerciseIntensityScore(workoutCount: 0, steps: steps,
                                           activeEnergyKilocalories: activeEnergyKilocalories,
                                           exerciseMinutes: exerciseMinutes)
        guard workoutCount > 0 else {
            let tier = activityTier(steps: steps, activeEnergyKilocalories: activeEnergyKilocalories,
                                    exerciseMinutes: exerciseMinutes)
            return noSessionExerciseScore(moved: moved, activityTier: tier, reading: reading)
        }
        let earlier = exerciseIntensityScore(workoutCount: workoutCount, steps: steps,
                                             activeEnergyKilocalories: activeEnergyKilocalories,
                                             exerciseMinutes: exerciseMinutes)
        // A workout the reading does not describe is one whose level and length are unknown.
        var best: Double = reading.sessions.count < workoutCount ? earlier : 0
        for session in reading.sessions.prefix(maximumScoredSessions) {
            best = max(best, sessionExerciseScore(session, earlier: earlier, moved: moved, reading: reading))
        }
        return min(max(best, 0), 1)
    }

    /// A day with no session: the earlier score for the day's activity, lifted on an earned rest day
    /// and, by goal family, on an active one. Every rule only lifts.
    static func noSessionExerciseScore(moved: Double, activityTier: Int, reading: ExerciseScoringReading) -> Double {
        var score = moved
        if reading.dayCall == .earnedRest {
            score = max(score, activityTier >= 1 ? earnedRestWithWalkScore : earnedRestScore)
        }
        if reading.goalFamily == .general, activityTier >= 2 { score = max(score, 0.85) }
        if reading.goalFamily == .recovery, activityTier >= 1 { score = max(score, 0.90) }
        return min(max(score, 0), 1)
    }

    /// One logged session's score. Unknown length: `earlier`. Unknown level: `earlier`, except that
    /// a general goal never reads the level, so a session of 15 minutes or more counts in full there
    /// (owner 2026-12-01: an Apple Health import counts like a session logged by hand). A session
    /// of unknown level under 15 minutes keeps `earlier`: with no level it is never lowered to
    /// movement. Known level, under 15 minutes: movement.
    static func sessionExerciseScore(
        _ session: ExerciseSessionReading, earlier: Double, moved: Double, reading: ExerciseScoringReading
    ) -> Double {
        guard let minutes = session.minutes, minutes.isFinite, minutes > 0 else { return earlier }
        guard let level = session.level else {
            let countsInFull = reading.goalFamily == .general && minutes >= fullSessionMinutes
            return countsInFull ? 1 : earlier
        }
        guard minutes >= fullSessionMinutes else { return max(moved, shortSessionScore) }
        return fullSessionExerciseScore(level: level, reading: reading) ?? earlier
    }

    /// A session of 15 minutes or more whose level is known, by goal family:
    ///
    /// - Training goals: 1.0 at the level the day called for, 0.90 harder than that, 0.80 lighter.
    /// - General goals: 1.0.
    /// - The recovery goal: 1.0 for a light session, or for any session on a day that called for rest
    ///   or light; otherwise 0.90.
    ///
    /// nil for a training goal on a day whose call is unknown: there is no level to measure against,
    /// and the caller scores the session as the earlier formula did.
    public static func fullSessionExerciseScore(level: WorkoutIntensity, reading: ExerciseScoringReading) -> Double? {
        switch reading.goalFamily {
        case .general:
            return 1
        case .recovery:
            return level == .light || reading.dayCall?.level == .light ? 1 : 0.90
        case .training:
            guard let called = reading.dayCall?.level else { return nil }
            let gap = exerciseLevelRank(level) - exerciseLevelRank(called)
            if gap == 0 { return 1 }
            return gap > 0 ? 0.90 : 0.80
        }
    }

    /// Light 0, moderate 1, hard 2.
    private static func exerciseLevelRank(_ level: WorkoutIntensity) -> Int {
        switch level {
        case .light: 0
        case .moderate: 1
        case .hard: 2
        }
    }
}
