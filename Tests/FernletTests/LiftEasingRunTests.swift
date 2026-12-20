// LiftEasingRunTests.swift
// FernletTests
//
// Easing off while lifting (watch plan step 5, A), the parts with no store: what a run's heart rate shows, the one
// offer the run keeps, the weight it offers, and what the load engine and the cardio tally make of it later.

import Foundation
import Testing
@testable import FernletDomainModel
@testable import Fernlet

private let start = Date(timeIntervalSince1970: 5_000_000)

@MainActor
@Suite struct LiftEasingRunTests {
    private typealias Run = GuidedWorkoutRunState

    private func lift(_ name: String = "Squat", sets: Int = 3, tracking: Run.Tracking? = nil) -> Run.Exercise {
        Run.Exercise(name: name, sets: sets, reps: "8", roleRaw: "main", fromCatalog: true, restSeconds: 60, tracking: tracking)
    }

    private func cardio(_ pace: String, rounds: Int? = nil) -> Run.Exercise {
        Run.Exercise(name: "Bike", sets: 1, reps: "", roleRaw: "main", fromCatalog: false, restSeconds: 0, holdSeconds: 600, blockRaw: "cardio",
                     segment: Run.Segment(paceRaw: pace, round: rounds == nil ? nil : 1, rounds: rounds, descriptor: "Bike"))
    }

    private func run(_ steps: [Run.Exercise]) -> Run {
        Run(sessionID: UUID(), committedDayKey: "2026-12-19", intensityRaw: "moderate", title: "Full Body A", suggestionExercisesText: "",
            suggestionNotes: "", sessionKindRaw: "strength", exercises: steps, setStartedAt: start)
    }

    /// Follows `run` at `bpm` once a second from `from` for `seconds`; the maximum is 180.
    private func hold(_ shown: inout GuidedRunHeartRate, _ bpm: Int, from: Double, seconds: Int, target: ClosedRange<Int>? = nil) {
        for second in 0...seconds {
            shown.reading(bpm, at: start.addingTimeInterval(from + Double(second)), maximum: 180, target: target)
        }
    }

    // MARK: What the heart rate shows

    @Test func aHardSetAndARestThatRanOutStillHighAreTwoSigns() {
        var run = run([lift()])
        var shown = GuidedRunHeartRate()
        shown.runChanged(to: run, maximum: 180, at: start)
        hold(&shown, 165, from: 0, seconds: 40)
        #expect(shown.easing.signs == 1)
        run.markSetDone(now: start.addingTimeInterval(41))
        shown.runChanged(to: run, maximum: 180, at: start.addingTimeInterval(41))
        hold(&shown, 150, from: 42, seconds: 60)
        #expect(shown.easing.hotLifts == ["Squat"], "the rest ended at 101 with the rate still at 150")
        hold(&shown, 150, from: 103, seconds: 30)
        #expect(shown.easing.signs == 2, "a rest counts once")
    }

    @Test func aRestSkippedOrStillGoingIsNoSign() {
        var run = run([lift()])
        var shown = GuidedRunHeartRate()
        run.markSetDone(now: start)
        shown.runChanged(to: run, maximum: 180, at: start)
        hold(&shown, 160, from: 1, seconds: 30)
        run.skipRest(now: start.addingTimeInterval(32))
        shown.runChanged(to: run, maximum: 180, at: start.addingTimeInterval(32))
        #expect(shown.easing.signs == 0)
    }

    @Test func aPauseStartsTheStretchOver() {
        var run = run([lift()])
        var shown = GuidedRunHeartRate()
        shown.runChanged(to: run, maximum: 180, at: start)
        hold(&shown, 170, from: 0, seconds: 25)
        run.pause(now: start.addingTimeInterval(26))
        shown.runChanged(to: run, maximum: 180, at: start.addingTimeInterval(26))
        run.resume(now: start.addingTimeInterval(30))
        shown.runChanged(to: run, maximum: 180, at: start.addingTimeInterval(30))
        hold(&shown, 170, from: 31, seconds: 25)
        #expect(shown.easing.signs == 0)
    }

    @Test func cardioIsNoLiftAndAWarmUpIsNeither() {
        var shown = GuidedRunHeartRate()
        shown.runChanged(to: run([cardio("steady")]), maximum: 180, at: start)
        hold(&shown, 170, from: 0, seconds: 300, target: 108...126)
        #expect(shown.easing.signs == 0 && shown.tally.isAboveTarget)

        var stretch = lift("Hip stretch", sets: 1)
        stretch.blockRaw = "warmUp"
        shown.runChanged(to: run([stretch]), maximum: 180, at: start)
        #expect(!shown.tally.isAboveTarget, "another run starts over")
        hold(&shown, 170, from: 0, seconds: 300)
        #expect(shown.easing.signs == 0)
    }

    @Test func theRunThatEndedKeepsWhatItShowedForItsLog() {
        let run = run([cardio("steady")])
        var shown = GuidedRunHeartRate()
        shown.runChanged(to: run, maximum: 180, at: start)
        hold(&shown, 170, from: 0, seconds: 300, target: 108...126)
        shown.runChanged(to: nil, maximum: nil, at: start.addingTimeInterval(301))
        #expect(shown.runID == run.sessionID && shown.tally.isAboveTarget)
    }

    @Test func anIntervalsEasyPartIsNotCounted() {
        #expect(run([cardio("easy")]).cardioPartCounts && run([cardio("hard", rounds: 8)]).cardioPartCounts)
        #expect(!run([cardio("easy", rounds: 8)]).cardioPartCounts && !run([lift()]).cardioPartCounts)
        #expect(run([lift()]).isOnLift && !run([cardio("easy")]).isOnLift && !run([lift("Any", sets: 0)]).isOnLift)
    }

    // MARK: The one offer

    @Test func theOfferIsMadeInOneRestAndNeverAgain() {
        var run = run([lift(sets: 4)])
        run.noteHotLifts(["Squat"])
        #expect(!run.offersEasing, "not during a set")
        run.markSetDone(now: start)
        #expect(run.offersEasing)
        run.skipRest(now: start.addingTimeInterval(60))
        #expect(!run.offersEasing)
        run.noteHotLifts(["Squat", "Row"])
        run.markSetDone(now: start.addingTimeInterval(90))
        #expect(!run.offersEasing, "ignored until the rest ended")
        #expect(run.easing?.hotLifts == ["Squat", "Row"], "the lifts are still marked")
    }

    @Test func theOfferAndItsAnswerSurviveARelaunch() throws {
        var run = run([lift()])
        run.markSetDone(now: start)
        run.noteHotLifts(["Squat"])
        var reopened = try JSONDecoder().decode(Run.self, from: JSONEncoder().encode(run))
        #expect(reopened.offersEasing)
        reopened.settleEasing()
        reopened = try JSONDecoder().decode(Run.self, from: JSONEncoder().encode(reopened))
        reopened.noteHotLifts(["Row"])
        #expect(!reopened.offersEasing)
    }

    @Test func aRunFromBeforeDecodesWithNoOffer() throws {
        let data = try JSONEncoder().encode(run([lift()]))
        let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(fields["easing"] == nil)
        #expect(try JSONDecoder().decode(Run.self, from: data).easing == nil)
    }

    /// Nothing about a heart rate reaches the Lock Screen while lifting.
    @Test func theLockScreenSaysNothingOfIt() throws {
        var plain = run([lift()])
        plain.markSetDone(now: start)
        var hot = plain
        hot.noteHotLifts(["Squat"])
        #expect(hot.offersEasing && hot.contentState == plain.contentState)
        let drawn = String(decoding: try JSONEncoder().encode(hot.contentState), as: UTF8.self).lowercased()
        for word in ["heart", "easing", "hot"] { #expect(!drawn.contains(word)) }
    }

    // MARK: The lighter weight

    private func tracking(_ selected: Double?, loads: [Double]? = nil, step: Double? = 5) -> Run.Tracking {
        var tracking = Run.Tracking(targetReps: 8, askReasonOnOverride: false, easierSession: false, compoundsBefore: 0)
        tracking.selected = selected
        tracking.loads = loads
        tracking.step = step
        tracking.unitRaw = step == nil ? nil : "lb"
        return tracking
    }

    private func lighter(_ tracking: Run.Tracking?, lift name: String = "Squat", fine: Double? = nil) -> Double? {
        GuidedEasing.lighterWeight(in: run([lift(name, tracking: tracking)]), fineStep: fine)
    }

    @Test func oneStepLighterIsThePersonsOwn() {
        #expect(lighter(tracking(20)) == 15)
        #expect(lighter(tracking(20, loads: [5, 12, 20, 25])) == 12)
        #expect(lighter(tracking(20), fine: 2.5) == 17.5)
    }

    @Test func thereIsNoLighterWeightToOffer() {
        #expect(lighter(nil) == nil, "no weight to change")
        #expect(lighter(tracking(nil)) == nil, "nothing picked")
        #expect(lighter(tracking(20, step: nil)) == nil, "no equipment")
        #expect(lighter(tracking(5, loads: [5, 12, 20])) == nil, "the lightest there is")
        #expect(lighter(tracking(5)) == nil, "never zero")
        #expect(lighter(tracking(5), fine: 5) == nil)
        #expect(lighter(tracking(40), lift: "Assisted Pull-up") == nil, "less help is harder")
        var check = tracking(100)
        check.calibrationRaw = "ramp"
        #expect(lighter(check) == nil, "the weights are the test")
    }
}

/// What a heart rate that stayed high does later: holds the lift back, and never anything else.
@Suite struct HeartRateMarkRuleTests {
    private func exposure(_ day: Int, reps: [Int] = [10, 10, 10], target: Int = 10, effort: ExerciseEffort? = nil, hot: Bool = false) -> LiftExposure {
        LiftExposure(date: start.addingTimeInterval(Double(day) * 86_400), weight: 135, unit: .lb, targetReps: target, repsPerSet: reps,
                     effort: effort, rangeLow: 125, rangeHigh: 145, structured: true, hrHot: hot)
    }

    private func plan(_ history: [LiftExposure]) -> LiftPlan {
        WorkoutLoadEngine.plan(WorkoutLoadEngine.LiftInputs(
            scheme: RepScheme(low: 8, high: 12), baseSets: 3, exposures: history, equipment: .barbell,
            isLowerBody: false, defaultUnit: .lb, today: start.addingTimeInterval(30 * 86_400), tier: .beginner
        ))
    }

    @Test func aMarkedLiftDoesNotStepUpNextTime() {
        #expect(plan([exposure(28)]).change == .moreReps)
        let held = plan([exposure(28, hot: true)])
        #expect(held.change == .same && held.reps == 10 && held.prescription?.suggested == 135)
        let top = plan([exposure(28, reps: [12, 12, 12], target: 12, hot: true)])
        #expect(top.change == .same && top.prescription?.suggested == 135)
        #expect(plan([exposure(25, hot: true), exposure(28)]).change == .moreReps, "only the next time")
    }

    @Test func aMarkedDaysMissesAreNotCounted() {
        let missed = [8, 8, 7]
        let counted = plan([exposure(24, reps: missed), exposure(28, reps: missed)])
        let hot = plan([exposure(24, reps: missed, hot: true), exposure(28, reps: missed, hot: true)])
        #expect(counted.change != .same)
        #expect(hot.change == .same && hot.prescription?.suggested == 135)
        #expect(WorkoutLoadEngine.trailingMisses([exposure(24, reps: missed, hot: true), exposure(28, reps: missed)]) == 1)
        #expect(!WorkoutTrend.isEvidence(exposure(28, reps: missed, hot: true)) && WorkoutTrend.isEvidence(exposure(28, hot: true)))
    }

    /// The mark never asks for more than the same session without it.
    @Test func aMarkNeverAdds() {
        for reps in [[10, 10, 10], [12, 12, 12], [10, 9, 7], [6, 5, 4]] {
            for effort in [nil, ExerciseEffort.easy, .good, .tough] {
                let before = exposure(25, effort: .easy)
                let plain = plan([before, exposure(28, reps: reps, effort: effort)])
                let hot = plan([before, exposure(28, reps: reps, effort: effort, hot: true)])
                let most = max(plain.prescription?.suggested ?? 0, 135)
                #expect((hot.prescription?.suggested ?? 0) <= most, "\(reps) \(String(describing: effort))")
                #expect(hot.prescription?.suggested ?? 0 <= 135)
                #expect(hot.sets <= max(plain.sets, 3))
            }
        }
        #expect(WorkoutLoadEngine.heldBack(150, after: exposure(28, hot: true), base: 135, assisted: false) == 135)
        #expect(WorkoutLoadEngine.heldBack(120, after: exposure(28, hot: true), base: 135, assisted: false) == 120)
        #expect(WorkoutLoadEngine.heldBack(30, after: exposure(28, hot: true), base: 40, assisted: true) == 40)
        #expect(WorkoutLoadEngine.heldBack(150, after: exposure(28), base: 135, assisted: false) == 150)
    }

    @Test func aLoggedLiftsMarkReachesTheEngine() {
        var result = ExerciseResult(name: "Squat", prescribedSets: 3, targetReps: 8)
        #expect(!LiftExposure(date: start, result: result, flag: nil).hrHot)
        result.hrHot = true
        #expect(LiftExposure(date: start, result: result, flag: nil).hrHot)
    }

    // MARK: Cardio above its target

    private func tally(_ readings: [(bpm: Int, seconds: Int)]) -> CardioTargetTally {
        var tally = CardioTargetTally()
        tally.partBegan(at: start)
        var at = 0.0
        for (bpm, seconds) in readings {
            for _ in 0..<seconds { tally.reading(bpm, at: start.addingTimeInterval(at), target: 110...125); at += 1 }
        }
        return tally
    }

    @Test func mostOfAWorkoutAboveItsTargetIsAbove() {
        #expect(tally([(140, 400)]).isAboveTarget)
        #expect(!tally([(120, 400)]).isAboveTarget)
        #expect(!tally([(120, 300), (140, 200)]).isAboveTarget)
        #expect(tally([(120, 100), (140, 300)]).isAboveTarget)
        #expect(!tally([(125, 400)]).isAboveTarget, "the top of the range is in it")
    }

    @Test func theShortestIntervalsStepCanBeAbove() {
        var intervals = CardioTargetTally()
        for round in 0..<6 {
            let part = start.addingTimeInterval(Double(round) * 180)
            intervals.partBegan(at: part)
            // A strap's reading every five seconds through one hard minute.
            for second in stride(from: 0, to: 60, by: 5) { intervals.reading(180, at: part.addingTimeInterval(Double(second)), target: 150...165) }
            intervals.interrupted()
        }
        #expect(intervals.isAboveTarget)
    }

    @Test func tooLittleIsNothing() {
        #expect(!tally([(150, 30 + 119)]).isAboveTarget)
        #expect(tally([(150, 30 + 122)]).isAboveTarget)
        var sparse = CardioTargetTally()
        sparse.partBegan(at: start)
        for minute in 0..<30 { sparse.reading(150, at: start.addingTimeInterval(Double(minute) * 60), target: 110...125) }
        #expect(sparse.countedSeconds == 0 && !sparse.isAboveTarget, "a reading a minute says nothing")
    }
}
