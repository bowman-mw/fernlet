import CoreLocation
import Foundation
import Testing
import FernletFoundation
import FernletDomainModel
@testable import Fernlet

/// The iPhone's store on the line to the Apple Watch (watch plan step 8): what it sends, that it never moves a
/// run the watch carries, and that a workout finished there is logged once. The watch at the other end is the
/// watch app's own ``WatchRunCarrier`` behind a transport that keeps what was sent.
@MainActor
@Suite(.serialized)
struct WatchPhoneLinkTests {
    private typealias Run = GuidedWorkoutRunState

    /// A line with a watch at the end of it.
    final class FakeWatch: WatchTransport {
        var onMessage: ((Data) -> Void)?
        var onChange: (() -> Void)?
        var hasCounterpart = true
        var isReachable = true
        var carrier = WatchRunCarrier()
        /// The kinds sent to the watch, in order.
        private(set) var sent: [String] = []
        func start() {}

        func send(_ data: Data, as delivery: WatchDelivery) -> Bool {
            guard isReachable || delivery != .live else { return false }
            if case .message(let head, _) = WatchLink.read(data) { sent.append(head.kind) }
            deliver(carrier.receive(data, now: Date()))
            return true
        }

        func deliver(_ replies: [WatchRunCarrier.Reply]) {
            for reply in replies {
                switch reply {
                case .ready(let run): say(WatchLink.Kind.ready, WatchNothing(), about: run)
                case .needPlan: say(WatchLink.Kind.needPlan, WatchNothing(), about: nil)
                case .answer(let answer): say(WatchLink.Kind.answer, answer, about: nil)
                case .state(let run): say(WatchLink.Kind.state, run, about: run)
                }
            }
        }

        func say<Body: Encodable>(_ kind: String, _ body: Body, about run: GuidedWorkoutRunState?) {
            let data = try? WatchLinkFixture.message(kind, body, about: run, link: carrier.linkID ?? UUID(),
                                                     sender: GuidedWorkoutRunState.CarrierToken.watch)
            if let data { onMessage?(data) }
        }

        /// Starts the plan on the watch and tells the iPhone.
        func begin() throws -> GuidedWorkoutRunState {
            let started = carrier.start(now: Date())
            let run = try #require(started)
            deliver([.state(run)])
            return run
        }

        /// Walks the run to its end, telling the iPhone of each change.
        func finish() throws -> GuidedWorkoutRunState {
            for _ in 1...200 {
                guard let moved = carrier.move({ $0.isResting ? $0.skipRest(now: Date()) : $0.markSetDone(now: Date()) }) else { break }
                deliver([.state(moved)])
            }
            return try #require(carrier.run)
        }
    }

    private let directory = uniqueAppGroupDirectory()

    private func session(_ name: String = "Push") -> WorkoutProgram.SessionSuggestion {
        let lifts = [PrescribedExercise(name: "Bench", sets: 2, reps: "8", role: .main, fromCatalog: true)]
        return WorkoutProgram.SessionSuggestion(
            title: name, timeLabel: "", kind: .strength, exercises: lifts,
            suggestion: WorkoutSuggestion(name: name, exercises: lifts.map(\.line).joined(separator: "\n"), notes: ""))
    }

    /// A store with `planned` as today's approved workout, and a watch on the line.
    private func linked(_ planned: WorkoutProgram.SessionSuggestion) -> (store: FernletStore, watch: FakeWatch) {
        let store = makeTestStore(appGroupDirectory: directory), watch = FakeWatch()
        store.startWatchLink(over: watch)
        let base = store.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        #expect(watch.carrier.plan == nil, "a workout nobody approved went to the watch")
        store.replaceGuidedWorkoutPlan(
            WorkoutProgram.DayPlan(splitName: "Test", dayTitle: "Day", sessions: [planned], droppedSlots: [], locationName: "Test"),
            replacing: Set(base.sessions.map(\.id)))
        store.approveTodaysGuidedPlan()
        return (store, watch)
    }

    @Test func anApprovedWorkoutIsReadyOnTheWatch() throws {
        let planned = session()
        let (store, watch) = linked(planned)
        #expect(watch.carrier.plan?.sessionID == planned.id && watch.carrier.canStart)
        #expect(store.watchLink.desk?.isReady == true)
        // Nothing new to say: nothing is sent.
        let before = watch.sent
        store.offerTodaysPlanToWatch()
        #expect(watch.sent == before)
        // Reworked: there is nothing to start.
        #expect(store.reworkTodaysGuidedPlan())
        #expect(watch.carrier.plan == nil)
    }

    /// Each question gets one answer, so the two never go on messaging each other.
    @Test func askingForThePlanEnds() throws {
        let planned = session()
        let (store, watch) = linked(planned)
        let context = WatchLink.Kind.context, plan = WatchLink.Kind.plan
        // The context, the plan it made the watch ask for, and the one that was on its way anyway.
        #expect(watch.sent == [context, plan, plan])
        // Back in reach with the plan still there: the context alone.
        watch.onChange?()
        #expect(watch.sent.dropFirst(3) == [context])
        // A watch that lost everything asks once.
        watch.carrier = WatchRunCarrier()
        watch.onChange?()
        #expect(watch.sent.dropFirst(4) == [context, plan])
        // One that hears the plan before it knows the pairing is told the pairing first.
        watch.carrier = WatchRunCarrier()
        store.watchLink.sendPlan()
        #expect(watch.sent.dropFirst(6) == [plan, context, plan])
        #expect(watch.carrier.plan?.sessionID == planned.id)
    }

    @Test func startedOnTheIPhoneItCannotStartOnTheWatch() throws {
        let planned = session()
        let (store, watch) = linked(planned)
        #expect(store.startGuidedRun(planned))
        #expect(!watch.carrier.canStart && watch.carrier.plan == nil)
        #expect(store.guidedRunState?.authority == nil, "a run only the iPhone has moves as it always did")
        store.guidedMarkSetDone()
        #expect(store.guidedRunState?.isResting == true)
        store.abandonGuidedRun()
    }

    @Test func theIPhoneAsksAndNeverMovesTheWatchsRun() throws {
        let planned = session()
        let (store, watch) = linked(planned)
        let begun = try watch.begin()
        #expect(store.guidedRunState == begun && store.isGuidedRunOnWatch)
        // Out of reach: the tap goes nowhere, and nothing moves here.
        watch.isReachable = false
        store.guidedMarkSetDone()
        store.moveGuidedRun { $0.end(now: Date()) }
        store.editGuidedRun { $0.title = "Changed here" }
        #expect(store.guidedRunState == begun && store.watchLink.asking == nil)
        #expect(!store.startGuidedRun(session("Other"), replacingActiveRun: true))
        // In reach: the watch moves it and this iPhone shows what it sends.
        watch.isReachable = true
        store.guidedMarkSetDone()
        #expect(watch.carrier.run?.isResting == true && store.guidedRunState == watch.carrier.run)
        #expect(store.watchLink.asking == nil, "the answer did not end the wait")
        #expect(store.guidedAdjustRest(by: 15) && store.guidedRunState == watch.carrier.run)
        store.guidedSkipRest()
        #expect(store.guidedRunState?.isWorking == true)
        store.guidedPause()
        #expect(watch.carrier.run?.isPaused == true && store.guidedRunState?.isPaused == true)
        store.guidedResume()
        #expect(store.guidedRunState?.isPaused == false)
        store.abandonGuidedRun()
        #expect(watch.carrier.run == nil && store.guidedRunState == nil)
        #expect(store.day.workouts.isEmpty)
    }

    /// A lost answer holds the buttons for a moment, not for good.
    @Test func aLostAnswerDoesNotBlockTheNextTap() throws {
        let (store, watch) = linked(session())
        let begun = try watch.begin()
        store.watchLink.noteAsked(UUID())
        store.guidedMarkSetDone()
        #expect(watch.carrier.run == begun, "a second request went out while the first was waiting")
        store.watchLink.noteAsked(UUID(), now: Date() - WatchPhoneLink.answerWait)
        store.guidedMarkSetDone()
        #expect(watch.carrier.run?.isResting == true && store.guidedRunState == watch.carrier.run)
        #expect(store.watchLink.asking == nil)
    }

    /// The Lock Screen's buttons leave the watch's run alone too.
    @Test func theLockScreenButtonsDoNotMoveTheWatchsRun() async throws {
        let (store, watch) = linked(session())
        let begun = try watch.begin()
        #expect(await GuidedWorkoutIntentRunner.markSetDone(directory: directory) == .noRunInProgress)
        store.reconcileGuidedRunFromAppGroup()
        #expect(store.guidedRunState?.currentSet == begun.currentSet && store.guidedRunState?.isWorking == true)
    }

    @Test func aWorkoutFinishedOnTheWatchIsLoggedOnceUnderItsOwnID() throws {
        let planned = session()
        let (store, watch) = linked(planned)
        _ = try watch.begin()
        let finished = try watch.finish()
        #expect(store.day.workouts.map(\.id) == [planned.id] && store.guidedCompletedSessionIDs.contains(planned.id))
        #expect(watch.carrier.waiting.isEmpty, "the watch was not told it is saved")
        // Sent again, to this store and to the app after a relaunch that forgot the day's finished sessions.
        watch.deliver([.state(finished)])
        store.guidedCompletedSessionIDs = []
        watch.deliver([.state(finished)])
        #expect(store.day.workouts.count == 1)
        #expect(watch.sent.filter { $0 == WatchLink.Kind.saved }.count == 3, "a workout sent again was not answered")
    }

    /// What the person answers on the watch after the finish lands on the row already logged, and an answer
    /// changed here since is not put back by a copy that comes again.
    @Test func anAnswerGivenOnTheWatchLandsOnTheLoggedWorkout() throws {
        let (store, watch) = linked(session())
        _ = try watch.begin()
        let finished = try watch.finish()
        let logged = try #require(store.loggedWorkout(forGuidedRun: finished))
        #expect(logged.effort == nil)
        let answer = watch.carrier.answerFinish { $0.finishEffort = 8 }
        let answered = try #require(answer)
        watch.deliver([.state(answered)])
        #expect(store.loggedWorkout(forGuidedRun: finished)?.effort == 8)
        #expect(watch.carrier.waiting.isEmpty, "the iPhone did not say it has the answer")
        #expect(store.saveWorkoutEffort(3, forGuidedRun: finished))
        watch.deliver([.state(answered)])
        #expect(store.loggedWorkout(forGuidedRun: finished)?.effort == 3)
        #expect(store.loadDay(for: finished.committedDayKey).workouts.count { $0.id == finished.sessionID } == 1)
    }

    /// Two workouts of the same name are two workouts: the watch's own id says which is which.
    @Test func aSecondWorkoutOfTheSameNameIsLoggedToo() throws {
        let planned = session()
        let (store, watch) = linked(planned)
        _ = store.day
        store.addWorkout(planned.workout(intensity: .moderate, loggedFromGuidedSession: true))
        _ = try watch.begin()
        _ = try watch.finish()
        #expect(store.day.workouts.count == 2 && store.day.workouts.contains { $0.id == planned.id })
    }

    /// A workout finished on the watch out of reach may be told while another is under way here, outdoors: it is logged,
    /// and the distance this iPhone has measured so far stays with its own run.
    @Test func aWorkoutFromTheWatchLeavesTheRunOutdoorsHereItsDistance() throws {
        let planned = session()
        let (store, watch) = linked(planned)
        store.worldLocation.apply(status: .authorizedWhenInUse, accuracy: .fullAccuracy, observed: false)
        var seams = store.guidedOutdoorSeams()
        seams.isAppActive = { true }
        store.guidedOutdoor = GuidedOutdoorDirector(recorder: store.guidedOutdoorRecorder, seams: seams)
        let begun = watch.carrier.start(now: Date())
        #expect(begun != nil && store.guidedRunState == nil)

        #expect(store.startGuidedRun(GuidedOutdoorFixture.session([GuidedOutdoorFixture.steady]), outdoor: .run))
        let here = try #require(store.guidedRunState)
        let started = try #require(here.startedAt)
        for step in 0..<11 {
            store.worldLocation.deliver(GuidedOutdoorFixture.fix(Double(step) * 20, Double(step) * 10, from: started))
        }
        _ = try watch.finish()
        #expect(store.day.workouts.map(\.id) == [planned.id] && store.guidedRunState?.sessionID == here.sessionID)
        #expect(store.guidedOutdoor.tracedRunID == here.sessionID, "the watch's finish dropped the line recorded here")

        store.guidedMarkSetDone()
        let logged = try #require(store.day.workouts.first { $0.id != planned.id })
        #expect(abs((logged.distanceMiles ?? 0) * 1_609.344 - 200) < 1)
    }

    /// The watch may go on for a day without the iPhone, so its run is never retired as left behind.
    @Test func theWatchsRunIsNotRetiredAsAbandoned() throws {
        let (store, watch) = linked(session())
        _ = try watch.begin()
        let file = directory.appendingPathComponent(Run.runStateFileName)
        var object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        object["updatedAt"] = "2020-01-01T00:00:00Z"
        try JSONSerialization.data(withJSONObject: object).write(to: file)
        store.reconcileGuidedRunFromAppGroup()
        #expect(store.guidedRunState?.isCarriedByWatch == true)
    }

    /// The grants outlive a relaunch: the same pairing, and never the same number twice.
    @Test func theGrantsOutliveARelaunch() throws {
        let (store, watch) = linked(session())
        let desk = try #require(store.watchLink.desk)
        let again = WatchPhoneLink(directory: directory)
        #expect(again.open()?.linkID == desk.linkID && again.open()?.lastEpoch == desk.lastEpoch)
        #expect(watch.carrier.linkID == desk.linkID)
        // A file that is there and cannot be read is not replaced: a new pairing would erase the watch.
        try Data("locked".utf8).write(to: directory.appendingPathComponent(WatchDesk.runStateFileName))
        #expect(WatchPhoneLink(directory: directory).open() == nil)
    }

    @Test func erasingFernletErasesTheWatch() throws {
        let (store, watch) = linked(session())
        _ = try watch.begin()
        let before = watch.carrier.linkID
        _ = store.resetAll()
        #expect(watch.carrier.linkID != before && watch.carrier.run == nil && watch.carrier.plan == nil)
        #expect(store.guidedRunState == nil)
    }

    /// No watch, or a watch without Fernlet: nothing is made, kept or sent.
    @Test func withoutAWatchNothingIsKept() throws {
        let store = makeTestStore(appGroupDirectory: directory), watch = FakeWatch()
        watch.hasCounterpart = false
        store.startWatchLink(over: watch)
        _ = store.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        store.approveTodaysGuidedPlan()
        #expect(watch.sent.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent(WatchDesk.runStateFileName).path))
    }
}
