import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// A workout on the Apple Watch as the iPhone shows it (watch plan step 9, owner 2026-12-20, F and D): "Continue on
/// iPhone" never leaves two writers, Move's cards follow what this iPhone knows, and a watch workout's heart rate
/// raises the maximum once, together with Move's card.
@MainActor
@Suite(.serialized)
struct WatchOnPhoneTests {
    typealias Run = GuidedWorkoutRunState

    /// A watch at the end of the line whose messages wait while it is out of reach, as Apple's queue keeps them.
    final class AwayWatch: WatchTransport {
        var onMessage: ((Data) -> Void)?
        var onChange: (() -> Void)?
        var hasCounterpart = true
        var isReachable = true
        var carrier = WatchRunCarrier()
        private var held: [Data] = []

        func start() {}

        func send(_ data: Data, as delivery: WatchDelivery) -> Bool {
            guard isReachable else {
                if delivery == .live { return false }
                held.append(data)
                return true
            }
            deliver(carrier.receive(data, now: Date()))
            return true
        }

        /// Out of reach, as the iPhone hears it.
        func leave() {
            isReachable = false
            onChange?()
        }

        /// Back in reach: what waited arrives, then the iPhone hears it.
        func comeBack() {
            isReachable = true
            let waiting = held
            held = []
            for data in waiting { deliver(carrier.receive(data, now: Date())) }
            onChange?()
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

        func say<Body: Encodable>(_ kind: String, _ body: Body, about run: Run?) {
            let data = try? WatchLinkFixture.message(kind, body, about: run, link: carrier.linkID ?? UUID(),
                                                     sender: Run.CarrierToken.watch)
            if let data { onMessage?(data) }
        }

        /// One change on the watch, told to the iPhone (Apple's queue brings it, in reach or not).
        @discardableResult
        func move(_ change: (inout Run) -> Void) -> Run? {
            let moved = carrier.move(change)
            if let moved { deliver([.state(moved)]) }
            return moved
        }

        /// Walks the watch's run to its end.
        func finish() throws -> Run {
            for _ in 1...200 {
                guard move({ $0.isResting ? $0.skipRest(now: Date()) : $0.markSetDone(now: Date()) }) != nil else { break }
            }
            return try #require(carrier.run)
        }
    }

    private let directory = uniqueAppGroupDirectory()

    private func session(_ name: String = "Push") -> WorkoutProgram.SessionSuggestion {
        let lifts = [PrescribedExercise(name: "Bench", sets: 3, reps: "8", role: .main, fromCatalog: true)]
        return WorkoutProgram.SessionSuggestion(
            title: name, timeLabel: "", kind: .strength, exercises: lifts,
            suggestion: WorkoutSuggestion(name: name, exercises: lifts.map(\.line).joined(separator: "\n"), notes: ""))
    }

    /// A store with `planned` as today's approved workout, and the watch on the line.
    private func linked(_ planned: WorkoutProgram.SessionSuggestion, watch: AwayWatch? = nil) -> FernletStore {
        let store = makeTestStore(appGroupDirectory: directory)
        store.startWatchLink(over: watch ?? AwayWatch())
        let base = store.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        store.replaceGuidedWorkoutPlan(
            WorkoutProgram.DayPlan(splitName: "Test", dayTitle: "Day", sessions: [planned], droppedSlots: [], locationName: "Test"),
            replacing: Set(base.sessions.map(\.id)))
        store.approveTodaysGuidedPlan()
        return store
    }

    // MARK: Continue on iPhone

    /// The desk issues the next grant and fences the session through every one before it, so the watch's copy, finished
    /// or not, is never taken again.
    @Test func takingBackIssuesTheNextGrantAndFencesTheOldOnes() throws {
        var desk = WatchDesk()
        let offeredFirst = desk.offer(WatchLinkFixture.plan())
        #expect(offeredFirst)
        var run = try #require(desk.offered)
        run.begin(now: WatchLinkFixture.start)
        // A later plan has a grant of its own meanwhile.
        let offeredSecond = desk.offer(WatchLinkFixture.plan())
        #expect(offeredSecond)
        let before = desk.lastEpoch

        let takenBack = desk.takeBack(run)
        let taken = try #require(takenBack)
        let grant = try #require(taken.authority)
        #expect(grant.carrierRaw == Run.CarrierToken.phone && !taken.isCarriedByWatch)
        #expect(grant.epoch == before + 1 && desk.lastEpoch == grant.epoch && grant.fencedThrough == before)
        #expect((grant.seq) > (run.authority?.seq ?? 0))
        #expect(taken.currentSet == run.currentSet && taken.exerciseIndex == run.exerciseIndex, "it carries on from the copy")
        #expect(desk.context.fences.contains { $0.sessionID == run.sessionID && $0.through == before })
        #expect(desk.offered?.sessionID != run.sessionID)

        var finished = run
        finished.end(now: WatchLinkFixture.at(60))
        finished.completedNaturally = true
        #expect(desk.verdict(on: run, over: taken) == .ignore)
        #expect(desk.verdict(on: finished, over: nil) == .ignore, "a late finish from the fenced grant is never logged")
        let twice = desk.takeBack(taken)
        #expect(twice == nil, "the iPhone's own run is not taken twice")
    }

    /// "Continue on iPhone" with the watch out of reach: the iPhone carries on from its last copy, the watch's later
    /// finish is ignored, the workout is logged once, and the watch says "Continued on iPhone" when it is back.
    @Test func continuingOnTheIPhoneLeavesOneWriterAndOneLog() throws {
        let watch = AwayWatch()
        let planned = session()
        let store = linked(planned, watch: watch)
        let begun = watch.carrier.start(now: Date())
        let started = try #require(begun)
        watch.deliver([.state(started)])
        store.guidedMarkSetDone()
        let lastHeard = try #require(store.guidedRunState)
        #expect(lastHeard.isResting && store.isGuidedRunOnWatch)

        watch.leave()
        #expect(store.watchLink.reach == .away)
        // The watch goes on out of reach; the iPhone hears nothing of it.
        let onWatchEpoch = lastHeard.authority?.epoch
        #expect(store.continueWatchRunHere())
        let here = try #require(store.guidedRunState)
        #expect(!store.isGuidedRunOnWatch && here.sessionID == lastHeard.sessionID)
        #expect(here.currentSet == lastHeard.currentSet && here.isResting, "it carries on from what the iPhone last heard")
        #expect((here.authority?.epoch ?? 0) > (onWatchEpoch ?? 0))
        #expect(!store.continueWatchRunHere(), "taken once")

        // The watch, still away, finishes its copy; the result comes in later and is not used.
        let watchFinished = try watch.finish()
        #expect(watchFinished.isFinishedNaturally)
        #expect(store.guidedRunState?.isDone == false && store.day.workouts.isEmpty, "a fenced result was taken")

        // The iPhone moves its own run to the end: one log.
        for _ in 1...200 {
            guard let run = store.guidedRunState, !run.isDone else { break }
            if run.isResting { store.guidedSkipRest() } else { store.guidedMarkSetDone() }
        }
        #expect(store.day.workouts.count == 1 && store.day.workouts.first?.name == planned.title)

        // Back in reach: the watch hears the fence, lets its copy go and says so; sent again, nothing more is logged.
        watch.comeBack()
        #expect(watch.carrier.continuedOnPhone && watch.carrier.waiting.isEmpty && watch.carrier.run == nil)
        watch.deliver([.state(watchFinished)])
        store.guidedCompletedSessionIDs = []
        watch.deliver([.state(watchFinished)])
        #expect(store.day.workouts.count == 1)
    }

    // MARK: Move's cards

    @Test func todaysCardSaysWhatTheWatchHas() throws {
        let watch = AwayWatch()
        watch.isReachable = false
        let planned = session()
        let store = linked(planned, watch: watch)
        #expect(store.watchPlanState(for: planned.id) == .sending, "offered, and the watch has not said it has it")
        watch.comeBack()
        #expect(store.watchPlanState(for: planned.id) == .ready)
        #expect(store.watchPlanState(for: UUID()) == nil)
        watch.hasCounterpart = false
        watch.onChange?()
        #expect(store.watchPlanState(for: planned.id) == nil, "no watch with Fernlet, no word about one")
    }

    @Test func theDaysRowWaitsOnlyWhileTheWatchIsAway() throws {
        let watch = AwayWatch()
        let store = linked(session(), watch: watch)
        let begun = watch.carrier.start(now: Date())
        let started = try #require(begun)
        watch.deliver([.state(started)])
        #expect(store.watchRunWaiting(on: started.committedDayKey) == nil, "in reach, the card says it")
        watch.leave()
        #expect(store.watchRunWaiting(on: started.committedDayKey)?.sessionID == started.sessionID)
        #expect(store.watchRunWaiting(on: "1999-01-01") == nil)
        #expect(store.continueWatchRunHere())
        #expect(store.watchRunWaiting(on: started.committedDayKey) == nil, "the iPhone's own run is no longer waited for")
    }

    /// The line under the step: a rest's time, or a cardio part's pace and time with the heart rate on cardio only.
    @Test func theStatusLineShowsHeartRateOnCardioOnly() {
        let now = GuidedOutdoorFixture.start
        var cardio = Run(sessionID: UUID(), committedDayKey: "2026-12-20", intensityRaw: "moderate", title: "Intervals",
                         suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: "cardio",
                         exercises: [GuidedOutdoorFixture.part(60, pace: "hard")], setStartedAt: now.addingTimeInterval(-22))
        #expect(WatchRunStatusLine.of(cardio, at: now, bpm: 152) == .cardio(paceRaw: "hard", seconds: 38, bpm: 152))
        #expect(WatchRunStatusLine.showsHeartRate(cardio))
        cardio.pause(now: now)
        #expect(WatchRunStatusLine.of(cardio, at: now.addingTimeInterval(30), bpm: 150) == .cardio(paceRaw: "hard", seconds: 38, bpm: nil))
        #expect(!WatchRunStatusLine.showsHeartRate(cardio))

        var lift = WatchLinkFixture.plan()
        lift.begin(now: now)
        #expect(WatchRunStatusLine.of(lift, at: now, bpm: 120) == nil && !WatchRunStatusLine.showsHeartRate(lift))
        lift.markSetDone(now: now)
        #expect(lift.isResting)
        #expect(WatchRunStatusLine.of(lift, at: now.addingTimeInterval(6), bpm: 120) == .rest(seconds: 84))
        #expect(!WatchRunStatusLine.showsHeartRate(lift), "no heart rate in a rest")
    }

    @Test func oneOClockIsTheHourTheClockShows() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        func at(_ hour: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: hour, minute: 15)))
        }
        #expect(WatchRunWords.showsOneOClock(try at(1), calendar: calendar, hourCycle: .oneToTwelve))
        #expect(WatchRunWords.showsOneOClock(try at(13), calendar: calendar, hourCycle: .oneToTwelve), "1:15 p.m.")
        #expect(!WatchRunWords.showsOneOClock(try at(13), calendar: calendar, hourCycle: .zeroToTwentyThree), "13:15")
        #expect(WatchRunWords.showsOneOClock(try at(1), calendar: calendar, hourCycle: .zeroToTwentyThree))
        #expect(!WatchRunWords.showsOneOClock(try at(0), calendar: calendar, hourCycle: .oneToTwelve), "12:15 a.m.")
        #expect(!WatchRunWords.showsOneOClock(try at(11), calendar: calendar, hourCycle: .zeroToTwentyThree))
    }

    @Test(arguments: ["es", "es-MX", "es-419"])
    func spanishSaysALaAtOneAndALasOtherwise(language: String) throws {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        let table = try #require(Bundle(path: path))
        let tail = " en tu reloj. Aparecerá aquí cuando tu reloj se vuelva a conectar."
        #expect(table.localizedString(forKey: "move.watchRun.startedAtOne", value: "missing", table: nil)
            == "Empezó a la %@" + tail)
        #expect(table.localizedString(forKey: "Started %@ on your watch. It'll appear here when your watch reconnects.",
                                      value: "missing", table: nil) == "Empezó a las %@" + tail)
    }

    @Test func theQuestionSaysWhereTheWorkoutCarriesOnFrom() {
        var lift = WatchLinkFixture.plan()
        lift.begin(now: Date())
        lift.markSetDone(now: Date())
        #expect(WatchRunWords.carriesOn(lift)
            == "Your workout carries on here from set 2 of 2. Anything your watch records after this won't be used.")
        let cardio = GuidedOutdoorFixture.run([GuidedOutdoorFixture.part(60)])
        #expect(WatchRunWords.carriesOn(cardio)
            == "Your workout carries on here from Steady cardio. Anything your watch records after this won't be used."
            + " Your distance counts from here.")
    }

    // MARK: A higher maximum after a watch workout (D)

    /// A store with two hard days kept, its own defaults with the heart rate switch on, and its fake Health.
    private struct MaxFixture {
        let store: FernletStore
        let cache: InMemoryDeviceHealthResidueStore
        let defaults: UserDefaults
        let estimate: Int
        let now = Date()
    }

    private func maxFixture(heartRate: Bool = true) throws -> MaxFixture {
        let cache = InMemoryDeviceHealthResidueStore()
        let store = makeTestStore(deviceHealthResidueStore: cache, healthKitService: HealthCopies())
        let defaults = try #require(UserDefaults(suiteName: "fernlet.tests.watchOnPhone.\(UUID().uuidString)"))
        WorkoutZonePreferences.save(WorkoutZonePreferences(liveHeartRate: heartRate, zoneNudges: false, fullUseAgreed: heartRate),
                                    in: defaults)
        let estimate = Int(HeartRateZones.tanakaMaximum(age: store.effectiveUserProfile.age).rounded())
        let made = MaxFixture(store: store, cache: cache, defaults: defaults, estimate: estimate)
        var learned = cache.learnedMaxHeartRate
        for (daysAgo, over) in [(3.0, 8), (5.0, 10)] {
            learned.add(CardioHeartRateEvidence(date: made.now.addingTimeInterval(-daysAgo * 86_400), highestSustainedBPM: estimate + over,
                                                sustainedSeconds: 20, effectiveMaximum: estimate, source: .phone), now: made.now)
        }
        #expect(cache.recordLearnedMaxHeartRate(learned))
        return made
    }

    /// A cardio workout the watch carried and finished, its summary holding one part's highest held rate.
    private func watchCardioRun(peak bpm: Int, at date: Date) -> Run {
        var run = GuidedOutdoorFixture.run([GuidedOutdoorFixture.part(60, pace: "hard")], outdoor: nil)
        run.authority = Run.Authority(carrierRaw: Run.CarrierToken.watch, epoch: 1, planRevision: 1)
        run.watchHeartRate = Run.WatchHeartRate(peaks: [.init(stepID: run.exercises[0].id, set: 1, bpm: bpm, at: date)])
        run.markSetDone(now: GuidedOutdoorFixture.at(60))
        return run
    }

    @Test func aWatchWorkoutRaisesTheMaximumOnceWithMovesCardAndUndoGoesBack() throws {
        let made = try maxFixture()
        let run = watchCardioRun(peak: made.estimate + 12, at: made.now.addingTimeInterval(-60))
        #expect(run.isFinishedNaturally)
        made.store.learnFromWatchRun(run, now: made.now, defaults: made.defaults)
        #expect(made.cache.learnedMaxHeartRate.evidence.count == 3, "the watch's part counts as an iPhone part does")
        #expect(made.cache.learnedMaxHeartRate.learned == nil && made.store.maxHeartRateCardOnMove == nil,
                "nothing is raised before Move shows the card")

        made.store.noteMaxHeartRateAfterWatchRun(now: made.now, defaults: made.defaults)
        let card = try #require(made.store.maxHeartRateCardOnMove)
        #expect(card.kind == .raised(previous: nil) && card.current == made.estimate && card.higher > made.estimate)
        #expect(made.cache.learnedMaxHeartRate.learned == card.higher)
        #expect(made.store.maxHeartRateCard(after: run) == nil, "shown once: on Move, never on a finish screen too")

        // The same workout sent again, and Move looking again: nothing more.
        made.store.learnFromWatchRun(run, now: made.now, defaults: made.defaults)
        made.store.noteMaxHeartRateAfterWatchRun(now: made.now, defaults: made.defaults)
        #expect(made.store.maxHeartRateCardOnMove == card && made.cache.learnedMaxHeartRate.learned == card.higher)

        made.store.declineMaxHeartRate(card, now: made.now, defaults: made.defaults)
        #expect(made.store.maxHeartRateCardOnMove == nil)
        #expect(made.cache.learnedMaxHeartRate.learned == nil, "Undo goes back to the estimate")
    }

    @Test func withoutHeartRateTheWatchsSummaryTeachesNothing() throws {
        let made = try maxFixture(heartRate: false)
        let run = watchCardioRun(peak: made.estimate + 12, at: made.now.addingTimeInterval(-60))
        made.store.learnFromWatchRun(run, now: made.now, defaults: made.defaults)
        #expect(made.cache.learnedMaxHeartRate.evidence.count == 2)
        made.store.noteMaxHeartRateAfterWatchRun(now: made.now, defaults: made.defaults)
        #expect(made.store.maxHeartRateCardOnMove == nil && made.cache.learnedMaxHeartRate.learned == nil)
    }

    /// Only the run's own cardio parts, at a rate a heart can beat, at a time already past.
    @Test func onlyPlausiblePartsOfTheRunCount() throws {
        let made = try maxFixture()
        var run = watchCardioRun(peak: 400, at: made.now.addingTimeInterval(-60))
        run.watchHeartRate?.peaks.append(.init(stepID: UUID(), set: 1, bpm: made.estimate + 12, at: made.now.addingTimeInterval(-60)))
        run.watchHeartRate?.peaks.append(.init(stepID: run.exercises[0].id, set: 2, bpm: made.estimate + 12,
                                               at: made.now.addingTimeInterval(3_600)))
        made.store.keepWatchHeartRateEvidence(of: run, now: made.now, defaults: made.defaults)
        #expect(made.cache.learnedMaxHeartRate.evidence.count == 2)
    }

    /// The line logs a finished cardio workout from the watch once, and Move's look is asked for once.
    @Test func aCardioWorkoutFromTheWatchAsksMoveToLookOnce() throws {
        let watch = AwayWatch()
        let planned = GuidedOutdoorFixture.session([GuidedOutdoorFixture.steady])
        let store = linked(planned, watch: watch)
        let begun = watch.carrier.start(now: Date())
        let started = try #require(begun)
        watch.deliver([.state(started)])
        let finished = try watch.finish()
        #expect(store.day.workouts.count == 1)
        #expect(store.watchRunForMaxCheck?.sessionID == finished.sessionID)
        store.watchRunForMaxCheck = nil
        watch.deliver([.state(finished)])
        #expect(store.watchRunForMaxCheck == nil, "a repeat is not learned from twice")
    }
}
