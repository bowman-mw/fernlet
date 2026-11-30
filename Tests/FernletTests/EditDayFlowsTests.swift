// EditDayFlowsTests.swift
// FernletTests
//
// Journal's Edit day beyond logging meals (owner, 2026-11-30; Log meal's day is `EditDayLogMealTests`):
// its Meals and Workouts sections are Food's and Move's own rows for the day it edits (Adjust and ✕,
// Edit and Remove), with a Log meal button per slot and Log workout. Source-pinned, as the meal side is: SwiftUI bodies are not inspectable here,
// and a sheet that goes back to a bare form compiles clean. Its inline sections match their own screens:
// the Sleep sheet's quality line, the Water sheet's step haptics, the Home care card's check-off haptics,
// and a feeling chosen with no words says it needs some. Save confirms a changed day. The store half (`WorkoutSheet` stamping a
// past day's workout at noon, `removeWorkout(id:date:)`) has its own suites.

import Foundation
import Testing
@testable import Fernlet

@Suite struct EditDayFlowsTests {
    /// The text of DayEditSheet, from its declaration to the row type that follows it.
    private func dayEditSheet() throws -> Substring {
        let journal = try RepoRoot.source("App/Fernlet/JournalView.swift")
        let lower = try #require(journal.range(of: "struct DayEditSheet: View {"))
        let upper = try #require(journal.range(of: "\nprivate enum DayEditFlow", range: lower.upperBound..<journal.endIndex))
        return journal[lower.lowerBound..<upper.lowerBound]
    }

    /// Workouts go through Log workout for the day, and only Log workout writes one.
    @Test func editDayOpensLogWorkoutForItsDay() throws {
        let sheet = try dayEditSheet()
        #expect(sheet.contains("WorkoutSheet(store: store, dateKey: dateKey)"))
        #expect(!sheet.contains("store.addWorkout("), "Edit day saves a bare workout of its own again")
        #expect(sheet.contains("WorkoutRow(store: store, workout: workout, date: dateKey, onChanged: reloadLogged)"),
                "the day's workouts are no longer Move's rows (Edit, Remove) for the edited day")
    }

    /// Every meal on the day can be adjusted and removed there, as on Food (owner, 2026-11-30: "you
    /// can't change already logged food"), and each slot has its own Log meal button.
    @Test func everyMealCanBeAdjustedAndEachSlotLogged() throws {
        let sheet = try dayEditSheet()
        #expect(sheet.contains("DayEditMealCard(store: store, meal: meal,"))
        #expect(sheet.contains("onCorrect: { openFlow = .adjustMeal(meal) }"))
        #expect(sheet.contains("MealCorrectionSheet(store: store, meal: meal, dateKey: dateKey)"))
        #expect(sheet.contains("pendingMealRemoval = DestructiveConfirmation("), "the ✕ no longer asks first")
        #expect(sheet.contains("slotButtons: [MealType] = [.breakfast, .lunch, .dinner, .snack]"))
        #expect(sheet.contains("Button { openFlow = .logMeal(slot) }"))
        let food = try RepoRoot.source("App/Fernlet/FoodView.swift")
        #expect(food.contains("date: dayKey\n"), "Adjust no longer saves to the meal's own day")
    }

    /// The inline sections feel and read as their own screens do.
    @Test func inlineSectionsMatchTheirOwnScreens() throws {
        let sheet = try dayEditSheet()
        #expect(sheet.contains("Text(sleepQuality.description)"), "the chosen sleep quality's line is gone")
        #expect(sheet.contains("FernletFeedback.system.play(WaterSheet.stepEvent(after: newCount))"),
                "the water stepper no longer feels like the Water sheet's")
        #expect(sheet.contains("value: steppedBottleCount"), "the stepper bypasses its haptics")
        let toggle = try #require(sheet.range(of: "private func togglePersonalCareTask("))
        let body = sheet[toggle.lowerBound...].prefix(600)
        #expect(body.contains("play(.tick)") && body.contains("play(.logged)"), "care chips are silent again")
        #expect(sheet.contains("Text(\"Add a few words to save this feeling.\")"),
                "a feeling with no words is dropped without a word again")
    }

    /// Save confirms a save that changed something with one `done` and "Day saved.", after it closes;
    /// a Save with nothing changed just closes.
    @Test func saveConfirmsAChangedDay() throws {
        let sheet = try dayEditSheet()
        #expect(sheet.contains("SheetSaveBar(label: \"Save\") { saveTapped() }"))
        let save = try #require(sheet.range(of: "private func saveTapped() {"))
        let body = String(sheet[save.lowerBound...].prefix(400))
        #expect(body.contains("let changed = savesSomething") && body.contains("guard changed else { return }"),
                "a Save that writes nothing (a feeling with no words) is confirmed too")
        #expect(body.contains("FernletFeedback.system.play(.done)"))
        #expect(body.contains("TaskConfirmation.daySaved.announceAfterSheetCloses()"))
        #expect(TaskConfirmation.daySaved.sentence.key == "Day saved.")
    }

    /// Edit day's own confirmations: what landed on the day, how many, and what was taken back.
    @Test func editDaysConfirmationsSayWhatHappened() {
        #expect(String(localized: TaskConfirmation.mealAddedToDay(count: 1).sentence) == "Meal added to this day.")
        #expect(String(localized: TaskConfirmation.mealAddedToDay(count: 3).sentence).contains("3"))
        #expect(String(localized: TaskConfirmation.workoutRemoved.sentence) == "Workout removed.")
    }
}
