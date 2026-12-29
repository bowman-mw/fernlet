import Foundation
import Testing
import FernletFoundation
import FernletDomainModel
@testable import Fernlet

/// The saved fields the Apple Watch app needs in a guided run (watch plan step 2, 2026-12-19): who carries
/// it, pauses, when each step was done and the rests taken. All optional, so a run an older build saved
/// still opens, and a run only the iPhone has moves as it always did.
@MainActor
@Suite struct GuidedRunWatchFieldsTests {
    private typealias Run = GuidedWorkoutRunState
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    private func run(_ names: [String] = ["Squat", "Row"], sets: Int = 3, block: String = "lifting", hold: Int? = nil) -> Run {
        var run = Run(
            sessionID: UUID(), committedDayKey: "2027-01-15", intensityRaw: "moderate", title: "Legs",
            suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: hold == nil ? "fullBody" : "cardio",
            exercises: names.map {
                Run.Exercise(name: $0, sets: sets, reps: "8", roleRaw: "main", fromCatalog: true, restSeconds: 90,
                             holdSeconds: hold, blockRaw: block, leadInSeconds: 0,
                             segment: hold == nil ? nil : Run.Segment(paceRaw: "hard", round: nil, rounds: nil, descriptor: $0))
            }, updatedAt: start)
        run.begin(now: start)
        return run
    }

    private func carried(by carrier: String = Run.CarrierToken.watch, epoch: Int = 1) -> Run {
        var run = run()
        run.authority = Run.Authority(carrierRaw: carrier, epoch: epoch, planRevision: 4)
        return run
    }

    private func request(_ action: String, seen: Int, seconds: Int? = nil) -> Run.Request {
        Run.Request(id: UUID(), actionRaw: action, seconds: seconds, seenSeq: seen)
    }

    // MARK: Times and rests

    @Test func eachStepKeepsItsFirstStartAndItsLastEnd() {
        var run = run(sets: 1)
        #expect(run.exercises[0].startedAt == start && run.exercises[0].endedAt == nil)
        #expect(run.exercises[1].startedAt == nil)
        run.markSetDone(now: at(50))
        #expect(run.exercises[0].endedAt == at(50) && run.exercises[1].startedAt == at(50))
        run.skipRest(now: at(60))
        run.markSetDone(now: at(90))
        #expect(run.exercises[1].endedAt == at(90) && run.finishedAt == at(90))
        #expect(run.schemaVersion == Run.currentSchemaVersion && run.engineVersion == Run.currentEngineVersion)
    }

    @Test func aStepComeBackToKeepsItsFirstStart() {
        var run = run()
        run.markSetDone(now: at(40))
        let moved = run.doNow(stepAt: 1, now: at(60))
        #expect(moved)
        #expect(run.exercises.map(\.name) == ["Row", "Squat"])
        #expect(run.exercises[0].startedAt == at(60) && run.exercises[0].endedAt == nil)
        #expect(run.exercises[1].startedAt == start && run.exercises[1].endedAt == at(60))
        for second in [70.0, 80, 90] {
            run.skipRest(now: at(second))
            run.markSetDone(now: at(second + 5))
        }
        #expect(run.currentExercise?.name == "Squat")
        #expect(run.currentExercise?.startedAt == start && run.currentExercise?.endedAt == nil)
    }

    /// A swapped-out lift that had done nothing leaves with its times; the new one starts at the swap.
    @Test func aSwapTimesTheLiftThatStays() {
        var run = run()
        run.markSetDone(now: at(40))
        let new = Run.Exercise(name: "Leg press", sets: 3, reps: "8", roleRaw: "main", fromCatalog: true, restSeconds: 90)
        let squat = run.exercises[0].id
        let swapped = run.swapCurrentExercise(squat, for: new, now: at(60))
        #expect(swapped)
        #expect(run.exercises[0].endedAt == at(60))
        #expect(run.exercises[1].name == "Leg press" && run.exercises[1].startedAt == at(60))
    }

    @Test func restsAreKeptAsTakenAndNeverLongerThanSet() {
        var run = run(sets: 4)
        run.markSetDone(now: at(0))
        run.skipRest(now: at(50))           // cut short
        run.markSetDone(now: at(100))
        run.skipRest(now: at(1_000))        // left far past its 90 s
        run.markSetDone(now: at(1_100))
        let lengthened = run.adjustRest(by: 15, now: at(1_110))
        #expect(lengthened)
        run.skipRest(now: at(1_300))        // the rest as lengthened
        #expect(run.exercises[0].restTaken == [50, 90, 105])
        #expect(run.exercises[0].usualRestTaken == 90)
        #expect(run.exercises[1].usualRestTaken == nil)
    }

    @Test func theLogKeepsTheUsualRestAndTheCardioParts() throws {
        var lifts = run()
        lifts.exercises[0].tracking = Run.Tracking(
            targetReps: 8, rangeLow: 95, rangeHigh: 105, suggested: 100, step: 5, unitRaw: "lb", equipmentRaw: "barbell",
            askReasonOnOverride: false, calibrationRaw: nil, easierSession: false, compoundsBefore: 0, selected: 100)
        lifts.exercises[0].restTaken = [60, 75, 400]
        #expect(GuidedRunLoadLog.result(for: lifts.exercises[0])?.restSeconds == 75)
        #expect(GuidedRunTimedLog.cardioParts(of: lifts) == nil)

        var cardio = run(["4 x 1 min"], sets: 1, block: "cardio", hold: 60)
        cardio.pause(now: at(20))
        cardio.resume(now: at(80))
        cardio.markSetDone(now: at(100))
        #expect(GuidedRunTimedLog.cardioParts(of: cardio) == [CardioPartResult(paceToken: "hard", seconds: 40)])
    }

    // MARK: Pause

    @Test func aPauseMovesTheRestOnAndLeavesTheLoggedLength() throws {
        var run = run(sets: 2)
        run.markSetDone(now: at(60))
        run.pause(now: at(70))
        #expect(run.isPaused)
        run.pause(now: at(75))                                    // a second tap changes nothing
        run.resume(now: at(370))
        #expect(!run.isPaused && run.pausedSeconds == 300)
        #expect(run.restStartedAt == at(360) && run.restEndsAt == at(450))
        run.skipRest(now: at(400))
        #expect(run.exercises[0].restTaken == [40])               // the pause is not rest
        run.markSetDone(now: at(420))
        run.skipRest(now: at(430))
        run.markSetDone(now: at(480))
        run.skipRest(now: at(490))
        run.markSetDone(now: at(900))
        #expect(run.finishedAt == at(900))
        #expect(GuidedRunDuration.minutes(of: run)?.minutes == 10)   // 15 minutes, 5 of them paused
    }

    /// A tap on a paused run goes on from the pause first, so it is never lost.
    @Test func aTapOnAPausedRunResumesIt() {
        var run = run(sets: 2)
        run.pause(now: at(30))
        run.markSetDone(now: at(90))
        #expect(!run.isPaused && run.isResting && run.pausedSeconds == 60)
        run.pause(now: at(100))
        run.end(now: at(160))
        #expect(run.isDone && !run.completedNaturally && run.abandonedAt == at(160) && run.pausedSeconds == 120)
        #expect(run.finishedAt == nil)
        let over = run
        run.end(now: at(500))
        run.pause(now: at(500))
        #expect(run == over)
    }

    // MARK: Who carries the run

    @Test func theHigherGrantWinsThenTheCountNeverAFencedOne() {
        let watch = Run.Authority(carrierRaw: "watch", epoch: 3, planRevision: 1, seq: 9)
        var ahead = watch
        ahead.seq = 12
        #expect(ahead.supersedes(watch) && !watch.supersedes(ahead) && !watch.supersedes(watch))

        let phone = ahead.takenBackByPhone()
        #expect(phone.epoch == 4 && phone.fencedThrough == 3 && phone.carrierRaw == "phone")
        #expect(phone.supersedes(ahead))
        ahead.seq = 400                                           // the watch went on without knowing
        #expect(!ahead.supersedes(phone))
        #expect(!watch.supersedes(phone))
    }

    @Test func aRequestActsOnceAndOnlyOnTheSetItWasMadeFor() {
        var run = carried()
        let done = request(Run.RequestToken.setDone, seen: 0)
        #expect(run.carryOut(done, now: at(30)) == .applied)
        #expect(run.currentSet == 2 && run.isResting && run.authority?.seq == 1)
        #expect(run.carryOut(done, now: at(31)) == .repeated)
        #expect(run.carryOut(request(Run.RequestToken.skipRest, seen: 0), now: at(32)) == .refused)
        #expect(run.isResting && run.authority?.seq == 1)
        #expect(run.carryOut(request(Run.RequestToken.adjustRest, seen: 1, seconds: 15), now: at(33)) == .applied)
        #expect(run.carryOut(request(Run.RequestToken.pause, seen: 0), now: at(40)) == .applied)   // fits any set
        #expect(run.isPaused && run.authority?.seq == 3)
        #expect(run.carryOut(request("dance", seen: 3), now: at(41)) == .refused)
        #expect(run.carryOut(request(Run.RequestToken.abandon, seen: 0), now: at(50)) == .applied)
        #expect(run.isDone && !run.completedNaturally)
    }

    @Test func aRunWithNoGrantTakesNoRequestAndKeepsNoCount() {
        var run = run()
        #expect(run.carryOut(request(Run.RequestToken.setDone, seen: 0), now: at(5)) == .refused)
        let moved = run.commit { $0.markSetDone(now: at(6)) }
        #expect(moved && run.authority == nil && run.currentSet == 2)
        let movedAgain = run.commit { $0.markSetDone(now: at(7)) }   // resting: nothing to move
        #expect(!movedAgain)
    }

    @Test func theCarriedOutRequestsAreBounded() {
        var run = carried()
        for turn in 0..<40 {
            let action = turn.isMultiple(of: 2) ? Run.RequestToken.pause : Run.RequestToken.resume
            #expect(run.carryOut(request(action, seen: 0), now: at(Double(turn))) == .applied)
        }
        #expect(run.authority?.appliedRequests?.count == Run.Authority.maxAppliedRequests)
        #expect(run.authority?.seq == 40)
    }

    /// "Skip to next exercise" and "Do this now" asked from the iPhone (watch plan step 8): the watch does what its own
    /// tap would, once, and only on the run as the iPhone showed it.
    @Test func skipAndDoThisNowAreCarriedOutAsTheWatchsOwnTaps() {
        var run = carried(), own = carried()
        own.skipToNextExercise(now: at(30))
        let skip = request(Run.RequestToken.skipExercise, seen: 0)
        #expect(run.carryOut(skip, now: at(30)) == .applied)
        #expect(run.exerciseIndex == own.exerciseIndex && run.currentExercise?.name == "Row")
        #expect(run.exercises.map(\.leftAfterSets) == own.exercises.map(\.leftAfterSets) && run.exercises[0].leftAfterSets == 0)
        #expect(run.carryOut(skip, now: at(31)) == .repeated && run.authority?.seq == 1)
        #expect(run.carryOut(request(Run.RequestToken.skipExercise, seen: 0), now: at(32)) == .refused, "the run moved since")

        let squat = run.exercises[0].id
        var doNow = request(Run.RequestToken.doNow, seen: 0)
        doNow.stepID = squat
        #expect(run.carryOut(doNow, now: at(33)) == .refused, "the run moved since it was shown")
        doNow.seenSeq = 1
        #expect(run.carryOut(doNow, now: at(33)) == .applied)
        #expect(run.currentExercise?.id == squat && run.authority?.seq == 2)
        // Nothing to do now: no step named, one that is not in the run, or the exercise under way.
        for stepID in [nil, UUID(), squat] {
            var other = request(Run.RequestToken.doNow, seen: 2)
            other.stepID = stepID
            #expect(run.carryOut(other, now: at(34)) == .refused)
        }
        // On the last exercise there is nothing to skip to.
        var last = carried()
        last.exercises.removeLast()
        #expect(last.carryOut(request(Run.RequestToken.skipExercise, seen: 0), now: at(35)) == .refused)
    }

    /// A request an earlier build sent has no step, and opens.
    @Test func aRequestWithoutAStepOpens() throws {
        let id = UUID()
        let json = Data(#"{"id":"\#(id.uuidString)","actionRaw":"pause","seenSeq":2}"#.utf8)
        let request = try JSONDecoder().decode(Run.Request.self, from: json)
        #expect(request == Run.Request(id: id, actionRaw: Run.RequestToken.pause, seconds: nil, seenSeq: 2))
        #expect(request.stepID == nil)
    }

    // MARK: Builds that differ

    /// A run an older build saved has none of these keys, and opens.
    @Test func anOlderRunOpensWithoutTheNewFields() throws {
        let new: Set<String> = ["abandonedAt", "pausedAt", "pausedSeconds", "authority", "schemaVersion", "engineVersion"]
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(run())) as? [String: Any])
        for key in new { object[key] = nil }
        var steps = try #require(object["exercises"] as? [[String: Any]])
        for index in steps.indices { for key in ["startedAt", "endedAt", "restTaken"] { steps[index][key] = nil } }
        object["exercises"] = steps
        var old = try JSONDecoder().decode(Run.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(old.authority == nil && old.schemaVersion == nil && old.exercises[0].startedAt == nil)
        old.markSetDone(now: at(40))
        old.skipRest(now: at(90))
        #expect(old.currentSet == 2 && old.isWorking && old.exercises[0].endedAt == nil)
    }

    /// A run only this iPhone has saves none of the keys that say otherwise.
    @Test func aPhoneRunSavesNoWatchKeys() throws {
        let object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(run())) as? [String: Any])
        #expect(Set(object.keys).isDisjoint(with: ["authority", "pausedAt", "pausedSeconds", "abandonedAt"]))
    }

    @Test func aCarriedRunSurvivesTheFile() throws {
        var run = carried()
        #expect(run.carryOut(request(Run.RequestToken.setDone, seen: 0), now: at(30)) == .applied)
        run.pause(now: at(40))
        let back = try JSONDecoder().decode(Run.self, from: JSONEncoder().encode(run))
        #expect(back == run)
    }

    // MARK: The logged workout

    private func object(_ workout: Workout) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(workout)) as? [String: Any])
    }

    private func logged(_ parts: [CardioPartResult]? = nil) -> Workout {
        Workout(name: "Intervals", type: .cardio, exercises: "", rpe: nil, notes: "", duration: 20, intensity: .moderate,
                exerciseResults: [ExerciseResult(name: "Squat", prescribedSets: 3, targetReps: 8)], cardioPartResults: parts)
    }

    /// Keys a newer build adds come back out of this one, on the row, a lift and a cardio part.
    @Test func aNewerBuildsKeysSurviveAnEditHere() throws {
        var newer = try object(logged([CardioPartResult(paceToken: "sprint", seconds: 60, distanceMeters: 210)]))
        newer["fromTheFuture"] = ["depth": 3]
        var parts = try #require(newer["cardioPartResults"] as? [[String: Any]])
        parts[0]["cadence"] = 172
        newer["cardioPartResults"] = parts
        var here = try JSONDecoder().decode(Workout.self, from: JSONSerialization.data(withJSONObject: newer))
        #expect(here.cardioPartResults?.first?.pace == nil && here.cardioPartResults?.first?.paceToken == "sprint")
        here.notes = "Edited"
        let back = try object(here)
        #expect((back["fromTheFuture"] as? [String: Any])?["depth"] as? Int == 3)
        #expect((back["cardioPartResults"] as? [[String: Any]])?.first?["cadence"] as? Int == 172)
        #expect(back["parkedUnknownKeys"] == nil)
    }

    @Test func aRowWithNoneOfItGainsNoKey() throws {
        let plain = try object(logged())
        #expect(Set(plain.keys).isDisjoint(with: ["cardioPartResults", "elevationGainMeters", "elevationLossMeters", "parkedUnknownKeys"]))
        let lift = try #require((plain["exerciseResults"] as? [[String: Any]])?.first)
        #expect(lift["restSeconds"] == nil && lift["hrHot"] == nil)
    }

    @Test func storedValuesAreHeldToTheirBounds() throws {
        var raw = try object(logged(Array(repeating: CardioPartResult(paceToken: "easy", seconds: 30), count: 90)))
        #expect((raw["cardioPartResults"] as? [Any])?.count == Workout.maxCardioParts)
        raw["elevationGainMeters"] = -4
        raw["elevationLossMeters"] = 120.5
        for index in 0..<50 { raw["zz\(index)"] = index }
        let read = try JSONDecoder().decode(Workout.self, from: JSONSerialization.data(withJSONObject: raw))
        #expect(read.elevationGainMeters == nil && read.elevationLossMeters == 120.5)
        #expect(read.parkedUnknownKeys.count == Workout.maxParkedKeys)
        #expect(ExerciseResult(name: "Squat", prescribedSets: 3, targetReps: 8, restSeconds: -5).restSeconds == nil)
        #expect(CardioPartResult(paceToken: nil, seconds: 5, distanceMeters: .infinity).distanceMeters == nil)
    }
}
