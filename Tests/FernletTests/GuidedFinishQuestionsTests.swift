// GuidedFinishQuestionsTests.swift
// FernletTests
//
// The finish screen's one question (watch plan step 5, E and F): which workout gets which, and what each answer
// writes onto the row the run logged.

import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

@MainActor
@Suite(.serialized) struct GuidedFinishQuestionsTests {
    private typealias Run = GuidedWorkoutRunState

    private func step(_ name: String, block: String? = nil, hold: Int? = nil, cardio: Bool = false) -> Run.Exercise {
        Run.Exercise(name: name, sets: 1, reps: "8", roleRaw: "main", fromCatalog: true, restSeconds: 60, holdSeconds: hold,
                     blockRaw: block, segment: cardio ? Run.Segment(paceRaw: "steady", round: nil, rounds: nil, descriptor: name) : nil)
    }

    private func finishedRun(_ steps: [Run.Exercise], in store: FernletStore) -> Run {
        Run(sessionID: UUID(), committedDayKey: store.todayKey, intensityRaw: "moderate", title: "Today", suggestionExercisesText: "",
            suggestionNotes: "", sessionKindRaw: "cardio", exercises: steps, phase: .done, completedNaturally: true)
    }

    /// Logs the row `run` would have.
    private func log(_ run: Run, in store: FernletStore) {
        let workout = Workout(id: run.sessionID, name: run.title, type: .cardio, exercises: "", rpe: nil, notes: "", duration: 20,
                              loggedFromGuidedSession: true, intensity: .moderate)
        store.addWorkout(workout, date: store.todayKey)
    }

    /// Cardio alone is asked how it felt, anything with a lift how hard it was: never both.
    @Test func whichQuestionAWorkoutGets() {
        let store = makeTestStore()
        let cardio = step("Treadmill - 20 min", block: "cardio", hold: 1200, cardio: true)
        #expect(finishedRun([step("Hip stretch", block: "warmUp", hold: 30), cardio], in: store).isCardioOnly)
        #expect(!finishedRun([step("Bench press", block: "lifting"), cardio], in: store).isCardioOnly)
        #expect(!finishedRun([step("Bench press")], in: store).isCardioOnly, "an untagged step is a lift")
        #expect(!finishedRun([step("Hip stretch", block: "mobility", hold: 30)], in: store).isCardioOnly)
    }

    @Test func howItFeltGoesOnTheLoggedRowAndClears() throws {
        let store = makeTestStore()
        let run = finishedRun([step("Treadmill - 20 min", block: "cardio", hold: 1200, cardio: true)], in: store)
        #expect(!store.saveCardioFeel(.easy, forGuidedRun: run), "no row to write it on")
        log(run, in: store)
        #expect(store.saveCardioFeel(.easy, forGuidedRun: run))
        #expect(store.saveCardioFeel(.tough, forGuidedRun: run))
        #expect(store.loggedWorkout(forGuidedRun: run)?.cardioFeel == .tough)
        #expect(store.loggedWorkout(forGuidedRun: run)?.effort == nil)
        #expect(store.saveCardioFeel(nil, forGuidedRun: run))
        #expect(store.loggedWorkout(forGuidedRun: run)?.cardioFeel == nil)
        #expect(store.day.workouts.count == 1)
    }

    @Test func howHardItWasIsTheWorkoutsEffortAndClears() throws {
        let store = makeTestStore()
        let run = finishedRun([step("Bench press")], in: store)
        log(run, in: store)
        for effort in [3, 10, 7] { #expect(store.saveWorkoutEffort(effort, forGuidedRun: run)) }
        let row = try #require(store.loggedWorkout(forGuidedRun: run))
        #expect(row.effort == 7 && row.rpe == nil && row.cardioFeel == nil)
        #expect(!store.saveWorkoutEffort(0, forGuidedRun: run) && !store.saveWorkoutEffort(11, forGuidedRun: run))
        #expect(store.loggedWorkout(forGuidedRun: run)?.effort == 7)
        #expect(store.saveWorkoutEffort(nil, forGuidedRun: run))
        #expect(store.loggedWorkout(forGuidedRun: run)?.effort == nil)
    }

    @Test func aPlannedWorkoutsRunIsAnsweredOnItsOwnRow() throws {
        let store = makeTestStore()
        let planned = PlannedWorkout(name: "Coach push", split: .push, source: .coach, exercises: "Bench press - 1 x 5 @ 135 lb",
                                     muscleGroups: [.chest], notes: "", duration: 45)
        store.planWorkout(planned, date: store.todayKey)
        let session = try #require(store.guidedSession(forPlanned: planned, date: store.todayKey))
        #expect(store.startGuidedRun(session))
        store.guidedMarkSetDone()
        let run = try #require(store.guidedRunState)
        #expect(run.isFinishedNaturally && !run.isCardioOnly)
        #expect(store.saveWorkoutEffort(6, forGuidedRun: run))
        let row = try #require(store.day.workouts.first { $0.plannedWorkoutID == planned.id })
        #expect(row.effort == 6)
        #expect(store.day.workouts.count == 1)
    }
}
