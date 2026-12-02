import Foundation
import LocalPersistence
import Testing
import FernletDomainModel
import StoreCore
@testable import Fernlet

/// Trends' gathering card (owner-approved review, section 2 "Trends"): how many days each derived
/// signal has of the days it needs (`DerivedSignalFactory.dayProgress(from:)`), and which signals fold
/// into the card (`TrendsGathering`). The counts must read the predicates the signals read, so a full
/// row and a readable signal never disagree.
struct SignalDayProgressTests {
    /// The seven names in factory order, the lookup keys the card's rows carry.
    static let signalNames = [
        "moodTrend", "energyTrend", "eatingPattern", "progressionTrend",
        "intensityReadiness", "micronutrientGaps7Day", "micronutrientGaps14Day"
    ]

    /// Nothing logged: all seven rows, in factory order, each at 0 of what it needs.
    @Test func anEmptyWindowGivesAllSevenAtZero() {
        let progress = DerivedSignalFactory.dayProgress(from: [])

        #expect(progress.map(\.signalName) == Self.signalNames)
        #expect(progress.allSatisfy { $0.have == 0 })
        #expect(progress.map(\.need) == [2, 2, 2, 2, 1,
                                         MicronutrientGapAnalyzer.minimumDaysWithData(forWindow: 7),
                                         MicronutrientGapAnalyzer.minimumDaysWithData(forWindow: 14)])
    }

    /// The rows come in the order `makeSignals` returns the signals.
    @Test func theRowsFollowTheSignalsOrder() {
        let key = "2026-05-14"
        let window = [(key, Self.day(key, mood: true))]
        let signals = DerivedSignalFactory.makeSignals(from: window, todayKey: key)

        #expect(DerivedSignalFactory.dayProgress(from: window).map(\.signalName) == signals.map(\.signalName))
    }

    /// One day with a journal mood, a meal and sleep: one day each toward mood, energy and eating,
    /// none toward progression, readiness has its day, and the meal carries no nutrient details.
    @Test func oneDayWithAMoodAMealAndSleep() {
        let key = "2026-05-14"
        let progress = Self.byName(DerivedSignalFactory.dayProgress(from: [(key, Self.day(key, mood: true, meal: true, sleep: true))]))

        #expect(progress["moodTrend"]?.have == 1)
        #expect(progress["energyTrend"]?.have == 1)
        #expect(progress["eatingPattern"]?.have == 1)
        #expect(progress["progressionTrend"]?.have == 0)
        #expect(progress["intensityReadiness"]?.have == 1)
        #expect(progress["micronutrientGaps7Day"]?.have == 0)
        #expect(progress["micronutrientGaps14Day"]?.have == 0)
    }

    /// The nutrient windows count only days whose meals carry details, each in its own trailing
    /// window: eight data days at the start of a fourteen-day window are 8 of 14 and 1 of 7.
    @Test func nutrientWindowsCountDaysWithDetailsInTheirOwnWindow() {
        let window = Self.keys(14).enumerated().map { index, key in
            (key, Self.day(key, meal: true, nutrientDetails: index < 8))
        }
        let progress = Self.byName(DerivedSignalFactory.dayProgress(from: window))

        #expect(progress["micronutrientGaps14Day"]?.have == 8)
        #expect(progress["micronutrientGaps7Day"]?.have == 1)
        #expect(progress["eatingPattern"]?.have == 2)
    }

    /// Readiness reads the last three days only: a meal four days back leaves it at 0, and sleep on
    /// the last day gives it its one day.
    @Test func readinessCountsOnlyTheLastThreeDays() {
        let keys = Self.keys(4)
        var window = keys.enumerated().map { index, key in (key, Self.day(key, meal: index == 0)) }
        #expect(Self.byName(DerivedSignalFactory.dayProgress(from: window))["intensityReadiness"]?.have == 0)
        #expect(Self.byName(DerivedSignalFactory.dayProgress(from: window))["eatingPattern"]?.have == 1)

        window[3] = (keys[3], Self.day(keys[3], sleep: true))
        #expect(Self.byName(DerivedSignalFactory.dayProgress(from: window))["intensityReadiness"]?.have == 1)
    }

    /// A full window caps every count at what the signal needs, and the initializer clamps both ends.
    @Test func countsAreCappedAtWhatEachSignalNeeds() {
        let window = Self.keys(14).map { key in
            (key, Self.day(key, mood: true, meal: true, sleep: true, workout: true, nutrientDetails: true))
        }
        let progress = DerivedSignalFactory.dayProgress(from: window)

        #expect(progress.allSatisfy { $0.have == $0.need })
        #expect(SignalDayProgress(signalName: "moodTrend", have: 5, need: 2).have == 2)
        #expect(SignalDayProgress(signalName: "moodTrend", have: -3, need: 2).have == 0)
        #expect(SignalDayProgress(signalName: "moodTrend", have: 4, need: 0) == SignalDayProgress(signalName: "moodTrend", have: 1, need: 1))
    }

    /// The rebuilder trims once for both: moods older than the 14-day window count toward nothing,
    /// matching the mood signal, which reads "insufficient data".
    @Test func theRebuilderCountsTheSameWindowTheSignalsRead() throws {
        let keys = Self.keys(16)
        let allDays = Dictionary(uniqueKeysWithValues: keys.enumerated().map { index, key in
            (key, Self.day(key, mood: index < 2, meal: true))
        })
        let rebuilt = DerivedSignalsRebuilder.rebuildWithDayProgress(allDays: allDays, todayKey: try #require(keys.last))

        #expect(Self.byName(rebuilt.dayProgress)["moodTrend"]?.have == 0)
        #expect(rebuilt.signals.first { $0.signalName == "moodTrend" }?.value == "insufficient data")
        #expect(rebuilt.signals.map(\.value) == DerivedSignalsRebuilder.rebuild(allDays: allDays, todayKey: try #require(keys.last)).map(\.value))
    }

    /// The service starts with all seven at 0 and replaces them on rebuild.
    @MainActor @Test func theServicePublishesTheProgressWithTheSignals() {
        let service = DerivedSignalsService()
        #expect(service.signalDayProgress == DerivedSignalFactory.dayProgress(from: []))

        let key = "2026-05-14"
        service.rebuild(allDays: [key: Self.day(key, mood: true)], todayKey: key, isSickToday: false)
        #expect(Self.byName(service.signalDayProgress)["moodTrend"]?.have == 1)
    }

    /// With nothing logged the card holds all seven; a ready signal leaves the card for its own.
    @MainActor @Test func theGatheringCardHoldsEveryTrendThatIsNotReady() {
        let empty = DerivedSignalFactory.dayProgress(from: [])
        #expect(TrendsGathering.waitingRows(signals: [], dayProgress: empty).map(\.signalName) == Self.signalNames)
        #expect(TrendsGathering.waitingRows(signals: [], dayProgress: []).map(\.signalName) == Self.signalNames)

        let ready = DerivedSignalRecord(signalName: "moodTrend", value: "steady", windowStart: "a", windowEnd: "b", sourceFields: [])
        let waiting = DerivedSignalRecord(signalName: "energyTrend", value: "insufficient data", windowStart: "a", windowEnd: "b", sourceFields: [])
        let rows = TrendsGathering.waitingRows(signals: [ready, waiting], dayProgress: empty)
        #expect(rows.map(\.signalName) == Array(Self.signalNames.dropFirst()))
        #expect(TrendsGathering.readySignals([ready, waiting]).map(\.signalName) == ["moodTrend"])
    }

    /// Only a full nutrient row that is still not ready says its meals lack details.
    @MainActor @Test func onlyAFullNutrientRowSaysItsMealsLackDetails() {
        #expect(TrendsGathering.lacksNutrientDetails(SignalDayProgress(signalName: "micronutrientGaps7Day", have: 7, need: 7)))
        #expect(TrendsGathering.lacksNutrientDetails(SignalDayProgress(signalName: "micronutrientGaps7Day", have: 6, need: 7)) == false)
        #expect(TrendsGathering.lacksNutrientDetails(SignalDayProgress(signalName: "moodTrend", have: 2, need: 2)) == false)
    }

    // MARK: - Fixtures

    /// `count` consecutive day keys in May 2026, oldest first.
    static func keys(_ count: Int) -> [String] {
        (1...count).map { "2026-05-\(String(format: "%02d", $0))" }
    }

    /// The rows keyed by signal name.
    static func byName(_ progress: [SignalDayProgress]) -> [String: SignalDayProgress] {
        Dictionary(uniqueKeysWithValues: progress.map { ($0.signalName, $0) })
    }

    /// A day holding the named logs. `nutrientDetails` gives its meal five micronutrient fields.
    static func day(
        _ key: String, mood: Bool = false, meal: Bool = false, sleep: Bool = false,
        workout: Bool = false, nutrientDetails: Bool = false
    ) -> FernletDay {
        var day = FernletDay(date: key)
        if mood { day.journals = [JournalEntry(text: "Steady.", tag: .good)] }
        if sleep { day.sleep = SleepLog(hours: 8, quality: .good, note: "") }
        if workout {
            day.workouts = [Workout(name: "Upper", type: .upper, exercises: "DB row 3x10", rpe: 7, notes: "",
                                    duration: 35, intensity: .moderate)]
        }
        if meal || nutrientDetails {
            let details = nutrientDetails
                ? Micronutrients(fiber: 14, vitaminC: 90, calcium: 200, iron: 9, potassium: 2000)
                : Micronutrients()
            day.meals = [Meal(name: "Lunch", mealType: .lunch, macros: Macros(protein: 20, carbs: 30, fat: 10),
                              micronutrientSnapshot: details, quality: .good, confidence: "Manual", note: "", source: "Manual")]
        }
        return day
    }
}
