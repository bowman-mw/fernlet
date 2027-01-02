import CoreLocation
import FernletDomainModel
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// The rules for a guided workout outdoors' numbers on its Live Activity (hike Live Activity step 6): what the card
/// carries, when a reading may redraw it, and the payload with and without them.
@MainActor
struct GuidedOutdoorCardRuleTests {
    private typealias Fixture = GuidedOutdoorFixture
    private typealias Content = WorkoutActivityAttributes.ContentState
    private static let us = Locale(identifier: "en_US")
    private static let spain = Locale(identifier: "es_ES")

    private static func numbers(_ metres: Double, up: Double? = nil, imperial: Bool = true) -> WorkoutRunOutdoor {
        WorkoutRunOutdoor(metres: metres, up: up, imperial: imperial)
    }

    // MARK: What the card carries

    @Test("a distance on the runner's line becomes the card's numbers")
    func numbersFromProgress() {
        let made = GuidedOutdoorCardRule.numbers(progress: .metres(1_931), climb: 94.5, imperial: true)
        #expect(made == WorkoutRunOutdoor(metres: 1_931, up: 94.5, imperial: true))
        let early = GuidedOutdoorCardRule.numbers(progress: .metres(120), climb: nil, imperial: false)
        #expect(early == WorkoutRunOutdoor(metres: 120, up: nil, imperial: false), "no climb until it can be trusted")
        #expect(early?.isDrawn == true)
    }

    @Test("without a distance on the runner's line the card carries nothing")
    func nothingWithoutADistance() {
        #expect(GuidedOutdoorCardRule.numbers(progress: nil, climb: 40, imperial: true) == nil, "indoors, off a measured part, no trace")
        #expect(GuidedOutdoorCardRule.numbers(progress: .finding, climb: 40, imperial: true) == nil)
        #expect(GuidedOutdoorCardRule.numbers(progress: .notPrecise, climb: 40, imperial: true) == nil)
    }

    @Test("a number that is not a number is never shown")
    func badNumbers() {
        #expect(GuidedOutdoorCardRule.numbers(progress: .metres(.nan), climb: 3, imperial: true) == nil)
        #expect(GuidedOutdoorCardRule.numbers(progress: .metres(.infinity), climb: 3, imperial: true) == nil)
        #expect(GuidedOutdoorCardRule.numbers(progress: .metres(-4), climb: .nan, imperial: true)
                == WorkoutRunOutdoor(metres: 0, up: nil, imperial: true))
        #expect(GuidedOutdoorCardRule.numbers(progress: .metres(10), climb: -2, imperial: true)?.up == nil)
    }

    @Test("the words are the walk card's")
    func words() {
        #expect(GuidedOutdoorCardRule.shown(Self.numbers(1_931, up: 94.5), locale: Self.us)
                == [WalkCardText.distance(metres: 1_931, imperial: true, locale: Self.us),
                    WalkCardText.height(metres: 94.5, imperial: true, locale: Self.us) ?? "?"])
        #expect(GuidedOutdoorCardRule.shown(Self.numbers(1_931, up: 94.5), locale: Self.us) == ["1.2 mi", "310 ft"])
        #expect(GuidedOutdoorCardRule.shown(Self.numbers(1_931), locale: Self.us) == ["1.2 mi", ""])
        #expect(GuidedOutdoorCardRule.shown(Self.numbers(1_931, up: 94.5, imperial: false), locale: Self.spain).count == 2)
        #expect(GuidedOutdoorCardRule.shown(nil, locale: Self.us).isEmpty)
        #expect(GuidedOutdoorCardRule.shown(WorkoutRunOutdoor(metres: nil, up: 3, imperial: true), locale: Self.us).isEmpty)
    }

    // MARK: When a reading redraws

    private static func posts(_ next: WorkoutRunOutdoor?, over shown: WorkoutRunOutdoor?, after seconds: TimeInterval?) -> Bool {
        GuidedOutdoorCardRule.shouldPost(next, over: shown, postedAt: seconds.map { _ in Fixture.start },
                                         now: Fixture.start.addingTimeInterval(seconds ?? 0), locale: us)
    }

    @Test("a reading redraws only when a shown text changes")
    func unchangedTextDoesNotPost() {
        let shown = Self.numbers(1_931, up: 94.5)
        #expect(!Self.posts(Self.numbers(1_935, up: 94.6), over: shown, after: 600), "still 1.2 mi and 310 ft")
        #expect(!Self.posts(shown, over: shown, after: 600))
        #expect(!Self.posts(nil, over: nil, after: nil))
        #expect(Self.posts(Self.numbers(2_100, up: 94.5), over: shown, after: 600), "1.3 mi")
        #expect(Self.posts(Self.numbers(1_931, up: 97), over: shown, after: 600), "318 ft")
        #expect(Self.posts(Self.numbers(1_931, up: 94.5, imperial: false), over: shown, after: 600), "the units changed")
        #expect(Self.posts(Self.numbers(1_931, up: 0), over: Self.numbers(1_931), after: 600), "the climb is known now")
    }

    @Test("and no sooner than fifteen seconds after the last reading that did")
    func theGap() {
        let shown = Self.numbers(1_931), next = Self.numbers(2_100)
        #expect(WalkCardRule.minimumGap == 15)
        #expect(!Self.posts(next, over: shown, after: 0))
        #expect(!Self.posts(next, over: shown, after: 14.9))
        #expect(Self.posts(next, over: shown, after: 15))
        #expect(Self.posts(next, over: shown, after: nil), "no reading has redrawn it yet")
        #expect(Self.posts(next, over: nil, after: nil), "the first distance")
        #expect(Self.posts(next, over: shown, after: -40), "a clock that went backwards does not hold it")
    }

    @Test("numbers that go are never held back")
    func goingIsAtOnce() {
        #expect(Self.posts(nil, over: Self.numbers(1_931), after: 1))
        #expect(Self.posts(WorkoutRunOutdoor(), over: Self.numbers(1_931), after: 1))
    }

    @Test("the pacer counts a yes as the redraw and forgets the gap with the distance")
    func pacer() {
        var now = Fixture.start
        let pacer = GuidedOutdoorCardPacer(clock: { now }, locale: { Self.us })
        #expect(pacer.readingRedraws(Self.numbers(0)) && pacer.readingPostedAt == Fixture.start)
        pacer.sent(Self.numbers(0))
        now = Fixture.at(10)
        #expect(!pacer.readingRedraws(Self.numbers(200)), "inside the gap")
        pacer.sent(Self.numbers(200))
        #expect(pacer.shown == Self.numbers(200) && pacer.readingPostedAt == Fixture.start, "a move's update is not a reading's")
        now = Fixture.at(15)
        #expect(!pacer.readingRedraws(Self.numbers(205)), "the same words")
        #expect(pacer.readingRedraws(Self.numbers(400)) && pacer.readingPostedAt == Fixture.at(15))
        pacer.sent(nil)
        #expect(pacer.shown == nil && pacer.readingPostedAt == nil)
        now = Fixture.at(16)
        #expect(pacer.readingRedraws(Self.numbers(400)), "a first distance again")
    }

    // MARK: The snapshot and its payload

    @Test("the bridge lays the numbers and the zone over the run's own snapshot")
    func snapshot() {
        let run = Fixture.run([Fixture.part(1_200)])
        let plain = GuidedWorkoutActivityBridge.snapshot(of: run, zone: nil, outdoor: nil)
        #expect(plain == run.contentState && plain.outdoor == nil)
        let numbers = Self.numbers(1_931, up: 94.5)
        let zone = Content.Zone(target: 2, bpm: 118, low: 110, high: 125)
        let laid = GuidedWorkoutActivityBridge.snapshot(of: run, zone: zone, outdoor: numbers)
        #expect(laid.outdoor == numbers && laid.zone == zone)
        var without = laid
        without.outdoor = nil
        without.zone = run.contentState.zone
        #expect(without == run.contentState, "nothing else moved")
        let empty = GuidedWorkoutActivityBridge.snapshot(of: run, zone: nil, outdoor: WorkoutRunOutdoor(up: 3, imperial: true))
        #expect(empty.outdoor == nil, "no distance, no numbers")
        // The update that is posted (which also says when a rest is over) carries the same numbers.
        #expect(GuidedWorkoutActivityBridge.content(for: run, zone: zone, outdoor: numbers, at: Fixture.start) == laid)
    }

    @Test("a payload without the numbers still decodes, and one with them round-trips")
    func payload() throws {
        let run = Fixture.run([Fixture.part(1_200)])
        let old = try JSONEncoder().encode(run.contentState)
        #expect(!String(decoding: old, as: UTF8.self).contains("outdoor"), "an older payload has no such key")
        #expect(try JSONDecoder().decode(Content.self, from: old).outdoor == nil)

        let with = GuidedWorkoutActivityBridge.snapshot(of: run, zone: nil, outdoor: Self.numbers(1_931, up: 94.5))
        let data = try JSONEncoder().encode(with)
        #expect(try JSONDecoder().decode(Content.self, from: data) == with)

        var object = try #require(try JSONSerialization.jsonObject(with: old) as? [String: Any])
        object["outdoor"] = ["metres": 320.5]
        let partial = try JSONDecoder().decode(Content.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(partial.outdoor == WorkoutRunOutdoor(metres: 320.5, up: nil, imperial: nil))
        object["outdoor"] = [String: Any]()
        let none = try JSONDecoder().decode(Content.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(none.outdoor?.isDrawn == false)
    }

    @Test("the director's climb is the recorder's settled climb, and goes with the trace")
    func climbed() {
        let recorder = WorldWalkRecorder()
        var holds = false
        let director = GuidedOutdoorDirector(recorder: recorder, seams: .init(
            claim: { holds = true }, release: { holds = false }, holdsClaim: { holds }, isAppActive: { true },
            now: { Fixture.start }, isDecoy: { false }, readCheckpoint: { _ in nil }, writeCheckpoint: { _, _ in },
            removeCheckpoint: {}))
        let run = Fixture.run([Fixture.part(1_200)])
        #expect(director.climbed == nil)
        director.runChanged(to: run)
        #expect(director.climbed == nil, "no heights yet")
        for step in 0...20 {
            director.record(Fixture.fix(Double(step) * 20, Double(step) * 10, altitude: 100 + Double(step) * 2), in: run)
        }
        let up = director.climbed ?? 0
        #expect(up > 10 && up == recorder.liveClimb?.up)
        director.decoyChanged(during: run)
        #expect(director.climbed == nil && director.metres == nil)
    }
}

/// A guided workout outdoors' numbers through the store: when the card carries them, when they go, how readings are
/// paced, and that a Lock Screen button's update keeps them.
///
/// Serialized, as the other suites that start guided runs are: each stands up a real store and its Live Activity.
@MainActor
@Suite(.serialized)
struct GuidedOutdoorCardStoreTests {
    private typealias Fixture = GuidedOutdoorFixture
    private typealias Run = GuidedWorkoutRunState

    /// A clock the test moves.
    private final class Clock {
        var now = Date()
    }

    /// A store whose location is allowed While Using, with the guided run's director told that the app is in front
    /// and the card paced by `clock`.
    private static func store(isPrecise: Bool = true, directory: URL = uniqueAppGroupDirectory(),
                              clock: Clock = Clock()) -> FernletStore {
        let store = makeTestStore(appGroupDirectory: directory)
        store.worldLocation.apply(status: .authorizedWhenInUse, accuracy: isPrecise ? .fullAccuracy : .reducedAccuracy,
                                  observed: false)
        var seams = store.guidedOutdoorSeams()
        seams.isAppActive = { true }
        store.guidedOutdoor = GuidedOutdoorDirector(recorder: store.guidedOutdoorRecorder, seams: seams)
        store.guidedOutdoorCard = GuidedOutdoorCardPacer(clock: { clock.now }, locale: { Locale(identifier: "en_US") })
        return store
    }

    /// Starts a 20-minute cardio session. The run, as started.
    private static func start(_ store: FernletStore, as outdoor: GuidedOutdoorActivity? = .run) throws -> Run {
        #expect(store.startGuidedRun(Fixture.session([Fixture.steady]), outdoor: outdoor))
        return try #require(store.guidedRunState)
    }

    /// Hands over readings 20 m and ten seconds apart, uphill, from the run's start.
    private static func walk(_ store: FernletStore, _ run: Run, steps: ClosedRange<Int> = 0...10) throws {
        let started = try #require(run.startedAt)
        for step in steps {
            store.worldLocation.deliver(Fixture.fix(Double(step) * 20, Double(step) * 10, altitude: 100 + Double(step) * 2,
                                                    from: started))
        }
    }

    private static func isAbout(_ metres: Double?, _ expected: Double) -> Bool {
        metres.map { abs($0 - expected) < 1 } ?? false
    }

    /// A run of a measured part and a lift, started a while ago, outdoors, for this store's day.
    private static func twoPartRun(_ store: FernletStore, started: Date) -> Run {
        var run = Run(sessionID: UUID(), committedDayKey: store.todayKey, intensityRaw: "moderate", title: "Cardio",
                      suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: "cardio",
                      exercises: [Fixture.part(1_200), Fixture.lift()], updatedAt: started)
        run.outdoorRaw = GuidedOutdoorActivity.run.rawValue
        run.begin(now: started)
        return run
    }

    // MARK: When the card carries them

    @Test func theNumbersFollowTheRunnersDistance() throws {
        let store = Self.store()
        let run = try Self.start(store)
        #expect(store.guidedOutdoorProgress == .finding && store.guidedOutdoorNumbers(for: run) == nil, "no reading yet")
        try Self.walk(store, run)
        let live = try #require(store.guidedRunState)
        let numbers = try #require(store.guidedOutdoorNumbers(for: live))
        #expect(store.guidedOutdoorProgress == .metres(numbers.metres ?? -1))
        #expect(Self.isAbout(numbers.metres, 200))
        #expect(numbers.up == store.guidedOutdoor.climbed && numbers.imperial == WorkoutMeasurementEntry.usesImperial)
        #expect(GuidedWorkoutActivityBridge.snapshot(of: live, zone: nil, outdoor: numbers).outdoor == numbers)

        // They stand still while the run is paused, and a reading then moves nothing.
        store.moveGuidedRun { $0.pause(now: Date()) }
        store.worldLocation.deliver(Fixture.fix(900, 110, from: try #require(run.startedAt)))
        let paused = try #require(store.guidedRunState)
        #expect(store.guidedOutdoorNumbers(for: paused) == numbers)
        #expect(store.guidedOutdoorCard.shown == numbers, "the pause's own update carried them")
        store.abandonGuidedRun()
    }

    @Test func noNumbersIndoorsNorWithoutPreciseLocationNorPermission() throws {
        let indoors = Self.store()
        let inside = try Self.start(indoors, as: nil)
        try Self.walk(indoors, inside)
        #expect(indoors.guidedOutdoorNumbers(for: inside) == nil && indoors.guidedOutdoorCard.shown == nil)
        indoors.abandonGuidedRun()

        let coarse = Self.store(isPrecise: false)
        let run = try Self.start(coarse)
        try Self.walk(coarse, run)
        #expect(coarse.guidedOutdoorProgress == .notPrecise)
        #expect(coarse.guidedOutdoorNumbers(for: run) == nil && coarse.guidedOutdoorCard.shown == nil)
        coarse.abandonGuidedRun()

        let denied = Self.store()
        let outside = try Self.start(denied)
        try Self.walk(denied, outside)
        #expect(denied.guidedOutdoorNumbers(for: outside) != nil)
        denied.worldLocation.apply(status: .denied, accuracy: .fullAccuracy)
        #expect(denied.guidedOutdoorNumbers(for: outside) == nil, "no permission, no distance")
        denied.abandonGuidedRun()
    }

    @Test func theNumbersGoWhenADecoyOpensAndWhenItCloses() throws {
        let store = Self.store()
        let run = try Self.start(store)
        try Self.walk(store, run)
        #expect(store.guidedOutdoorCard.shown != nil)
        store.duressSessionActive = true
        let live = try #require(store.guidedRunState)
        #expect(store.guidedOutdoorNumbers(for: live) == nil && store.guidedOutdoorCard.shown == nil, "off the card at once")
        try Self.walk(store, run, steps: 11...14)
        #expect(store.guidedOutdoorNumbers(for: live) == nil && store.guidedOutdoorCard.shown == nil, "never measured partway")
        store.abandonGuidedRun()

        // A run started in the decoy is measured there, and leaves the card when the decoy closes.
        let inside = try Self.start(store)
        try Self.walk(store, inside)
        #expect(store.guidedOutdoorCard.shown != nil)
        store.duressSessionActive = false
        #expect(store.guidedOutdoorNumbers(for: inside) == nil && store.guidedOutdoorCard.shown == nil)
        store.abandonGuidedRun()
        store.duressSessionActive = false
    }

    @Test func theNumbersGoWithTheRun() throws {
        let store = Self.store()
        let run = try Self.start(store)
        try Self.walk(store, run)
        #expect(store.guidedOutdoorCard.shown != nil)
        store.abandonGuidedRun()
        #expect(store.guidedOutdoorNumbers(for: run) == nil && store.guidedOutdoorCard.shown == nil, "given up")

        let finished = try Self.start(store)
        try Self.walk(store, finished)
        store.guidedMarkSetDone()
        let done = try #require(store.guidedRunState)
        #expect(done.isDone && store.guidedOutdoorNumbers(for: done) == nil)
        #expect(store.guidedOutdoorNumbers(for: finished) == nil, "the trace went to the log")
        store.clearGuidedRun()
        #expect(store.guidedOutdoorCard.shown == nil)
    }

    @Test func aRunTheWatchCarriesHasNoNumbers() throws {
        let store = Self.store()
        var watched = Self.twoPartRun(store, started: Date().addingTimeInterval(-300))
        watched.authority = Run.Authority(carrierRaw: Run.CarrierToken.watch, epoch: 1, planRevision: 1)
        store.showWatchRun(watched)
        #expect(store.isGuidedRunOnWatch)
        try Self.walk(store, watched)
        #expect(store.guidedOutdoorNumbers(for: watched) == nil && store.guidedOutdoorCard.shown == nil)
        #expect(!store.guidedOutdoorRecorder.isRecording)

        // Nor would a run measured here, were it the watch's.
        let other = Self.store()
        let run = try Self.start(other)
        try Self.walk(other, run)
        var carried = try #require(other.guidedRunState)
        #expect(other.guidedOutdoorNumbers(for: carried) != nil)
        carried.authority = Run.Authority(carrierRaw: Run.CarrierToken.watch, epoch: 1, planRevision: 1)
        #expect(other.guidedOutdoorNumbers(for: carried) == nil)
        other.abandonGuidedRun()
    }

    // MARK: How readings are paced

    @Test func readingsRedrawTheCardAtMostEveryFifteenSeconds() throws {
        let clock = Clock()
        let store = Self.store(clock: clock)
        let run = try Self.start(store)
        #expect(store.guidedOutdoorCard.shown == nil && store.guidedOutdoorCard.readingPostedAt == nil)
        try Self.walk(store, run)
        let first = try #require(store.guidedOutdoorCard.shown)
        #expect(first.metres == 0 && store.guidedOutdoorCard.readingPostedAt == clock.now, "the first reading drew it")
        #expect(Self.isAbout(store.guidedOutdoorNumbers(for: run)?.metres, 200), "the rest waited")

        clock.now += 14
        try Self.walk(store, run, steps: 11...11)
        #expect(store.guidedOutdoorCard.shown == first)
        clock.now += 1
        try Self.walk(store, run, steps: 12...12)
        #expect(Self.isAbout(store.guidedOutdoorCard.shown?.metres, 240) && store.guidedOutdoorCard.readingPostedAt == clock.now)

        // A move of the run redraws at once, and is not a reading's redraw.
        let drawn = clock.now
        clock.now += 2
        try Self.walk(store, run, steps: 13...13)
        #expect(Self.isAbout(store.guidedOutdoorCard.shown?.metres, 240))
        store.moveGuidedRun { $0.pause(now: Date()) }
        #expect(Self.isAbout(store.guidedOutdoorCard.shown?.metres, 260) && store.guidedOutdoorCard.readingPostedAt == drawn)
        store.abandonGuidedRun()
    }

    // MARK: The Lock Screen buttons

    /// The intents read the run from its file, which never holds the numbers; their update asks the store.
    @Test func aLockScreenButtonKeepsTheNumbers() async throws {
        let directory = uniqueAppGroupDirectory()
        let store = Self.store(directory: directory)
        let file = GuidedWorkoutRunStateStore(directory: directory)
        let started = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 600).rounded())
        #expect(file.write(Self.twoPartRun(store, started: started)))
        store.reconcileGuidedRunFromAppGroup()
        let run = try #require(store.guidedRunState)
        try Self.walk(store, run)
        let numbers = try #require(store.guidedOutdoorNumbers(for: run))
        #expect(Self.isAbout(numbers.metres, 200))

        let memory = GuidedWorkoutCardMemory()
        #expect(memory.outdoor == nil)
        store.lendGuidedCardNumbers(to: memory)
        store.moveGuidedRun { $0.pause(now: Date()) }
        let outcome = await GuidedWorkoutIntentRunner.resume(directory: directory)
        guard case .applied = outcome else {
            Issue.record("the button did nothing: \(outcome)")
            return
        }
        // The simulator's own answer about location can arrive while the button is awaited; the test's stands.
        store.worldLocation.apply(status: .authorizedWhenInUse, accuracy: .fullAccuracy, observed: false)
        let resumed = try #require(file.read())
        #expect(!resumed.isPaused && store.guidedRunState?.isPaused == true, "the store has not looked yet")
        #expect(memory.outdoor?(resumed) == numbers, "the button's update carries them")
        #expect(GuidedWorkoutActivityBridge.snapshot(of: resumed, zone: nil, outdoor: memory.outdoor?(resumed)).outdoor == numbers)
        #expect(store.guidedOutdoorCard.shown == numbers)
        store.reconcileGuidedRunFromAppGroup()
        #expect(store.guidedRunState?.isPaused == false && memory.outdoor?(resumed) == numbers)

        // Nothing of them is in the run's file.
        for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
            let text = String(decoding: try Data(contentsOf: directory.appendingPathComponent(name)), as: UTF8.self)
            #expect(!text.contains("metres") && !text.contains("\"up\"") && !text.contains("\"outdoor\""), "\(name)")
        }

        // A button that moves the run off its measured part takes them off with the same update.
        var now = Date()
        for _ in 0..<4 where file.read()?.exerciseIndex == 0 {
            now += 5
            if file.read()?.phase == .resting {
                _ = await GuidedWorkoutIntentRunner.skipRest(directory: directory)
            } else {
                _ = await GuidedWorkoutIntentRunner.markSetDone(directory: directory, now: now)
            }
        }
        let lifting = try #require(file.read())
        #expect(lifting.exerciseIndex == 1 && !lifting.isDone)
        #expect(memory.outdoor?(lifting) == nil && store.guidedOutdoorCard.shown == nil)
        store.reconcileGuidedRunFromAppGroup()
        store.abandonGuidedRun()
    }
}
