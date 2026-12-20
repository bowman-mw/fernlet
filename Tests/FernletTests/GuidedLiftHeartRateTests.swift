// GuidedLiftHeartRateTests.swift
// FernletTests
//
// Easing off while lifting (watch plan step 5, A), through the director and the store: one quiet session for lifts
// and cardio, the card's answers, and the marks a finished workout leaves on this iPhone only.

import Foundation
import Testing
import FernletDomainModel
import FernletPersistence
import FernletUI
import HealthKitGateway
@testable import Fernlet

@MainActor
private final class FakeLiftSource: LiveHeartRateSource {
    var isAvailable = true
    private(set) var started: [WorkoutActivityType] = []
    private(set) var stops = 0

    func requestReadAccess() async -> Bool { true }
    func start(activity: WorkoutActivityType, onReading: @escaping @MainActor (Int) -> Void, onEnded: @escaping @MainActor () -> Void) async -> Bool {
        started.append(activity)
        return true
    }
    func stop() { stops += 1 }
    func retireRecoveredSession() async {}
}

/// A director over a fake sensor, its own clock, and what it told the store. The maximum is 180.
@MainActor
private final class Rig {
    let source = FakeLiftSource()
    var now = Date()
    var sharing = true
    var switchOn = true
    /// Whether the person agreed to lifts being read and results kept.
    var agreed = true
    var decoy = false
    private(set) var published = 0
    private(set) var evidence: [CardioHeartRateEvidence] = []
    private(set) var noted: [[String]] = []
    private(set) var cues = 0
    weak var store: FernletStore?

    /// Holds the rig on purpose: a store keeps its director, and a test may drop the rig first. The two stay
    /// for the rest of the test run.
    lazy var director = GuidedZoneDirector(
        source: source,
        switches: { [self] in WorkoutZonePreferences(liveHeartRate: switchOn, zoneNudges: true, fullUseAgreed: agreed) },
        sharingAllowed: { [self] in sharing },
        zones: { HeartRateZones(age: 40) },
        feedback: FernletFeedback { [self] _ in cues += 1 },
        announcer: FernletAnnouncer { [self] _ in cues += 1 },
        cuePreferences: { FernletFeedbackPreferences(hapticsEnabled: true, soundsEnabled: true) },
        isAppActive: { true },
        clock: { [self] in now },
        recordEvidence: { [self] in evidence.append($0) },
        isDecoy: { [self] in decoy || store?.duressSessionActive == true },
        noteHotLifts: { [self] lifts in
            noted.append(lifts)
            store?.editGuidedRun { $0.noteHotLifts(lifts) }
        },
        publish: { [self] in published += 1 }
    )

    /// A reading a second for `seconds`.
    func hold(_ bpm: Int, seconds: Int) {
        for _ in 0...seconds {
            director.receive(bpm: bpm)
            now += 1
        }
    }
}

@MainActor
@Suite(.serialized) struct GuidedLiftHeartRateTests {
    private typealias Run = GuidedWorkoutRunState

    private func lift(_ name: String = "Squat", sets: Int = 3) -> Run.Exercise {
        var tracking = Run.Tracking(targetReps: 8, askReasonOnOverride: false, easierSession: false, compoundsBefore: 0)
        tracking.selected = 135
        tracking.suggested = 135
        tracking.step = 5
        tracking.unitRaw = "lb"
        return Run.Exercise(name: name, sets: sets, reps: "8", roleRaw: "main", fromCatalog: true, restSeconds: 60, tracking: tracking)
    }

    private func cardio(_ pace: String = "steady") -> Run.Exercise {
        Run.Exercise(name: "Bike", sets: 1, reps: "", roleRaw: "main", fromCatalog: false, restSeconds: 0, holdSeconds: 600, blockRaw: "cardio",
                     segment: Run.Segment(paceRaw: pace, round: nil, rounds: nil, descriptor: "Bike - 10 min"))
    }

    private func run(_ steps: [Run.Exercise], day: String = "2026-12-19", kind: String = "strength", at date: Date = Date()) -> Run {
        Run(sessionID: UUID(), committedDayKey: day, intensityRaw: "moderate", title: "Full Body A", suggestionExercisesText: "",
            suggestionNotes: "", sessionKindRaw: kind, exercises: steps, setStartedAt: date)
    }

    // MARK: The session

    @Test func liftingIsReadAndNothingOfItIsShown() async {
        let rig = Rig()
        rig.director.runChanged(to: run([lift()]))
        await rig.director.sessionStartSettled()
        #expect(rig.source.started == [.traditionalStrengthTraining])
        rig.hold(190, seconds: 60)
        #expect(rig.director.reading == nil && rig.published == 0 && rig.cues == 0)
        rig.director.runChanged(to: nil)
        #expect(rig.evidence.isEmpty, "never the maximum heart rate")
        #expect(rig.source.stops == 1)
    }

    @Test func oneSessionGoesThroughLiftsAndCardio() async {
        let rig = Rig()
        var run = run([cardio(), lift(), cardio("hard")])
        rig.director.runChanged(to: run)
        await rig.director.sessionStartSettled()
        rig.hold(120, seconds: 5)
        #expect(rig.director.reading?.bpm == 120)
        let published = rig.published

        run.exerciseIndex = 1
        rig.director.runChanged(to: run)
        #expect(rig.director.reading == nil && rig.director.isSessionRunning)
        rig.hold(190, seconds: 40)
        #expect(rig.director.reading == nil && rig.published == published)

        run.exerciseIndex = 2
        rig.director.runChanged(to: run)
        rig.hold(150, seconds: 2)
        #expect(rig.director.reading?.bpm == 150)
        #expect(rig.source.started.count == 1 && rig.source.stops == 0)
        #expect(rig.evidence.isEmpty, "the 190 was lifting")
    }

    /// Someone who turned the switch on before it read lifts, and has not said yes: cardio is read and shown as it
    /// was, a lift is not read, and nothing is kept. Their yes starts the lift they are on.
    @Test func withoutTheNewYesItWorksAsBefore() async {
        let rig = Rig()
        rig.agreed = false
        var run = run([cardio(), lift()])
        rig.director.runChanged(to: run)
        await rig.director.sessionStartSettled()
        rig.hold(190, seconds: 60)
        #expect(rig.director.reading?.bpm == 190, "cardio is shown as before")

        run.exerciseIndex = 1
        rig.director.runChanged(to: run)
        await rig.director.sessionStartSettled()
        #expect(rig.evidence.isEmpty, "a held 190 is not kept")
        #expect(!rig.director.isSessionRunning && rig.source.stops == 1)
        #expect(!rig.director.mayKeepHeartRate && rig.director.heartRateShown(inRun: run.sessionID) == nil)

        rig.agreed = true
        rig.director.switchesChanged()
        await rig.director.sessionStartSettled()
        #expect(rig.director.isSessionRunning && rig.source.started.count == 2)
        #expect(rig.director.mayKeepHeartRate)
    }

    @Test func cardioIsNotMarkedWithoutTheNewYes() async {
        let cache = InMemoryDeviceHealthResidueStore()
        let store = makeTestStore(deviceHealthResidueStore: cache, healthKitService: HealthCopies())
        let rig = Rig()
        rig.agreed = false
        let state = run([cardio()], day: store.todayKey, kind: "cardio")
        rig.director.runChanged(to: state)
        await rig.director.sessionStartSettled()
        rig.hold(150, seconds: 300)
        store.guidedZones = rig.director
        let workout = Workout(name: "Bike", type: .cardio, exercises: "", rpe: nil, notes: "", duration: 10, intensity: .moderate)
        #expect(!store.markingHeartRate(workout, from: state).carriesHeartRateMark)
    }

    /// The question is asked only where it would do anything, and an answer ends it.
    @Test func theQuestionIsAskedOnceWhereItWouldDoAnything() throws {
        for answer in [true, false] {
            let defaults = try #require(UserDefaults(suiteName: "fernlet.tests.heartRateQuestion.\(UUID().uuidString)"))
            let health = HealthCopies()
            let store = makeTestStore(healthKitService: health)
            #expect(!store.asksAboutHeartRateUse(defaults: defaults), "the switch is off")
            defaults.set(true, forKey: WorkoutZonePreferences.liveHeartRateKey)
            #expect(store.asksAboutHeartRateUse(defaults: defaults))
            health.sharing = false
            #expect(!store.asksAboutHeartRateUse(defaults: defaults), "nothing is read without sharing")
            health.sharing = true
            store.duressSessionActive = true
            #expect(!store.asksAboutHeartRateUse(defaults: defaults), "never in a decoy")
            store.answerHeartRateUse(answer, defaults: defaults)
            store.duressSessionActive = false
            #expect(store.asksAboutHeartRateUse(defaults: defaults), "a decoy cannot answer it")
            store.answerHeartRateUse(answer, defaults: defaults)
            #expect(!store.asksAboutHeartRateUse(defaults: defaults))
            #expect(WorkoutZonePreferences.current(in: defaults).usesHeartRateFully == answer)
            #expect(WorkoutZonePreferences.current(in: defaults).liveHeartRate, "the switch stays on either way")
        }
    }

    @Test func noLiftIsReadWithoutLeaveOrInADecoy() async {
        for block in 0..<3 {
            let rig = Rig()
            switch block {
            case 0: rig.switchOn = false
            case 1: rig.sharing = false
            default: rig.decoy = true
            }
            rig.director.runChanged(to: run([lift()]))
            await rig.director.sessionStartSettled()
            #expect(rig.source.started.isEmpty, "case \(block)")
        }
        #expect(GuidedZonePlan.sessionActivity(for: run([lift(), cardio()])) != .mixedCardio)
    }

    // MARK: The card

    /// A store mid-workout whose heart rate stayed high in two sets of squats, resting.
    private func restingStore(cache: InMemoryDeviceHealthResidueStore? = nil, sets: Int = 3) async throws -> (store: FernletStore, rig: Rig) {
        let directory = uniqueAppGroupDirectory()
        let store = makeTestStore(appGroupDirectory: directory, deviceHealthResidueStore: cache ?? InMemoryDeviceHealthResidueStore(),
                                  healthKitService: HealthCopies())
        let rig = Rig()
        rig.store = store
        store.guidedZones = rig.director
        #expect(GuidedWorkoutRunStateStore(directory: directory).write(run([lift(sets: sets), lift("Row", sets: 1)], day: store.todayKey)))
        store.reconcileGuidedRunFromAppGroup()
        await rig.director.sessionStartSettled()
        rig.hold(170, seconds: 35)
        store.guidedMarkSetDone()
        store.guidedSkipRest()
        #expect(store.guidedRunState?.easing == nil, "one sign says nothing")
        rig.hold(170, seconds: 35)
        store.guidedMarkSetDone()
        return (store, rig)
    }

    @Test func theCardComesInTheRestAfterTheSecondSign() async throws {
        let (store, _) = try await restingStore()
        let run = try #require(store.guidedRunState)
        #expect(store.offersEasing(in: run) && run.easing?.hotLifts == ["Squat"])
        store.duressSessionActive = true
        #expect(!store.offersEasing(in: run), "never in a decoy")
    }

    @Test func eachAnswerEndsTheOffer() async throws {
        let (longer, _) = try await restingStore()
        let end = try #require(longer.guidedRunState?.restEndsAt)
        #expect(longer.guidedEaseWithMoreRest())
        let moved = try #require(longer.guidedRunState?.restEndsAt)
        #expect(abs(moved.timeIntervalSince(end) - 60) < 1)
        #expect(longer.guidedRunState?.offersEasing == false)

        let (lighter, _) = try await restingStore()
        let run = try #require(lighter.guidedRunState)
        let weight = try #require(GuidedEasing.lighterWeight(in: run, fineStep: nil))
        #expect(weight == 130)
        lighter.guidedEaseWithLess(weight, asPicked: false)
        #expect(lighter.guidedRunState?.currentExercise?.tracking?.selected == 130)
        #expect(lighter.guidedRunState?.offersEasing == false)

        let (neither, _) = try await restingStore()
        let before = neither.guidedRunState
        neither.guidedEaseNotNow()
        #expect(neither.guidedRunState?.offersEasing == false)
        #expect(neither.guidedRunState?.restEndsAt == before?.restEndsAt)
        #expect(neither.guidedRunState?.currentExercise?.tracking?.selected == 135)
    }

    // MARK: The log

    /// Finishes the run in `store`.
    private func finish(_ store: FernletStore) {
        for _ in 0..<12 where store.guidedRunState?.isDone == false {
            store.guidedRunState?.isResting == true ? store.guidedSkipRest() : store.guidedMarkSetDone()
        }
    }

    @Test func aHotLiftIsMarkedInTheLogAndKeptOnThisDevice() async throws {
        let cache = InMemoryDeviceHealthResidueStore()
        let (store, _) = try await restingStore(cache: cache)
        finish(store)
        let logged = try #require(store.day.workouts.first)
        #expect(logged.hotLiftNames == ["Squat"], "not the row")
        #expect(cache.residue(for: store.todayKey)?.hotLifts == [logged.id.uuidString: ["Squat"]])
    }

    @Test func nothingIsMarkedOnceSharingStopsOrInADecoy() async throws {
        for decoy in [false, true] {
            let cache = InMemoryDeviceHealthResidueStore()
            let (store, rig) = try await restingStore(cache: cache)
            if decoy { store.duressSessionActive = true } else { rig.sharing = false }
            finish(store)
            #expect(store.day.workouts.allSatisfy { !$0.carriesHeartRateMark }, "decoy \(decoy)")
            #expect(cache.residue(for: store.todayKey) == nil)
        }
    }

    @Test func anEditKeepsTheMarksAndADeletedWorkoutTakesThemAlong() async throws {
        let cache = InMemoryDeviceHealthResidueStore()
        let (store, _) = try await restingStore(cache: cache)
        finish(store)
        var edited = try #require(store.day.workouts.first)
        let id = edited.id
        edited.notes = "Felt fine"
        edited = edited.markingHeartRate(hotLifts: ["Row"], aboveTarget: true)
        #expect(store.updateWorkout(edited, date: store.todayKey))
        let row = try #require(store.day.workouts.first { $0.id == id })
        #expect(row.notes == "Felt fine" && row.hotLiftNames == ["Squat"] && row.cardioAboveTarget == nil)

        #expect(store.removeWorkout(id: id, date: store.todayKey))
        #expect(cache.residue(for: store.todayKey) == nil)
    }

    @Test func cardioAboveItsTargetIsMarkedAndKeptOnThisDevice() async throws {
        let cache = InMemoryDeviceHealthResidueStore()
        let cases: [(bpm: Int, above: Bool?)] = [(150, true), (120, nil)]
        for (bpm, above) in cases {
            let store = makeTestStore(appGroupDirectory: uniqueAppGroupDirectory(), deviceHealthResidueStore: cache, healthKitService: HealthCopies())
            let rig = Rig()
            rig.store = store
            let state = run([cardio()], day: store.todayKey, kind: "cardio")
            rig.director.runChanged(to: state)
            await rig.director.sessionStartSettled()
            rig.hold(bpm, seconds: 300)
            store.guidedZones = rig.director
            let workout = Workout(name: "Bike", type: .cardio, exercises: "", rpe: nil, notes: "", duration: 10, intensity: .moderate)
            #expect(store.markingHeartRate(workout, from: state).cardioAboveTarget == above)
            #expect(store.markingHeartRate(workout, from: run([cardio()])).cardioAboveTarget == nil, "another run's")
            rig.director.forgetCurrentPart()
            #expect(store.markingHeartRate(workout, from: state).cardioAboveTarget == nil, "forgotten by the wipe")
        }
    }

    @Test func aMixedWorkoutIsNeverMarkedAsCardio() async {
        let store = makeTestStore(healthKitService: HealthCopies())
        let rig = Rig()
        let state = run([cardio(), lift()], day: store.todayKey)
        rig.director.runChanged(to: state)
        await rig.director.sessionStartSettled()
        rig.hold(150, seconds: 300)
        store.guidedZones = rig.director
        let workout = Workout(name: "Both", type: .fullBody, exercises: "", rpe: nil, notes: "", duration: 10, intensity: .moderate)
        #expect(store.markingHeartRate(workout, from: state).cardioAboveTarget == nil)
    }

    /// Both log paths leave the marks through the same step.
    @Test func bothLogPathsMarkTheWorkout() throws {
        for path in ["App/Fernlet/FernletStore.swift", "App/Fernlet/PlannedWorkoutRun.swift"] {
            let source = try RepoRoot.source(path)
            #expect(source.contains("markingHeartRate(") && source.contains("keepHeartRateMarks(of: workout, date: dayKey)"), "\(path)")
        }
    }
}
