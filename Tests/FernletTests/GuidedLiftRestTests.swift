// GuidedLiftRestTests.swift
// FernletTests
//
// The rest between two lifts in the guided runner (owner, 2026-12-22): the finished lift's own rest, at least a
// minute, with the last-rep question in it.

import Foundation
import Testing
@testable import FernletDomainModel
@testable import Fernlet

@MainActor
@Suite struct GuidedLiftRestTests {
    private typealias Run = GuidedWorkoutRunState
    private let start = Date(timeIntervalSince1970: 2_000_000_000)
    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    private func lift(_ name: String, sets: Int = 1, rest: Int = 90, block: String = "lifting", calibration: String? = nil) -> Run.Exercise {
        var tracking = Run.Tracking(targetReps: 8, askReasonOnOverride: false, easierSession: false, compoundsBefore: 0)
        tracking.selected = 40
        tracking.unitRaw = "lb"
        tracking.calibrationRaw = calibration
        return Run.Exercise(name: name, sets: sets, reps: "8", roleRaw: "main", fromCatalog: true, restSeconds: rest, blockRaw: block, tracking: tracking)
    }

    private func run(_ steps: [Run.Exercise]) -> Run {
        var run = Run(sessionID: UUID(), committedDayKey: "2033-05-18", intensityRaw: "moderate", title: "Push",
                      suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: "strength", exercises: steps, updatedAt: start)
        run.begin(now: start)
        return run
    }

    // MARK: When, and how long

    @Test func theFinishedLiftsOwnRestAtLeastAMinute() {
        for (own, given) in [(120, 120), (60, 60), (30, 60), (0, 60)] {
            var run = run([lift("Bench press", rest: own), lift("Row", rest: 200)])
            run.markSetDone(now: at(10))
            #expect(run.isBetweenLifts && run.restDuration == given, "\(own)")
            #expect(run.currentExercise?.name == "Row" && run.currentSet == 1 && run.restedLift?.name == "Bench press")
            #expect(run.restEndsAt == at(10 + TimeInterval(given)))
        }
    }

    @Test func noRestAroundAnythingButTwoLifts() {
        typealias Block = Run.BlockToken
        let pairs = [(Block.warmUp, Block.lifting), (Block.activation, Block.lifting), (Block.activation, Block.activation),
                     (Block.lifting, Block.cardio), (Block.lifting, Block.coolDown), (Block.coolDown, Block.coolDown)]
        for (first, second) in pairs {
            var run = run([lift("Bench press", block: first), lift("Row", block: second)])
            run.markSetDone(now: at(10))
            #expect(run.isWorking && run.currentExercise?.name == "Row", "\(first) to \(second)")
        }
        var ramp = run([lift("Squat", calibration: Run.CalibrationToken.ramp), lift("Squat", sets: 3)])
        ramp.markSetDone(now: at(10))
        #expect(ramp.isWorking, "a lift's warm-up sets lead into it")
        var last = run([lift("Squat")])
        last.markSetDone(now: at(10))
        #expect(last.isFinishedNaturally)
    }

    @Test func aSkippedLiftHasNoRestAfterIt() {
        var skipped = run([lift("Bench press", sets: 3), lift("Row")])
        skipped.skipToNextExercise(now: at(10))
        #expect(skipped.isWorking && skipped.currentExercise?.name == "Row")
    }

    // MARK: In it

    @Test func theQuestionIsInTheRestAndGoesWithIt() {
        var run = run([lift("Bench press"), lift("Row")])
        run.markSetDone(now: at(10))
        #expect(run.lastRepLift?.name == "Bench press")
        run.skipRest(now: at(40))
        #expect(run.isWorking && run.lastRepLift == nil && run.restAfterLift == nil && run.currentSet == 1)
    }

    @Test func itTeachesNoUsualRest() {
        var run = run([lift("Bench press", sets: 2), lift("Row", sets: 2)])
        run.markSetDone(now: at(0))
        run.skipRest(now: at(50))
        run.markSetDone(now: at(60))
        run.skipRest(now: at(100))
        #expect(run.exercises[0].restTaken == [50] && run.exercises[1].restTaken == nil)
        run.markSetDone(now: at(110))
        run.skipRest(now: at(140))
        #expect(run.exercises[1].restTaken == [30], "a rest between sets still counts")
    }

    @Test func anotherLiftPutNextKeepsTheRest() throws {
        var moved = run([lift("Bench press"), lift("Row"), lift("Curl")])
        moved.markSetDone(now: at(10))
        let went = moved.doNow(stepAt: 2, now: at(30))
        #expect(went)
        #expect(moved.currentExercise?.name == "Curl" && moved.isBetweenLifts && moved.restEndsAt == at(100))
        var swapped = run([lift("Bench press"), lift("Row")])
        swapped.markSetDone(now: at(10))
        let next = try #require(swapped.currentExercise)
        let took = swapped.swapCurrentExercise(next.id, for: lift("Pulldown"), now: at(30))
        #expect(took)
        #expect(swapped.currentExercise?.name == "Pulldown" && swapped.isBetweenLifts && swapped.restEndsAt == at(100))
        #expect(swapped.restedLift?.name == "Bench press")
    }

    @Test func theHeartRateIsTheFinishedLifts() {
        let maximum = 180.0
        var followed = GuidedRunHeartRate()
        var run = run([lift("Bench press"), lift("Row")])
        followed.runChanged(to: run, maximum: maximum, at: start)
        run.markSetDone(now: at(10))
        followed.runChanged(to: run, maximum: maximum, at: at(10))
        for second in stride(from: 12.0, through: 110, by: 4) {
            followed.reading(170, at: at(second), maximum: maximum, target: nil)
        }
        #expect(followed.easing.liftsSeen == ["Bench press"], "the next lift has not begun")
    }

    @Test func aRunFromBeforeOpensAndARestSurvivesTheFile() throws {
        var run = run([lift("Bench press"), lift("Row")])
        #expect(!String(decoding: try JSONEncoder().encode(run), as: UTF8.self).contains("restAfterLift"))
        run.markSetDone(now: at(10))
        let back = try JSONDecoder().decode(Run.self, from: JSONEncoder().encode(run))
        #expect(back.isBetweenLifts && back.restedLift?.name == "Bench press")
    }

    // MARK: Said

    @Test func theNextLiftIsSaidAsItsRestBegins() {
        let before = run([lift("Bench press"), lift("Row")])
        var resting = before
        resting.markSetDone(now: at(10))
        #expect(GuidedRunSpokenCue.move(from: before, to: resting, cause: .setDone)?.contains("Row") == true)
        var working = resting
        working.skipRest(now: at(50))
        #expect(GuidedRunSpokenCue.move(from: resting, to: working, cause: .skip) == nil, "not said twice")
        func heard(_ from: Run, _ to: Run) -> String? {
            GuidedRunAnnouncement.spoken(from: from, to: to).map { var line = $0.sentence; line.locale = Locale(identifier: "en_US"); return String(localized: line) }
        }
        #expect(heard(before, resting) == "Set done. Resting. Next exercise: Row. Set 1 of 1.")
        #expect(heard(resting, working) == "Set 1 of 1.")
    }

    // MARK: Time

    /// The plan counts the rest the runner gives, step for step.
    @Test func thePlanAndTheRunCountTheSameRests() {
        let plan = [("Warm-up", SessionBlock.activation, 45), ("Squat", .lifting, 150), ("Bench press", .lifting, 90), ("Curl", .lifting, 45), ("Row", .lifting, 60)]
            .map { PrescribedExercise(name: $0.0, sets: 2, reps: "8", role: .main, fromCatalog: true, restSecondsOverride: $0.2, block: $0.1) }
        let run = run(plan.map { lift($0.name, sets: $0.sets, rest: $0.restSecondsOverride ?? 0, block: $0.block.rawValue) })
        let counted = WorkoutSessionTime.changeoverSeconds(in: plan) { $0.restSecondsOverride ?? 0 }
        #expect(counted == 60 + 150 + 90 + 60)
        #expect(run.changeoverSecondsAhead() == counted)
        #expect(run.estimatedSecondsRemaining() == WorkoutSessionTime.seconds(of: plan, goal: .strength))
        #expect(WorkoutSessionBudget.Clock(goal: .strength, steps: plan).seconds(plan) == WorkoutSessionTime.seconds(of: plan, goal: .strength))
    }

    @Test func theTimeLeftCountsTheRestGoingOnOnce() {
        var run = run([lift("Bench press", rest: 120), lift("Row")])
        let whole = run.estimatedSecondsRemaining()
        run.markSetDone(now: at(10))
        #expect(run.estimatedSecondsRemaining() == whole - WorkoutSessionTime.workSecondsPerSet, "only the set done is gone")
    }
}
