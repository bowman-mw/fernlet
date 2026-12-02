//
//  RicherExerciseScoringTests.swift
//  FernletTests
//
//  Richer scoring, part 2 (owner's picks 2026-12-01): the exercise score by goal family and by what
//  the day called for, with earned rest counting. Nothing was checked against real days before this
//  shipped (the owner picked "ship straight away"), so every row of the plan's Exercise table is a
//  case here. The formulas themselves are pinned in this file; what the app passes them (the day's
//  call from readiness, the sessions) is pinned in `RicherScoringInputsTests`.
//

import Foundation
import Testing
import FernletDomainModel
import FernletScoring

struct RicherExerciseScoringTests {

    // MARK: - The plan's Exercise table

    /// One row of the Exercise table in the richer-scoring plan.
    struct ExerciseDay {
        var label: String
        var family: ExerciseGoalFamily
        var call: ExerciseDayCall
        /// The logged session's level and minutes, nil for a day with no session.
        var session: (level: WorkoutIntensity, minutes: Double)?
        /// Apple Health's steps for the day (0, 6,000 or 10,000 in the table).
        var steps: Int?
        /// The earlier formula, and the picked one (option B).
        var earlier: Double
        var richer: Double

        var reading: ExerciseScoringReading {
            ExerciseScoringReading(
                dayCall: call, goalFamily: family,
                sessions: session.map { [ExerciseSessionReading(level: $0.level, minutes: $0.minutes)] } ?? [])
        }
        var workoutCount: Int { session == nil ? 0 : 1 }
    }

    static let table: [ExerciseDay] = [
        ExerciseDay(label: "Session at the level the day called for", family: .training, call: .moderate,
                    session: (.moderate, 40), steps: nil, earlier: 0.90, richer: 1.00),
        ExerciseDay(label: "Same, plus an active day", family: .training, call: .moderate,
                    session: (.moderate, 40), steps: 10_000, earlier: 1.00, richer: 1.00),
        ExerciseDay(label: "Hard session on a day that called for light", family: .training, call: .light,
                    session: (.hard, 45), steps: nil, earlier: 0.90, richer: 0.90),
        ExerciseDay(label: "Light session on a day that called for hard (training goal)", family: .training, call: .hard,
                    session: (.light, 30), steps: nil, earlier: 0.90, richer: 0.80),
        ExerciseDay(label: "8-minute logged session", family: .general, call: .moderate,
                    session: (.moderate, 8), steps: nil, earlier: 0.90, richer: 0.60),
        ExerciseDay(label: "Rest day after two hard sessions, quiet day", family: .training, call: .earnedRest,
                    session: nil, steps: 0, earlier: 0.45, richer: 0.85),
        ExerciseDay(label: "Rest day after two hard sessions, went for a walk", family: .training, call: .earnedRest,
                    session: nil, steps: 6_000, earlier: 0.60, richer: 0.95),
        ExerciseDay(label: "No session, nothing calling for rest, quiet day", family: .general, call: .moderate,
                    session: nil, steps: 0, earlier: 0.45, richer: 0.45),
        ExerciseDay(label: "No session, 10,000 steps (general goal)", family: .general, call: .moderate,
                    session: nil, steps: 10_000, earlier: 0.70, richer: 0.85),
        ExerciseDay(label: "Recovery goal, a walk-level day, no session", family: .recovery, call: .moderate,
                    session: nil, steps: 6_000, earlier: 0.60, richer: 0.90)
    ]

    private static func richer(_ day: ExerciseDay) -> Double {
        FernletScoring.richerExerciseScore(workoutCount: day.workoutCount, steps: day.steps,
                                           activeEnergyKilocalories: nil, exerciseMinutes: nil, reading: day.reading)
    }

    @Test func everyRowOfThePlansExerciseTable() {
        #expect(Self.table.count == 10)
        for day in Self.table {
            let earlier = FernletScoring.exerciseIntensityScore(workoutCount: day.workoutCount, steps: day.steps)
            #expect(abs(earlier - day.earlier) < 1e-9, "\(day.label): the earlier formula gives \(earlier)")
            #expect(abs(Self.richer(day) - day.richer) < 1e-9, "\(day.label): the richer score is \(Self.richer(day))")
        }
    }

    /// The same rows through `computeBreakdown`: the reading makes the workout part the richer score
    /// and adds the earlier formula as the unweighted entry; without it nothing at all changes.
    @Test func theBreakdownCarriesBothReadings() {
        for day in Self.table { Self.checkBreakdown(day) }
    }

    private static func checkBreakdown(_ day: ExerciseDay) {
        let weights = GoalWeights.forGoal(.strength)
        func breakdown(_ reading: ExerciseScoringReading?) -> ScoreBreakdown {
            FernletScoring.computeBreakdown(
                journalTag: .good, mealCount: 3, workoutCount: day.workoutCount, sleepQuality: .good,
                bottleCount: 6, hydrationTarget: 8, hygiene: [.teethAM, .shower], weights: weights,
                activitySteps: day.steps, exerciseReading: reading)
        }
        let original = FernletScoring.computeBreakdown(
            journalTag: .good, mealCount: 3, workoutCount: day.workoutCount, sleepQuality: .good,
            bottleCount: 6, hydrationTarget: 8, hygiene: [.teethAM, .shower], weights: weights,
            activitySteps: day.steps)
        let unchanged = breakdown(nil)
        #expect(unchanged == original, "\(day.label)")
        #expect(unchanged.components[FernletScoring.legacyWorkoutComponentKey] == nil, "\(day.label)")
        #expect(abs((unchanged.components["workout"] ?? -1) - day.earlier) < 1e-9, "\(day.label)")

        let richer = breakdown(day.reading)
        #expect(abs((richer.components["workout"] ?? -1) - day.richer) < 1e-9, "\(day.label)")
        #expect(richer.components[FernletScoring.legacyWorkoutComponentKey] == original.components["workout"], "\(day.label)")
        #expect(richer.components[FernletScoring.legacyMealComponentKey] == nil, "\(day.label)")
        // The unweighted entry never enters the overall: only the workout part's change does.
        let change = (day.richer - day.earlier) * richer.appliedWeights.workoutWeight
        #expect(abs(richer.overall - (original.overall + change)) < 1e-9, "\(day.label)")
        var others = richer.components
        others[FernletScoring.legacyWorkoutComponentKey] = nil
        others["workout"] = original.components["workout"]
        #expect(others == original.components, "\(day.label)")
    }

    // MARK: - Goal families

    @Test func everyGoalHasItsFamily() {
        let expected: [GoalType: ExerciseGoalFamily] = [
            .strength: .training, .sportsPrep: .training, .bodybuilding: .training,
            .wellness: .general, .exploring: .general, .mentalHealth: .general, .weightManagement: .general,
            .recovery: .recovery
        ]
        #expect(GoalType.allCases.count == 8)
        for goal in GoalType.allCases { #expect(ExerciseGoalFamily(goal: goal) == expected[goal], "\(goal)") }
    }

    /// The tokens are frozen English: they may be stored or compared, and are never drawn.
    @Test func theTokensAreFrozen() {
        #expect(ExerciseDayCall.allCases.map(\.rawValue) == ["earnedRest", "light", "moderate", "hard"])
        #expect(ExerciseGoalFamily.allCases.map(\.rawValue) == ["training", "general", "recovery"])
        #expect(FernletScoring.legacyWorkoutComponentKey == "legacyWorkout")
        #expect(ExerciseDayCall.earnedRest.level == .light)
        #expect(ExerciseDayCall.light.level == .light)
        #expect(ExerciseDayCall.moderate.level == .moderate)
        #expect(ExerciseDayCall.hard.level == .hard)
    }

    private static func score(
        _ family: ExerciseGoalFamily, _ call: ExerciseDayCall?, _ sessions: [(WorkoutIntensity?, Double?)],
        workouts: Int? = nil, steps: Int? = nil
    ) -> Double {
        let reading = ExerciseScoringReading(dayCall: call, goalFamily: family,
                                             sessions: sessions.map { ExerciseSessionReading(level: $0.0, minutes: $0.1) })
        return FernletScoring.richerExerciseScore(workoutCount: workouts ?? sessions.count, steps: steps,
                                                  activeEnergyKilocalories: nil, exerciseMinutes: nil, reading: reading)
    }

    /// Training goals: 1.0 at the level the day called for, 0.90 harder, 0.80 lighter. An earned
    /// rest day calls for light, like any light day.
    @Test func trainingGoalsNeedTheLevelTheDayCalledFor() {
        let expected: [ExerciseDayCall: [WorkoutIntensity: Double]] = [
            .earnedRest: [.light: 1.0, .moderate: 0.90, .hard: 0.90],
            .light: [.light: 1.0, .moderate: 0.90, .hard: 0.90],
            .moderate: [.light: 0.80, .moderate: 1.0, .hard: 0.90],
            .hard: [.light: 0.80, .moderate: 0.80, .hard: 1.0]
        ]
        for call in ExerciseDayCall.allCases {
            for level in WorkoutIntensity.allCases {
                #expect(Self.score(.training, call, [(level, 30)]) == expected[call]?[level], "\(call) \(level)")
            }
        }
    }

    @Test func generalGoalsTakeAnySessionOfFifteenMinutes() {
        for call in ExerciseDayCall.allCases {
            for level in WorkoutIntensity.allCases {
                #expect(Self.score(.general, call, [(level, 15)]) == 1.0, "\(call) \(level)")
                #expect(Self.score(.general, call, [(level, 14.9)]) == 0.60, "\(call) \(level)")
            }
        }
    }

    /// The recovery goal: a light session, or any session on a rest or light day, is 1.0; otherwise 0.90.
    @Test func theRecoveryGoalTakesAnyGentleMovement() {
        for call in ExerciseDayCall.allCases {
            #expect(Self.score(.recovery, call, [(.light, 20)]) == 1.0, "\(call)")
        }
        for level in [WorkoutIntensity.moderate, .hard] {
            #expect(Self.score(.recovery, .earnedRest, [(level, 20)]) == 1.0)
            #expect(Self.score(.recovery, .light, [(level, 20)]) == 1.0)
            #expect(Self.score(.recovery, .moderate, [(level, 20)]) == 0.90)
            #expect(Self.score(.recovery, .hard, [(level, 20)]) == 0.90)
        }
        // No session: a walk-level day is 0.90, a very active one too, a quiet one the earlier 0.45.
        #expect(Self.score(.recovery, .moderate, [], steps: 6_000) == 0.90)
        #expect(Self.score(.recovery, .moderate, [], steps: 10_000) == 0.90)
        #expect(Self.score(.recovery, .moderate, [], steps: 0) == 0.45)
    }

    /// Nothing known about what the day called for (no recent days to read): a training goal's
    /// session scores as before, the other families do not need the call, and no such day is a rest day.
    @Test func aDayWithNoCallScoresATrainingSessionAsBefore() {
        for level in WorkoutIntensity.allCases {
            #expect(Self.score(.training, nil, [(level, 40)]) == 0.90, "\(level)")
            #expect(Self.score(.training, nil, [(level, 40)], steps: 10_000) == 1.0, "\(level): the activity bonus stays")
            #expect(Self.score(.general, nil, [(level, 40)]) == 1.0, "\(level)")
        }
        #expect(Self.score(.recovery, nil, [(.light, 40)]) == 1.0)
        #expect(Self.score(.recovery, nil, [(.hard, 40)]) == 0.90)
        #expect(Self.score(.training, nil, [(.hard, 8)]) == 0.60, "a short session is still movement")
        #expect(Self.score(.training, nil, [], steps: 0) == 0.45, "an unknown call is never a rest day")
    }

    // MARK: - Short sessions

    @Test func aSessionUnderFifteenMinutesReadsAsMovement() {
        for family in ExerciseGoalFamily.allCases {
            // 0.60, or the day's activity score when that is higher (0.45 + 0.25 on a very active day).
            #expect(Self.score(family, .moderate, [(.hard, 8)]) == 0.60, "\(family)")
            #expect(Self.score(family, .moderate, [(.hard, 8)], steps: 6_000) == 0.60, "\(family)")
            #expect(abs(Self.score(family, .moderate, [(.hard, 8)], steps: 10_000) - 0.70) < 1e-9, "\(family)")
        }
        #expect(FernletScoring.fullSessionMinutes == 15)
        #expect(FernletScoring.shortSessionScore == 0.60)
    }

    // MARK: - Unknown counts as before

    /// A workout whose level or length is unknown (an Apple Health import nothing could be read
    /// for) scores exactly as the earlier formula did, activity bonus included, whatever the day's
    /// call. The one exception is ``aFullSessionOfUnknownLevelCountsUnderTheGeneralGoals()``.
    @Test func anUnknownWorkoutScoresAsBefore() {
        let unknown: [[(WorkoutIntensity?, Double?)]] = [
            [(nil, 40)], [(.moderate, nil)], [(nil, nil)], [(.hard, 0)], [(.hard, -5)], [(.hard, .nan)], []
        ]
        for family in ExerciseGoalFamily.allCases {
            for call in ExerciseDayCall.allCases {
                for steps in [nil, 0, 6_000, 10_000] as [Int?] {
                    let earlier = FernletScoring.exerciseIntensityScore(workoutCount: 1, steps: steps)
                    for sessions in unknown {
                        let countsInFull = family == .general && sessions.first?.0 == nil && sessions.first?.1 == 40
                        #expect(Self.score(family, call, sessions, workouts: 1, steps: steps) == (countsInFull ? 1.0 : earlier),
                                "\(family) \(call) \(String(describing: steps)) \(sessions)")
                    }
                }
            }
        }
        #expect(abs(FernletScoring.exerciseIntensityScore(workoutCount: 1, steps: 6_000) - 0.95) < 1e-9)
        #expect(FernletScoring.exerciseIntensityScore(workoutCount: 1, steps: 10_000) == 1.0)
    }

    /// Owner 2026-12-01: the general goals never read the level, so a session of 15 minutes or more
    /// counts in full even when its level is unknown, as the same session logged by hand does. Under
    /// 15 minutes it keeps the earlier score: with no level it is never lowered to movement. The
    /// training and recovery goals still need the level.
    @Test func aFullSessionOfUnknownLevelCountsUnderTheGeneralGoals() {
        for call in ExerciseDayCall.allCases.map(Optional.some) + [nil] {
            #expect(Self.score(.general, call, [(nil, 15)]) == 1.0, "\(String(describing: call))")
            #expect(Self.score(.general, call, [(nil, 40)]) == 1.0, "\(String(describing: call))")
            #expect(Self.score(.general, call, [(nil, 14.9)]) == 0.90, "\(String(describing: call))")
            #expect(Self.score(.general, call, [(nil, 14.9)], steps: 10_000) == 1.0)
            #expect(Self.score(.training, call, [(nil, 40)]) == 0.90, "\(String(describing: call))")
            #expect(Self.score(.recovery, call, [(nil, 40)]) == 0.90, "\(String(describing: call))")
        }
    }

    /// The two activity tiers are the earlier formula's own: 0.45, 0.60 and 0.70 with no workout.
    @Test func theActivityTiersAreTheEarlierFormulasOwn() {
        let steps: [Int?] = [nil, 0, 5_999, 6_000, 9_999, 10_000]
        let energy: [Double?] = [nil, 0, 249, 250, 499, 500]
        let minutes: [Double?] = [nil, 0, 14, 15, 29, 30]
        for s in steps {
            for e in energy {
                for m in minutes {
                    let tier = FernletScoring.activityTier(steps: s, activeEnergyKilocalories: e, exerciseMinutes: m)
                    let earlier = FernletScoring.exerciseIntensityScore(
                        workoutCount: 0, steps: s, activeEnergyKilocalories: e, exerciseMinutes: m)
                    #expect(abs(earlier - (0.45 + [0, 0.15, 0.25][tier])) < 1e-9, "\(String(describing: s)) \(String(describing: e)) \(String(describing: m))")
                }
            }
        }
    }

    // MARK: - Rest only when earned

    @Test func restCountsOnlyWhenEarned() {
        for family in ExerciseGoalFamily.allCases {
            #expect(Self.score(family, .earnedRest, [], steps: 0) == 0.85, "\(family)")
            #expect(Self.score(family, .earnedRest, []) == 0.85, "\(family): no Apple Health activity at all")
            #expect(Self.score(family, .earnedRest, [], steps: 6_000) == 0.95, "\(family)")
            #expect(Self.score(family, .earnedRest, [], steps: 10_000) == 0.95, "\(family)")
        }
        // A day that called for light for another reason (low energy, a deload week) is not a rest day.
        #expect(Self.score(.training, .light, [], steps: 0) == 0.45)
        #expect(abs(Self.score(.training, .light, [], steps: 6_000) - 0.60) < 1e-9)
        #expect(abs(Self.score(.training, .light, [], steps: 10_000) - 0.70) < 1e-9)
        #expect(Self.score(.general, .light, [], steps: 0) == 0.45)
        #expect(FernletScoring.earnedRestScore == 0.85)
        #expect(FernletScoring.earnedRestWithWalkScore == 0.95)
    }

    // MARK: - More never lowers

    /// One more session never lowers the day, and a more active day never lowers it.
    @Test func oneMoreSessionOrAMoreActiveDayNeverLowersTheScore() {
        let candidates: [(WorkoutIntensity?, Double?)] = [
            (.light, 8), (.light, 30), (.moderate, 30), (.hard, 30), (.hard, 10), (nil, 30), (.moderate, nil)
        ]
        var checked = 0
        for family in ExerciseGoalFamily.allCases {
            for call in ExerciseDayCall.allCases {
                for first in candidates {
                    for second in candidates {
                        var previous = 0.0
                        for steps in [0, 6_000, 10_000] {
                            let one = Self.score(family, call, [first], steps: steps)
                            let two = Self.score(family, call, [first, second], steps: steps)
                            #expect(two >= one, "\(family) \(call) \(first) + \(second) at \(steps)")
                            #expect(two >= Self.score(family, call, [second], steps: steps))
                            #expect(one >= previous, "\(family) \(call) \(first): \(steps) steps lowered it")
                            #expect(one >= 0 && one <= 1 && two <= 1)
                            previous = one
                            checked += 1
                        }
                    }
                }
            }
        }
        #expect(checked == 3 * 4 * 7 * 7 * 3)
    }

    // MARK: - Sick days and the period adjustment

    @Test func aSickDayStillGivesExerciseNoWeight() {
        let weights = GoalWeights.forGoal(.strength)
        func breakdown(_ reading: ExerciseScoringReading?, workouts: Int) -> ScoreBreakdown {
            FernletScoring.computeBreakdown(
                journalTag: .tired, mealCount: 2, workoutCount: workouts, sleepQuality: .ok, bottleCount: 5,
                hydrationTarget: 8, hygiene: [.shower], weights: weights, isSick: true, exerciseReading: reading)
        }
        for day in Self.table {
            let with = breakdown(day.reading, workouts: day.workoutCount)
            let without = breakdown(nil, workouts: day.workoutCount)
            #expect(with.appliedWeights == weights.adjustedForSickness(true), "\(day.label): the sick-day split moved")
            #expect(with.appliedWeights.workoutWeight == 0, "\(day.label)")
            #expect(with.overall == without.overall, "\(day.label): exercise moved a sick day's score")
        }
    }

    @Test func thePeriodAdjustmentIsUntouched() {
        let weights = GoalWeights.forGoal(.wellness)
        let reading = ExerciseScoringReading(dayCall: .earnedRest, goalFamily: .general)
        func breakdown(_ adjustment: PeriodScoringAdjustment?) -> ScoreBreakdown {
            guard let adjustment else {
                return FernletScoring.computeBreakdown(
                    journalTag: .good, mealCount: 3, workoutCount: 0, sleepQuality: .good, bottleCount: 6,
                    hydrationTarget: 8, hygiene: [.shower], weights: weights, exerciseReading: reading)
            }
            return FernletScoring.computeBreakdown(
                journalTag: .good, mealCount: 3, workoutCount: 0, sleepQuality: .good, bottleCount: 6,
                hydrationTarget: 8, hygiene: [.shower], weights: weights, periodAdjustment: adjustment,
                exerciseReading: reading)
        }
        // `.none` is the identity with the reading too.
        #expect(breakdown(PeriodScoringAdjustment.none) == breakdown(nil))
        // A suggested leniency still moves 30% of the workout weight, exactly as before the reading.
        let lenient = breakdown(PeriodScoringAdjustment(phase: .unknown, hydrationRelief: .none, leniency: .suggested))
        #expect(lenient.appliedWeights == weights.adjustedForPeriod(.suggested))
        #expect(lenient.components["workout"] == 0.85, "the adjustment changes weights, never the part")
    }
}
