// GuidedRunChangesTests.swift
// FernletTests
//
// Changing a workout while doing it (owner, 2026-12-13): swap, add and remove are the run state's own
// transitions, so these pin what the Lock Screen card, the log and a relaunch all read. Also the gear
// line and "20 lb each" (`ExerciseGear`), which never change a stored weight. How the card looks, and
// the Lock Screen agreeing on a locked phone, are owed on a device.

import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// Serialized: the store tests stand up a real `FernletStore`, which reaches the `Activity<…>` registry.
@MainActor
@Suite(.serialized) struct GuidedRunChangesTests {
    private typealias Run = GuidedWorkoutRunState
    private let now = Date()

    private static func tracking(
        calibration: String? = nil, selected: Double = 100, usual: Run.Tracking.UsualSets? = nil
    ) -> Run.Tracking {
        var tracking = Run.Tracking(
            targetReps: 8, rangeLow: 95, rangeHigh: 105, suggested: 100, step: 5, unitRaw: "lb", equipmentRaw: "barbell",
            askReasonOnOverride: false, calibrationRaw: calibration, easierSession: false, compoundsBefore: 0, selected: selected
        )
        tracking.usual = usual
        return tracking
    }

    private static func step(
        _ name: String, sets: Int = 4, calibration: String? = nil, usual: Run.Tracking.UsualSets? = nil, block: String = "lifting"
    ) -> Run.Exercise {
        Run.Exercise(name: name, sets: sets, reps: "8", roleRaw: "main", fromCatalog: true, restSeconds: 90, blockRaw: block,
                     tracking: block == "lifting" ? tracking(calibration: calibration, usual: usual) : nil)
    }

    private static func run(_ exercises: [Run.Exercise], at index: Int = 0) -> Run {
        Run(sessionID: UUID(), committedDayKey: "2026-12-13", intensityRaw: "moderate", title: "Push",
            suggestionExercisesText: "Bench press - 4 x 8", suggestionNotes: "", sessionKindRaw: "strength",
            exercises: exercises, exerciseIndex: index, setStartedAt: Date())
    }

    // MARK: Swap

    @Test func aSwapBeforeAnySetReplacesTheExercise() throws {
        var run = Self.run([Self.step("Bench press"), Self.step("Row")])
        let id = try #require(run.currentExercise?.id)
        let changed1 = run.swapCurrentExercise(id, for: Self.step("Chest press", sets: 9), now: now)
        #expect(changed1)
        #expect(run.exercises.map(\.name) == ["Chest press", "Row"])
        #expect(run.currentExercise?.sets == 4, "the sets that were left, not the replacement's own")
        #expect(run.currentSet == 1)
        #expect(run.exerciseIndex == 0)
    }

    @Test func aSwapAfterTwoSetsKeepsThemAndHandsOnTheRest() throws {
        var run = Self.run([Self.step("Bench press"), Self.step("Row")])
        run.markSetDone(now: now)
        run.skipRest(now: now)
        run.markSetDone(now: now)
        #expect(run.isResting)
        let id = try #require(run.currentExercise?.id)
        let changed2 = run.swapCurrentExercise(id, for: Self.step("Chest press"), now: now)
        #expect(changed2)
        #expect(run.exercises.map(\.name) == ["Bench press", "Chest press", "Row"])
        #expect(run.exercises.map(\.sets) == [2, 2, 4])
        #expect(run.exerciseIndex == 1)
        #expect(run.isWorking, "a new exercise starts at its first set, not in the old one's rest")
        #expect(run.restEndsAt == nil)
        let kept = try #require(GuidedRunLoadLog.result(for: run.exercises[0]))
        #expect(kept.repsPerSet == [8, 8])
        #expect(kept.workingWeight == 100)
        #expect(kept.easierSession == true, "a lift cut short by a swap never moves its weight")
    }

    @Test func editedRepsAndDropSetsStayWithTheSetsDone() throws {
        var run = Self.run([Self.step("Bench press")])
        let id = run.exercises[0].id
        run.markSetDone(now: now)
        run.setActualSets(reps: [7, 10, 8, 8, 8], weights: [100, 80, 100, 100, 100],
                          drops: [false, true, false, false, false], forExercise: id)
        let changed3 = run.swapCurrentExercise(id, for: Self.step("Chest press"), now: now)
        #expect(changed3)
        let kept = try #require(run.exercises[0].tracking)
        #expect(kept.actualReps == [7, 10], "the drop set stays with the set it followed")
        #expect(kept.actualWeights == [100, 80])
        #expect(run.exercises[1].sets == 3)
    }

    @Test func aSwapOnAWarmUpSetTakesTheLiftAlong() throws {
        var run = Self.run([Self.step("Back squat", sets: 1, calibration: "ramp"),
                            Self.step("Back squat", sets: 1, calibration: "ramp"),
                            Self.step("Back squat", sets: 3), Self.step("Row")])
        run.markSetDone(now: now)
        let id = try #require(run.currentExercise?.id)
        let changed4 = run.swapCurrentExercise(id, for: Self.step("Leg press", sets: 9), now: now)
        #expect(changed4)
        #expect(run.exercises.map(\.name) == ["Back squat", "Leg press", "Row"])
        #expect(run.currentExercise?.name == "Leg press")
        #expect(run.currentExercise?.sets == 3)
    }

    @Test func aSwapOnAStrengthCheckHandsOnItsUsualSets() throws {
        let usual = Run.Tracking.UsualSets(sets: 3, reps: 8, restSeconds: 120)
        var run = Self.run([Self.step("Back squat", sets: 1, calibration: "ramp", usual: usual),
                            Self.step("Back squat", sets: 1, calibration: "test", usual: usual)])
        let id = try #require(run.currentExercise?.id)
        let changed5 = run.swapCurrentExercise(id, for: Self.step("Leg press", sets: 9), now: now)
        #expect(changed5)
        #expect(run.exercises.map(\.name) == ["Leg press"])
        #expect(run.currentExercise?.sets == 3)
        #expect(!run.strengthCheckWasSkipped, "a swapped lift's check was not put off")
    }

    @Test func aSwapIsRefusedOnceTheRunMovedOn() throws {
        var run = Self.run([Self.step("Bench press", sets: 1), Self.step("Row")])
        let stale = try #require(run.currentExercise?.id)
        run.markSetDone(now: now)
        let before = run
        let changed6 = run.swapCurrentExercise(stale, for: Self.step("Chest press"), now: now)
        #expect(!changed6)
        let changed7 = run.swapCurrentExercise(run.exercises[1].id, for: Self.step("Row"), now: now)
        #expect(!changed7, "the same exercise")
        #expect(run == before)
    }

    // MARK: Add and remove

    @Test func anAddedExerciseGoesAfterTheWholeCurrentLift() {
        var run = Self.run([Self.step("Back squat", sets: 1, calibration: "ramp"), Self.step("Back squat"), Self.step("Row")])
        let changed8 = run.addExerciseAfterCurrent(Self.step("Leg press"))
        #expect(changed8)
        #expect(run.exercises.map(\.name) == ["Back squat", "Back squat", "Leg press", "Row"])
        #expect(run.exerciseIndex == 0)
        var full = Self.run((0..<Run.maxSteps).map { Self.step("Lift \($0)") })
        let changed9 = full.addExerciseAfterCurrent(Self.step("Leg press"))
        #expect(!changed9)
    }

    @Test func onlyExercisesStillAheadCanBeRemovedWithTheirWarmUps() {
        var run = Self.run([Self.step("Bench press"), Self.step("Back squat", sets: 1, calibration: "ramp"),
                            Self.step("Back squat"), Self.step("Row")])
        let changed10 = run.removeUpcomingExercise(run.exercises[0].id)
        #expect(!changed10, "never the one being done")
        let changed11 = run.removeUpcomingExercise(run.exercises[1].id)
        #expect(changed11)
        #expect(run.exercises.map(\.name) == ["Bench press", "Row"])
        let changed12 = run.removeUpcomingExercise(run.exercises[1].id)
        #expect(changed12)
        #expect(run.exercises.map(\.name) == ["Bench press"])
        #expect(!run.canSkipToNextExercise)
    }

    @Test func aWorkingSetAheadOfTheCurrentWarmUpIsNotRemovable() {
        let run = Self.run([Self.step("Back squat", sets: 1, calibration: "ramp"), Self.step("Back squat")])
        #expect(!run.canRemoveUpcoming(run.exercises[1].id))
    }

    @Test func aStretchIsNeitherSwappedNorAddedAfter() {
        let run = Self.run([Self.step("Cat-cow", block: "warmUp"), Self.step("Bench press")])
        #expect(!run.canChangeCurrentExercise)
        #expect(!run.canAddExercise)
    }

    @Test func aChangedRunSurvivesARelaunch() throws {
        var run = Self.run([Self.step("Bench press"), Self.step("Row")])
        run.markSetDone(now: now)
        _ = run.swapCurrentExercise(run.exercises[0].id, for: Self.step("Chest press"), now: now)
        run.plannedExercisesText = "Bench press - 4 x 8"
        let read = try JSONDecoder().decode(Run.self, from: JSONEncoder().encode(run))
        #expect(read.exercises == run.exercises)
        #expect(read.plannedExercisesText == "Bench press - 4 x 8")
    }

    // MARK: Gear and "each"

    @Test func gearIsNamedWhereAWeightIsHeld() {
        #expect(ExerciseGear.name(forExercise: "Biceps curl") == Equipment.dumbbell.displayName)
        #expect(ExerciseGear.name(forExercise: "Bench press") == Equipment.barbell.displayName)
        #expect(ExerciseGear.name(forExercise: "Push-up") == nil)
        #expect(ExerciseGear.name(forExercise: "A lift nobody knows") == nil)
    }

    @Test func onlyTwoDumbbellLiftsReadEach() {
        #expect(ExerciseGear.isPerHand("Biceps curl"))
        #expect(!ExerciseGear.isPerHand("Dumbbell pullover"), "one dumbbell, both hands")
        #expect(!ExerciseGear.isPerHand("Dumbbell row"), "one arm at a time")
        #expect(!ExerciseGear.isPerHand("Biceps curl", weighedWith: .cable))
        let marked = WorkoutExerciseCatalog.baseExercises.filter(\.perHand)
        #expect(!marked.isEmpty)
        #expect(marked.allSatisfy { $0.equipment == .dumbbell })
    }

    @Test func theLockScreenSaysEachAndKeepsTheNumber() throws {
        var step = Self.step("Biceps curl")
        step.perHand = true
        step.tracking?.selected = 20
        step.lastTime = Run.LastTime(sets: 3, reps: "8", weight: 20, unitRaw: "lb")
        let load = try #require(Self.run([step]).currentLoad)
        let english = Locale(identifier: "en_US")
        #expect(load.weight == 20)
        #expect(WorkoutActivityLoadText.weightText(load, locale: english) == "20 lb each")
        #expect(WorkoutActivityLoadText.lastTimeLine(load, locale: english) == "Last time: 3 × 8 @ 20 lb each")
        step.perHand = nil
        let plain = try #require(Self.run([step]).currentLoad)
        #expect(WorkoutActivityLoadText.weightText(plain, locale: english) == "20 lb")
        #expect(GuidedRunLoadLog.result(for: step)?.loggedLine == "Biceps curl - 4 x 8 @ 20 lb", "the log is unchanged")
    }
}
