// GuidedRestAlertTests.swift
// FernletTests
//
// Pins the workout card's alert at a rest's end (roadmap N118, 2027-01-01): when the keep-awake session is
// wanted and when it is let go, that a refused or failed session falls back to the banner, that the cue
// director's timer posts the card's alert only while covered and out of sight, that the banner stands
// behind the card as a backstop and is withdrawn once the card has alerted (never both), that "Start next
// set" and −15 s / +15 s move the moment, and that the card's new field is optional.
//
// What no test here can check is owed on a phone: that a locked iPhone really keeps running under the
// session, that the card vibrates or chimes (silent switch, a Focus), and that a session reading nothing
// still counts for iOS.

import ActivityKit
import Foundation
import Testing
import UserNotifications
import FernletDomainModel
import FernletUI
@testable import AppServices
@testable import Fernlet

/// A keep-awake session that records its claims and answers as the test says.
@MainActor
private final class FakeAwakeSource: RestAlertSessionSource {
    var isAvailable = true
    /// Whether a claim is granted.
    var grants = true
    /// When set, a claim waits here until ``land()``.
    var holdsStarts = false
    private(set) var claims: [WorkoutActivityType] = []
    private(set) var releases = 0
    private var onEnded: (@MainActor () -> Void)?
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func keepAwake(activity: WorkoutActivityType, onEnded: @escaping @MainActor () -> Void) async -> Bool {
        claims.append(activity)
        if holdsStarts {
            await withCheckedContinuation { waiting.append($0) }
        }
        guard grants else { return false }
        self.onEnded = onEnded
        return true
    }

    func stopKeepingAwake() {
        releases += 1
        onEnded = nil
    }

    /// Lets every waiting claim land.
    func land() {
        let landing = waiting
        waiting = []
        for continuation in landing { continuation.resume() }
    }

    /// The session stops by itself.
    func fail() {
        let ended = onEnded
        onEnded = nil
        ended?()
    }
}

/// Records what the cue director posted to the workout card and asked the notification center to hold.
@MainActor
private final class RestEndRecorder {
    var cards: [GuidedRestEndCard] = []
    var schedules: [[NotificationService.WorkoutCue]] = []
    var played: [FernletFeedbackEvent] = []
    var covers = true
    var isActive = false

    var feedback: FernletFeedback { FernletFeedback { [self] in played.append($0.event) } }
}

/// A number and a switch a test's closures may change.
@MainActor
private final class Tally {
    var count = 0
    var isOn = false
}

@MainActor
@Suite struct GuidedRestAlertTests {

    // MARK: Fixtures

    private nonisolated static let start = Date(timeIntervalSince1970: 3_000_000)
    private nonisolated static let sounds = FernletFeedbackPreferences(hapticsEnabled: true, soundsEnabled: true)
    private nonisolated static let hapticsOnly = FernletFeedbackPreferences(hapticsEnabled: true, soundsEnabled: false)
    private nonisolated static let bothOff = FernletFeedbackPreferences(hapticsEnabled: false, soundsEnabled: false)
    private nonisolated static let switchOn = WorkoutZonePreferences(liveHeartRate: true, zoneNudges: false, fullUseAgreed: false)

    private static func run(at origin: Date = GuidedRestAlertTests.start) -> GuidedWorkoutRunState {
        GuidedWorkoutRunState(
            sessionID: UUID(), committedDayKey: "2027-01-01", intensityRaw: "moderate", title: "Rest alerts",
            suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: "strength",
            exercises: [GuidedWorkoutRunState.Exercise(
                name: "Squat", sets: 3, reps: "8", roleRaw: "main", fromCatalog: true, restSeconds: 60, blockRaw: "lifting")],
            setStartedAt: origin
        )
    }

    /// The run resting after its first set, from `origin` for sixty seconds.
    private static func resting(at origin: Date = GuidedRestAlertTests.start) -> GuidedWorkoutRunState {
        var state = run(at: origin)
        state.markSetDone(now: origin)
        return state
    }

    private func director(
        _ source: FakeAwakeSource, cues: FernletFeedbackPreferences = GuidedRestAlertTests.sounds,
        switches: WorkoutZonePreferences = GuidedRestAlertTests.switchOn, sharing: Bool = true, cards: Bool = true,
        active: @escaping @MainActor () -> Bool = { true }, changed: @escaping @MainActor () -> Void = {}
    ) -> GuidedRestAlertDirector {
        GuidedRestAlertDirector(
            source: source, cuePreferences: { cues }, switches: { switches }, sharingAllowed: { sharing },
            cardsAllowed: { cards }, isAppActive: active, coverChanged: changed)
    }

    private func cueDirector(
        _ record: RestEndRecorder, clock: GuidedRunCueClock,
        preferences: FernletFeedbackPreferences = GuidedRestAlertTests.sounds
    ) -> GuidedRunCueDirector {
        GuidedRunCueDirector(
            feedback: record.feedback, preferences: { preferences }, isAppActive: { record.isActive },
            scheduleBackground: { cues, _ in record.schedules.append(cues) },
            now: { clock.now }, sleep: { try await clock.sleep($0) },
            restAlertCovers: { record.covers }, postRestEnd: { _, card in record.cards.append(card) })
    }

    // MARK: When the session is wanted

    /// Only a live run, with a cue switch on, Live Activities allowed, the heart-rate switch on, a Health
    /// store and workout sharing; sharing is asked only when everything else holds.
    @Test func sessionIsWantedOnlyByThePersonsLeave() {
        func wants(
            _ run: GuidedWorkoutRunState?, cues: Bool = true, cards: Bool = true, switchOn: Bool = true,
            available: Bool = true, sharing: Bool = true
        ) -> Bool {
            GuidedRestAlertPlan.wantsSession(
                run: run, cuesOn: cues, cardsAllowed: cards, switchOn: switchOn, sourceAvailable: available,
                sharingAllowed: { sharing })
        }
        let live = Self.run()
        #expect(wants(live))
        #expect(wants(Self.resting()))
        var paused = Self.resting()
        paused.pause(now: Self.start.addingTimeInterval(5))
        #expect(wants(paused), "a paused workout is still the workout")
        var done = live
        done.end(now: Self.start)
        #expect(!wants(nil) && !wants(done))
        #expect(!wants(live, cues: false) && !wants(live, cards: false) && !wants(live, switchOn: false))
        #expect(!wants(live, available: false) && !wants(live, sharing: false))

        let asked = Tally()
        _ = GuidedRestAlertPlan.wantsSession(
            run: live, cuesOn: true, cardsAllowed: true, switchOn: false, sourceAvailable: true,
            sharingAllowed: { asked.count += 1; return true })
        #expect(asked.count == 0, "the keychain-backed switches are read last")
    }

    // MARK: The director

    /// The claim is taken as a run starts, kept through its moves, and let go when the run goes away.
    @Test func claimLastsTheLengthOfTheWorkout() async {
        let source = FakeAwakeSource()
        let changes = Tally()
        let alerts = director(source, changed: { changes.count += 1 })
        alerts.runChanged(to: Self.run())
        await alerts.sessionStartSettled()
        #expect(alerts.isCovering && source.claims == [.traditionalStrengthTraining] && changes.count == 1)
        alerts.runChanged(to: Self.resting())
        await alerts.sessionStartSettled()
        #expect(source.claims.count == 1 && source.releases == 0, "one claim for the whole run")
        alerts.runChanged(to: nil)
        #expect(!alerts.isCovering && source.releases == 1 && changes.count == 2)
    }

    /// Without the person's leave, or with nothing to alert with, no claim is made at all.
    @Test func noClaimWithoutLeave() async {
        for (cues, switches, sharing, cards) in [
            (Self.bothOff, Self.switchOn, true, true),
            (Self.sounds, WorkoutZonePreferences.defaultSwitches, true, true),
            (Self.sounds, Self.switchOn, false, true),
            (Self.sounds, Self.switchOn, true, false),
        ] {
            let source = FakeAwakeSource()
            let alerts = director(source, cues: cues, switches: switches, sharing: sharing, cards: cards)
            alerts.runChanged(to: Self.run())
            await alerts.sessionStartSettled()
            #expect(!alerts.isCovering && source.claims.isEmpty)
        }
    }

    /// A claim is taken only with the app in front; the next change seen in front takes it.
    @Test func claimIsTakenOnlyInFront() async {
        let source = FakeAwakeSource()
        let front = Tally()
        let alerts = director(source, active: { front.isOn })
        let run = Self.run()
        alerts.runChanged(to: run)
        await alerts.sessionStartSettled()
        #expect(source.claims.isEmpty)
        front.isOn = true
        alerts.runChanged(to: run)
        await alerts.sessionStartSettled()
        #expect(alerts.isCovering)
    }

    /// A refused session, and one that fails, fall back to the banner and are not retried in that run;
    /// another run tries again.
    @Test func refusedOrFailedFallsBackForThatRun() async {
        let source = FakeAwakeSource()
        source.grants = false
        let alerts = director(source)
        let first = Self.run()
        alerts.runChanged(to: first)
        await alerts.sessionStartSettled()
        alerts.runChanged(to: first)
        await alerts.sessionStartSettled()
        #expect(!alerts.isCovering && source.claims.count == 1)

        source.grants = true
        let second = Self.run()
        alerts.runChanged(to: second)
        await alerts.sessionStartSettled()
        #expect(alerts.isCovering && source.claims.count == 2)
        source.fail()
        #expect(!alerts.isCovering)
        alerts.runChanged(to: second)
        await alerts.sessionStartSettled()
        #expect(!alerts.isCovering && source.claims.count == 2)
    }

    /// A run that ends while the claim is still being taken lets it go as it lands.
    @Test func aStopDuringTheStartLetsTheClaimGo() async {
        let source = FakeAwakeSource()
        source.holdsStarts = true
        let alerts = director(source)
        alerts.runChanged(to: Self.run())
        await Self.turns(until: { source.claims.count == 1 })
        alerts.runChanged(to: nil)
        source.land()
        await alerts.sessionStartSettled()
        #expect(!alerts.isCovering && source.releases == 1)
    }

    /// The memory wall: a start in flight does not pin the director, and the claim it lands is let go.
    @Test func aStartInFlightDoesNotPinTheDirector() async {
        let source = FakeAwakeSource()
        source.holdsStarts = true
        weak var released: GuidedRestAlertDirector?
        do {
            let alerts = director(source)
            released = alerts
            alerts.runChanged(to: Self.run())
            await Self.turns(until: { source.claims.count == 1 })
        }
        #expect(released == nil, "the waiting start must not hold the director")
        source.land()
        await Self.turns(until: { source.releases == 1 })
        #expect(source.releases == 1, "a claim that lands for nobody is let go")
    }

    // MARK: The cue director's rest end

    /// Covered and out of sight: the card alerts at the rest's end with the chime, and the banner, held
    /// four seconds behind as a backstop, is withdrawn. Never both.
    @Test func coveredRestEndAlertsOnTheCardAndWithdrawsTheBanner() async throws {
        let record = RestEndRecorder()
        let clock = GuidedRunCueClock(now: Self.start)
        let cues = cueDirector(record, clock: clock)
        let rest = Self.resting()
        let end = try #require(rest.restEndsAt)
        cues.runChanged(to: rest)
        await cues.backgroundSettled()
        #expect(record.schedules == [[NotificationService.WorkoutCue(
            kind: .restEnded, fireAt: end.addingTimeInterval(GuidedRunCuePlan.bannerBackstopSeconds))]])
        await clock.waitUntilWaitedOn()
        #expect(record.cards.isEmpty)
        clock.move(to: end)
        await cues.timedCuesSettled()
        await cues.backgroundSettled()
        #expect(record.cards == [.alert(sound: FernletSound.chime.fileName)])
        #expect(record.schedules.last == [], "the banner is withdrawn once the card has alerted")
        #expect(record.played.isEmpty, "nothing plays in the app while it is out of sight")
    }

    /// Haptics only: the alert carries the silent file. Both switches off: the card never alerts.
    @Test func alertSoundFollowsTheSwitches() async throws {
        for (preferences, expected) in [
            (Self.hapticsOnly, GuidedRestEndCard.alert(sound: GuidedRunCuePlan.silentNotificationSound)),
            (Self.bothOff, GuidedRestEndCard.wordsOnly),
        ] {
            let record = RestEndRecorder()
            let clock = GuidedRunCueClock(now: Self.start)
            let cues = cueDirector(record, clock: clock, preferences: preferences)
            let rest = Self.resting()
            cues.runChanged(to: rest)
            await clock.waitUntilWaitedOn()
            clock.move(to: try #require(rest.restEndsAt))
            await cues.timedCuesSettled()
            #expect(record.cards == [expected])
        }
    }

    /// Covered with the app in front: the in-app cue plays, the card only says so, and the backstop goes.
    @Test func inFrontTheAppCuesAndTheCardStaysQuiet() async throws {
        let record = RestEndRecorder()
        record.isActive = true
        let clock = GuidedRunCueClock(now: Self.start)
        let cues = cueDirector(record, clock: clock)
        let rest = Self.resting()
        cues.runChanged(to: rest)
        await clock.waitUntilWaitedOn()
        clock.move(to: try #require(rest.restEndsAt))
        await cues.timedCuesSettled()
        await cues.backgroundSettled()
        #expect(record.cards == [.wordsOnly] && record.played == [.restEnded])
        #expect(record.schedules.last == [])
    }

    /// Not covered: the banner is the cue, at the rest's end, exactly as before, and it is kept.
    @Test func uncoveredKeepsTheBannerAtTheRestsEnd() async throws {
        let record = RestEndRecorder()
        record.covers = false
        let clock = GuidedRunCueClock(now: Self.start)
        let cues = cueDirector(record, clock: clock)
        let rest = Self.resting()
        let end = try #require(rest.restEndsAt)
        cues.runChanged(to: rest)
        await clock.waitUntilWaitedOn()
        clock.move(to: end)
        await cues.timedCuesSettled()
        await cues.backgroundSettled()
        #expect(record.schedules == [[NotificationService.WorkoutCue(kind: .restEnded, fireAt: end)]])
        #expect(record.cards == [.wordsOnly])
    }

    /// A timer that wakes too late alerts nothing and leaves the backstop banner to do it.
    @Test func aLateTimerLeavesTheBackstop() async throws {
        let record = RestEndRecorder()
        let clock = GuidedRunCueClock(now: Self.start)
        let cues = cueDirector(record, clock: clock)
        let rest = Self.resting()
        let end = try #require(rest.restEndsAt)
        cues.runChanged(to: rest)
        await clock.waitUntilWaitedOn()
        clock.move(to: end.addingTimeInterval(GuidedRunCuePlan.lateTolerance + 1))
        await cues.timedCuesSettled()
        await cues.backgroundSettled()
        #expect(record.cards.isEmpty)
        #expect(record.schedules.last?.map(\.kind) == [.restEnded])
        #expect(GuidedRunCuePlan.bannerBackstopSeconds > GuidedRunCuePlan.lateTolerance)
    }

    /// "Start next set" cancels the alert; +15 s and −15 s move it, and the backstop with it.
    @Test func skipAndAdjustMoveTheAlert() async throws {
        let record = RestEndRecorder()
        let clock = GuidedRunCueClock(now: Self.start)
        let cues = cueDirector(record, clock: clock)
        var rest = Self.resting()
        let firstEnd = try #require(rest.restEndsAt)
        cues.runChanged(to: rest)
        await clock.waitUntilWaitedOn()

        let lengthened = rest.adjustRest(by: 15, now: Self.start.addingTimeInterval(10))
        #expect(lengthened)
        let longer = try #require(rest.restEndsAt)
        #expect(longer == firstEnd.addingTimeInterval(15))
        cues.runChanged(to: rest)
        #expect(cues.armedCues.map(\.fireAt) == [longer])
        await cues.backgroundSettled()
        #expect(record.schedules.last?.map(\.fireAt) == [longer.addingTimeInterval(GuidedRunCuePlan.bannerBackstopSeconds)])

        let shortened = rest.adjustRest(by: -15, now: Self.start.addingTimeInterval(20))
        #expect(shortened)
        cues.runChanged(to: rest)
        #expect(cues.armedCues.map(\.fireAt) == [firstEnd])
        await cues.backgroundSettled()
        #expect(record.schedules.last?.map(\.fireAt) == [firstEnd.addingTimeInterval(GuidedRunCuePlan.bannerBackstopSeconds)])

        let again = rest.adjustRest(by: 15, now: Self.start.addingTimeInterval(30))
        #expect(again)
        cues.runChanged(to: rest)
        await clock.waitUntilWaitedOn()
        clock.move(to: firstEnd)
        await clock.waitUntilWaitedOn()
        #expect(record.cards.isEmpty, "the old end no longer alerts")

        var skipped = rest
        skipped.skipRest(now: firstEnd.addingTimeInterval(5))
        cues.runChanged(to: skipped)
        #expect(cues.armedCues.isEmpty)
        clock.move(to: longer.addingTimeInterval(60))
        await cues.timedCuesSettled()
        await cues.backgroundSettled()
        #expect(record.cards.isEmpty && record.schedules.last == [])
    }

    /// When the session begins or ends mid-rest, the banner moves behind the card or back to the end.
    @Test func coverChangeMovesTheBanner() async throws {
        let record = RestEndRecorder()
        record.covers = false
        let cues = cueDirector(record, clock: GuidedRunCueClock(now: Self.start))
        let rest = Self.resting()
        let end = try #require(rest.restEndsAt)
        cues.runChanged(to: rest)
        record.covers = true
        cues.restEndCoverChanged()
        record.covers = false
        cues.restEndCoverChanged()
        await cues.backgroundSettled()
        #expect(record.schedules.map { $0.map(\.fireAt) } == [
            [end], [end.addingTimeInterval(GuidedRunCuePlan.bannerBackstopSeconds)], [end]])
    }

    // MARK: The card

    /// The posted snapshot says the rest is over only once its timer has run out, never while paused,
    /// and carries the zone it was given.
    @Test func snapshotSaysWhenTheRestIsOver() throws {
        let rest = Self.resting()
        let end = try #require(rest.restEndsAt)
        #expect(GuidedWorkoutActivityBridge.content(for: rest, zone: nil, at: end.addingTimeInterval(-1)).restIsOver == nil)
        #expect(GuidedWorkoutActivityBridge.content(for: rest, zone: nil, at: end).restIsOver == true)
        #expect(GuidedWorkoutActivityBridge.content(for: Self.run(), zone: nil, at: end).restIsOver == nil)
        var paused = rest
        paused.pause(now: end.addingTimeInterval(-10))
        #expect(GuidedWorkoutActivityBridge.content(for: paused, zone: nil, at: end.addingTimeInterval(60)).restIsOver == nil)
        #expect(rest.contentState.restIsOver == nil, "the run's own snapshot has no clock")
    }

    /// The new field is optional both ways: a payload from before it decodes, and a snapshot that does
    /// not set it writes no key, so an older widget reads what it always read.
    @Test func restIsOverIsOptionalInThePayload() throws {
        let rest = Self.resting()
        let plain = try JSONEncoder().encode(rest.contentState)
        let keys = try #require(JSONSerialization.jsonObject(with: plain) as? [String: Any])
        #expect(keys["restIsOver"] == nil)
        let decoded = try JSONDecoder().decode(WorkoutActivityAttributes.ContentState.self, from: plain)
        #expect(decoded.restIsOver == nil && decoded == rest.contentState)

        var over = rest.contentState
        over.restIsOver = true
        let again = try JSONDecoder().decode(
            WorkoutActivityAttributes.ContentState.self, from: try JSONEncoder().encode(over))
        #expect(again.restIsOver == true)
    }

    /// The alert says what the banner says, and a quiet post carries no alert.
    @Test func alertSaysWhatTheBannerSays() {
        let words = NotificationService.restEndedWords(addressing: .feminine)
        let banner = NotificationService.workoutCueContent(for: .restEnded, soundFileName: nil, addressing: .feminine)
        #expect(words.title == banner.title && words.body == banner.body && !words.title.isEmpty)
        #expect(GuidedRestAlertPlan.alert(for: .wordsOnly, addressing: .feminine) == nil)
        #expect(GuidedRestAlertPlan.alert(for: .alert(sound: FernletSound.chime.fileName), addressing: .feminine) != nil)
    }

    // MARK: The store

    /// The store tells the director about a run this iPhone carries and hands it none for a run the
    /// Apple Watch carries: never a session beside a watch-run workout.
    @Test func neverBesideAWatchRunWorkout() async {
        let directory = uniqueAppGroupDirectory()
        let store = makeTestStore(appGroupDirectory: directory)
        let source = FakeAwakeSource()
        let alerts = director(source)
        store.guidedRestAlerts = alerts
        let mine = Self.run(at: Date())
        #expect(GuidedWorkoutRunStateStore(directory: directory).write(mine))
        store.reconcileGuidedRunFromAppGroup()
        await alerts.sessionStartSettled()
        #expect(alerts.isCovering)

        var onWatch = mine
        onWatch.authority = GuidedWorkoutRunState.Authority(
            carrierRaw: GuidedWorkoutRunState.CarrierToken.watch, epoch: 1, planRevision: 0)
        store.showWatchRun(onWatch)
        #expect(!alerts.isCovering && source.releases == 1)
        store.clearGuidedRun()
    }

    // MARK: Helpers

    /// Lets other tasks run until `done` holds. Bounded, so a condition that never holds fails the test
    /// that checks it instead of hanging.
    private static func turns(until done: @MainActor () -> Bool) async {
        for _ in 0 ..< 100_000 {
            if done() { return }
            await Task.yield()
        }
    }
}
