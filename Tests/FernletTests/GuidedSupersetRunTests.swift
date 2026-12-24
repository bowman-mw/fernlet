import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// Supersets and drop sets in the guided runner (step 7, owner's picks 2026-12-23): the order, the rests, the drops and
/// what they log, the countdown against the plan card, and every change a person can make halfway. The run's rules are
/// spelled apart from the domain's, so these also hold the two together.
@MainActor
@Suite(.serialized)
struct GuidedSupersetRunTests {
    private typealias Run = GuidedWorkoutRunState
    private nonisolated static let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let appGroupDirectory = uniqueAppGroupDirectory()

    // MARK: Fixtures

    private static func planned(
        _ name: String, sets: Int = 3, superset: String? = nil, rest: Int? = 40, change: Int? = nil,
        drop: WorkoutDropSet? = nil, weight: Double? = 100, isWarmUp: Bool = false
    ) -> PrescribedExercise {
        let load = weight.map { WeightPrescription(low: $0 - 5, high: $0 + 5, suggested: $0, step: 5, unit: .lb, confidence: .low) }
        return PrescribedExercise(
            name: name, sets: isWarmUp ? 1 : sets, reps: "8", role: .main, fromCatalog: true, restSecondsOverride: rest,
            guidance: LoadGuidance(targetReps: 8, prescription: load, equipment: .machine, unit: .lb, calibration: isWarmUp ? .ramp : nil, warmUp: isWarmUp),
            superset: superset, supersetSwitchSeconds: change, dropSet: drop)
    }

    private static func session(_ steps: [PrescribedExercise]) -> WorkoutProgram.SessionSuggestion {
        WorkoutProgram.SessionSuggestion(
            title: "Lower", timeLabel: "", kind: .strength, exercises: steps,
            suggestion: WorkoutSuggestion(name: "Lower", exercises: steps.map(\.line).joined(separator: "\n"), notes: ""))
    }

    private static let toFailure = WorkoutDropSet(weightPercent: 50, reps: nil)

    private func store(starting steps: [PrescribedExercise]) throws -> (FernletStore, Run) {
        let store = makeTestStore(appGroupDirectory: appGroupDirectory)
        #expect(store.startGuidedRun(Self.session(steps)))
        return (store, try #require(store.guidedRunState))
    }

    /// The run `steps` start, begun at ``start``.
    private func run(_ steps: [PrescribedExercise]) -> Run {
        let store = makeTestStore(appGroupDirectory: appGroupDirectory)
        var run = Run(sessionID: UUID(), committedDayKey: "2026-12-23", intensityRaw: "moderate", title: "Lower",
                      suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: "strength",
                      exercises: store.guidedRunExercises(for: Self.session(steps)))
        run.begin(now: Self.start)
        return run
    }

    /// What a whole run did: each step as the person meets it ("A1", "A1 drop"), with "10" for a switch and "rest 40" for
    /// a rest, and the seconds it took with 45 for a set and 30 for a drop. Bounded.
    private static func walk(_ run: inout Run, from now: Date = start) -> (steps: [String], seconds: Int) {
        var now = now, steps: [String] = []
        let began = now
        for _ in 0..<200 where !run.isDone {
            if let left = run.switchSecondsLeft(at: now) {
                steps.append("\(left)")
                now += TimeInterval(left)
            }
            guard let exercise = run.currentExercise else { break }
            if run.isResting, let end = run.restEndsAt {
                steps.append("rest \(Int(end.timeIntervalSince(now)))")
                now = end
                run.skipRest(now: now)
                continue
            }
            steps.append("\(exercise.name)\(exercise.isRampSet ? " warm-up" : "\(run.currentSet)")\(run.isOnDrop ? " drop" : "")")
            now += run.isOnDrop ? 30 : 45
            run.markSetDone(now: now)
        }
        return (steps, Int(now.timeIntervalSince(began)))
    }

    // MARK: Order and rests

    @Test func aPairGoesRoundByRound() {
        var run = run([Self.planned("A", superset: "A"), Self.planned("B", superset: "A", rest: 90), Self.planned("C", sets: 1)])
        let walked = Self.walk(&run)
        #expect(walked.steps == ["A1", "10", "B1", "rest 40", "A2", "10", "B2", "rest 40", "A3", "10", "B3", "rest 60", "C1"],
                "between rounds the first lift's rest as set; after the last round at least 60 s")
        #expect(run.isFinishedNaturally)
    }

    @Test func aLiftWithFewerSetsDropsOutOfTheLastRounds() {
        var run = run([Self.planned("A", superset: "A", change: 0), Self.planned("B", sets: 1, superset: "A")])
        #expect(Self.walk(&run).steps == ["A1", "B1", "rest 40", "A2", "rest 40", "A3"])
    }

    @Test func everyWarmUpSetComesBeforeTheFirstRound() {
        var run = run([Self.planned("A", isWarmUp: true), Self.planned("A", sets: 2, superset: "A"),
                       Self.planned("B", isWarmUp: true), Self.planned("B", sets: 2, superset: "A")])
        #expect(Self.walk(&run).steps == ["A warm-up", "B warm-up", "A1", "10", "B1", "rest 40", "A2", "10", "B2"])
    }

    @Test func aDropFollowsItsSetWithNoRest() {
        var alone = run([Self.planned("A", sets: 2, drop: Self.toFailure)])
        #expect(Self.walk(&alone).steps == ["A1", "A1 drop", "rest 40", "A2", "A2 drop"])
        var pair = run([Self.planned("A", sets: 2, superset: "A", drop: Self.toFailure), Self.planned("B", sets: 2, superset: "A")])
        #expect(Self.walk(&pair).steps == ["A1", "A1 drop", "10", "B1", "rest 40", "A2", "A2 drop", "10", "B2"])
    }

    @Test func theScreensAreToldWhatFollows() {
        var run = run([Self.planned("A", sets: 2, superset: "A"), Self.planned("B", sets: 2, superset: "A")])
        #expect(run.switchesTo?.name == "B" && run.restAfterCurrentSet == nil && run.contentState.nextName == "B")
        #expect(run.stepsAhead == [1] && run.stopPosition == (0, 1) && run.blockPosition == (1, 1))
        run.markSetDone(now: Self.start)
        #expect(run.switchesTo == nil && run.restAfterCurrentSet == 40 && run.contentState.nextName == nil)
        #expect(run.stepsAhead == [0], "the first lift comes round again")
        run.markSetDone(now: Self.start)
        #expect(run.isResting && run.currentExercise?.name == "A" && run.switchesToAfterNext?.name == "B")
        run.skipRest(now: Self.start)
        run.markSetDone(now: Self.start)
        #expect(run.isOnLastSet && run.contentState.isLastSet == true)
    }

    // MARK: The run's rules are the domain's

    /// Plans whose groups and time the two spellings must agree on.
    private static var plans: [[PrescribedExercise]] {
        let drop = WorkoutDropSet(weightPercent: 60, reps: 10)
        return [
            [planned("X"), planned("A", superset: "A"), planned("B", superset: "A"), planned("Y")],
            [planned("A", superset: "A", change: 0), planned("B", sets: 1, superset: "A"), planned("C", sets: 4, superset: "A", change: 25)],
            [planned("A", superset: "A", drop: toFailure), planned("B", superset: "A", rest: 120), planned("Y", drop: drop)],
            [planned("A", isWarmUp: true), planned("A", superset: "A"), planned("B", isWarmUp: true), planned("B", superset: "A", drop: drop)],
            [planned("A", superset: "A"), planned("B", superset: "B"), planned("C", superset: "B"), planned("D", superset: "A")],
            (0..<8).map { planned("L\($0)", sets: 2, superset: "A") },
            [planned("A"), planned("B", drop: toFailure)]
        ]
    }

    @Test func theGroupsAndTheCountdownAreThePlanCards() throws {
        for (place, steps) in Self.plans.enumerated() {
            let (store, run) = try store(starting: steps)
            let groups = WorkoutSupersets.groups(in: steps)
            #expect(run.supersetGroups.map(\.members) == groups.map(\.members), "plan \(place)")
            #expect(groups.count == [1, 1, 1, 1, 1, 2, 0][place], "plan \(place) has the groups it is here for")
            let card = WorkoutSessionTime.seconds(of: steps, goal: store.settings.selectedGoal)
            #expect(run.estimatedSecondsRemaining() == card, "plan \(place)")
            store.clearGuidedRun()
        }
    }

    /// The countdown is right at every step, not only at Start: what is left plus what was walked is always the whole.
    @Test func theCountdownHoldsAllTheWay() {
        for (place, steps) in Self.plans.enumerated() {
            var run = run(steps)
            let whole = run.estimatedSecondsRemaining() - run.changeoverSecondsAhead()
            var now = Self.start
            for _ in 0..<200 where !run.isDone {
                if run.isResting, let end = run.restEndsAt { now = end; run.skipRest(now: now) }
                let before = run.estimatedSecondsRemaining()
                run.markSetDone(now: now)
                #expect(run.estimatedSecondsRemaining() < before, "plan \(place)")
            }
            #expect(run.isDone && whole > 0 && run.estimatedSecondsRemaining() == 0)
        }
        // Lifts done one after another take what the card says, with their rests and switches.
        var run = run([Self.planned("A", superset: "A", drop: Self.toFailure), Self.planned("B", superset: "A"), Self.planned("C")])
        let said = run.estimatedSecondsRemaining()
        #expect(Self.walk(&run).seconds == said)
    }

    @Test func theDropsWeightIsTheDomains() throws {
        for percent in [30, 50, 65, 90] {
            let drop = WorkoutDropSet(weightPercent: percent, reps: nil)
            let lift = try #require(run([Self.planned("A", drop: drop)]).exercises.first)
            for weight in stride(from: 5.0, through: 200, by: 5) {
                #expect(lift.dropWeight(after: weight) == drop.weight(after: weight, step: 5), "\(percent) % of \(weight)")
            }
        }
        #expect(Run.dropSeconds == WorkoutDropSet.dropSeconds && Run.maxSupersetMembers == WorkoutSupersets.maximumMembers)
        #expect(Run.defaultSwitchSeconds == WorkoutSupersets.defaultSwitchSeconds && Run.maxSwitchSeconds == WorkoutSupersets.switchRange.upperBound)
    }

    // MARK: What a drop logs

    @Test func aDropIsLoggedUnderItsSetAndNeverAsALighterOne() throws {
        let (store, started) = try store(starting: [Self.planned("A", sets: 2, drop: Self.toFailure)])
        #expect(started.exercises.first?.dropSet?.weightPercent == 50)
        store.guidedMarkSetDone()
        #expect(store.guidedRunState?.drop == .init(weight: 50, reps: 8), "half the weight, at the set's own reps")
        store.guidedSetDropWeight(40, asPicked: false)
        store.guidedSetDropReps(11)
        store.guidedMarkSetDone()
        store.guidedSkipRest()
        store.guidedMarkSetDone()
        store.guidedSkipDrop()
        let run = try #require(store.guidedRunState)
        #expect(run.isFinishedNaturally)
        let result = try #require(store.loggedWorkout(forGuidedRun: run)?.exerciseResults?.first)
        #expect(result.repsPerSet == [8, 11, 8] && result.alignedSetWeights == [100, 40, 100] && result.plannedDrops == [1])
        #expect(result.workingWeight == 100 && result.ownSets.map(\.reps) == [8, 8])
        #expect(result.loggedLine.contains("did 8 @ 100, 11 @ 40, 8 @ 100"))
        let exposure = LiftExposure(date: Self.start, result: result)
        #expect(exposure.repsPerSet == [8, 8] && exposure.weight == 100, "a planned drop is part of its set")
        let read = try JSONDecoder().decode(ExerciseResult.self, from: JSONEncoder().encode(result))
        #expect(read == result)
    }

    /// The weight goes up after a lift done as planned, with its drops or without them.
    @Test func aPlannedDropDoesNotHoldTheWeightBack() throws {
        var plain = ExerciseResult(name: "A", prescribedSets: 2, targetReps: 8, rangeLow: 95, rangeHigh: 105, suggestedWeight: 100,
                                   selectedWeight: 100, unit: .lb, equipment: .machine, effort: .easy)
        let expected = LiftExposure(date: Self.start, result: plain)
        plain.record([LoggedSet(reps: 8, weight: 100), LoggedSet(reps: 6, weight: 50, isPlannedDrop: true),
                      LoggedSet(reps: 8, weight: 100), LoggedSet(reps: 5, weight: 50, isPlannedDrop: true)], unit: .lb)
        let dropped = LiftExposure(date: Self.start, result: plain)
        #expect(dropped.completed && dropped.completed == expected.completed && dropped.lighterSets == 0)
        // One the person added themselves still counts as a lighter set.
        plain.record([LoggedSet(reps: 8, weight: 100), LoggedSet(reps: 8, weight: 100), LoggedSet(reps: 6, weight: 50)], unit: .lb)
        #expect(LiftExposure(date: Self.start, result: plain).lighterSets == 1 && plain.plannedDrops == nil)
    }

    @Test func theRepsEditorOpensOnWhatTheTapsRecorded() throws {
        var run = run([Self.planned("A", sets: 3, drop: Self.toFailure)])
        run.markSetDone(now: Self.start)
        run.markSetDone(now: Self.start)
        run.skipRest(now: Self.start)
        run.markSetDone(now: Self.start)
        run.markSetDone(now: Self.start)
        let rows = GuidedRepsRow.rows(for: run.exercises[0])
        #expect(rows.map(\.isDrop) == [false, true, false, true, false] && rows.map(\.weight) == ["100", "50", "100", "50", "100"])
        let saved = GuidedRepsRow.saved(rows)
        let before = run
        run.setActualSets(reps: saved.reps, weights: saved.weights, drops: saved.drops, forExercise: run.exercises[0].id)
        #expect(GuidedRunLoadLog.result(for: run.exercises[0]) == GuidedRunLoadLog.result(for: before.exercises[0]), "saving it untouched changes nothing")
        #expect(run.exercises[0].reps(ofSet: 3) == 8)
    }

    // MARK: Changes halfway

    private func pair() -> Run {
        run([Self.planned("A", superset: "A"), Self.planned("B", superset: "A"), Self.planned("C", sets: 1)])
    }

    @Test func aSkippedLiftLeavesTheOtherToGoOn() {
        var run = pair()
        run.skipToNextExercise(now: Self.start)
        #expect(run.currentExercise?.name == "B" && run.isWorking && run.exercises[0].tracking?.skipped == true)
        #expect(Self.walk(&run).steps == ["B1", "rest 40", "B2", "rest 40", "B3", "rest 60", "C1"])
    }

    @Test func aSwapTakesItsPlaceForTheSetsLeft() throws {
        var run = pair()
        Self.advance(&run, sets: 2)
        run.skipRest(now: Self.start)
        run.markSetDone(now: Self.start)
        let other = try #require(self.run([Self.planned("Z", sets: 2)]).exercises.first)
        #expect(run.currentExercise?.name == "B" && run.currentSet == 2)
        let swapped = run.swapCurrentExercise(try #require(run.currentExercise?.id), for: other, now: Self.start)
        #expect(swapped && run.currentExercise?.name == "Z" && run.currentSuperset?.members.count == 2)
        #expect(Self.walk(&run).steps == ["Z1", "rest 40", "A3", "10", "Z2", "rest 60", "C1"])
    }

    @Test func anAddedLiftGoesAfterTheWholeSuperset() throws {
        var run = pair()
        let other = try #require(self.run([Self.planned("N", sets: 1)]).exercises.first)
        let added = run.addExerciseAfterCurrent(other)
        #expect(added)
        #expect(run.exercises.map(\.name) == ["A", "B", "N", "C"])
    }

    @Test func takingOneOutLeavesOrdinarySets() {
        var run = pair()
        Self.advance(&run, sets: 1)
        let tookCurrent = run.removeUpcomingExercise(run.exercises[1].id)
        #expect(!tookCurrent, "the one being done can't be taken out")
        let tookOther = run.removeUpcomingExercise(run.exercises[0].id)
        #expect(tookOther)
        #expect(run.supersetGroups.isEmpty && run.currentExercise?.name == "B")
        #expect(Self.walk(&run).steps.filter { $0.hasPrefix("B") } == ["B1", "B2", "B3"])
        #expect(run.exercises.contains { $0.name == "A" }, "the set already done stays in the log")
    }

    @Test func doThisNowMovesTheWholeSuperset() {
        var ahead = run([Self.planned("X", sets: 2), Self.planned("A", sets: 1, superset: "A"), Self.planned("B", sets: 1, superset: "A")])
        let moved = ahead.doNow(stepAt: 2, now: Self.start)
        #expect(moved && ahead.exercises.map(\.name) == ["A", "B", "X"])
        #expect(Self.walk(&ahead).steps == ["A1", "10", "B1", "rest 60", "X1", "rest 40", "X2"])
        // Left halfway, it carries on where it stopped.
        var left = pair()
        Self.advance(&left, sets: 1)
        let leftFor = left.doNow(stepAt: 2, now: Self.start)
        #expect(leftFor && left.currentExercise?.name == "C")
        #expect(Self.walk(&left).steps == ["C1", "rest 60", "B1", "rest 40", "A2", "10", "B2", "rest 40", "A3", "10", "B3"])
    }

    /// Finishes `sets` sets, leaving the run on whatever follows. Bounded by `sets`.
    private static func advance(_ run: inout Run, sets: Int) {
        for _ in 0..<sets {
            if run.isResting { run.skipRest(now: start) }
            run.markSetDone(now: start)
        }
    }

    // MARK: Time passing without the app

    @Test func aRestThatRanOutWhileLockedWaitsWithTheRightLift() {
        var run = pair()
        Self.advance(&run, sets: 2)
        let later = Self.start.addingTimeInterval(3_600)
        #expect(run.isResting && (run.restEndsAt ?? later) < later && run.contentState.exerciseName == "A")
        run.skipRest(now: later)
        #expect(run.isWorking && run.currentSet == 2 && run.setStartedAt == later && run.switchEnd(at: later) == nil)
    }

    @Test func aPauseHoldsTheSwitch() {
        var run = pair()
        run.markSetDone(now: Self.start)
        run.pause(now: Self.start.addingTimeInterval(4))
        #expect(run.switchSecondsLeft(at: Self.start.addingTimeInterval(500)) == 6)
        run.resume(now: Self.start.addingTimeInterval(500))
        #expect(run.switchSecondsLeft(at: Self.start.addingTimeInterval(502)) == 4)
    }

    /// Force-closed on a drop and on a switch: the next launch opens on the same step, and its sheet has the pair and
    /// the drops.
    @Test func aRelaunchOpensOnTheSameStep() throws {
        let steps = [Self.planned("A", superset: "A", change: 15, drop: Self.toFailure), Self.planned("B", superset: "A")]
        let (first, _) = try store(starting: steps)
        first.guidedMarkSetDone()
        let onDrop = try #require(first.guidedRunState)
        let second = makeTestStore(appGroupDirectory: appGroupDirectory)
        second.reconcileGuidedRunFromAppGroup()
        // The file keeps whole seconds, so the step is compared rather than the instants.
        let opened = try #require(second.guidedRunState)
        #expect(onDrop.isOnDrop && opened.drop == onDrop.drop && opened.exerciseIndex == 0 && opened.currentSet == 1)
        #expect(opened.exercises.map(\.tracking) == onDrop.exercises.map(\.tracking) && opened.supersetGroups == onDrop.supersetGroups)
        let resumed = try #require(second.guidedSessionForResume())
        #expect(resumed.exercises.map(\.superset) == ["A", "A"] && resumed.exercises.first?.dropSet == Self.toFailure)
        #expect(WorkoutSupersets.switchSeconds(after: resumed.exercises[0]) == 15)
        second.guidedMarkSetDone()
        #expect(second.guidedRunState?.currentExercise?.name == "B" && second.guidedRunState?.switchEndsAt != nil)
        second.clearGuidedRun()
    }

    /// A run saved before supersets has none of the new keys: it opens, and goes on as it did.
    @Test func aRunFromTheVersionBeforeStillOpens() throws {
        var old = run([Self.planned("A", sets: 2), Self.planned("B", sets: 1)])
        old.markSetDone(now: Self.start)
        let data = try JSONEncoder().encode(old)
        let text = String(decoding: data, as: UTF8.self)
        for key in ["superset", "switchSeconds", "dropSet", "turnSets", "\"drop\"", "switchEndsAt", "turnBeganAt"] {
            #expect(!text.contains(key), "\(key) is written for a run without a superset")
        }
        var read = try JSONDecoder().decode(Run.self, from: data)
        #expect(read == old)
        read.skipRest(now: Self.start)
        #expect(Self.walk(&read).steps == ["A2", "rest 60", "B1"])
    }

    // MARK: Screens and voice

    @Test func aSupersetIsOneStopOnTheTrail() {
        var run = run([Self.planned("X", sets: 1), Self.planned("A", isWarmUp: true), Self.planned("A", superset: "A"),
                       Self.planned("B", superset: "A"), Self.planned("Y", sets: 1)])
        #expect(run.trailProgress.names == ["X", "A + B", "Y"])
        run.skipToNextExercise(now: Self.start)
        #expect(run.trailProgress.current == 1 && run.blockPosition == (2, 3) && run.stopPosition == (1, 3))
        run.skipWarmUpSets(now: Self.start)
        run.skipToNextExercise(now: Self.start)
        #expect(run.trailProgress.current == 1 && !run.trailProgress.leftBehind.contains(1))
        #expect(WatchExerciseRow.rows(of: run).map(\.name) == ["X", "A + B", "Y"])
    }

    @Test func bothLiftsAreAskedAboutAfterTheSuperset() throws {
        var run = run([Self.planned("A", sets: 1, superset: "A"), Self.planned("B", sets: 1, superset: "A"), Self.planned("C")])
        var before = run
        run.markSetDone(now: Self.start)
        #expect(run.lastRepLifts.isEmpty && run.liftToAskAbout(after: before) == nil, "not halfway through")
        before = run
        run.markSetDone(now: Self.start)
        #expect(run.lastRepLifts.map(\.name) == ["A", "B"] && run.isBetweenLifts)
        let first = try #require(run.liftToAskAbout(after: before))
        #expect(first == run.exercises[0].id)
        run.setLastRep(LastRepNote.clean.rawValue, effort: LastRepNote.clean.effort.rawValue, forExercise: first)
        #expect(run.lastRepLift?.name == "B" && run.liftToAskAbout(next: first) == run.exercises[1].id)
        #expect(run.liftToAskAbout(next: run.exercises[1].id) == nil)
    }

    @Test func theDropIsOnTheLockScreen() {
        var run = run([Self.planned("A", sets: 1, superset: "A", drop: Self.toFailure), Self.planned("B", sets: 1, superset: "A")])
        run.markSetDone(now: Self.start)
        let shown = run.contentState
        #expect(shown.isDrop == true && shown.isDropToFailure == true && shown.nextName == "B" && shown.isLastSet == false)
        #expect(shown.load?.weight == 50 && shown.totalExercises == 1)
        #expect(!run.canSkipToNextExercise && !run.canChangeCurrentExercise && WatchRunSkip(run) == .drop)
    }

    @Test func eachMoveIsSaid() throws {
        var run = run([Self.planned("A", sets: 2, superset: "A", drop: Self.toFailure), Self.planned("B", sets: 2, superset: "A")])
        func said(_ move: (inout Run) -> Void) -> String? {
            let before = run
            move(&run)
            return GuidedRunAnnouncement.spoken(from: before, to: run).map { String(localized: $0.sentence) }
        }
        let drop = said { $0.markSetDone(now: Self.start) }
        #expect(drop == "Drop to 50 pounds, to failure")
        let change = said { $0.markSetDone(now: Self.start) }
        #expect(change?.contains("B") == true)
        let rest = said { $0.markSetDone(now: Self.start) }
        #expect(rest == "Set done. Resting. Next: A.")
        let again = said { $0.skipRest(now: Self.start) }
        #expect(again == "Set 2 of 2.")
        let voice = GuidedRunSpokenCue.move(from: run, to: { var next = run; next.markSetDone(now: Self.start); return next }(), cause: .setDone)
        #expect(voice == "Drop to 50 pounds, to failure")
    }

    // MARK: The iPhone and the watch

    /// The watch's own taps, its number tiles included, leave the same run as the iPhone's.
    @Test func theWatchMovesTheRunTheSameWay() throws {
        let begun = run([Self.planned("A", sets: 2, superset: "A", drop: Self.toFailure), Self.planned("B", sets: 2, superset: "A"), Self.planned("C", sets: 1)])
        var phone = begun
        var watch = try JSONDecoder().decode(Run.self, from: JSONEncoder().encode(begun))
        var now = Self.start
        for step in 0..<60 where !phone.isDone {
            now += 20
            if phone.isResting {
                phone.skipRest(now: now)
                watch.skipRest(now: now)
            } else {
                if phone.isOnDrop {
                    phone.setDropReps(5 + step)
                    watch.setRepsOfCurrentSet(5 + step)
                }
                phone.markSetDone(now: now)
                watch.markSetDone(now: now)
            }
            watch = try JSONDecoder().decode(Run.self, from: JSONEncoder().encode(watch))
            #expect(phone == watch, "step \(step)")
        }
        #expect(phone.isFinishedNaturally && phone.exercises[0].tracking?.actualDrops == [false, true, false, true])
    }

    /// A lift with drops: the watch's reps land on the set, not on the drop's row.
    @Test func theWatchsRepsLandOnTheirOwnSet() {
        var run = run([Self.planned("A", sets: 2, drop: Self.toFailure)])
        run.setRepsOfCurrentSet(9)
        run.markSetDone(now: Self.start)
        run.markSetDone(now: Self.start)
        run.skipRest(now: Self.start)
        #expect(run.repsOfCurrentSet == 8)
        run.setRepsOfCurrentSet(7)
        #expect(run.exercises[0].tracking?.actualReps == [9, 9, 7] && run.repsOfCurrentSet == 7)
        #expect(Run.nextRep(of: run.exercises[0]) == 8)
    }

    /// The button that ends a set also ends the drop and the next lift's set, so a double tap must not take both.
    @Test func aDoubleTapTakesOneStepOnly() async throws {
        var run = run([Self.planned("A", superset: "A", drop: Self.toFailure), Self.planned("B", superset: "A")])
        #expect(!run.isRepeatTap(at: Self.start))
        run.markSetDone(now: Self.start)
        #expect(run.isOnDrop && run.isRepeatTap(at: Self.start.addingTimeInterval(0.4)))
        #expect(!run.isRepeatTap(at: Self.start.addingTimeInterval(3)))
        run.markSetDone(now: Self.start.addingTimeInterval(20))
        #expect(run.currentExercise?.name == "B" && run.isRepeatTap(at: Self.start.addingTimeInterval(20.4)))
        run.markSetDone(now: Self.start.addingTimeInterval(60))
        #expect(run.isResting && !run.isRepeatTap(at: Self.start.addingTimeInterval(60)))

        let (_, started) = try store(starting: [Self.planned("A", drop: Self.toFailure)])
        #expect(started.isWorking)
        let tap = Date()
        #expect(await GuidedWorkoutIntentRunner.markSetDone(directory: appGroupDirectory, now: tap) == .applied(.working))
        #expect(await GuidedWorkoutIntentRunner.markSetDone(directory: appGroupDirectory, now: tap.addingTimeInterval(0.4)) == .wrongPhase)
        #expect(GuidedWorkoutRunStateStore(directory: appGroupDirectory).read()?.isOnDrop == true)
    }

    @Test func aTempoBeginsOnceTheSwitchIsOver() throws {
        var run = pair()
        run.exercises[1].tempo = .init(try #require(LiftTempo(text: "3-1-1-0")), style: LiftTempoStyle(start: .lowering, words: .downUp))
        run.markSetDone(now: Self.start)
        let counter = WatchTempoCounter(now: { Self.start }, wait: { _ in throw CancellationError() })
        counter.follow(run, isOn: true)
        #expect(counter.count?.startedAt == Self.start.addingTimeInterval(10))
    }
}
