//
//  RicherScoringInputsTests.swift
//  FernletTests
//
//  Richer scoring, parts 2 and 3 (owner's picks 2026-12-01): what the app hands the food and
//  exercise formulas. Every input goes through the one builder
//  (`DiaryStore.scoringInputs(for:journals:)`), so this file pins the builder: what the day called
//  for and why (rest only when earned), which sessions have a known level, when a meal's data
//  counts, the never-entered body profile, Weight Management measured against maintenance, the
//  saved day's unweighted readings and the period bridge reading them. The formulas themselves are
//  pinned in `RicherExerciseScoringTests` and `RicherFoodScoringTests`.
//

import Foundation
import Testing
import FernletDomainModel
import FernletScoring
@testable import FernletPersistence
import LocalPersistence
import DiaryStore
import PeriodContextBridge
@testable import Fernlet

@MainActor
struct RicherScoringInputsTests {

    // MARK: - Fixtures

    /// A strength session logged by hand. Its RPE is 7 unless a test says otherwise, so its level is
    /// one somebody set (`DayScoringInputs.levelWasSet`); 7 is also the readiness load's neutral
    /// value, so the load is what it would be with no RPE.
    private static func session(_ level: WorkoutIntensity, minutes: Int? = 60, rpe: Double? = 7,
                                healthKitUUID: UUID? = nil, authored: Bool? = nil) -> Workout {
        Workout(name: "Session", type: .fullBody, exercises: "Squat", rpe: rpe, notes: "", duration: minutes,
                healthKitUUID: healthKitUUID, healthKitAuthored: authored, intensity: level)
    }

    private static func day(_ key: String, workouts: [Workout] = [], tag: FeelingTag? = nil, sleep: SleepLog? = nil,
                            meals: Int = 0, body: HealthBodyContext? = nil) -> (String, FernletDay) {
        var day = FernletDay(date: key, meals: (0..<meals).map { _ in MealParser.parse("toast") }, workouts: workouts,
                             journals: tag.map { [JournalEntry(text: "A day.", tag: $0)] } ?? [], sleep: sleep)
        if let body { day.healthContext = HealthDailyContext(body: body) }
        return (key, day)
    }

    private static func call(_ days: [(String, FernletDay)], sick: Bool = false) -> ExerciseDayCall? {
        DerivedSignalFactory.exerciseDayCall(from: days, dayKey: days.last?.0 ?? "", isSick: sick)
    }

    private static func readiness(_ days: [(String, FernletDay)], sick: Bool = false) -> String? {
        DerivedSignalFactory.makeSignals(from: days, todayKey: days.last?.0 ?? "", isSickToday: sick)
            .first { $0.signalName == "intensityReadiness" }?.value
    }

    private static func key(_ store: FernletStore, daysBack: Int) throws -> String {
        try #require(BodybuildingWeeks.dayKey(store.todayKey, addingDays: -daysBack, calendar: BodybuildingWeeks.calendar()))
    }

    // MARK: - What the day called for, and why

    @Test func restIsEarnedByTwoHardSessionsOrAHeavyLoad() {
        // Two hard sessions in the two days before.
        let afterTwoHard = [Self.day("2026-11-17", workouts: [Self.session(.hard)]),
                            Self.day("2026-11-18", workouts: [Self.session(.hard)]),
                            Self.day("2026-11-19", tag: .neutral)]
        #expect(Self.call(afterTwoHard) == .earnedRest)
        #expect(Self.readiness(afterTwoHard) == "ready for light")
        // One very long hard session: 200 min × 1.35 = 270 load, over the 260 mark.
        let afterHeavyLoad = [Self.day("2026-11-18", workouts: [Self.session(.hard, minutes: 200)]),
                              Self.day("2026-11-19", tag: .good)]
        #expect(Self.call(afterHeavyLoad) == .earnedRest)
        // One ordinary hard session is not enough.
        let afterOneHard = [Self.day("2026-11-18", workouts: [Self.session(.hard)], tag: .good),
                            Self.day("2026-11-19", tag: .good)]
        #expect(Self.call(afterOneHard) != .earnedRest)
        #expect(Self.call(afterOneHard) != .light)
    }

    @Test func theWatchSayingRecoverIsARestDay() {
        // Resting heart rate 95 and HRV 10 after a night rated good: recovery (0 + 0 + 0.86) / 3 = 0.29.
        let strained = HealthBodyContext(sleepHours: 8, restingHeartRateBPM: 95, heartRateVariabilityMS: 10)
        let days = [Self.day("2026-11-18", tag: .good, sleep: SleepLog(hours: 8, quality: .good, note: ""), body: strained),
                    Self.day("2026-11-19", tag: .good)]
        #expect(Self.call(days) == .earnedRest)
        #expect(Self.readiness(days) == "ready for light")
    }

    @Test func lowEnergyAloneIsNotARestDay() {
        // A short night rated poor and a hard day in the journal, with no training at all.
        let days = [Self.day("2026-11-18", tag: .hard, sleep: SleepLog(hours: 4, quality: .poor, note: "")),
                    Self.day("2026-11-19", tag: .hard)]
        #expect(Self.readiness(days) == "ready for light")
        #expect(Self.call(days) == .light, "low energy alone counted as earned rest")
        // The exercise part of such a day with no session is the earlier 0.45, not the rest day's 0.85.
        let reading = ExerciseScoringReading(dayCall: Self.call(days), goalFamily: .training)
        #expect(FernletScoring.richerExerciseScore(workoutCount: 0, steps: 0, activeEnergyKilocalories: nil,
                                                   exerciseMinutes: nil, reading: reading) == 0.45)
    }

    @Test func theOtherReadinessLinesMapStraightAcross() {
        let steady = [Self.day("2026-11-18", tag: .neutral, sleep: SleepLog(hours: 7, quality: .ok, note: "")),
                      Self.day("2026-11-19", tag: .neutral)]
        #expect(Self.readiness(steady) == "ready for moderate")
        #expect(Self.call(steady) == .moderate)

        let fresh = [Self.day("2026-11-18", tag: .bright, sleep: SleepLog(hours: 8, quality: .great, note: ""), meals: 3),
                     Self.day("2026-11-19", tag: .bright, sleep: SleepLog(hours: 8, quality: .great, note: ""), meals: 3)]
        #expect(Self.readiness(fresh) == "ready for hard")
        #expect(Self.call(fresh) == .hard)

        // An unwell day reads light (exercise has no weight then), never an earned rest day.
        #expect(Self.readiness(steady, sick: true) == "needs rest")
        #expect(Self.call(steady, sick: true) == .light)
        // Nothing to read: no call at all.
        let bare = [("2026-11-19", FernletDay(date: "2026-11-19"))]
        #expect(Self.readiness(bare) == "insufficient data")
        #expect(Self.call(bare) == nil)
        #expect(Self.call([]) == nil)
    }

    /// A session never changes what its own day called for: the call is read as the day stood before
    /// its sessions. The readiness line itself still counts them, exactly as it did.
    @Test func aDaysOwnSessionsAreLeftOutOfItsCall() {
        let before = [Self.day("2026-11-18", tag: .neutral, sleep: SleepLog(hours: 7, quality: .ok, note: "")),
                      Self.day("2026-11-19", tag: .neutral)]
        let after = [before[0],
                     Self.day("2026-11-19", workouts: [Self.session(.hard), Self.session(.hard)], tag: .neutral)]
        #expect(Self.call(before) == .moderate)
        #expect(Self.call(after) == .moderate, "the day's own hard sessions made it a rest day")
        #expect(Self.readiness(after) == "ready for light", "the readiness line changed")
    }

    // MARK: - The day call through the store

    @Test func aRestDayAfterTwoHardSessionsCountsThroughTheStore() throws {
        let store = makeTestStore()
        store.settings.selectedGoal = .strength
        #expect(store.diary.exerciseDayCall(for: store.day) == nil, "nothing logged yet")
        #expect(!store.restingTodayCounts)
        store.diary.appendWorkout(Self.session(.hard), date: try Self.key(store, daysBack: 2))
        store.diary.appendWorkout(Self.session(.hard), date: try Self.key(store, daysBack: 1))
        #expect(store.diary.exerciseDayCall(for: store.day) == .earnedRest)
        #expect(store.restingTodayCounts)
        let rest = store.scoreBreakdown(for: store.day)
        #expect(rest.components["workout"] == 0.85)
        #expect(rest.components[FernletScoring.legacyWorkoutComponentKey] == 0.45)
        #expect(store.score == rest.overall, "Home and the builder differ")

        // A light session on the rest day fits it; the line goes once a session is logged.
        store.diary.appendWorkout(Self.session(.light, minutes: 30), date: store.todayKey)
        #expect(!store.restingTodayCounts)
        #expect(store.diary.exerciseDayCall(for: store.day) == .earnedRest, "today's session changed today's call")
        #expect(store.scoreBreakdown(for: store.day).components["workout"] == 1.0)
        #expect(store.scoreBreakdown(for: store.day).components[FernletScoring.legacyWorkoutComponentKey] == 0.9)
    }

    /// "The last three days" are calendar days for the score: sessions from last week do not make
    /// today a rest day, even when no day in between has a row.
    @Test func staleSessionsDoNotEarnRest() throws {
        let store = makeTestStore()
        let fiveBack = try Self.key(store, daysBack: 5)
        let fourBack = try Self.key(store, daysBack: 4)
        store.diary.appendWorkout(Self.session(.hard), date: fiveBack)
        store.diary.appendWorkout(Self.session(.hard), date: fourBack)
        #expect(store.diary.exerciseDayCall(for: store.day) == nil)
        #expect(!store.restingTodayCounts)
        #expect(store.scoreBreakdown(for: store.day).components["workout"] == 0.45)
        // Read by rows alone, the same history would have called it earned.
        let rows = [(fiveBack, store.loadDay(for: fiveBack)), (fourBack, store.loadDay(for: fourBack)),
                    (store.todayKey, store.day)]
        #expect(DerivedSignalFactory.exerciseDayCall(from: rows, dayKey: store.todayKey, isSick: false) == .earnedRest)
    }

    @Test func aPastDayReadsItsOwnTwoDaysBefore() throws {
        let store = makeTestStore()
        let past = try Self.key(store, daysBack: 10)
        store.diary.appendWorkout(Self.session(.hard), date: try Self.key(store, daysBack: 12))
        store.diary.appendWorkout(Self.session(.hard), date: try Self.key(store, daysBack: 11))
        store.addJournal(text: "Rested.", tag: .good, date: past)
        #expect(store.diary.exerciseDayCall(for: store.loadDay(for: past)) == .earnedRest)
        #expect(store.scoreBreakdown(for: store.loadDay(for: past)).components["workout"] == 0.85)
        #expect(store.diary.exerciseDayCall(for: store.day) == nil, "today is not that day")
    }

    @Test func aDeloadWeekNeverCallsForMoreThanLight() throws {
        #expect(DayScoringInputs.dayCall(.hard, inDeloadWeek: true) == .light)
        #expect(DayScoringInputs.dayCall(.moderate, inDeloadWeek: true) == .light)
        #expect(DayScoringInputs.dayCall(.light, inDeloadWeek: true) == .light)
        #expect(DayScoringInputs.dayCall(nil, inDeloadWeek: true) == .light)
        #expect(DayScoringInputs.dayCall(.earnedRest, inDeloadWeek: true) == .earnedRest)
        for call in [ExerciseDayCall.hard, .moderate, .light, .earnedRest] {
            #expect(DayScoringInputs.dayCall(call, inDeloadWeek: false) == call)
        }
        #expect(DayScoringInputs.dayCall(nil, inDeloadWeek: false) == nil)

        let store = makeTestStore()
        store.settings.selectedGoal = .bodybuilding
        store.addJournal(text: "Steady.", tag: .neutral, date: try Self.key(store, daysBack: 1))
        store.addJournal(text: "Steady.", tag: .neutral)
        #expect(store.diary.exerciseDayCall(for: store.day) == .moderate)
        store.markDeloadWeek(start: store.todayKey, isDeload: true)
        #expect(store.diary.exerciseDayCall(for: store.day) == .light)
        #expect(!store.restingTodayCounts, "a deload day with no session is not an earned rest day")
        // A moderate session in the deload week is harder than the day called for: 0.90.
        store.diary.appendWorkout(Self.session(.moderate, minutes: 40), date: store.todayKey)
        #expect(store.scoreBreakdown(for: store.day).components["workout"] == 0.90)
    }

    @Test func anUnwellDayIsNeverAnEarnedRestDay() throws {
        let store = makeTestStore()
        store.settings.selectedGoal = .strength
        store.diary.appendWorkout(Self.session(.hard), date: try Self.key(store, daysBack: 2))
        store.diary.appendWorkout(Self.session(.hard), date: try Self.key(store, daysBack: 1))
        #expect(store.restingTodayCounts)
        let well = store.scoreBreakdown(for: store.day)
        store.setSick(true, on: store.todayKey)
        #expect(!store.restingTodayCounts)
        #expect(store.diary.exerciseDayCall(for: store.day) == .light)
        let sick = store.scoreBreakdown(for: store.day)
        #expect(sick.appliedWeights == GoalWeights.forGoal(.strength).adjustedForSickness(true), "the sick-day split moved")
        #expect(sick.appliedWeights.workoutWeight == 0)
        #expect(well.appliedWeights.workoutWeight == 0.28)
    }

    // MARK: - Sessions

    @Test func anImportedWorkoutHasNoLevelAndScoresAsBefore() throws {
        let imported = Self.session(.moderate, minutes: 45, healthKitUUID: UUID())
        let authored = Self.session(.hard, minutes: 50, healthKitUUID: UUID(), authored: true)
        let noLength = Self.session(.hard, minutes: nil)
        var newerToken = Self.session(.moderate, minutes: 30)
        newerToken.unknownIntensityToken = "extreme"
        #expect(imported.isHealthImported)
        #expect(DayScoringInputs.exerciseSessions(for: [imported, authored, noLength, newerToken], goal: .strength) == [
            ExerciseSessionReading(level: nil, minutes: 45),
            ExerciseSessionReading(level: .hard, minutes: 50),
            ExerciseSessionReading(level: .hard, minutes: nil),
            ExerciseSessionReading(level: nil, minutes: 30)
        ])

        let store = makeTestStore()
        store.settings.selectedGoal = .strength
        store.addJournal(text: "Steady.", tag: .neutral, date: try Self.key(store, daysBack: 1))
        store.addJournal(text: "Steady.", tag: .neutral)
        store.diary.appendWorkout(imported, date: store.todayKey)
        let inputs = store.diary.scoringInputs(for: store.day)
        #expect(inputs.exerciseReading == ExerciseScoringReading(
            dayCall: .moderate, goalFamily: .training, sessions: [ExerciseSessionReading(level: nil, minutes: 45)]))
        let breakdown = inputs.breakdown()
        #expect(breakdown.components["workout"] == 0.9, "an Apple Health import moved")
        #expect(breakdown.components[FernletScoring.legacyWorkoutComponentKey] == 0.9)

        // With an active day the bonus is still there: 0.9 + 0.1.
        var active = store.day
        active.healthContext = HealthDailyContext(activity: HealthActivitySummary(steps: 12_000))
        #expect(store.scoreBreakdown(for: active).components["workout"] == 1.0)
    }

    @Test func theGoalsFamilyAndTheSessionsReachTheReading() {
        let store = makeTestStore()
        store.diary.appendWorkout(Self.session(.hard, minutes: 40), date: store.todayKey)
        for (goal, family) in [(GoalType.wellness, ExerciseGoalFamily.general), (.sportsPrep, .training), (.recovery, .recovery)] {
            store.settings.selectedGoal = goal
            let reading = store.diary.scoringInputs(for: store.day).exerciseReading
            #expect(reading.goalFamily == family)
            #expect(reading.sessions == [ExerciseSessionReading(level: .hard, minutes: 40)])
        }
        // Any session of 15 minutes or more is a full day for a general goal.
        store.settings.selectedGoal = .wellness
        #expect(store.scoreBreakdown(for: store.day).components["workout"] == 1.0)
    }

    // MARK: - A length for a session logged without one (owner's pick 2026-12-01, option 3)

    /// A strength session with `lines` and no minutes, at a level somebody set.
    private static func lifted(_ lines: [String], level: WorkoutIntensity = .moderate, minutes: Int? = nil) -> Workout {
        Workout(name: "Session", type: .fullBody, exercises: lines.joined(separator: "\n"), rpe: 7, notes: "",
                duration: minutes, intensity: level)
    }

    private static func minutes(of workout: Workout, goal: GoalType = .strength) -> Double? {
        DayScoringInputs.exerciseSessions(for: [workout], goal: goal).first?.minutes
    }

    @Test func aSessionWithNoMinutesTakesItsLengthFromItsSets() throws {
        // Squat is a hinge-or-squat lift (180 s between sets under a strength goal), bench press a
        // push (120 s as an accessory), a name the catalog does not know rests 90 s.
        // 3 x 45 + 2 x 180 = 495 s; 3 x 45 + 2 x 120 = 375 s; 3 x 45 + 2 x 90 = 315 s; two changeovers.
        let nine = Self.lifted(["Back squat - 3 x 5 @ 185 lb", "Bench press 3x8 @135", "Cable thing - 3 x 12"])
        let estimate = try #require(Self.minutes(of: nine))
        #expect(abs(estimate - Double(495 + 375 + 315 + 120) / 60) < 0.001)

        // Five sets across two lifts: 495 + (2 x 45 + 120) + 60 = 765 s, under fifteen minutes, so no
        // length at all. A guess never turns a session into "movement".
        #expect(Self.minutes(of: Self.lifted(["Back squat - 3 x 5", "Bench press - 2 x 5"])) == nil)

        // Nothing to read: a name alone, a treadmill line, no lines.
        #expect(Self.minutes(of: Self.lifted(["Leg day"])) == nil)
        #expect(Self.minutes(of: Self.lifted(["Treadmill 3.5 mph 5% incline"])) == nil)
        #expect(Self.minutes(of: Self.lifted([])) == nil)

        // Minutes on the row always win, short ones included.
        #expect(Self.minutes(of: Self.lifted(["Back squat - 9 x 5"], minutes: 8)) == 8)
        #expect(Self.minutes(of: Self.lifted(["Leg day"], minutes: 50)) == 50)
    }

    @Test func theEstimateReadsWhatWasDoneHoldsAndNamedMinutes() throws {
        // "(did …)" is what happened: two sets, not the four the line planned. 2 x 45 + 180 = 270 s.
        let done = WorkoutSessionTime.estimatedMinutes(
            ofLogged: Self.lifted(["Back squat - 4 x 5 @ 185 lb (did 5 @ 185, 4 @ 185)"]), goal: .strength)
        #expect(done == 270.0 / 60)
        // A hold counts its own seconds and the lead-in: 3 x (30 + 5) + 2 x 90 = 285 s.
        let hold = WorkoutSessionTime.estimatedMinutes(ofLogged: Self.lifted(["Mystery hold - 3 x 30 s"]), goal: .strength)
        #expect(hold == 285.0 / 60)
        // A line that names its minutes counts them, and "3 sets" with no reps counts three sets.
        let mixed = WorkoutSessionTime.estimatedMinutes(
            ofLogged: Self.lifted(["Rowing machine - 20 min", "Cable thing 3 sets"]), goal: .strength)
        #expect(mixed == Double(1200 + 315 + 60) / 60)
        // The goal's own rests: the same nine sets are shorter under a recovery goal.
        let nine = Self.lifted(["Back squat - 3 x 5", "Bench press - 3 x 8", "Cable thing - 3 x 12"])
        let strength = try #require(WorkoutSessionTime.estimatedMinutes(ofLogged: nine, goal: .strength))
        let recovery = try #require(WorkoutSessionTime.estimatedMinutes(ofLogged: nine, goal: .recovery))
        #expect(recovery < strength)
        // Bounded: a line cannot claim more than twenty sets, a row more than sixty-four lines.
        let huge = Self.lifted(Array(repeating: "Cable thing - 99 x 5", count: 200))
        let capped = try #require(WorkoutSessionTime.estimatedMinutes(ofLogged: huge, goal: .strength))
        #expect(capped == Double(64 * (20 * 45 + 19 * 90) + 63 * 60) / 60)
    }

    @Test func aSessionLoggedWithoutMinutesReachesTheGoalTable() throws {
        let store = makeTestStore()
        store.settings.selectedGoal = .strength
        store.addJournal(text: "Steady.", tag: .neutral, date: try Self.key(store, daysBack: 1))
        store.addJournal(text: "Steady.", tag: .neutral)
        #expect(store.diary.exerciseDayCall(for: store.day) == .moderate)
        let nineSets = ["Back squat - 3 x 5", "Bench press - 3 x 8", "Barbell row - 3 x 8"]

        // "Already did this — log it": the plan's lines at the plan's level, no minutes.
        var alreadyDone = Workout(name: "Full body", type: .fullBody, exercises: nineSets.joined(separator: "\n"),
                                  rpe: nil, notes: "", duration: nil, loggedFromGuidedSession: true, intensity: .moderate)
        var day = store.day
        day.workouts = [alreadyDone]
        #expect(store.scoreBreakdown(for: day).components["workout"] == 1.0, "fits the day")
        #expect(store.scoreBreakdown(for: day).components[FernletScoring.legacyWorkoutComponentKey] == 0.9)
        alreadyDone.intensity = .light
        day.workouts = [alreadyDone]
        #expect(store.scoreBreakdown(for: day).components["workout"] == 0.80, "lighter than the day called for")

        // By hand with an RPE: the table. Five sets: as before, never "movement".
        day.workouts = [Self.lifted(nineSets)]
        #expect(store.scoreBreakdown(for: day).components["workout"] == 1.0)
        day.workouts = [Self.lifted(["Back squat - 3 x 5", "Bench press - 2 x 5"])]
        #expect(store.scoreBreakdown(for: day).components["workout"] == 0.9)
        day.workouts = [Self.lifted(["Leg day"], level: .hard)]
        #expect(store.scoreBreakdown(for: day).components["workout"] == 0.9, "no sets to read: as before")

        // A general goal takes any full session as a full day.
        store.settings.selectedGoal = .wellness
        day.workouts = [Self.lifted(nineSets, level: .hard)]
        #expect(store.scoreBreakdown(for: day).components["workout"] == 1.0)
    }

    // MARK: - A level nobody set (owner's pick 2026-12-01: it scores as before)

    @Test func aLevelNobodySetIsUnknownWhereTheLevelIsRead() {
        let byHandNoRPE = Self.session(.moderate, minutes: 45, rpe: nil)
        let byHandWithRPE = Self.session(.moderate, minutes: 45, rpe: 6)
        var ticked = Self.session(.moderate, minutes: 45, rpe: nil)
        ticked.plannedWorkoutID = UUID()
        var planRun = ticked
        planRun.loggedFromGuidedSession = true
        var planEditedToHard = ticked
        planEditedToHard.intensity = .hard
        var guided = Self.session(.moderate, minutes: 45, rpe: nil)
        guided.loggedFromGuidedSession = true
        let lightByHand = Self.session(.light, minutes: 45, rpe: nil)
        let trackedRun = Workout(name: "Run", type: .cardio, mode: .activity, activityType: .running, exercises: "",
                                 rpe: nil, notes: "", duration: 30, intensity: .moderate)
        let rows = [byHandNoRPE, byHandWithRPE, ticked, planRun, planEditedToHard, guided, lightByHand, trackedRun]
        let known: [WorkoutIntensity?] = [nil, .moderate, nil, nil, .hard, .moderate, .light, .moderate]
        for goal in [GoalType.strength, .sportsPrep, .bodybuilding, .recovery] {
            #expect(DayScoringInputs.exerciseSessions(for: rows, goal: goal).map(\.level) == known, "\(goal)")
        }
        // A general goal never reads the level, so an unset one is passed as saved and costs nothing.
        for goal in [GoalType.wellness, .exploring, .mentalHealth, .weightManagement] {
            #expect(DayScoringInputs.exerciseSessions(for: rows, goal: goal).map(\.level) == rows.map(\.intensity), "\(goal)")
        }
    }

    @Test func aLevelNobodySetScoresAsBeforeThroughTheStore() throws {
        let store = makeTestStore()
        store.settings.selectedGoal = .strength
        // Two hard sessions make today a rest day: a moderate session is harder than it called for.
        store.diary.appendWorkout(Self.session(.hard), date: try Self.key(store, daysBack: 2))
        store.diary.appendWorkout(Self.session(.hard), date: try Self.key(store, daysBack: 1))
        var day = store.day
        let active = HealthDailyContext(activity: HealthActivitySummary(steps: 12_000))

        day.workouts = [Self.session(.moderate, minutes: 45, rpe: 6)]
        #expect(store.scoreBreakdown(for: day).components["workout"] == 0.90, "a level somebody set: the table")
        day.healthContext = active
        #expect(store.scoreBreakdown(for: day).components["workout"] == 0.90, "the table number is flat")

        var ticked = Self.session(.moderate, minutes: 45, rpe: nil)
        ticked.plannedWorkoutID = UUID()
        for unset in [Self.session(.moderate, minutes: 45, rpe: nil), ticked] {
            day.healthContext = nil
            day.workouts = [unset]
            #expect(store.scoreBreakdown(for: day).components["workout"] == 0.9, "as before")
            day.healthContext = active
            #expect(store.scoreBreakdown(for: day).components["workout"] == 1.0, "as before, activity bonus included")
        }

        // Under a general goal the same rows are a full day, as they were before this rule.
        store.settings.selectedGoal = .wellness
        day.healthContext = nil
        day.workouts = [ticked]
        #expect(store.scoreBreakdown(for: day).components["workout"] == 1.0)
    }

    // MARK: - Meals: which data counts

    private static func typed(_ text: String = "toast and jam") -> Meal { MealParser.parse(text) }

    private static func detailed(protein: Int = 30, carbs: Int = 50, fat: Int = 12, fibre: Double? = nil,
                                 groups: [PlainFoodGroup?] = []) -> Meal {
        var micro = Micronutrients()
        micro.fiber = fibre
        let components = groups.map {
            MealComponentSnapshot(name: "Food", quantity: 1, unit: "serving", macros: Macros(protein: 5, carbs: 5, fat: 1),
                                  micronutrients: Micronutrients(), foodGroup: $0)
        }
        return Meal(name: "Plate", mealType: .lunch, macros: Macros(protein: protein, carbs: carbs, fat: fat),
                    micronutrientSnapshot: micro, componentSnapshots: components, quality: .good,
                    confidence: MealConfidence.logged.token, note: "", source: MealLogSource.manual)
    }

    @Test func aDayTypedByNameScoresExactlyAsBefore() {
        let store = makeTestStore()
        store.diary.markBodyProfileSaved()
        for (count, expected) in [(1, 0.40), (2, 0.75), (3, 0.90), (4, 0.90)] {
            // The keyword path fills micronutrients from the catalog; they are left out with the macros.
            var meal = Self.typed()
            meal.micronutrientSnapshot.fiber = 12
            store.day.meals = Array(repeating: meal, count: count)
            let inputs = store.diary.scoringInputs(for: store.day)
            #expect(inputs.foodReading == FoodScoringReading(), "\(count) meals")
            let breakdown = inputs.breakdown()
            #expect(breakdown.components["meal"] == expected, "\(count) meals")
            #expect(breakdown.components[FernletScoring.legacyMealComponentKey] == expected, "\(count) meals")
        }
    }

    @Test func whichMealsCarryDetailedNutrition() {
        let detailedTokens: Set<MealConfidence> = [.reviewed, .corrected, .foodMatch, .recipe, .logged, .savedProduct,
                                                   .scannedProduct, .scannedLabel, .suggestedFood]
        for token in MealConfidence.allCases {
            var meal = Self.typed()
            meal.confidence = token.token
            #expect(DayScoringInputs.carriesDetailedNutrition(meal) == detailedTokens.contains(token), "\(token)")
        }
        #expect(MealConfidence.allCases.count == 13)
        // A legacy English stamp reads the same as its token; a stamp nobody knows carries nothing.
        var legacy = Self.typed()
        legacy.confidence = "Estimated"
        #expect(!DayScoringInputs.carriesDetailedNutrition(legacy))
        legacy.confidence = "Logged"
        #expect(DayScoringInputs.carriesDetailedNutrition(legacy))
        legacy.confidence = "high"
        #expect(!DayScoringInputs.carriesDetailedNutrition(legacy))
        // A meal built from foods is detailed whatever its stamp.
        var built = Self.detailed(groups: [.grains])
        built.confidence = MealConfidence.estimated.token
        #expect(DayScoringInputs.carriesDetailedNutrition(built))
    }

    @Test func aPartIsUnknownWhenFewerThanHalfTheMealsCarryItsData() {
        func reading(_ meals: [Meal], energy: Int? = nil) -> FoodScoringReading {
            DayScoringInputs.foodReading(meals: meals, proteinTarget: 100, fibreTarget: 30, energyTarget: energy)
        }
        #expect(reading([]) == FoodScoringReading())
        // One detailed meal of three: nothing is known. 30 + 2 × the keyword guess is never read.
        #expect(reading([Self.detailed(), Self.typed(), Self.typed()]) == FoodScoringReading())
        // One of two (exactly half) and two of three: protein is known, from the day's total as the rings add it.
        let half = reading([Self.detailed(protein: 30), Self.detailed(protein: 50)])
        #expect(half.proteinToTarget == 0.8)
        let twoOfThree = [Self.detailed(protein: 30), Self.detailed(protein: 30), Self.typed()]
        let total = twoOfThree.reduce(0) { $0 + $1.macros.protein }
        #expect(reading(twoOfThree).proteinToTarget == Double(total) / 100)
        #expect(reading([Self.detailed(), Self.typed()]).proteinToTarget != nil)
        // Fibre needs the figure on at least half the meals.
        #expect(reading([Self.detailed(fibre: 9), Self.detailed(), Self.detailed()]).fibreToTarget == nil)
        #expect(reading([Self.detailed(fibre: 9), Self.detailed(fibre: 15), Self.detailed()]).fibreToTarget == 0.8)
        // The food groups need a stamped food in at least half the meals.
        let oneStamped = reading([Self.detailed(groups: [.vegetables]), Self.detailed(), Self.detailed()])
        #expect(oneStamped.foodGroupCount == nil && oneStamped.hasVegetableOrFruit == nil)
        let twoStamped = reading([Self.detailed(groups: [.grains, .proteinFoods]), Self.detailed(groups: [.grains, .dairy, nil]),
                                  Self.detailed()])
        #expect(twoStamped.foodGroupCount == 3)
        #expect(twoStamped.hasVegetableOrFruit == false)
        #expect(reading([Self.detailed(groups: [.fruit])]).hasVegetableOrFruit == true)
        // A food with no group (a drink, a mixed dish, a meal from before the stamp) adds nothing.
        #expect(reading([Self.detailed(groups: [nil, nil])]).foodGroupCount == nil)
        // Energy is read only with a target, against the day's total.
        let plate = Self.detailed(protein: 30, carbs: 50, fat: 12)
        #expect(plate.calories == 428)
        #expect(reading([plate]).energyToTarget == nil)
        #expect(reading([plate], energy: 2_140).energyToTarget == 0.2)
        #expect(reading([plate], energy: 0).energyToTarget == nil)
    }

    @Test func aStrongDetailedDayThroughTheStore() {
        let store = makeTestStore()
        let targets = store.nutritionTargets
        let plate = Self.detailed(protein: targets.protein / 3 + 1, carbs: 60, fat: 15, fibre: Double(targets.fiber) / 3,
                                  groups: [.vegetables, .grains, .proteinFoods, .beansAndNuts])
        store.day.meals = [plate, plate, plate]
        let inputs = store.diary.scoringInputs(for: store.day)
        #expect(inputs.foodReading.energyToTarget == nil, "the default profile was read as entered")
        #expect((inputs.foodReading.proteinToTarget ?? 0) >= 1)
        #expect(inputs.foodReading.foodGroupCount == 4)
        #expect(inputs.foodReading.hasVegetableOrFruit == true)
        let breakdown = inputs.breakdown()
        #expect(abs((breakdown.components["meal"] ?? -1) - 1.0) < 1e-9)
        #expect(breakdown.components[FernletScoring.legacyMealComponentKey] == 0.9)
        #expect(store.score == breakdown.overall)

        // Three thin detailed meals score below three typed by name: the catch the owner accepted.
        let thin = Self.detailed(protein: 3, carbs: 40, fat: 5, fibre: 0, groups: [.grains])
        store.day.meals = [thin, thin, thin]
        let thinMeal = store.scoreBreakdown(for: store.day).components["meal"] ?? -1
        #expect(thinMeal < 0.9 && thinMeal >= 0.75)
    }

    // MARK: - The never-entered body profile

    @Test func theEnergyReadingIsOffUntilTheBodyProfileIsKnown() {
        let store = makeTestStore()
        let plate = Self.detailed(protein: 40, carbs: 200, fat: 40)
        store.day.meals = [plate]
        #expect(store.settings.userProfile == UserNutritionProfile())
        #expect(store.settings.bodyProfileSaved == nil)
        #expect(!store.diary.bodyProfileIsKnown)
        #expect(store.diary.scoringEnergyTarget == nil)
        #expect(store.diary.scoringInputs(for: store.day).foodReading.energyToTarget == nil)
        #expect(store.diary.scoringInputs(for: store.day).foodReading.proteinToTarget != nil, "protein needs no profile flag")

        // Saved once from the profile editor, even at the defaults.
        store.diary.markBodyProfileSaved()
        #expect(store.settings.bodyProfileSaved == true)
        #expect(store.diary.scoringEnergyTarget == store.nutritionTargets.calories)
        let energy = store.diary.scoringInputs(for: store.day).foodReading.energyToTarget
        #expect(energy == Double(plate.calories) / Double(store.nutritionTargets.calories))

        // A profile that differs from the defaults was entered by somebody.
        let typed = makeTestStore()
        typed.settings.userProfile.weightPounds = 150
        #expect(typed.settings.bodyProfileSaved == nil)
        #expect(typed.diary.bodyProfileIsKnown)

        // Apple Health supplied one on this device.
        let health = makeTestStore()
        _ = health.diary.recordHealthImportedBodyProfile(DeviceHealthBodyProfile(age: 41))
        #expect(health.diary.bodyProfileIsKnown)
        #expect(health.diary.scoringEnergyTarget != nil)
        _ = health.diary.recordHealthImportedBodyProfile(DeviceHealthBodyProfile())
        #expect(!health.diary.bodyProfileIsKnown, "an empty import counted as a profile")
    }

    @Test func theProfileEditorSetsTheFlagAndItSurvivesStorage() throws {
        let store = makeTestStore()
        var edited = store.diary.effectiveUserProfile
        edited.age = 31
        store.applyEditedBodyProfile(edited)
        #expect(store.settings.bodyProfileSaved == true)
        #expect(store.settings.userProfile.age == 31)

        // Absent from a blob until set; an additive key that round-trips; gone after a reset.
        let fresh = try JSONEncoder().encode(FernletSettings())
        #expect(!(String(data: fresh, encoding: .utf8) ?? "").contains("bodyProfileSaved"))
        #expect(try JSONDecoder().decode(FernletSettings.self, from: fresh).bodyProfileSaved == nil)
        let stored = try JSONDecoder().decode(FernletSettings.self, from: JSONEncoder().encode(store.settings))
        #expect(stored.bodyProfileSaved == true)
        #expect(stored.bodyProfileWasEntered)
        #expect(FernletSettings().bodyProfileSaved == nil)
        #expect(!FernletSettings().bodyProfileWasEntered)
    }

    // MARK: - Weight Management measures against maintenance

    @Test func weightManagementIsMeasuredAgainstMaintenance() throws {
        let store = makeTestStore()
        store.settings.selectedGoal = .weightManagement
        store.diary.markBodyProfileSaved()
        let maintenance = NutritionTargetCalculator.maintenanceCalories(for: store.diary.effectiveSettings)
        let reduced = store.nutritionTargets.calories
        #expect(reduced < maintenance, "the reduced target is not below maintenance")
        #expect(store.diary.scoringEnergyTarget == maintenance)

        // One detailed meal at 70% of the REDUCED target is not yet enough...
        let underCarbs = Int((Double(reduced) * 0.70 / 4).rounded(.down))
        store.day.meals = [Self.detailed(protein: 0, carbs: underCarbs, fat: 0)]
        let under = try #require(store.diary.scoringInputs(for: store.day).foodReading.energyToTarget)
        #expect(under == Double(underCarbs * 4) / Double(maintenance))
        let underEnough = FernletScoring.enoughFoodScore(mealCount: 1, energyToTarget: under)
        #expect(underEnough < 0.75 && underEnough > 0.25)
        #expect(abs(underEnough - 0.75 * under / 0.70) < 1e-9)
        // ...and 70% of maintenance is.
        let enoughCarbs = Int((Double(maintenance) * 0.70 / 4).rounded(.up))
        store.day.meals = [Self.detailed(protein: 0, carbs: enoughCarbs, fat: 0)]
        let reached = try #require(store.diary.scoringInputs(for: store.day).foodReading.energyToTarget)
        #expect(abs(FernletScoring.enoughFoodScore(mealCount: 1, energyToTarget: reached) - 0.75) < 1e-12)

        // Every other goal measures against the calorie target the Food tab works from.
        store.settings.selectedGoal = .strength
        #expect(store.diary.scoringEnergyTarget == store.nutritionTargets.calories)
        store.settings.calorieTargetOverride = 2_000
        #expect(store.diary.scoringEnergyTarget == 2_000)
        // A typed target does not move the Weight Management mark off maintenance.
        store.settings.selectedGoal = .weightManagement
        #expect(store.diary.scoringEnergyTarget == maintenance)
    }

    // MARK: - Saved days and the period bridge

    @Test func aSavedDayCarriesTheEarlierReadingsAndTheBridgeReadsThem() throws {
        let store = makeTestStore()
        let past = try Self.key(store, daysBack: 6)
        store.diary.appendWorkout(Self.session(.hard), date: try Self.key(store, daysBack: 8))
        store.diary.appendWorkout(Self.session(.hard), date: try Self.key(store, daysBack: 7))
        store.diary.appendMeal(Self.detailed(protein: 20, carbs: 40, fat: 10, groups: [.grains]), date: past)
        store.storeDaySummary("A rest day.", for: past)
        let row = try #require(store.dailyScores.first { $0.dateKey == past })
        #expect(row.formulaVersion == 3)
        #expect(row.componentScores?["workout"] == 0.85)
        #expect(row.componentScores?[FernletScoring.legacyWorkoutComponentKey] == 0.45)
        #expect(row.componentScores?[FernletScoring.legacyMealComponentKey] == 0.40)
        #expect(row.componentScores?["meal"] != 0.40, "one thin detailed meal scored exactly as one typed by name")
        let sample = try #require(store.periodWellbeingByDay[past])
        #expect(sample.exercise == 0.45, "the bridge read the richer exercise part")
        #expect(sample.nutrition == 0.40, "the bridge read the richer food part")
    }

    @Test func thePeriodBridgeFallsBackOnRowsSavedBefore() {
        let store = makeTestStore()
        store.dailyScores = [
            DailyHealthScore(dateKey: "2026-12-02", score: 0.8, companionState: .thriving, computedAt: Date(),
                             componentScores: ["journal": 1.0, "mood": 0.85, "sleep": 1.0, "legacySleep": 0.78,
                                               "workout": 1.0, "legacyWorkout": 0.9, "meal": 0.8, "legacyMeal": 0.9],
                             formulaVersion: 3),
            // Saved by formula 2: richer sleep, the earlier food and exercise formulas under their own keys.
            DailyHealthScore(dateKey: "2026-12-01", score: 0.7, companionState: .okay, computedAt: Date(),
                             componentScores: ["journal": 1.0, "mood": 0.6, "sleep": 0.9, "legacySleep": 0.72,
                                               "workout": 0.45, "meal": 0.75],
                             formulaVersion: 2),
            DailyHealthScore(dateKey: "2026-11-30", score: 0.7, companionState: .okay, computedAt: Date(),
                             componentScores: ["journal": 1.0, "mood": 0.6, "sleep": 0.72, "workout": 0.7, "meal": 0.4])
        ]
        let byDay = store.periodWellbeingByDay
        #expect(byDay["2026-12-02"]?.exercise == 0.9, "the bridge mixed the richer exercise part into its history")
        #expect(byDay["2026-12-02"]?.nutrition == 0.9, "the bridge mixed the richer food part into its history")
        #expect(byDay["2026-12-02"]?.sleep == 0.78)
        #expect(byDay["2026-12-01"]?.exercise == 0.45)
        #expect(byDay["2026-12-01"]?.nutrition == 0.75)
        #expect(byDay["2026-11-30"]?.exercise == 0.7)
        #expect(byDay["2026-11-30"]?.nutrition == 0.4)
    }

    @Test func aRowSavedBeforeIsKeptAsItIs() {
        let store = makeTestStore()
        let old = DailyHealthScore(dateKey: "2026-11-10", score: 0.61, companionState: .okay,
                                   computedAt: Date(timeIntervalSince1970: 1_790_000_000),
                                   componentScores: ["journal": 0.55, "mood": 0.55, "meal": 0.9, "workout": 0.9],
                                   formulaVersion: 2)
        store.dailyScores = [old]
        store.diary.appendWorkout(Self.session(.light, minutes: 30), date: store.todayKey)
        #expect(store.dailyHealthScore(for: "2026-11-10", day: store.loadDay(for: "2026-11-10")) == old, "a saved day was rescored")
    }
}
