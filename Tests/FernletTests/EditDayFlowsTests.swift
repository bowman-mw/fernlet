// EditDayFlowsTests.swift
// FernletTests
//
// Journal's Edit day beyond its meals (owner, 2026-11-30; meals are `EditDayLogMealTests`): its Workouts
// section opens the full Log workout sheet for the day it edits and lists the day's workouts, the ones
// it logged with a Remove. Source-pinned, as the meal side is: SwiftUI bodies are not inspectable here,
// and a sheet that goes back to a bare form compiles clean. Its inline sections match their own screens:
// the Sleep sheet's quality line, the Water sheet's step haptics, the Home care card's check-off haptics,
// and a feeling chosen with no words says it needs some. The store half (`WorkoutSheet` stamping a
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
        #expect(sheet.contains("store.removeWorkout(id: workout.id, date: dateKey)"),
                "Remove no longer takes the workout off the edited day")
    }

    /// A Remove shows only beside what this sheet logged, never beside the day's earlier rows.
    @Test func onlyWhatTheSheetLoggedCarriesARemove() throws {
        let sheet = try dayEditSheet()
        #expect(sheet.contains("isAdded: addedMealIDs.contains(meal.id)"))
        #expect(sheet.contains("isAdded: addedWorkoutIDs.contains(workout.id)"))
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
}
