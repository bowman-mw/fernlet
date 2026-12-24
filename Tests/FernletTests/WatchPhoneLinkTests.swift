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
        /// How often the last context was handed over again with a new list beside it.
        private(set) var repeats = 0
        private var lastContext: Data?
        func start() {}

        func send(_ data: Data, as delivery: WatchDelivery) -> Bool {
            guard isReachable || delivery != .live else { return false }
            // The same context again, for the list beside it (step 11): the watch app does not answer it twice
            // (`WatchRunKeeper.receive`).
            guard data != lastContext else {
                repeats += 1
                return true
            }
            if case .message(let head, _) = WatchLink.read(data) {
                sent.append(head.kind)
                if head.kind == WatchLink.Kind.context { lastContext = data }
            }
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

    private func session(_ name: String = "Push", lifts names: [String] = ["Bench"], weighed: Bool = false) -> WorkoutProgram.SessionSuggestion {
        let weight = WeightPrescription(low: 95, high: 110, suggested: 100, step: 5, unit: .lb, confidence: .low)
        let guidance = LoadGuidance(targetReps: 8, prescription: weight, equipment: .barbell, unit: .lb)
        let lifts = names.map {
            PrescribedExercise(name: $0, sets: 2, reps: "8", role: .main, fromCatalog: true, guidance: weighed ? guidance : nil)
        }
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

    /// A superset with drops done on the watch: the iPhone shows the same step after every tap, asks the watch to skip a
    /// drop rather than doing it itself, and logs the drops under their sets.
    @Test func aSupersetOnTheWatchStaysInStep() throws {
        var planned = session(lifts: ["Bench", "Row"], weighed: true)
        for place in planned.exercises.indices { planned.exercises[place].superset = "A" }
        planned.exercises[0].dropSet = WorkoutDropSet(weightPercent: 50, reps: nil)
        let (store, watch) = linked(planned)
        #expect(try watch.begin().supersetGroups.count == 1, "the plan went over without its superset")
        var order: [String] = []
        for _ in 1...40 {
            guard let run = watch.carrier.run, !run.isDone else { break }
            if run.isWorking { order.append("\(run.currentExercise?.name ?? "")\(run.currentSet)\(run.isOnDrop ? " drop" : "")") }
            let sent = watch.carrier.move { $0.isResting ? $0.skipRest(now: Date()) : $0.markSetDone(now: Date()) }
            let moved = try #require(sent)
            watch.deliver([.state(moved)])
            #expect(store.guidedRunState?.exerciseIndex == moved.exerciseIndex && store.guidedRunState?.currentSet == moved.currentSet)
            #expect(store.guidedRunState?.drop == moved.drop && store.guidedRunState?.contentState == moved.contentState)
            guard moved.isOnDrop, moved.currentSet == 2 else { continue }
            order.append("Bench2 drop")
            store.guidedSkipDrop()
            #expect(watch.carrier.run?.isOnDrop == false && store.guidedRunState?.isOnDrop == false, "the watch skipped it")
        }
        #expect(order == ["Bench1", "Bench1 drop", "Row1", "Bench2", "Bench2 drop", "Row2"])
        let finished = try #require(watch.carrier.run)
        let results = try #require(store.loggedWorkout(forGuidedRun: finished)?.exerciseResults)
        #expect(results.map(\.repsPerSet) == [[8, 8, 8], [8, 8]] && results[0].plannedDrops == [1])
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
        // The first list took a context with it, before anything was approved: a watch must know the pairing to take it.
        // Then the context, the plan it made the watch ask for, and the one that was on its way anyway.
        #expect(watch.sent == [context, context, plan, plan])
        // Back in reach with the plan still there: the context alone.
        watch.onChange?()
        #expect(watch.sent.dropFirst(4) == [context])
        // A watch that lost everything asks once.
        watch.carrier = WatchRunCarrier()
        watch.onChange?()
        #expect(watch.sent.dropFirst(5) == [context, plan])
        // One that hears the plan before it knows the pairing is told the pairing first.
        watch.carrier = WatchRunCarrier()
        store.watchLink.sendPlan()
        #expect(watch.sent.dropFirst(7) == [plan, context, plan])
        // And the list ends too: with nothing new to say, neither it nor the context goes again.
        let repeats = watch.repeats, sent = watch.sent
        store.sendListToWatch()
        store.offerTodaysPlanToWatch()
        #expect(repeats > 0 && watch.repeats == repeats && watch.sent == sent)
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

    /// "Skip to next exercise" and "Do this now" on the iPhone ask the watch, once each, and the iPhone shows what the
    /// watch did (watch plan step 8).
    @Test func skipAndDoThisNowAreAskedOfTheWatch() throws {
        let (store, watch) = linked(session(lifts: ["Move one", "Move two", "Move three"]))
        let begun = try watch.begin()
        let bench = try #require(begun.currentExercise?.id)
        // Out of reach: nothing moves, and the trail is told so. (Read back from its file, the run has a new stamp.)
        store.reconcileGuidedRunFromAppGroup()
        let shown = try #require(store.guidedRunState)
        watch.isReachable = false
        store.guidedSkipToNextExercise()
        #expect(!store.guidedDoNow(begun.exercises[2].id))
        #expect(watch.carrier.run == begun && store.guidedRunState == shown && store.watchLink.asking == nil)

        watch.isReachable = true
        let before = watch.sent.count
        store.guidedSkipToNextExercise()
        #expect(watch.sent.count == before + 1, "one request, not a walk of set-done requests")
        let skipped = try #require(watch.carrier.run)
        #expect(skipped.currentExercise?.name == "Move two" && skipped.exercises.first { $0.id == bench }?.leftAfterSets == 0)
        #expect(store.guidedRunState == skipped && store.watchLink.asking == nil)

        // Bring the skipped lift back.
        #expect(store.guidedDoNow(bench))
        #expect(watch.carrier.run?.currentExercise?.id == bench && store.guidedRunState == watch.carrier.run)
        // An exercise that cannot be done now is not asked for.
        let sent = watch.sent.count
        #expect(!store.guidedDoNow(bench) && !store.guidedDoNow(UUID()))
        #expect(watch.sent.count == sent)
        // A request still out holds the next tap.
        store.watchLink.noteAsked(UUID())
        let squat = try #require(watch.carrier.run?.exercises.first { $0.name == "Move three" }?.id)
        #expect(!store.guidedDoNow(squat))
        #expect(watch.carrier.run?.currentExercise?.id == bench)
        store.watchLink.noteAsked(nil)
        store.abandonGuidedRun()
        #expect(watch.carrier.run == nil)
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

    /// What the watch's heart rate showed (watch plan step 9, D) arrives with the finished workout and opens on this
    /// iPhone: each cardio part's highest rate held for 15 seconds, whether a cardio workout sat above its range, and the
    /// lifts it stayed high in. What the iPhone learns from it is Move's, not this test's.
    @Test func theWatchsHeartRateSummaryArrivesWithTheFinishedWorkout() throws {
        let planned = session()
        let (store, watch) = linked(planned)
        let begun = try watch.begin()
        let shown = Run.WatchHeartRate(peaks: [.init(stepID: begun.exercises[0].id, set: 1, bpm: 188, at: Date())],
                                       cardioAboveTarget: true)
        var sent: Run?
        for _ in 1...200 {
            guard var moved = watch.carrier.move({ $0.isResting ? $0.skipRest(now: Date()) : $0.markSetDone(now: Date()) }) else { break }
            if moved.isDone {
                // As the watch's carrier stamps it on the finishing change.
                moved.watchHeartRate = shown
                moved.easing = Run.Easing(hotLifts: ["Bench"])
                sent = moved
            }
            watch.deliver([.state(moved)])
        }
        let finished = try #require(sent)
        let arrived = try #require(store.guidedRunState)
        #expect(arrived.sessionID == finished.sessionID && arrived.isFinishedNaturally)
        #expect(arrived.watchHeartRate == shown && arrived.easing?.hotLifts == ["Bench"])
        #expect(store.day.workouts.map(\.id) == [planned.id], "logged once, as any watch workout")
        // Through the line itself, as the iPhone reads the message.
        let bytes = try WatchLinkFixture.message(WatchLink.Kind.state, finished, about: finished, link: try #require(watch.carrier.linkID),
                                                 sender: Run.CarrierToken.watch)
        guard case .message(_, let opened) = WatchLink.read(bytes) else { Issue.record("unreadable"); return }
        #expect(WatchLink.body(Run.self, of: opened)?.watchHeartRate == shown)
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

    /// "Missed" reaches the logged row as it is tapped, how far the rep got after it, and neither undoes an answer
    /// changed here since.
    @Test func theLastRepAnsweredOnTheWatchLandsOnTheLoggedLift() throws {
        let (store, watch) = linked(session(weighed: true))
        _ = try watch.begin()
        let finished = try watch.finish()
        let lift = try #require(finished.lastRepLift?.id)
        func answer(_ note: LastRepNote) throws {
            let sent = watch.carrier.answerFinish { $0.setLastRep(note.rawValue, effort: note.effort.rawValue, forExercise: lift) }
            watch.deliver([.state(try #require(sent))])
        }
        func logged() -> ExerciseResult? { store.loggedWorkout(forGuidedRun: finished)?.exerciseResults?.first }
        try answer(.missed)
        #expect(logged()?.lastRep == .missed && logged()?.effort == .tough)
        try answer(.missedHalfway)
        #expect(logged()?.lastRep == .missedHalfway)
        let run = try #require(store.guidedRunState)
        let asked = try #require(run.lastRepLift)
        #expect(store.saveLastRep(.easy, reps: 8, for: asked, inGuidedRun: run) != nil)
        try answer(.missedAlmost)
        #expect(logged()?.lastRep == .easy)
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

    // MARK: Planned and pasted workouts

    private static func planned(_ name: String = "Coach push", source: WorkoutPlanSource = .coach,
                                lines: [String] = ["Sandbag carry - 2 x 8", "Wall walk - 1 x 5"]) -> PlannedWorkout {
        PlannedWorkout(name: name, split: .push, source: source, exercises: lines.joined(separator: "\n"),
                       muscleGroups: [.chest], notes: "", duration: 30)
    }

    /// A store with a watch on the line and no approved workout.
    private func linkedWithoutPlan() -> (store: FernletStore, watch: FakeWatch) {
        let store = makeTestStore(appGroupDirectory: directory), watch = FakeWatch()
        store.startWatchLink(over: watch)
        watch.onChange?()
        return (store, watch)
    }

    /// A workout planned for today, or pasted from a coach or an AI, goes to the watch under the one session id the
    /// iPhone's own Start uses, however often it is opened; a Start here takes it back.
    @Test func aPlannedWorkoutIsReadyOnTheWatchUnderOneSessionID() throws {
        let (store, watch) = linkedWithoutPlan()
        #expect(watch.carrier.plan == nil)
        let planned = Self.planned()
        store.planWorkout(planned, date: store.todayKey)
        let offered = try #require(watch.carrier.plan)
        #expect(offered.plannedWorkoutID == planned.id && offered.committedDayKey == store.todayKey && watch.carrier.canStart)
        #expect(offered.title == planned.displayedName && offered.exercises.count == 2)
        // Opened again and again on the iPhone: the same run, so nothing new goes to the watch.
        let before = watch.sent
        let first = try #require(store.guidedSession(forPlanned: planned, date: store.todayKey))
        let second = try #require(store.guidedSession(forPlanned: planned, date: store.todayKey))
        store.offerTodaysPlanToWatch()
        #expect(first.id == offered.sessionID && second.id == offered.sessionID)
        #expect(watch.sent == before)
        // Another day's plan is not offered.
        store.planWorkout(Self.planned("Tomorrow"), date: FernletDate.dayKey(for: Date().addingTimeInterval(86_400)))
        #expect(watch.carrier.plan == offered)
        // Started here: the watch can no longer start it.
        #expect(store.startGuidedRun(second))
        #expect(!watch.carrier.canStart && watch.carrier.plan == nil)
        #expect(store.guidedRunState?.sessionID == offered.sessionID && !store.isGuidedRunOnWatch)
        store.abandonGuidedRun()
    }

    /// A planned workout run on the watch completes its row, as "log it" does, and is logged once.
    @Test func aPlannedWorkoutFinishedOnTheWatchCompletesItsRow() throws {
        let (store, watch) = linkedWithoutPlan()
        let planned = Self.planned()
        store.planWorkout(planned, date: store.todayKey)
        let begun = try watch.begin()
        #expect(store.guidedRunState == begun && store.isGuidedRunOnWatch)
        // On the iPhone the row's Start opens the run the watch carries.
        #expect(store.guidedSession(forPlanned: planned, date: store.todayKey)?.id == begun.sessionID)
        let finished = try watch.finish()
        #expect(store.day.plannedWorkouts.isEmpty)
        #expect(store.day.workouts.map(\.plannedWorkoutID) == [planned.id])
        #expect(watch.carrier.waiting.isEmpty && watch.carrier.plan == nil)
        watch.deliver([.state(finished)])
        #expect(store.day.workouts.count == 1)

        // Its logged row removed, the plan comes back as a new run, never under the id already logged.
        let logged = try #require(store.day.workouts.first)
        #expect(store.removeWorkout(id: logged.id, date: store.todayKey))
        let again = try #require(watch.carrier.plan)
        #expect(again.plannedWorkoutID == planned.id && again.sessionID != finished.sessionID)
    }

    /// Today's approved workout goes first; the planned one follows once it is done. A planned row changed or
    /// removed here changes what the watch holds.
    @Test func theApprovedWorkoutComesBeforeAPlannedOne() throws {
        let approved = session()
        let (store, watch) = linked(approved)
        let planned = Self.planned(source: .user)
        store.planWorkout(planned, date: store.todayKey)
        #expect(watch.carrier.plan?.sessionID == approved.id)
        _ = try watch.begin()
        _ = try watch.finish()
        let next = try #require(watch.carrier.plan)
        #expect(next.plannedWorkoutID == planned.id && watch.carrier.canStart)

        var changed = planned
        changed.exercises = "Bear crawl - 2 x 10"
        store.planWorkout(changed, date: store.todayKey)
        let revised = try #require(watch.carrier.plan)
        #expect(revised.sessionID == next.sessionID && revised.exercises.count == 1)
        #expect((revised.authority?.planRevision ?? 0) > (next.authority?.planRevision ?? 0))
        store.deletePlannedWorkout(changed, date: store.todayKey)
        #expect(watch.carrier.plan == nil)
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
