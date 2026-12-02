//
//  HealthWorkoutLevelTests.swift
//  FernletTests
//
//  The real level of a workout imported from Apple Health (owner's pick 2026-12-01, "option 3"):
//  the effort rating first, then, for a cardio-type workout, the energy it took, else unknown and
//  scored as before. Pinned here: the bands, the row that keeps the level, what the exercise score
//  and readiness then read, and that the level never leaves the device. What the Health sync reads
//  off a sample is pinned in `WorkoutHealthKitSyncTests`.
//

import Foundation
import Testing
import FernletDomainModel
import FernletPersistence
import FernletScoring
import DiaryStore
import LocalPersistence
import CloudKitSync
@testable import Fernlet

@MainActor
struct HealthWorkoutLevelTests {

    // MARK: - Fixtures

    private static func imported(_ level: WorkoutIntensity = .moderate, minutes: Int? = 45,
                                 source: HealthWorkoutLevelSource? = nil, mode: WorkoutMode = .activity) -> Workout {
        Workout(name: "Outdoor Run", type: .cardio, mode: mode, activityType: mode == .activity ? .running : nil,
                exercises: "", rpe: nil, notes: "", duration: minutes, healthKitUUID: UUID(), intensity: level,
                healthLevelSource: source)
    }

    private static func measured(_ level: WorkoutIntensity, _ source: HealthWorkoutLevelSource = .effortRating) -> MeasuredHealthWorkoutLevel {
        MeasuredHealthWorkoutLevel(level: level, source: source)
    }

    private static func key(_ store: FernletStore, daysBack: Int) throws -> String {
        try #require(BodybuildingWeeks.dayKey(store.todayKey, addingDays: -daysBack, calendar: BodybuildingWeeks.calendar()))
    }

    /// A store under a strength goal on a day that calls for moderate (two steady days, nothing hard).
    private static func strengthStoreOnAModerateDay(cache: InMemoryDeviceHealthResidueStore) throws -> FernletStore {
        let store = makeTestStore(deviceHealthResidueStore: cache)
        store.settings.selectedGoal = .strength
        store.addJournal(text: "Steady.", tag: .neutral, date: try key(store, daysBack: 1))
        store.addJournal(text: "Steady.", tag: .neutral)
        #expect(store.diary.exerciseDayCall(for: store.day) == .moderate)
        return store
    }

    // MARK: - The bands

    @Test func effortRatingsBandAsLightModerateHard() {
        let expected: [(Double, WorkoutIntensity?)] = [
            (1, .light), (2, .light), (3, .light), (4, .moderate), (5, .moderate), (6, .moderate),
            (7, .hard), (8, .hard), (9, .hard), (10, .hard),
            // Read to the nearest whole number; 0 is "left unrated"; nothing outside 1 to 10.
            (3.4, .light), (3.6, .moderate), (6.6, .hard), (0, nil), (0.4, nil), (10.6, nil), (11, nil),
            (-3, nil), (.nan, nil), (.infinity, nil)
        ]
        for (effort, level) in expected {
            #expect(HealthWorkoutLevel.level(forEffort: effort) == level, "\(effort)")
        }
    }

    @Test func averageMETsBandAtThreeAndSix() {
        let expected: [(Double, WorkoutIntensity?)] = [
            (1, .light), (2.99, .light), (3, .moderate), (5.99, .moderate), (6, .hard), (13.1, .hard), (25, .hard),
            (0.9, nil), (0, nil), (25.1, nil), (400, nil), (-2, nil), (.nan, nil), (.infinity, nil)
        ]
        for (mets, level) in expected {
            #expect(HealthWorkoutLevel.level(forMETs: mets) == level, "\(mets)")
        }
    }

    @Test func energyOverWeightAndTimeAddsTheRestingMET() throws {
        // 400 kcal over 70 kg and 40 minutes: 400 / (70 × 2/3) + 1.
        let mets = try #require(HealthWorkoutLevel.estimatedMETs(
            activeEnergyKilocalories: 400, durationMinutes: 40, bodyWeightKilograms: 70))
        #expect(abs(mets - (400 / (70 * (40.0 / 60)) + 1)) < 1e-9)
        #expect(HealthWorkoutLevel.level(forMETs: mets) == .hard)
        // A missing or implausible figure is no reading at all.
        let none: [(Double?, Double?, Double?)] = [
            (nil, 40, 70), (400, nil, 70), (400, 40, nil), (0, 40, 70), (-5, 40, 70), (400, 4.9, 70),
            (400, 40, 24), (400, 40, 351), (.nan, 40, 70), (400, .infinity, 70)
        ]
        for (energy, minutes, weight) in none {
            #expect(HealthWorkoutLevel.estimatedMETs(activeEnergyKilocalories: energy, durationMinutes: minutes,
                                                     bodyWeightKilograms: weight) == nil, "\(String(describing: energy)) \(String(describing: minutes)) \(String(describing: weight))")
        }
    }

    /// The order: the person's rating, the watch's estimate, the METs on the sample, energy over
    /// weight. Energy is read only for a workout it speaks for.
    @Test func theReadingsAreTakenInOrder() {
        var reading = HealthWorkoutLevelReading(
            effortRating: 2, estimatedEffort: 5, averageMETs: 9, activeEnergyKilocalories: 100,
            durationMinutes: 40, bodyWeightKilograms: 70, energySpeaksForIt: true)
        #expect(HealthWorkoutLevel.level(from: reading) == Self.measured(.light, .effortRating))
        reading.effortRating = nil
        #expect(HealthWorkoutLevel.level(from: reading) == Self.measured(.moderate, .estimatedEffort))
        reading.estimatedEffort = 0   // unrated: falls through
        #expect(HealthWorkoutLevel.level(from: reading) == Self.measured(.hard, .averageMETs))
        reading.averageMETs = nil
        // 100 kcal over 70 kg and 40 minutes is 2.14, plus 1: moderate.
        #expect(HealthWorkoutLevel.level(from: reading) == Self.measured(.moderate, .energyPerWeight))
        reading.bodyWeightKilograms = nil
        #expect(HealthWorkoutLevel.level(from: reading) == nil)

        let strength = HealthWorkoutLevelReading(averageMETs: 4.2, activeEnergyKilocalories: 300, durationMinutes: 50,
                                                 bodyWeightKilograms: 70, energySpeaksForIt: false)
        #expect(HealthWorkoutLevel.level(from: strength) == nil, "energy never speaks for strength")
        var rated = strength
        rated.effortRating = 8
        #expect(HealthWorkoutLevel.level(from: rated) == Self.measured(.hard, .effortRating))
    }

    @Test func energySpeaksForCardioButNotForStrengthOrOther() {
        let silent: Set<WorkoutActivityType> = [
            .traditionalStrengthTraining, .functionalStrengthTraining, .coreTraining, .crossTraining, .other
        ]
        for type in WorkoutActivityType.allCases {
            #expect(type.levelReadsFromEnergy == !silent.contains(type), "\(type)")
        }
        #expect(HealthWorkoutLevelSource.allCases.filter(\.isEffort) == [.effortRating, .estimatedEffort])
    }

    // MARK: - The row

    /// `applyHealthLevel` on a copy-in, copy-out basis: a mutating call cannot sit inside `#expect`.
    private static func apply(_ measured: MeasuredHealthWorkoutLevel?, to row: inout Workout, keeping: Bool = false) -> Bool {
        row.applyHealthLevel(measured, keepingEffortLevel: keeping)
    }

    @Test func aLevelIsWrittenOnlyOnAnAppleHealthImport() {
        var row = Self.imported()
        #expect(row.healthLevelIsUnmeasured)
        let wrote = Self.apply(Self.measured(.hard), to: &row)
        #expect(wrote)
        #expect(row.intensity == .hard)
        #expect(row.healthLevelSource == .effortRating)
        #expect(!row.healthLevelIsUnmeasured)
        let wroteAgain = Self.apply(Self.measured(.hard), to: &row)
        #expect(!wroteAgain, "the same level changes nothing")

        // Nothing to read any more: back to the placeholder.
        let cleared = Self.apply(nil, to: &row)
        #expect(cleared)
        #expect(row.intensity == .moderate)
        #expect(row.healthLevelSource == nil)
        #expect(row.healthLevelIsUnmeasured)

        // A workout logged in Fernlet keeps the level the person gave it, Health copy or not.
        var logged = Workout(name: "Legs", type: .lower, exercises: "Squat", rpe: nil, notes: "", duration: 50, intensity: .light)
        var authored = logged
        authored.healthKitUUID = UUID()
        authored.healthKitAuthored = true
        let wroteLogged = Self.apply(Self.measured(.hard), to: &logged)
        let wroteAuthored = Self.apply(Self.measured(.hard), to: &authored)
        #expect(!wroteLogged && !wroteAuthored)
        #expect(logged.intensity == .light && authored.intensity == .light)
        #expect(!logged.healthLevelIsUnmeasured && !authored.healthLevelIsUnmeasured)
    }

    /// When the ratings could not be read, a level that came from one stays; an energy level, or
    /// none, is still replaced.
    @Test func aRatedLevelSurvivesAReadThatCouldNotSeeTheRatings() {
        var rated = Self.imported(.hard, source: .effortRating)
        let swapped = Self.apply(Self.measured(.light, .averageMETs), to: &rated, keeping: true)
        let dropped = Self.apply(nil, to: &rated, keeping: true)
        #expect(!swapped && !dropped)
        #expect(rated.intensity == .hard && rated.healthLevelSource == .effortRating)
        let replaced = Self.apply(Self.measured(.light, .averageMETs), to: &rated)
        #expect(replaced)

        var fromEnergy = Self.imported(.hard, source: .averageMETs)
        let updated = Self.apply(Self.measured(.moderate, .averageMETs), to: &fromEnergy, keeping: true)
        #expect(updated)
        #expect(fromEnergy.intensity == .moderate)
    }

    /// The source rides on the row only when set, so every other row encodes exactly as before, and
    /// a token a newer build wrote reads as "not measured".
    @Test func theSourceIsEncodedOnlyWhenSet() throws {
        let plain = Self.imported()
        let plainJSON = try #require(String(data: try JSONEncoder().encode(plain), encoding: .utf8))
        #expect(!plainJSON.contains("healthLevelSource"))

        let rated = Self.imported(.hard, source: .estimatedEffort)
        let data = try JSONEncoder().encode(rated)
        #expect(try JSONDecoder().decode(Workout.self, from: data) == rated)

        let json = try #require(String(data: data, encoding: .utf8))
        let newer = json.replacingOccurrences(of: "\"estimatedEffort\"", with: "\"zoneMinutes\"")
        let decoded = try JSONDecoder().decode(Workout.self, from: Data(newer.utf8))
        #expect(decoded.healthLevelSource == nil)
        #expect(decoded.healthLevelIsUnmeasured)
    }

    // MARK: - What the score reads

    @Test func aMeasuredImportPassesItsLevelAndAnUnmeasuredOneDoesNot() {
        let unmeasured = Self.imported()
        let rated = Self.imported(.hard, minutes: 50, source: .effortRating)
        let fromEnergy = Self.imported(.light, minutes: 30, source: .averageMETs)
        let measuredModerate = Self.imported(.moderate, minutes: 40, source: .effortRating, mode: .strengthTraining)
        for goal in [GoalType.strength, .wellness, .recovery] {
            #expect(DayScoringInputs.exerciseSessions(for: [unmeasured, rated, fromEnergy, measuredModerate], goal: goal) == [
                ExerciseSessionReading(level: nil, minutes: 45),
                ExerciseSessionReading(level: .hard, minutes: 50),
                ExerciseSessionReading(level: .light, minutes: 30),
                // A strength import rated moderate has no RPE, but its level was set by the rating.
                ExerciseSessionReading(level: .moderate, minutes: 40)
            ], "\(goal)")
        }
    }

    /// The owner's table through the store: on a day that called for moderate, a strength goal's
    /// import scores 1.0 when it fits, 0.90 harder, 0.80 lighter, and as before with no level.
    @Test func aMeasuredImportReachesTheGoalByLevelTable() throws {
        let cache = InMemoryDeviceHealthResidueStore()
        let store = try Self.strengthStoreOnAModerateDay(cache: cache)
        let row = Self.imported()
        let sampleID = try #require(row.healthKitUUID)
        store.upsertWorkout(row, date: store.todayKey)
        func workoutScore(steps: Int? = nil) -> Double? {
            var day = store.day
            if let steps { day.healthContext = HealthDailyContext(activity: HealthActivitySummary(steps: steps)) }
            return store.scoreBreakdown(for: day).components["workout"]
        }
        #expect(workoutScore() == 0.9, "no level: as before")
        #expect(workoutScore(steps: 12_000) == 1.0, "no level: the activity bonus still adds")

        let table: [(WorkoutIntensity, Double)] = [(.moderate, 1.0), (.hard, 0.90), (.light, 0.80)]
        for (level, expected) in table {
            #expect(store.setImportedWorkoutLevel(Self.measured(level), healthKitUUID: sampleID, date: store.todayKey,
                                                  keepingEffortLevel: false), "\(level)")
            #expect(workoutScore() == expected, "\(level)")
            // A known level takes the table number flat: the activity bonus no longer adds.
            #expect(workoutScore(steps: 12_000) == expected, "\(level) on an active day")
            #expect(cache.residue(for: store.todayKey)?.importedWorkouts.first?.intensity == level)
        }
        #expect(!store.setImportedWorkoutLevel(Self.measured(.light), healthKitUUID: sampleID, date: store.todayKey,
                                               keepingEffortLevel: false), "already light")
        #expect(!store.setImportedWorkoutLevel(Self.measured(.hard), healthKitUUID: UUID(), date: store.todayKey,
                                               keepingEffortLevel: false), "no such import")
    }

    /// Owner 2026-12-01: under the any-session goals an import of 15 minutes or more counts in full
    /// even with no level, like the same session logged by hand; a shorter one scores as before.
    @Test func anUnmeasuredImportCountsInFullUnderAnAnySessionGoal() {
        for goal in [GoalType.wellness, .exploring, .mentalHealth, .weightManagement] {
            let store = makeTestStore()
            store.settings.selectedGoal = goal
            store.upsertWorkout(Self.imported(), date: store.todayKey)
            #expect(store.scoreBreakdown(for: store.day).components["workout"] == 1.0, "\(goal)")
            #expect(store.scoreBreakdown(for: store.day).components[FernletScoring.legacyWorkoutComponentKey] == 0.9)
        }
        let store = makeTestStore()
        store.settings.selectedGoal = .wellness
        store.upsertWorkout(Self.imported(minutes: 10), date: store.todayKey)
        #expect(store.scoreBreakdown(for: store.day).components["workout"] == 0.9, "a short import is never lowered")
    }

    // MARK: - Readiness

    /// Owner 2026-12-01: readiness reads the real level too, so two hard Apple Health sessions earn
    /// a rest day. With no level they count as moderate, as they always have.
    @Test func hardAppleHealthSessionsEarnARestDay() {
        func days(_ level: WorkoutIntensity, _ source: HealthWorkoutLevelSource?) -> [(String, FernletDay)] {
            [("2026-11-17", FernletDay(date: "2026-11-17", workouts: [Self.imported(level, minutes: 60, source: source)])),
             ("2026-11-18", FernletDay(date: "2026-11-18", workouts: [Self.imported(level, minutes: 60, source: source)])),
             ("2026-11-19", FernletDay(date: "2026-11-19", journals: [JournalEntry(text: "A day.", tag: .neutral)]))]
        }
        #expect(DerivedSignalFactory.exerciseDayCall(from: days(.hard, .effortRating), dayKey: "2026-11-19", isSick: false) == .earnedRest)
        #expect(DerivedSignalFactory.exerciseDayCall(from: days(.moderate, nil), dayKey: "2026-11-19", isSick: false) != .earnedRest)
    }

    // MARK: - The level stays on this device

    /// A past day's import lives only in the device cache: the level is written there, read back
    /// through the diary, and no synced day row is written for it.
    @Test func aPastDaysLevelIsWrittenToTheDeviceCacheAlone() throws {
        let cache = InMemoryDeviceHealthResidueStore()
        let first = makeTestStoreWithRepositories(deviceHealthResidueStore: cache)
        let store = first.store
        let yesterday = try Self.key(store, daysBack: 1)
        let row = Self.imported()
        let sampleID = try #require(row.healthKitUUID)
        store.upsertWorkout(row, date: yesterday)
        #expect(store.flushPendingSnapshotSave())
        #expect(first.repository.loadAllDays()[yesterday] == nil, "an import-only day writes no row at all")

        #expect(store.setImportedWorkoutLevel(Self.measured(.hard, .averageMETs), healthKitUUID: sampleID, date: yesterday,
                                              keepingEffortLevel: false))
        #expect(store.flushPendingSnapshotSave())

        let kept = try #require(cache.residue(for: yesterday)?.importedWorkouts.first)
        #expect(kept.intensity == .hard && kept.healthLevelSource == .averageMETs)
        #expect(store.loadDay(for: yesterday).workouts.first?.intensity == .hard)
        // Nothing of it in what syncs: the level write made no day row, and no row holds an import.
        let rowsAfter = first.repository.loadAllDays()
        #expect(rowsAfter[yesterday] == nil)
        #expect(rowsAfter.values.allSatisfy { day in day.workouts.allSatisfy { !$0.isHealthImported } })
    }

    /// The storage strip still takes a measured import out of every synced write, and the device
    /// cache carries the level and its source through its own encoding.
    @Test func aMeasuredImportIsStillStrippedAndStillRestored() throws {
        let row = Self.imported(.hard, source: .effortRating)
        let day = FernletDay(date: "2026-11-19", workouts: [row])
        #expect(day.strippingHealthKitValues().workouts.isEmpty)
        let residue = try #require(day.healthKitResidue)
        let decoded = try JSONDecoder().decode(DeviceHealthResidue.self, from: try JSONEncoder().encode(residue))
        #expect(decoded.importedWorkouts == [row])
        #expect(day.strippingHealthKitValues().overlayingHealthKitResidue(decoded).workouts == [row])
    }
}
