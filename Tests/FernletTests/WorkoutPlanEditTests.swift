import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// Editing a planned workout (owner 2026-12-16): Edit opens the planner filled with the plan, not blank,
/// and a plan's exercises can be put in order, so a lift added or swapped in can go where it belongs.
@MainActor
struct WorkoutPlanEditTests {

    /// A planned day's Edit carries its plan in the presentation itself: the day page's sheet is
    /// presented by a ``WorkoutPlanSheetRoute``, never a flag beside a separately stored plan (which let
    /// the sheet open blank until something else redrew the page).
    @Test func editOpensThePlannerOnThePlan() throws {
        let plan = PlannedWorkout(name: "Leg day", split: .legs, source: .user, mode: .strengthTraining,
                                  exercises: "Leg press - 3 x 10", muscleGroups: [], notes: "", duration: nil)
        #expect(WorkoutPlanSheetRoute.edit(plan).editingPlan?.id == plan.id)
        #expect(WorkoutPlanSheetRoute.new.editingPlan == nil)
        #expect(WorkoutPlanSheetRoute.edit(plan).id != WorkoutPlanSheetRoute.new.id)

        let move = try RepoRoot.source("App/Fernlet/MoveView.swift")
        let day = try #require(move.range(of: "struct MoveDayDetailView: View {"))
        let row = try #require(move.range(of: "struct PlannedWorkoutRow: View {"))
        let page = move[day.upperBound..<row.lowerBound]
        #expect(page.contains(".sheet(item: $planSheet"))
        #expect(page.contains("editingPlan: route.editingPlan"))
        #expect(!page.contains("showPlanSheet"), "a flag beside the plan opened the planner blank")
    }

    /// The planner seeds its rows from the plan it edits, a repeated workout's lines included.
    @Test func aRepeatedPlanReopensWithItsExercises() {
        let rows = WorkoutSheetRules.exerciseEntries(from: "Leg extension - 3 x 10\nLeg press - 3 x 10")
        #expect(rows.map(\.exercise.name) == ["Leg extension", "Leg press"])
        #expect(rows.map(\.sets) == ["3", "3"])
        #expect(rows.map(\.reps) == ["10", "10"])
    }

    /// One step up or down swaps neighbours; nothing moves past either end.
    @Test func plannedExercisesMoveOnePlaceAtATime() {
        let rows = WorkoutSheetRules.exerciseEntries(from: "Back squat 3x5\nLeg press 3x10\nLeg extension 3x12")
        let names = { (rows: [WorkoutExerciseEntry]) in rows.map(\.exercise.name) }
        #expect(names(ReorderStep.stepping(rows, at: 2, by: -1)) == ["Back squat", "Leg extension", "Leg press"])
        #expect(names(ReorderStep.stepping(rows, at: 0, by: 1)) == ["Leg press", "Back squat", "Leg extension"])
        #expect(names(ReorderStep.stepping(rows, at: 0, by: -1)) == names(rows))
        #expect(names(ReorderStep.stepping(rows, at: 2, by: 1)) == names(rows))
        #expect(names(ReorderStep.stepping(rows, at: 5, by: -1)) == names(rows))
    }

    /// The plan sheet's rows carry the grip and the move actions, and a move refolds the plan steps.
    @Test func thePlanSheetOffersReordering() throws {
        let move = try RepoRoot.source("App/Fernlet/MoveView.swift")
        let sheet = try #require(move.range(of: "struct WorkoutPlanSheet: View {"))
        let end = try #require(move.range(of: "struct GoalRow: View {"))
        let body = move[sheet.upperBound..<end.lowerBound]
        #expect(body.contains("ReorderGrip()"))
        #expect(body.contains(".accessibilityAction(named: Text(\"Move up\"))"))
        #expect(body.contains(".accessibilityAction(named: Text(\"Move down\"))"))
        #expect(body.contains("plannedLiftRow(entry, at: index)"))
    }
}
