import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// The Journal day review's plain line (owner's pick and wording, 2026-12-12): facts in short sentences,
/// written by code. The four example days are the ones the owner approved.
@MainActor
struct DayReviewLineTests {
    private static let macros = Macros(protein: 20, carbs: 40, fat: 10)
    private static func meal() -> Meal {
        Meal(name: "Soup", mealType: .lunch, macros: macros, macroSnapshot: macros, calorieSnapshot: 330,
             micronutrientSnapshot: Micronutrients(), quality: .good, confidence: "high", note: "", source: "manual")
    }
    private static func workout() -> Workout {
        Workout(name: "Run", type: .upper, exercises: "", rpe: nil, notes: "", duration: 30, intensity: .moderate)
    }
    private static func line(_ day: FernletDay, care: Int = 0) -> String {
        DayReviewLine.text(for: day, careTasksDone: care, addressing: .neutral)
    }

    @Test func aFullDay() {
        var day = FernletDay(date: "2026-12-11")
        day.journals = [JournalEntry(text: "", tag: .hard), JournalEntry(text: "", tag: .good)]
        day.meals = [Self.meal(), Self.meal(), Self.meal()]
        day.workouts = [Self.workout()]
        day.sleep = SleepLog(hours: 8, quality: .good, note: "")
        day.bottleCount = 6
        #expect(Self.line(day, care: 4) == "You felt good. You logged 3 meals and did a workout. You slept well. "
                + "You drank 6 bottles of water. You ticked off 4 care tasks.")
    }

    @Test func aSparseDay() {
        var day = FernletDay(date: "2026-12-11")
        day.meals = [Self.meal()]
        #expect(Self.line(day) == "You logged a meal.")
    }

    @Test func aHardDaySaysWhatWasMarked() {
        var day = FernletDay(date: "2026-12-11")
        day.journals = [JournalEntry(text: "", tag: .hard)]
        day.meals = [Self.meal()]
        day.sleep = SleepLog(hours: 4, quality: .poor, note: "")
        #expect(Self.line(day) == "You marked the day as hard. You logged a meal. You slept poorly.")
    }

    @Test func anEmptyDay() {
        #expect(Self.line(FernletDay(date: "2026-12-11")) == "Nothing logged yet. Tap \"Edit day\" to add missed details.")
    }

    /// The old line said "Nothing logged yet" here.
    @Test func aDayOfOnlyCareTasksIsNotEmpty() {
        let day = FernletDay(date: "2026-12-11")
        #expect(Self.line(day, care: 1) == "You ticked off a care task.")
    }

    /// Both counts of the joined sentence are ruled on their own.
    @Test(arguments: [
        (1, 1, "You logged a meal and did a workout."), (1, 2, "You logged a meal and did 2 workouts."),
        (2, 1, "You logged 2 meals and did a workout."), (2, 2, "You logged 2 meals and did 2 workouts."),
        (0, 1, "You did a workout."), (0, 2, "You did 2 workouts."), (2, 0, "You logged 2 meals."),
    ])
    func mealsAndWorkouts(meals: Int, workouts: Int, expected: String) {
        var day = FernletDay(date: "2026-12-11")
        day.meals = (0..<meals).map { _ in Self.meal() }
        day.workouts = (0..<workouts).map { _ in Self.workout() }
        #expect(Self.line(day) == expected)
    }

    @Test func everyFeelingAndSleepQualityIsASentence() {
        var lines: Set<String> = []
        for tag in FeelingTag.allCases {
            var day = FernletDay(date: "2026-12-11")
            day.journals = [JournalEntry(text: "", tag: tag)]
            lines.insert(Self.line(day))
        }
        for quality in SleepQuality.allCases {
            var day = FernletDay(date: "2026-12-11")
            day.sleep = SleepLog(hours: nil, quality: quality, note: "")
            lines.insert(Self.line(day))
        }
        #expect(lines.count == FeelingTag.allCases.count + SleepQuality.allCases.count)
        #expect(lines.allSatisfy { $0.hasPrefix("You ") && $0.hasSuffix(".") && !$0.contains("journal.day") })
    }
}
