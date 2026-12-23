import Foundation
import Testing
import FernletFoundation
import FernletDomainModel
@testable import Fernlet

/// The rules behind the watch's workout screens (watch plan step 8): the one skip button, the Crown's numbers, the
/// question after a lift, the Exercises list, and the answer after the finish. The screens hold no rule of their
/// own. Plain values here; nothing in this file is proof on a watch.
@MainActor
@Suite struct WatchScreenRulesTests {
    private typealias Run = GuidedWorkoutRunState
    private typealias F = WatchLinkFixture

    private static func lift(_ name: String, sets: Int = 2, calibration: String? = nil, loads: [Double]? = nil,
                             selected: Double? = 25, block: String? = nil) -> Run.Exercise {
        Run.Exercise(name: name, sets: sets, reps: "10", roleRaw: "main", fromCatalog: true, restSeconds: 60, blockRaw: block ?? Run.BlockToken.lifting,
                     tracking: .init(targetReps: 10, rangeLow: nil, rangeHigh: nil, suggested: selected, step: 5, unitRaw: "lb",
                                     equipmentRaw: "dumbbell", confidenceRaw: nil, askReasonOnOverride: false,
                                     calibrationRaw: calibration, easierSession: false, compoundsBefore: 0, selected: selected, loads: loads))
    }

    private static func timed(_ name: String, block: String, pace: String? = nil) -> Run.Exercise {
        Run.Exercise(name: name, sets: 1, reps: "", roleRaw: "main", fromCatalog: true, restSeconds: 0, holdSeconds: 60, blockRaw: block,
                     segment: pace.map { .init(paceRaw: $0, round: 1, rounds: 2, descriptor: "Intervals") })
    }

    private static func run(_ exercises: [Run.Exercise]) -> Run {
        var run = F.plan()
        run.exercises = exercises
        run.begin(now: F.start)
        return run
    }

    // MARK: Skip

    @Test func theSkipButtonIsTheIPhonesForThatMoment() {
        typealias Block = Run.BlockToken
        let squat = Self.lift("Squat"), row = Self.lift("Row")
        #expect(WatchRunSkip(Self.run([Self.timed("Reach", block: Block.warmUp), squat])) == .warmUp)
        #expect(WatchRunSkip(Self.run([Self.lift("Squat", sets: 1, calibration: "ramp"), squat])) == .warmUpSets)
        #expect(WatchRunSkip(Self.run([squat, row])) == .exercise)
        #expect(WatchRunSkip(Self.run([row])) == .lastLift)
        let cardio = [Self.timed("Hard", block: Block.cardio, pace: "hard"), Self.timed("Easy", block: Block.cardio, pace: "easy")]
        #expect(WatchRunSkip(Self.run(cardio)) == .finishEarly)
        #expect(WatchRunSkip(Self.run(cardio + [Self.timed("Reach", block: Block.coolDown)])) == .cardio)
        #expect(WatchRunSkip(Self.run([Self.timed("Reach", block: Block.coolDown)])) == .coolDown)
        #expect(WatchRunSkip(Self.run([Run.Exercise(name: "Walk", sets: 0, reps: "", roleRaw: "main", fromCatalog: false, restSeconds: 0)])) == nil)
    }

    @Test func skippingAnExerciseKeepsWhatWasDone() {
        var run = Self.run([Self.lift("Squat", sets: 3), Self.lift("Row")])
        run.markSetDone(now: F.at(30))
        WatchRunSkip.exercise.apply(to: &run, now: F.at(40))
        #expect(run.exerciseIndex == 1 && run.currentSet == 1 && run.isWorking)
        #expect(run.exercises[0].tracking?.skipped == true)
        #expect(run.exercises[0].leftAfterSets == 1)
        #expect(run.exercises[0].tracking?.doneWeights == [25])
        // On the last exercise there is nothing next, so it never finishes the workout by itself.
        run.skipToNextExercise(now: F.at(50))
        #expect(run.exerciseIndex == 1 && !run.isDone)
    }

    // MARK: The Crown's numbers

    @Test func theCrownWalksTheWeightsOfTheGym() throws {
        let owned = try #require(Self.lift("Squat", loads: [10, 15, 25, 40]).tracking)
        var dial = try #require(WatchNumberDial.weight(owned))
        #expect(dial.stops == [10, 15, 25, 40] && dial.value == 25)
        dial.move(to: 99)
        #expect(dial.value == 40)
        dial.move(to: -4)
        #expect(dial.value == 10)
        // With no known gear it goes by the step, never to nothing.
        let byStep = try #require(Self.lift("Squat", selected: 15).tracking)
        let stepped = try #require(WatchNumberDial.weight(byStep))
        #expect(Array(stepped.stops.prefix(4)) == [5, 10, 15, 20] && stepped.value == 15)
        #expect(stepped.stops.count <= 2 * WatchNumberDial.reach + 1)
        // A lift with no weight yet starts at the lightest one there is.
        let unpicked = try #require(Self.lift("Squat", loads: [8, 12], selected: nil).tracking)
        #expect(WatchNumberDial.weight(unpicked)?.value == 8)
        var bodyweight = owned
        bodyweight.step = nil
        #expect(WatchNumberDial.weight(bodyweight) == nil)
    }

    @Test func theRepsBelongToTheSetOnScreen() {
        var run = Self.run([Self.lift("Squat", sets: 3), Self.lift("Row")])
        run.markSetDone(now: F.at(30))
        run.skipRest(now: F.at(60))
        #expect(run.repsOfCurrentSet == 10)
        run.setRepsOfCurrentSet(7)
        #expect(run.repsOfCurrentSet == 7)
        #expect(run.exercises[0].tracking?.actualReps == [10, 7, 10])
        run.setRepsOfCurrentSet(10)
        #expect(run.exercises[0].tracking?.actualReps == nil, "back on the plan reads as done as planned")
        #expect(WatchNumberDial.reps(7).value == 7)
        #expect(WatchNumberDial.effort().stops == (1...10).map(Double.init))
    }

    // MARK: After a lift

    @Test func aLiftIsAskedAboutOnceItsLastSetIsDone() {
        let first = Self.run([Self.lift("Squat"), Self.lift("Row", sets: 1)])
        var run = first
        run.markSetDone(now: F.at(30))
        #expect(run.liftToAskAbout(after: first) == nil, "a set is left")
        run.skipRest(now: F.at(60))
        let last = run
        run.markSetDone(now: F.at(90))
        #expect(run.liftToAskAbout(after: last) == run.exercises[0].id)
        // The workout's last lift too.
        run.skipRest(now: F.at(100))
        let end = run
        run.markSetDone(now: F.at(120))
        #expect(run.isDone && run.liftToAskAbout(after: end) == run.exercises[1].id)
    }

    @Test func noQuestionAfterASkipAWarmUpSetOrAMaxAttempt() {
        let start = Self.run([Self.lift("Squat", sets: 1), Self.lift("Row")])
        var skipped = start
        skipped.skipToNextExercise(now: F.at(10))
        #expect(skipped.liftToAskAbout(after: start) == nil)
        for kind in [Run.CalibrationToken.ramp, Run.CalibrationToken.attempt] {
            let before = Self.run([Self.lift("Squat", sets: 1, calibration: kind), Self.lift("Row")])
            var after = before
            after.markSetDone(now: F.at(10))
            #expect(after.liftToAskAbout(after: before) == nil, "\(kind) is asked about")
        }
    }

    // MARK: The list

    @Test func theListShowsExercisesNotSteps() {
        typealias Block = Run.BlockToken
        var run = Self.run([Self.timed("Reach", block: Block.warmUp), Self.lift("Squat", sets: 1, calibration: "ramp"), Self.lift("Squat", sets: 3),
                            Self.lift("Row"), Self.lift("Curl"), Self.timed("Fold", block: Block.coolDown)])
        #expect(WatchExerciseRow.rows(of: run).map(\.name) == ["Reach", "Squat", "Row", "Curl"], "only the stretch being done is listed")
        run.skipBlock(now: F.at(5))
        run.skipWarmUpSets(now: F.at(6))
        for second in [10, 20, 30] {
            run.markSetDone(now: F.at(Double(second)))
            run.skipRest(now: F.at(Double(second) + 5))
        }
        run.skipToNextExercise(now: F.at(40))
        let rows = WatchExerciseRow.rows(of: run)
        #expect(rows.map(\.name) == ["Squat", "Row", "Curl"])
        #expect(rows[1].standing == .skipped && rows[2].standing == .now)
        #expect(rows[1].doNow != nil && rows[2].doNow == nil)
        #expect(rows[0].doNow == nil)
        #expect(WatchExerciseRow.rows(of: Self.run([Self.lift("Squat"), Self.lift("Row", sets: 3)]))[1].standing == .ahead(sets: 3))
    }

    /// Nothing on the watch scrolls, so the list is cut into pages and opens on the one with the exercise being done.
    @Test func theListIsCutIntoPagesThatHoldEveryExerciseOnce() {
        func rows(_ count: Int, now: Int, name: String = "Lift") -> [WatchExerciseRow] {
            (0..<count).map { WatchExerciseRow(id: UUID(), name: "\(name) \($0)", standing: $0 == now ? .now : .ahead(sets: 3), doNow: nil) }
        }
        for (isLarge, perPage) in [(true, 2), (false, 3)] {
            for count in 0...12 {
                let all = rows(count, now: count - 1), pages = WatchExercisePages(all, isLargeText: isLarge)
                #expect((0..<pages.count).flatMap { pages.rows(on: $0) } == all)
                #expect(pages.count <= 1 || (0..<pages.count).allSatisfy { pages.rows(on: $0).count <= perPage })
                #expect((pages.count <= 1) == (count <= perPage + 1), "the arrows' room holds one more row when there is one page")
                #expect(pages.place(nil) == max(0, pages.count - 1))
            }
        }
        let pages = WatchExercisePages(rows(7, now: 4), isLargeText: false)
        #expect(pages.place(nil) == 1 && pages.place(0) == 0 && pages.place(9) == 2)
        #expect(pages.rows(on: 3).isEmpty && !pages.isStacked)
        let long = WatchExercisePages(rows(5, now: 0, name: "Cable overhead triceps extension"), isLargeText: false)
        #expect(long.isStacked && long.count == 3, "a long name gets two lines, so fewer exercises go on a page")
    }

    // MARK: The note before a check

    /// The note has a page of its own, so it must come up before the set it is for, and never for an ordinary one.
    @Test func aTestSetAndAMaxAttemptHaveANoteToReadFirst() {
        let test = Self.run([Self.lift("Squat", sets: 1, calibration: Run.CalibrationToken.test)]).checkNote
        let attempt = Self.run([Self.lift("Squat", sets: 1, calibration: Run.CalibrationToken.attempt)]).checkNote
        let other = Self.run([Self.lift("Row", sets: 1, calibration: Run.CalibrationToken.attempt)]).checkNote
        #expect(test != nil && attempt != nil && other != nil)
        #expect(Set([test, attempt, other]).count == 3, "another lift or another check is read again")
        #expect(Self.run([Self.lift("Squat", sets: 1, calibration: Run.CalibrationToken.ramp)]).checkNote == nil)
        #expect(Self.run([Self.lift("Squat")]).checkNote == nil)
    }

    // MARK: After the finish

    @Test func theLengthLeavesThePausesOut() {
        var run = Self.run([Self.lift("Squat", sets: 1)])
        #expect(run.minutesTaken == nil)
        run.pause(now: F.at(60))
        run.resume(now: F.at(660))
        run.markSetDone(now: F.at(1860))
        #expect(run.minutesTaken == 21)
    }

    @Test func anAnswerAfterTheFinishGoesToTheIPhoneOnceMore() throws {
        var (desk, watch) = try F.ready()
        _ = try F.begin(&watch)
        #expect(watch.answerFinish { $0.finishEffort = 6 } == nil, "nothing to answer before the finish")
        let finished = try F.finish(&watch)
        let answer = watch.answerFinish { $0.finishEffort = 6 }
        let answered = try #require(answer)
        #expect(watch.waiting.map(\.finishEffort) == [6] && watch.isRunWaiting)
        // The iPhone's word about the first copy does not let the answer go.
        _ = watch.receive(try F.message(WatchLink.Kind.saved, WatchNothing(), about: finished, link: desk.linkID), now: F.start)
        #expect(watch.isRunWaiting)
        _ = watch.receive(try F.message(WatchLink.Kind.saved, WatchNothing(), about: answered, link: desk.linkID), now: F.start)
        #expect(!watch.isRunWaiting && watch.waiting.isEmpty)
        #expect(desk.verdict(on: answered, over: nil) == .save)
        desk.noteSaved(finished.sessionID)
        #expect(desk.verdict(on: answered, over: nil) == .alreadySaved)
    }

    @Test func theWatchKnowsWhereAWorkoutGoes() throws {
        let desk = WatchDesk()
        var watch = WatchRunCarrier(), context = desk.context
        _ = watch.receive(try F.context(desk), now: F.start)
        #expect(!watch.savesToHealth, "a context that doesn't say reads as no")
        context.savesToHealth = true
        _ = watch.receive(try F.message(WatchLink.Kind.context, context, link: desk.linkID), now: F.start)
        #expect(watch.savesToHealth)
    }

    @Test func aRunTakenBackKeepsItsNameForTheNote() throws {
        var (desk, watch) = try F.ready()
        let run = try F.begin(&watch)
        #expect(desk.startedHere(run.sessionID) == true)
        _ = watch.receive(try F.context(desk), now: F.start)
        #expect(watch.continuedOnPhone && watch.continuedTitle == "Legs")
    }
}
