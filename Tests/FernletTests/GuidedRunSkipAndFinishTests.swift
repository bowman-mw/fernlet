// GuidedRunSkipAndFinishTests.swift
// FernletTests
//
// "Skip and finish" on the guided runner's last lift (owner, 2026-12-16): the run state's rule
// (`canSkipAndFinish`) and transition (`skipAndFinish(now:)`), what the finished run logs for the
// skipped lift, and the store's seam (`guidedSkipAndFinish()`), which finishes through the same
// transition handling as the last "Finish workout" set.

import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// The last lift's "Skip and finish": when it is offered, what it does to the run, and what is logged.
@MainActor
struct GuidedRunSkipAndFinishTests {

    // MARK: - Fixtures

    static let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    /// One step: a tracked lift (the default), or an untracked line (`tracked: false`), in `block`.
    func step(_ name: String, sets: Int = 3, block: String? = nil, tracked: Bool = true) -> GuidedWorkoutRunState.Exercise {
        let tracking = GuidedWorkoutRunState.Tracking(
            targetReps: 8, rangeLow: nil, rangeHigh: nil, suggested: 50, step: 5, unitRaw: "lb",
            equipmentRaw: "dumbbell", confidenceRaw: "medium", askReasonOnOverride: false,
            calibrationRaw: nil, easierSession: false, compoundsBefore: 0, selected: 50
        )
        return GuidedWorkoutRunState.Exercise(name: name, sets: sets, reps: "8", roleRaw: "accessory", fromCatalog: true,
                                              restSeconds: 60, blockRaw: block, tracking: tracked ? tracking : nil)
    }

    func run(_ exercises: [GuidedWorkoutRunState.Exercise]) -> GuidedWorkoutRunState {
        GuidedWorkoutRunState(sessionID: UUID(), committedDayKey: "2026-12-16", intensityRaw: "moderate", title: "Pull",
                              suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: "strength",
                              exercises: exercises, setStartedAt: Self.t0)
    }

    /// Walks the run to the first set of its last step: every set done, every rest skipped.
    func walkToLastStep(_ state: inout GuidedWorkoutRunState) {
        for _ in 0..<40 where state.exerciseIndex < state.exercises.count - 1 && !state.isDone {
            if state.isResting { state.skipRest(now: Self.t0) } else { state.markSetDone(now: Self.t0) }
        }
    }

    // MARK: - The rule

    @Test func offeredOnlyOnTheLastLift() {
        var state = run([step("Row"), step("Curl")])
        #expect(!state.canSkipAndFinish && state.canSkipToNextExercise)
        walkToLastStep(&state)
        #expect(state.currentExercise?.name == "Curl" && state.isBetweenLifts)
        #expect(state.canSkipAndFinish && !state.canSkipToNextExercise)
        // Resting between the last lift's sets: still offered.
        state.skipRest(now: Self.t0)
        state.markSetDone(now: Self.t0)
        #expect(state.isResting && state.canSkipAndFinish)
    }

    @Test func notOfferedOnceTheRunIsDone() {
        var state = run([step("Curl", sets: 1)])
        state.markSetDone(now: Self.t0)
        #expect(state.isFinishedNaturally && !state.canSkipAndFinish)
        var ended = run([step("Curl")])
        ended.end(now: Date())
        #expect(!ended.canSkipAndFinish)
    }

    @Test func notOfferedOnAnUntrackedLastLineSoNothingPlannedReadsAsDone() {
        let state = run([step("Farmer carry", tracked: false)])
        #expect(!state.canSkipAndFinish)
    }

    @Test func notOfferedInBlocksThatEndThemselves() {
        typealias Token = GuidedWorkoutRunState.BlockToken
        for block in [Token.warmUp, Token.coolDown, Token.cardio, Token.mobility] {
            #expect(!run([step("Last", block: block)]).canSkipAndFinish, "block \(block)")
        }
        #expect(run([step("Last", block: Token.lifting)]).canSkipAndFinish)
        #expect(run([step("Last", block: Token.activation)]).canSkipAndFinish)
    }

    // MARK: - The transition

    @Test func skipAndFinishMarksTheLiftSkippedAndFinishesNaturally() {
        var state = run([step("Row", sets: 1), step("Curl")])
        walkToLastStep(&state)
        let finishAt = Self.t0.addingTimeInterval(600)
        state.skipAndFinish(now: finishAt)
        #expect(state.isFinishedNaturally && state.finishedAt == finishAt)
        #expect(state.exercises.map { $0.tracking?.skipped == true } == [false, true])
        #expect(state.restEndsAt == nil && state.restStartedAt == nil)
    }

    @Test func skipAndFinishDoesNothingWhereItIsNotOffered() {
        var state = run([step("Row"), step("Curl")])
        let before = state
        state.skipAndFinish(now: Self.t0)
        #expect(state == before)
    }

    @Test func theLogSaysSkippedAndInventsNoSets() throws {
        var state = run([step("Row", sets: 1), step("Curl")])
        walkToLastStep(&state)
        state.markSetDone(now: Self.t0)   // one curl set done, then the person stops
        state.skipAndFinish(now: Self.t0.addingTimeInterval(60))
        let log = try #require(GuidedRunLoadLog.log(for: state))
        let lines = log.text.components(separatedBy: "\n")
        #expect(lines.contains("Curl - skipped"))
        #expect(!lines.contains { $0.hasPrefix("Curl") && $0 != "Curl - skipped" })
        #expect(log.results.map(\.name) == ["Row"], "only the row is a result; the curl leaves none")
    }

    // MARK: - The store

    @Test func theStoreLogsTheSessionWithTheLastLiftSkipped() throws {
        let store = makeTestStore(appGroupDirectory: uniqueAppGroupDirectory())
        store.clearGuidedRun()
        let lifts = ["Row", "Curl"].map { name in
            PrescribedExercise(
                name: name, sets: 1, reps: "8", role: .accessory, fromCatalog: true,
                guidance: LoadGuidance(targetReps: 8,
                                       prescription: WeightPrescription(low: 40, high: 50, suggested: 45, step: 5,
                                                                        unit: .lb, confidence: .medium),
                                       equipment: .dumbbell, unit: .lb)
            )
        }
        let session = WorkoutProgram.SessionSuggestion(
            title: "Pull", timeLabel: "", kind: .strength, exercises: lifts,
            suggestion: WorkoutSuggestion(name: "Pull", exercises: lifts.map(\.line).joined(separator: "\n"), notes: "")
        )
        let base = store.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        let plan = WorkoutProgram.DayPlan(splitName: "Test", dayTitle: "Day", sessions: [session], droppedSlots: [],
                                          locationName: "Test")
        store.replaceGuidedWorkoutPlan(plan, replacing: Set(base.sessions.map(\.id)))
        #expect(store.startGuidedRun(session) == true)

        store.guidedSkipAndFinish()   // not the last lift yet: nothing moves
        #expect(store.guidedRunState?.exerciseIndex == 0 && store.guidedRunState?.isDone == false)
        store.guidedMarkSetDone()     // the row's only set
        store.guidedSkipRest()
        #expect(store.guidedRunState?.canSkipAndFinish == true)
        store.guidedSkipAndFinish()

        let run = try #require(store.guidedRunState)
        #expect(run.isFinishedNaturally)
        let logged = try #require(store.day.workouts.first { $0.name == "Pull" })
        let lines = logged.exercises.components(separatedBy: "\n")
        #expect(lines.contains("Curl - skipped"))
        #expect(lines.contains { $0.hasPrefix("Row - 1 x 8") })
        #expect(logged.exerciseResults?.map(\.name) == ["Row"])
        store.clearGuidedRun()
    }
}
