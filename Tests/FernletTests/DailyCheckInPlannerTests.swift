import Foundation
import Testing
import FernletDomainModel
import FernletFoundation
@testable import Fernlet

/// The daily check-in's words: picked from what has been logged, and never the same line twice within two
/// weeks, even when the same conditions hold every day.
struct DailyCheckInPlannerTests {

    /// `count` consecutive day keys from 2026-12-01.
    private func dayKeys(_ count: Int, from start: String = "2026-12-01") -> [String] {
        let first = FernletDate.date(fromDayKey: start)!
        return (0..<count).map { FernletDate.dayKey(for: Calendar.current.date(byAdding: .day, value: $0, to: first)!) }
    }

    @Test func noLineRepeatsWithinTwoWeeksWhateverTheConditions() {
        let lines = DailyCheckInCatalog.lines
        for held in [Set<DailyCheckInLine.Condition>(), [.waterLow], [.waterLow, .mealsSteady, .journalQuiet], Set(DailyCheckInLine.Condition.allCases)] {
            let picks = DailyCheckInPlanner.plan(dayKeys: dayKeys(60), conditions: { _ in held }, history: [:], lines: lines)
            for (index, pick) in picks.enumerated() {
                let window = picks[max(0, index - DailyCheckInPlanner.repeatGapDays)..<index]
                #expect(!window.contains { $0.line.id == pick.line.id }, "\(pick.line.id) repeated within two weeks under \(held)")
            }
        }
    }

    @Test func linesUsedBeforeThePlanStillCount() {
        let days = dayKeys(20)
        let history = Dictionary(uniqueKeysWithValues: days.prefix(10).enumerated().map { ($1, "g\(String(format: "%02d", $0 + 1))") })
        let picks = DailyCheckInPlanner.plan(dayKeys: Array(days.suffix(10)), conditions: { _ in [] }, history: history,
                                             lines: DailyCheckInCatalog.lines)
        // The gap is two weeks, so a line may return once it is over: day 16 may use day 1's line again.
        for (index, pick) in picks.enumerated() {
            let recent = days[max(0, index + 10 - DailyCheckInPlanner.repeatGapDays)..<10].compactMap { history[$0] }
            #expect(!recent.contains(pick.line.id), "\(pick.line.id) from the last two weeks came back on \(pick.dayKey)")
        }
    }

    @Test func whatWasLoggedShapesTheWords() {
        let picks = DailyCheckInPlanner.plan(dayKeys: dayKeys(14), conditions: { _ in [.waterLow] }, history: [:],
                                             lines: DailyCheckInCatalog.lines)
        #expect(picks.contains { $0.line.condition == .waterLow }, "low water never came up")
        #expect(picks.contains { $0.line.condition == nil }, "the general lines lost their turn")
    }

    @Test func theWeekdayFallbackFitsBesideTheOtherCues() {
        #expect(DailyCheckInPlanner.totalDays > DailyCheckInPlanner.windowDays)
        #expect(DailyCheckInPlanner.totalDays <= 50, "iOS keeps 64 pending notifications; workout and cooking cues need room")
    }

    @Test func theCatalogueHasEnoughVariety() {
        let lines = DailyCheckInCatalog.lines
        #expect(Set(lines.map(\.id)).count == lines.count, "two lines share an id")
        #expect(Set(lines.map(\.body)).count == lines.count, "two lines say the same thing")
        #expect(DailyCheckInCatalog.general.count > DailyCheckInPlanner.repeatGapDays, "a day could run out of fresh general lines")
        for condition in DailyCheckInLine.Condition.allCases {
            #expect(lines.filter { $0.condition == condition }.count >= 4, "\(condition) has too few lines")
        }
    }

    @Test func signalsReadTheWeek() {
        func day(_ key: String, meals: Int = 0, water: Int = 0) -> FernletDay {
            var day = FernletDay(date: key)
            day.bottleCount = water
            let macros = Macros(protein: 10, carbs: 20, fat: 5)
            day.meals = (0..<meals).map { _ in
                Meal(name: "Meal", mealType: .lunch, macros: macros, macroSnapshot: macros, calorieSnapshot: 165,
                     micronutrientSnapshot: Micronutrients(), quality: .good, confidence: "high", note: "", source: "manual")
            }
            return day
        }
        let week = dayKeys(7).map { day($0, meals: 2, water: 1) }
        let signals = DailyCheckInSignals.read(today: day("2026-12-08"), previous: week, hydrationTarget: 6)
        #expect(signals.mealsSteady && signals.waterLow && signals.journalQuiet && !signals.quietFewDays && !signals.loggedToday)
        let quiet = DailyCheckInSignals.read(today: day("2026-12-08"), previous: [], hydrationTarget: 6)
        #expect(quiet.quietFewDays && !quiet.journalQuiet, "an empty week reads as quiet, not as a journal to nudge")
    }
}
