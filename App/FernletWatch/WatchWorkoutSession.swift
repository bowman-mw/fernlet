import Foundation
import FernletDomainModel
import HealthKit
import Observation
import os

/// The Apple Health workout session on the watch (the watch plan, step 8): the one file of the watch app that speaks
/// HealthKit (`WatchBoundaryTests`), and the one exception `HealthKitWriteGateTests` makes outside the gateway.
///
/// **Why it runs.** A running session keeps Fernlet in front when the wrist goes down, so the taps on the wrist and a
/// timed step moving on keep working with the screen off. ``WatchSessionRules`` says when: a workout under way on this
/// watch, while the iPhone copies workouts to Apple Health.
///
/// **Never a workout in Apple Health from here.** Every end ends the session and DISCARDS its builder's workout. The
/// iPhone saves the one workout, from the run the watch sends (`theWatchRunsOneSessionAndWritesNothing`). The only
/// type it asks to share is the workout type, which a session needs; the data source collects heart rate and
/// nothing else, and that only when the iPhone says the person allows it. Apple Health keeps the readings the watch's
/// sensor recorded, as for any workout app.
///
/// **Heart rate stays here.** The latest reading is held in memory while the session runs and handed to the keeper,
/// whose rules keep only a summary that leaves with the finished workout (watch plan step 9). The session is mirrored to
/// the iPhone, which reads the same session through Apple Health.
///
/// **Asked at the first Start** (owner, 2026-12-20): Apple's own sheet, in the two sentences the owner approved the same
/// day (the watch's `Info.plist` and `InfoPlist.xcstrings`). A build without them never asks, since Apple Health refuses
/// an app that has none; without a session the watch works as before: a step whose time ran out while the wrist was
/// down moves on when it comes up.
///
/// HealthKit calls the delegates on its own queue, so they are `nonisolated` and hop to the main actor.
///
/// Observable for its reading alone, so the cardio screen's heart-rate line follows it.
@Observable
final class WatchWorkoutSession: NSObject {
    /// The latest heart-rate reading, whole beats per minute. In memory only, and gone when the session ends.
    private(set) var reading: WatchHeartRateReading?
    /// Told each reading as it is kept (`WatchRunKeeper`, for the heart-rate rules of the workout under way).
    @ObservationIgnored var onReading: ((WatchHeartRateReading) -> Void)?
    /// Made on first use, so a watch that never runs a session never touches Apple Health.
    @ObservationIgnored private lazy var healthStore = HKHealthStore()
    /// The running session, if any.
    @ObservationIgnored private var session: HKWorkoutSession?
    /// Its live builder, whose workout is always discarded.
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    /// The run the session (running or starting) belongs to.
    @ObservationIgnored private var runID: UUID?
    /// Whether the session reads heart rate.
    @ObservationIgnored private var readsHeartRate = false
    /// Bumped by every end, so a start that lands after one knows it is no longer wanted.
    @ObservationIgnored private var generation = 0
    /// The run whose session Apple Health refused or that failed: not tried again for that run.
    @ObservationIgnored private var refusedRunID: UUID?
    /// A session left running by an earlier launch has been looked for.
    @ObservationIgnored private var recoveryChecked = false
    private static let log = Logger(subsystem: "MBO.Fernlet", category: "watch-session")
    /// The two sentences Apple Health shows when it asks. Apple Health refuses an app that has none.
    private static let usageKeys = ["NSHealthShareUsageDescription", "NSHealthUpdateUsageDescription"]

    /// Whether this watch can run a session at all: Apple Health is here, and the app carries its permission sentences.
    static var canRun: Bool {
        HKHealthStore.isHealthDataAvailable() && usageKeys.allSatisfy { Bundle.main.object(forInfoDictionaryKey: $0) != nil }
    }

    /// Runs the session `wanted` calls for, ending any other first; nil ends it. Called after every change of the run.
    func follow(_ wanted: WatchSessionRules.Wanted?) {
        guard let wanted, Self.canRun, wanted.sessionID != refusedRunID else {
            end()
            return
        }
        guard runID == wanted.sessionID else {
            end()
            begin(wanted)
            return
        }
        if readsHeartRate != wanted.readsHeartRate { collectHeartRate(wanted.readsHeartRate) }
    }

    /// The latest reading if it is fresh (``WatchHeartRateReading/freshSeconds``), else nil.
    func freshReading(at now: Date) -> WatchHeartRateReading? {
        guard let reading, reading.isFresh(at: now) else { return nil }
        return reading
    }

    /// Ends the session and discards its workout. Safe to call with nothing running.
    func end() {
        generation += 1
        runID = nil
        if reading != nil { reading = nil }
        guard let session else { return }
        let ending = builder
        self.session = nil
        builder = nil
        session.end()
        // Never a workout in Apple Health from the watch: the iPhone saves the one workout.
        ending?.discardWorkout()
    }

    // MARK: Starting

    /// Asks Apple Health (its own sheet, shown only for what was never answered), then opens the session.
    private func begin(_ wanted: WatchSessionRules.Wanted) {
        runID = wanted.sessionID
        readsHeartRate = wanted.readsHeartRate
        let ticket = generation
        Task { [weak self] in
            guard let self else { return }
            await self.retireRecoveredSession()
            let allowed = await self.authorize(readingHeartRate: wanted.readsHeartRate)
            guard ticket == self.generation else { return }
            guard allowed else { return self.refuse("refused") }
            self.open(wanted)
        }
    }

    /// Makes the session and its builder and starts both. The builder collects heart rate alone, or nothing.
    private func open(_ wanted: WatchSessionRules.Wanted) {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = wanted.activity == .cardio ? .mixedCardio : .traditionalStrengthTraining
        configuration.locationType = .unknown
        let made: HKWorkoutSession
        do {
            made = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
        } catch {
            return refuse("notMade")
        }
        let liveBuilder = made.associatedWorkoutBuilder()
        liveBuilder.dataSource = Self.dataSource(healthStore: healthStore, configuration: configuration,
                                                 readsHeartRate: wanted.readsHeartRate)
        made.delegate = self
        liveBuilder.delegate = self
        session = made
        builder = liveBuilder
        let now = Date()
        let ticket = generation
        made.prepare()
        made.startActivity(with: now)
        liveBuilder.beginCollection(withStart: now) { [weak self] began, _ in
            guard !began else { return }
            Task { @MainActor [weak self] in
                guard let self, ticket == self.generation else { return }
                self.refuse("notCollecting")
            }
        }
    }

    /// Apple Health said no, or the session stopped by itself: end it, and leave this run without one.
    private func refuse(_ why: String) {
        Self.log.info("the workout session did not run: \(why, privacy: .public)")
        refusedRunID = runID
        end()
    }

    /// Asks to share the workout type, which a session needs, and to read heart rate when it will. True when
    /// workouts may be shared; Apple Health never says whether reading was allowed.
    private func authorize(readingHeartRate: Bool) async -> Bool {
        let workouts = HKObjectType.workoutType()
        let read: Set<HKObjectType> = readingHeartRate ? [HKQuantityType(.heartRate)] : []
        do {
            try await healthStore.requestAuthorization(toShare: [workouts], read: read)
        } catch {
            return false
        }
        return healthStore.authorizationStatus(for: workouts) == .sharingAuthorized
    }

    /// Turns reading heart rate on or off in the session under way; on asks Apple Health first.
    private func collectHeartRate(_ on: Bool) {
        readsHeartRate = on
        let heartRate = HKQuantityType(.heartRate)
        guard on else {
            builder?.dataSource?.disableCollection(for: heartRate)
            reading = nil
            return
        }
        let ticket = generation
        Task { [weak self] in
            guard let self, await self.authorize(readingHeartRate: true), ticket == self.generation, self.readsHeartRate else { return }
            self.builder?.dataSource?.enableCollection(for: heartRate, predicate: nil)
        }
    }

    /// Ends and discards a session an earlier launch left running, once per launch, so no second one runs beside ours.
    private func retireRecoveredSession() async {
        guard !recoveryChecked else { return }
        recoveryChecked = true
        let store = healthStore
        let recovered: HKWorkoutSession? = await withCheckedContinuation { continuation in
            store.recoverActiveWorkoutSession { found, _ in continuation.resume(returning: found) }
        }
        guard let recovered else { return }
        recovered.end()
        // Never a workout in Apple Health from the watch, from a session left behind either.
        recovered.associatedWorkoutBuilder().discardWorkout()
    }

    /// A data source that collects heart rate when `readsHeartRate`, and nothing else ever.
    private static func dataSource(
        healthStore: HKHealthStore,
        configuration: HKWorkoutConfiguration,
        readsHeartRate: Bool
    ) -> HKLiveWorkoutDataSource {
        let source = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
        // R2: bounded by the data source's own default type set.
        for type in source.typesToCollect {
            source.disableCollection(for: type)
        }
        if readsHeartRate { source.enableCollection(for: HKQuantityType(.heartRate), predicate: nil) }
        return source
    }

    // MARK: From HealthKit, on the main actor

    /// A reading arrived: kept while the session reads heart rate.
    private func deliver(_ bpm: Int) {
        guard session != nil, readsHeartRate, HeartRateZones.plausibleBPM.contains(bpm) else { return }
        let kept = WatchHeartRateReading(bpm: bpm, at: Date())
        reading = kept
        onReading?(kept)
    }

    /// The session is ready: mirror it to the iPhone. The iPhone may not be there; the run goes on either way.
    private func mirror(_ mirrored: HKWorkoutSession) {
        guard mirrored === session else { return }
        Task {
            do {
                try await mirrored.startMirroringToCompanionDevice()
            } catch {
                Self.log.info("the workout session is not mirrored to the iPhone")
            }
        }
    }

    /// The session stopped by itself.
    private func failed(_ failing: HKWorkoutSession) {
        guard failing === session else { return }
        refuse("failed")
    }
}

extension WatchWorkoutSession: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        guard toState == .prepared else { return }
        Task { @MainActor [weak self] in self?.mirror(workoutSession) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor [weak self] in self?.failed(workoutSession) }
    }
}

extension WatchWorkoutSession: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let heartRate = HKQuantityType(.heartRate)
        guard collectedTypes.contains(heartRate),
              let quantity = workoutBuilder.statistics(for: heartRate)?.mostRecentQuantity() else { return }
        let value = quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        guard value.isFinite, abs(value) < 1_000 else { return }
        let bpm = Int(value.rounded())
        Task { @MainActor [weak self] in self?.deliver(bpm) }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {
        // Pauses and laps carry nothing the watch reads.
    }
}
