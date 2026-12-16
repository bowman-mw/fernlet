import Foundation
import Testing
import FernletDomainModel
import FernletFoundation
@testable import Fernlet

/// "Repeat a past workout" on the Suggest sheet (owner's pick C, 2026-12-15): which past workouts are
/// offered, what one repeats as (sets and reps, never last time's weights, a lift logged as you go
/// counting the sets done), and that repeating puts it on today once and opens in the runner.
@MainActor
struct WorkoutRepeatTests {

    /// A lift logged as you go the old way: first saved with one set, grown to three, its count left at 1.
    static func grownResult(_ name: String, weights: [String]) throws -> ExerciseResult {
        var result = try #require(ExerciseResult.handLogged(
            name: name, sets: [LoggedSet(reps: 10, weight: Double(weights[0]))], unit: .lb))
        result.record(weights.map { LoggedSet(reps: 10, weight: Double($0)) }, unit: .lb)
        return result
    }

    /// The owner's Leg day as it was stored: "1 x 10 … (did …)" lines over records of three sets.
    static func legDay(name: String = "Leg day") throws -> Workout {
        let results = [try grownResult("Leg extension", weights: ["120", "130", "140"]),
                       try grownResult("Leg press", weights: ["240", "260", "260"])]
        var workout = Workout(name: name, type: .lower, exercises: results.map(\.loggedLine).joined(separator: "\n"),
                              rpe: nil, notes: "", duration: nil, intensity: .moderate)
        workout.exerciseResults = results
        return workout
    }

    @Test func aWorkoutRepeatsAsTheSetsDoneWithoutWeights() throws {
        let workout = try Self.legDay()
        #expect(workout.exerciseLines.first?.hasPrefix("Leg extension - 1 x 10") == true)
        let lines = try #require(WorkoutRepeat.lines(of: workout))
        #expect(lines == ["Leg extension - 3 x 10", "Leg press - 3 x 10"])
    }

    @Test func activitiesAreNotOffered() {
        var run = Workout(name: "Run", type: .lower, exercises: "Run - 30 min", rpe: nil, notes: "", duration: 30,
                          intensity: .moderate)
        run.mode = .activity
        #expect(WorkoutRepeat.lines(of: run) == nil)
    }

    @Test func theNewestOfEachNameIsOfferedAndRepeatingPlansItOnce() throws {
        let store = makeTestStore()
        let older = try Self.legDay()
        let newer = try Self.legDay(name: "leg day")
        store.addWorkout(older)
        store.addWorkout(newer)
        store.addWorkout(try Self.legDay(name: "Upper day"))
        let offers = store.repeatableWorkouts()
        #expect(offers.count == 2, "one per name, case aside")

        let offer = try #require(offers.first { $0.workout.name == "Upper day" })
        let planned = try #require(store.planRepeat(of: offer))
        #expect(planned.source == .user)
        #expect(planned.exercises == "Leg extension - 3 x 10\nLeg press - 3 x 10")
        #expect(PlannedWorkoutRun.canGuide(planned))
        #expect(store.planRepeat(of: offer)?.id == planned.id, "repeating twice reuses today's plan")
        #expect(store.loadDay(for: store.todayKey).plannedWorkouts.filter { $0.name == "Upper day" }.count == 1)
        #expect(store.guidedSession(forPlanned: planned, date: store.todayKey) != nil)
    }

    /// Owner 2026-12-16: a past workout can be reused through the planner too. The Plan workout sheet offers the same
    /// menu, and a pick fills the plan for the sheet's day (any day, not only today), weights left out.
    @Test func thePlannerRepeatsAPastWorkoutOnAnyDay() throws {
        let store = makeTestStore()
        store.addWorkout(try Self.legDay(name: "Upper day"))
        let offer = try #require(store.repeatableWorkouts().first)
        #expect(WorkoutRepeat.menuTitle(offer).hasPrefix("Upper day · "))
        let planned = WorkoutRepeat.plannedWorkout(for: offer)
        let later = try #require(FernletDate.date(fromDayKey: store.todayKey)
            .flatMap { Calendar.current.date(byAdding: .day, value: 3, to: $0) })
        let laterKey = FernletDate.dayKey(for: later)
        store.planWorkout(planned, date: laterKey)
        let saved = try #require(store.loadDay(for: laterKey).plannedWorkouts.first { $0.id == planned.id })
        #expect(saved.exercises == "Leg extension - 3 x 10\nLeg press - 3 x 10")
        #expect(PlannedWorkoutRun.canGuide(saved), "the runner takes it on its day (it guides today's plans only)")

        let move = try RepoRoot.source("App/Fernlet/MoveView.swift")
        let sheet = try #require(move.range(of: "struct WorkoutPlanSheet: View {"))
        let body = move[sheet.upperBound...]
        #expect(body.contains("fillPlan(from: WorkoutRepeat.plannedWorkout(for: offer))"))
        #expect(body.contains("repeatOffers = store.repeatableWorkouts()"))
        #expect(body.contains(".accessibilityIdentifier(\"plan.repeat\")"))
    }
}
