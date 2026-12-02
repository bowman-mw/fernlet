// DayScoringInputs.swift
// DiaryStore
//
// The one place a day's scoring inputs are built (owner's pick 2026-12-01, "one set of inputs for
// Home and the saved day, nudge included"). Home's live score, the score saved for a day, and the
// background recompute behind the widget all read ``DiaryStore/scoringInputs(for:journals:)``.

import Foundation
import FernletDomainModel
import FernletScoring
import FernletPersistence

/// Everything `FernletScoring.computeBreakdown` reads for one day, gathered once.
///
/// Before 2026-12-01 Home's live score and the saved day each listed these arguments themselves, and
/// the lists had drifted: Home passed the micronutrient gaps, the saved day did not, so the same day
/// could read a point apart on Home and in Journal. Both now build one of these and call
/// ``breakdown()``. A new scoring input is added here, in ``DiaryStore/scoringInputs(for:journals:)``,
/// and nowhere else.
public nonisolated struct DayScoringInputs: Equatable {
    /// The day's last journal entry's tag, nil for no entry.
    public var journalTag: FeelingTag?
    /// Whether the day's journal holds only one-tap mood check-ins.
    public var journalIsCheckInOnly: Bool
    /// Meals logged on the day.
    public var mealCount: Int
    /// Workouts logged on the day.
    public var workoutCount: Int
    /// The person's own sleep rating, nil when they gave none. A log HealthKit sync created on its
    /// own (`FernletDay.sleepLogIsHealthKitShell`) carries no rating.
    public var sleepQuality: SleepQuality?
    /// Bottles of water logged.
    public var bottleCount: Int
    /// The settings' daily bottle target.
    public var hydrationTarget: Int
    /// The day's legacy hygiene set.
    public var hygiene: Set<HygieneItem>
    /// How many personal-care tasks there are.
    public var hygieneTaskCount: Int
    /// How many of them are done on the day.
    public var completedPersonalCareTaskCount: Int
    /// The goal's weight vector, before the sickness and period adjustments.
    public var weights: ScoringWeights
    /// Whether the day is marked unwell.
    public var isSick: Bool
    /// The windowed nutrient gaps behind the micronutrient nudge, one entry per nutrient.
    public var nutrientGaps: [NutrientGap]
    /// The share of the day's meals that carry micronutrient data.
    public var micronutrientDataCoverageRatio: Double
    /// Apple Health's hours for the night, nil when it has none.
    public var sleepHours: Double?
    /// Apple Health's stage minutes for the night.
    public var sleepStages: SleepStagesData?
    /// Apple Health's steps for the day.
    public var activitySteps: Int?
    /// Apple Health's active energy for the day.
    public var activeEnergyKilocalories: Double?
    /// Apple Health's exercise minutes for the day.
    public var exerciseMinutes: Double?
    /// The pre-gated period adjustment (the identity unless the person opted in).
    public var periodAdjustment: PeriodScoringAdjustment
    /// The pre-gated body-signals nudge (0 unless the person opted in).
    public var stressModifier: Double
    /// The richer sleep score's reading: the hours band for the person's age group, and the hours on
    /// the sleep log for a night Apple Health has no hours for.
    public var sleepReading: SleepScoringReading
    /// The richer food score's reading: the day's energy, protein and fibre against their targets
    /// and the food groups its foods cover, each nil when not known (DayFoodReading.swift).
    public var foodReading: FoodScoringReading
    /// The richer exercise score's reading: what the day called for, the goal's family and the
    /// day's sessions (DayExerciseReading.swift).
    public var exerciseReading: ExerciseScoringReading

    /// The day's breakdown from these inputs, through `FernletScoring.computeBreakdown`.
    public func breakdown() -> ScoreBreakdown {
        FernletScoring.computeBreakdown(
            journalTag: journalTag,
            journalIsCheckInOnly: journalIsCheckInOnly,
            mealCount: mealCount,
            workoutCount: workoutCount,
            sleepQuality: sleepQuality,
            bottleCount: bottleCount,
            hydrationTarget: hydrationTarget,
            hygiene: hygiene,
            hygieneTaskCount: hygieneTaskCount,
            completedPersonalCareTaskCount: completedPersonalCareTaskCount,
            weights: weights,
            isSick: isSick,
            nutrientGaps: nutrientGaps,
            micronutrientDataCoverageRatio: micronutrientDataCoverageRatio,
            sleepHours: sleepHours,
            sleepStages: sleepStages,
            activitySteps: activitySteps,
            activeEnergyKilocalories: activeEnergyKilocalories,
            exerciseMinutes: exerciseMinutes,
            periodAdjustment: periodAdjustment,
            stressModifier: stressModifier,
            sleepReading: sleepReading,
            foodReading: foodReading,
            exerciseReading: exerciseReading
        )
    }

    /// The sleep hours band for an age in whole years (owner's pick 2026-12-01): under 18 years
    /// 8 to 10 hours, 18 to 64 years 7 to 9 hours, 65 and over 7 to 8 hours, and 7 to 9 hours when the
    /// age is not known. The age stops here: only the band's two numbers go on to `FernletScoring`.
    ///
    /// The owner's band for teenagers is written for 14 to 17 years. An age under 14 takes the same
    /// band, the nearest one there is.
    public static func sleepHoursBand(forAge age: Int?) -> SleepHoursBand {
        guard let age else { return .adult }
        if age >= 65 { return .olderAdult }
        if age < 18 { return .teen }
        return .adult
    }
}

extension DiaryStore {
    /// The scoring inputs for `targetDay`: the one builder behind Home's live score, every saved
    /// day's score and the background recompute.
    ///
    /// - The micronutrient gaps come from the facade's hook (``attachScoringNutrientGaps(_:)``), so a
    ///   saved day carries the same nudge Home showed.
    /// - The sleep rating is nil for a log HealthKit sync created on its own, so a tracked night the
    ///   person never rated is scored on what was tracked.
    /// - The hours on the sleep log go along for a night Apple Health has no hours for.
    /// - The hours band follows ``effectiveUserProfile``'s age: this device's Apple Health birth date
    ///   when it has one, else the typed age.
    /// - The food reading measures the day's meals against today's protein, fibre and energy targets
    ///   (``foodScoringReading(for:)``); the energy part is off until the body profile is known.
    /// - The exercise reading carries what the day called for, read as the day stood before its own
    ///   sessions (``exerciseDayCall(for:)``), the goal's family and the sessions.
    ///
    /// - Parameters:
    ///   - targetDay: The day to score.
    ///   - journals: The journal entries to score in place of `targetDay.journals`. The facade passes
    ///     today's entries as a surface may show them, so a duress decoy scores its own journal.
    /// - Returns: The inputs; ``DayScoringInputs/breakdown()`` scores them.
    public func scoringInputs(for targetDay: FernletDay, journals: [JournalEntry]? = nil) -> DayScoringInputs {
        assert(!targetDay.date.isEmpty, "date key required")
        let entries = journals ?? targetDay.journals
        let body = targetDay.healthContext?.body
        let activity = targetDay.healthContext?.activity
        return DayScoringInputs(
            journalTag: entries.last?.tag,
            journalIsCheckInOnly: FernletScoring.isCheckInOnly(entries),
            mealCount: targetDay.meals.count,
            workoutCount: targetDay.workouts.count,
            sleepQuality: targetDay.sleepLogIsHealthKitShell ? nil : targetDay.sleep?.quality,
            bottleCount: targetDay.bottleCount,
            hydrationTarget: settings.hydrationTarget,
            hygiene: targetDay.hygiene,
            hygieneTaskCount: personalCareTasks.count,
            completedPersonalCareTaskCount: personalCareProgress(for: targetDay).completed,
            weights: GoalWeights.forGoal(settings.selectedGoal),
            isSick: isSick(on: targetDay.date),
            nutrientGaps: scoringNutrientGaps(targetDay.date),
            micronutrientDataCoverageRatio: FernletScoring.micronutrientDataCoverageRatio(for: targetDay.meals),
            sleepHours: body?.sleepHours,
            sleepStages: body?.sleepStages,
            activitySteps: activity?.steps,
            activeEnergyKilocalories: activity?.activeEnergyKilocalories,
            exerciseMinutes: activity?.exerciseMinutes,
            periodAdjustment: periodAdjustment(targetDay.date),
            stressModifier: stressModifier(targetDay.date),
            sleepReading: SleepScoringReading(
                hoursBand: DayScoringInputs.sleepHoursBand(forAge: effectiveUserProfile.age),
                loggedHours: targetDay.sleep?.hours
            ),
            foodReading: foodScoringReading(for: targetDay),
            exerciseReading: exerciseScoringReading(for: targetDay)
        )
    }
}
