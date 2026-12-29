// GuidedRunDoNowTests.swift
// FernletTests
//
// "Do this now" from the trail's stops (owner, 2026-12-17): a tap on a stop ahead does that exercise
// next and keeps the current one waiting; a tap on a skipped stop brings it back. The run stays one
// list walked by one cursor, so these pin the order, the set each lift starts again at, and that no
// set already done is lost. How the picked stop and its card look is owed on a device.

import Foundation
import CoreGraphics
import Testing
import FernletDomainModel
@testable import Fernlet

@MainActor
@Suite struct GuidedRunDoNowTests {
    private typealias Run = GuidedWorkoutRunState
    private let now = Date()

    private static func step(_ name: String, sets: Int = 3, calibration: String? = nil, block: String = "lifting",
                             tracked: Bool = true) -> Run.Exercise {
        let tracking = Run.Tracking(
            targetReps: 8, rangeLow: 95, rangeHigh: 105, suggested: 100, step: 5, unitRaw: "lb", equipmentRaw: "barbell",
            askReasonOnOverride: false, calibrationRaw: calibration, easierSession: false, compoundsBefore: 0, selected: 100
        )
        return Run.Exercise(name: name, sets: sets, reps: "8", roleRaw: "main", fromCatalog: true, restSeconds: 90,
                            blockRaw: block, tracking: block == "lifting" && tracked ? tracking : nil)
    }

    private static func run(_ exercises: [Run.Exercise], at index: Int = 0) -> Run {
        Run(sessionID: UUID(), committedDayKey: "2026-12-17", intensityRaw: "moderate", title: "Push",
            suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: "strength",
            exercises: exercises, exerciseIndex: index, setStartedAt: Date())
    }

    /// Finishes `sets` sets of the current step, resting between them as the runner does.
    private func finish(_ sets: Int, of run: inout Run) {
        for _ in 0..<sets {
            if run.isResting { run.skipRest(now: now) }
            run.markSetDone(now: now)
        }
    }

    /// What `FernletStore.guidedSkipToNextExercise` does, bounded the same way.
    private func skipToNext(_ run: inout Run) {
        let start = run.exerciseIndex
        run.markCurrentSkipped()
        var budget = 2 * run.totalSetsForCurrent + 2
        while !run.isDone, run.exerciseIndex == start, budget > 0 {
            budget -= 1
            if run.isResting { run.skipRest(now: now) } else { run.markSetDone(now: now) }
        }
    }

    // MARK: A stop ahead

    @Test func aStopAheadComesForwardAndTheCurrentLiftWaitsNext() {
        var run = Self.run([Self.step("Bench press"), Self.step("Row"), Self.step("Lat pulldown")])
        let moved = run.doNow(stepAt: 2, now: now)
        #expect(moved)
        #expect(run.exercises.map(\.name) == ["Lat pulldown", "Bench press", "Row"])
        #expect(run.exerciseIndex == 0)
        #expect(run.currentSet == 1)
        #expect(run.isWorking)
        #expect(run.exercises.allSatisfy { $0.leftAfterSets == nil }, "nothing was done, so nothing to remember")
    }

    @Test func aLiftLeftPartWayStartsAgainAtItsNextSet() throws {
        var run = Self.run([Self.step("Bench press"), Self.step("Row")])
        finish(2, of: &run)
        #expect(run.isResting)
        let moved = run.doNow(stepAt: 1, now: now)
        #expect(moved)
        #expect(run.exercises.map(\.name) == ["Row", "Bench press"])
        #expect(run.isWorking, "the rest is over: the new lift starts")
        #expect(run.currentSet == 1)
        #expect(run.exercises[1].leftAfterSets == 2)
        #expect(run.exercises[1].tracking?.doneWeights == [100, 100])

        finish(3, of: &run)
        #expect(run.currentExercise?.name == "Bench press")
        #expect(run.currentSet == 3)
        #expect(run.setsCompletedForCurrent == 2)
        #expect(run.currentExercise?.leftAfterSets == nil)
        run.skipRest(now: now)
        run.markSetDone(now: now)
        #expect(run.isFinishedNaturally)

        let log = try #require(GuidedRunLoadLog.log(for: run))
        #expect(log.results.map(\.name) == ["Row", "Bench press"])
        #expect(log.results.allSatisfy { $0.prescribedSets == 3 }, "one line a lift, every set in it")
    }

    @Test func warmUpSetsAlreadyDoneStayBehindAndTheRestWaits() {
        var run = Self.run([Self.step("Back squat", sets: 1, calibration: "ramp"), Self.step("Back squat", sets: 1, calibration: "ramp"),
                            Self.step("Back squat"), Self.step("Row")])
        run.markSetDone(now: now)
        #expect(run.exerciseIndex == 1)
        let moved = run.doNow(stepAt: 3, now: now)
        #expect(moved)
        #expect(run.exercises.map(\.name) == ["Back squat", "Row", "Back squat", "Back squat"])
        #expect(run.exerciseIndex == 1)
    }

    @Test func theTimeLeftCountsOnlyTheSetsStillToDo() {
        var whole = Self.run([Self.step("Row"), Self.step("Bench press")])
        var left = whole
        left.exercises[1].leftAfterSets = 2
        whole.exercises[1].sets = 1
        #expect(left.estimatedSecondsRemaining() == whole.estimatedSecondsRemaining())
    }

    // MARK: A skipped stop

    @Test func aSkippedLiftComesBackWithItsSets() throws {
        var run = Self.run([Self.step("Bench press"), Self.step("Row"), Self.step("Lat pulldown")])
        finish(1, of: &run)
        skipToNext(&run)
        #expect(run.currentExercise?.name == "Row")
        #expect(run.exercises[0].tracking?.skipped == true)
        #expect(run.wasLeftBehind(0))
        #expect(run.trailProgress.leftBehind == [0])

        finish(1, of: &run)
        let moved = run.doNow(stepAt: 0, now: now)
        #expect(moved)
        #expect(run.exercises.map(\.name) == ["Bench press", "Row", "Lat pulldown"])
        #expect(run.exerciseIndex == 0)
        #expect(run.currentSet == 2, "the set after the one it had done")
        #expect(run.currentExercise?.tracking?.skipped == nil)
        #expect(run.exercises[1].leftAfterSets == 1, "Row waits with its set")
        #expect(run.trailProgress.leftBehind.isEmpty)

        finish(2, of: &run)
        #expect(run.currentExercise?.name == "Row")
        #expect(run.currentSet == 2)
    }

    @Test func aSkippedLiftWithNoLoadComesBackToo() {
        var run = Self.run([Self.step("Push-up", tracked: false), Self.step("Row")])
        skipToNext(&run)
        #expect(run.doNowStep(around: 0) == 0)
        let moved = run.doNow(stepAt: 0, now: now)
        #expect(moved)
        #expect(run.exercises.map(\.name) == ["Push-up", "Row"])
        #expect(run.currentSet == 1)
    }

    @Test func aSkippedLiftComesBackBeforeTheCoolDown() {
        var run = Self.run([Self.step("Bench press"), Self.step("Row", sets: 1),
                            Self.step("Child's pose", sets: 1, block: "coolDown"), Self.step("Hamstring stretch", sets: 1, block: "coolDown")])
        skipToNext(&run)
        finish(2, of: &run)
        #expect(run.currentExercise?.name == "Hamstring stretch")
        let moved = run.doNow(stepAt: 0, now: now)
        #expect(moved)
        #expect(run.exercises.map(\.name) == ["Row", "Bench press", "Child's pose", "Hamstring stretch"])
        #expect(run.currentExercise?.name == "Bench press")
        #expect(run.currentSet == 1)
    }

    // MARK: What can't be done now

    @Test func onlyLiftsNotInHandCanBeDoneNow() {
        var run = Self.run([Self.step("Cat-cow", sets: 1, block: "warmUp"), Self.step("Bench press"), Self.step("Row"),
                            Self.step("Child's pose", sets: 1, block: "coolDown")])
        #expect(run.doNowStep(around: 2) == nil, "not from the warm-up")
        run.markSetDone(now: now)
        #expect(run.currentExercise?.name == "Bench press")
        #expect(run.doNowStep(around: 1) == nil, "the lift in hand")
        #expect(run.doNowStep(around: 0) == nil, "never the warm-up")
        #expect(run.doNowStep(around: 3) == nil, "never the cool-down")
        #expect(run.doNowStep(around: 2) == 2)
        finish(3, of: &run)
        #expect(run.currentExercise?.name == "Row")
        #expect(run.doNowStep(around: 1) == nil, "a finished lift was not left")
        let refused = run.doNow(stepAt: 1, now: now)
        #expect(!refused)
        run.end(now: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(run.doNowStep(around: 1) == nil)
    }

    @Test func aSkippedWarmUpSetOrCheckIsNotBroughtBack() {
        var run = Self.run([Self.step("Back squat", sets: 1, calibration: "ramp"), Self.step("Back squat"), Self.step("Row")])
        run.skipWarmUpSets(now: now)
        finish(3, of: &run)
        #expect(run.currentExercise?.name == "Row")
        #expect(run.doNowStep(around: 0) == nil)
        #expect(run.trailProgress.leftBehind.isEmpty)
    }

    @Test func anActivationExerciseMovesAsALiftDoes() {
        var run = Self.run([Self.step("Pallof press", sets: 2, block: "activation"),
                            Self.step("Single-leg stance", sets: 1, block: "activation"),
                            Self.step("Single-leg stance", sets: 1, block: "activation"), Self.step("Goblet squat")])
        let moved = run.doNow(stepAt: 3, now: now)
        #expect(moved)
        #expect(run.exercises.map(\.name) == ["Goblet squat", "Pallof press", "Single-leg stance", "Single-leg stance"])
        let both = run.doNow(stepAt: 3, now: now)
        #expect(both, "both sides of the stance come together")
        #expect(run.exercises.map(\.name) == ["Single-leg stance", "Single-leg stance", "Goblet squat", "Pallof press"])
    }

    // MARK: Around it

    @Test func removingAWaitingLiftKeepsItsSetsDone() throws {
        var run = Self.run([Self.step("Bench press"), Self.step("Row")])
        finish(2, of: &run)
        _ = run.doNow(stepAt: 1, now: now)
        let removed = run.removeUpcomingExercise(run.exercises[1].id)
        #expect(removed)
        #expect(run.exercises.map(\.name) == ["Bench press", "Row"])
        #expect(run.exercises[0].sets == 2)
        #expect(run.exercises[0].leftAfterSets == nil)
        #expect(run.currentExercise?.name == "Row")
        finish(3, of: &run)
        let log = try #require(GuidedRunLoadLog.log(for: run))
        #expect(log.results.first { $0.name == "Bench press" }?.prescribedSets == 2)
    }

    @Test func theMarkSurvivesARelaunchAndAnOlderRunReadsWithoutIt() throws {
        var run = Self.run([Self.step("Bench press"), Self.step("Row")])
        finish(1, of: &run)
        _ = run.doNow(stepAt: 1, now: now)
        let data = try JSONEncoder().encode(run)
        let read = try JSONDecoder().decode(Run.self, from: data)
        #expect(read.exercises == run.exercises)

        let plain = try JSONEncoder().encode(Self.run([Self.step("Bench press")]))
        #expect(String(decoding: plain, as: UTF8.self).contains("leftAfterSets") == false, "an untouched run's file is as it was")
    }

    @Test func aTapPicksTheNearestStop() {
        let strip = MoveTrailStripGeometry(count: 4, available: 218)
        #expect(strip.pitch == 50)
        #expect(strip.stop(at: 0) == 0)
        #expect(strip.stop(at: 30) == 0)
        #expect(strip.stop(at: 35) == 1)
        #expect(strip.stop(at: 157) == 3)
        #expect(strip.stop(at: 217) == 3, "the flag's width goes to the last stop")
        #expect(MoveTrailStripGeometry(count: 0, available: 218).stop(at: 10) == nil)
    }
}
