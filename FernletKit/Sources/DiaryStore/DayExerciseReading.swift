// DayExerciseReading.swift
// DiaryStore
//
// What the richer exercise score reads for one day (owner's picks 2026-12-01): what the day called
// for, the goal's family and the day's sessions. Built here and handed to `FernletScoring` through
// ``DiaryStore/scoringInputs(for:journals:)``, like every other scoring input.

import Foundation
import FernletDomainModel
import FernletScoring
import LocalPersistence

extension DayScoringInputs {
    /// A day's logged sessions as the exercise score reads them: the level and the minutes.
    ///
    /// A workout imported from Apple Health carries the level Apple Health's own readings gave it
    /// (the effort rating, else the energy a cardio-type workout took: `HealthWorkoutLevel`). When
    /// nothing could be read, the import's "moderate" is only a placeholder that says nothing about
    /// the session (``Workout/healthLevelIsUnmeasured``), so it is passed as unknown and scores as it
    /// did under the earlier formula. The same goes for a row whose level is a token this build does
    /// not know.
    /// A workout logged with no length has no minutes, and scores as before for the same reason.
    public static func exerciseSessions(for workouts: [Workout]) -> [ExerciseSessionReading] {
        workouts.prefix(FernletScoring.maximumScoredSessions).map { workout in
            let levelIsKnown = !workout.healthLevelIsUnmeasured && workout.unknownIntensityToken == nil
            return ExerciseSessionReading(level: levelIsKnown ? workout.intensity : nil,
                                          minutes: workout.duration.map(Double.init))
        }
    }

    /// The day call inside a week marked as a deload week ("Lighter week"): never more than light.
    /// An earned rest day stays one, and a day nothing is known about calls for light too.
    public static func dayCall(_ call: ExerciseDayCall?, inDeloadWeek: Bool) -> ExerciseDayCall? {
        guard inDeloadWeek else { return call }
        return call == .earnedRest ? .earnedRest : .light
    }

    /// Whether a day has anything on it that readiness reads, so a day with no row does not count
    /// as one of "the last three days".
    static func hasReadinessContent(_ day: FernletDay) -> Bool {
        !day.meals.isEmpty || !day.workouts.isEmpty || !day.journals.isEmpty || day.sleep != nil
            || day.bottleCount > 0 || !day.hygiene.isEmpty || day.healthContext != nil
    }
}

extension DiaryStore {
    /// What `targetDay` called for, for the exercise score: the readiness rules read as the day stood
    /// before its own sessions (`DerivedSignalFactory.exerciseDayCall(from:dayKey:isSick:)`), and
    /// never more than light in a week marked as a deload week.
    ///
    /// "The last three days" are the day itself and the two calendar days before it. The readiness
    /// line on Move reads the last three days that have a row, which is the same thing unless a
    /// whole day went by with nothing logged; then the score does not reach further back, so a rest
    /// day is only earned by sessions that are really that recent.
    ///
    /// nil when nothing is known about what the day called for.
    public func exerciseDayCall(for targetDay: FernletDay) -> ExerciseDayCall? {
        assert(!targetDay.date.isEmpty, "date key required")
        var days = exerciseCallDays(before: targetDay.date)
        days.append((targetDay.date, targetDay))
        let call = DerivedSignalFactory.exerciseDayCall(from: days, dayKey: targetDay.date,
                                                        isSick: isSick(on: targetDay.date))
        return DayScoringInputs.dayCall(call, inDeloadWeek: isDeloadWeek(holding: targetDay.date))
    }

    /// The exercise score's reading for `targetDay`: the day call, the selected goal's family and
    /// the day's sessions.
    func exerciseScoringReading(for targetDay: FernletDay) -> ExerciseScoringReading {
        ExerciseScoringReading(dayCall: exerciseDayCall(for: targetDay),
                               goalFamily: ExerciseGoalFamily(goal: settings.selectedGoal),
                               sessions: DayScoringInputs.exerciseSessions(for: targetDay.workouts))
    }

    /// Whether resting today counts: today called for rest because of training (or the watch says
    /// recover), no session is logged, and the day is not marked unwell. The Move tab shows one
    /// plain line on such a day ("Resting today is part of training."), with no number.
    public var restingTodayCounts: Bool {
        guard day.workouts.isEmpty, !isSick(on: todayKey) else { return false }
        return exerciseDayCall(for: day) == .earnedRest
    }

    /// Drops the remembered days behind today's day call, so the next read goes back to the
    /// repository. The facade calls it whenever it rebuilds the derived signals (after every
    /// snapshot save and after a sync lands), which is also when the readiness line is refreshed.
    public func invalidateExerciseDayCall() {
        exerciseCallPriorDays = nil
    }

    /// Whether the week holding `dayKey` is marked as a deload week, under any goal.
    private func isDeloadWeek(holding dayKey: String) -> Bool {
        guard let monday = BodybuildingWeeks.weekStartKey(forDayKey: dayKey, calendar: BodybuildingWeeks.calendar()) else {
            return false
        }
        return settings.bodybuildingCalendar.isDeload(weekStart: monday)
    }

    /// The two calendar days before `dayKey` that have anything on them, oldest first. Today's are
    /// remembered (``exerciseCallPriorDays``) because Home reads the live score on every draw; a
    /// past day's are read fresh, since a past day is scored once.
    private func exerciseCallDays(before dayKey: String) -> [(String, FernletDay)] {
        if dayKey == todayKey, let remembered = exerciseCallPriorDays, remembered.dayKey == dayKey {
            return remembered.days
        }
        let calendar = BodybuildingWeeks.calendar()
        var days: [(String, FernletDay)] = []
        for offset in [-2, -1] {
            guard let key = BodybuildingWeeks.dayKey(dayKey, addingDays: offset, calendar: calendar) else { continue }
            let earlier = loadDay(for: key)
            if DayScoringInputs.hasReadinessContent(earlier) { days.append((key, earlier)) }
        }
        if dayKey == todayKey { exerciseCallPriorDays = (dayKey, days) }
        return days
    }
}
