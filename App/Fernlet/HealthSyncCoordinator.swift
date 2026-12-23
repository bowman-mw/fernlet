import Foundation
import HealthKit
import FernletDomainModel
import HealthKitGateway

/// The state the health sync flow needs from the app store.
///
/// Refines `WorkoutSyncContext` so the same host can back the owned `WorkoutHealthKitSync`.
/// Mirrors the `WorkoutHealthKitSync`/`WorkoutSyncContext` pattern so ``HealthSyncCoordinator``
/// depends on this seam rather than the concrete ``FernletStore`` (plan §5d), which is its only
/// production conformer.
@MainActor
protocol HealthSyncContext: WorkoutSyncContext {
    var day: FernletDay { get set }
    func scheduleSnapshotSave()
}

/// HealthKit ingestion: daily-context merge + HealthKit-derived sleep + workout
/// import / backfill / observe, extracted from ``FernletStore`` (plan §5d).
///
/// Owns the `HealthKitServicing` dependency and the lazily-built `WorkoutHealthKitSync` pipeline,
/// keeping HealthKit off the store/core path. The host is held `unowned` through the
/// ``HealthSyncContext`` seam — the store owns this coordinator, so the coordinator can never
/// outlive it. @MainActor: it mutates `host.day` and schedules snapshot saves on the store's
/// main-actor state; the workout sync legs are async and best-effort (an unauthorized or failed
/// HealthKit call degrades to a no-op rather than surfacing an error).
@MainActor
final class HealthSyncCoordinator {
    private unowned let host: any HealthSyncContext

    /// The gateway this coordinator was given, or `nil` when its host was built headless.
    ///
    /// A `var` since P10 item 4 so ``attachHealthKitServiceIfMissing(_:)`` can fill it in — see
    /// that method for the cold-background-wake hazard it closes.
    private var providedHealthKitService: (any HealthKitServicing)?

    /// Whether ``workoutHealthKitSync``'s `lazy` initializer has run.
    ///
    /// Set by ``makeWorkoutHealthKitSync()``, which is the initializer, so it cannot drift from it.
    /// It is what makes a late attach REFUSABLE: once the sync exists it holds its gateway for
    /// good, and attaching after that would change this coordinator's answer while the live sync
    /// kept the old one.
    private var didBuildWorkoutHealthKitSync = false

    private lazy var workoutHealthKitSync = makeWorkoutHealthKitSync()

    init(host: any HealthSyncContext, healthKitService: (any HealthKitServicing)?) {
        self.host = host
        self.providedHealthKitService = healthKitService
    }

    /// Whether a workout logged now would be copied to Apple Health: Fernlet's own switch and Apple's permission,
    /// the two ``WorkoutHealthKitSync/saveIfAuthorized(_:date:)`` asks. The watch words its last screen by it.
    var copiesWorkouts: Bool {
        guard let service = providedHealthKitService, service.isWriteSharingEnabled(for: .workoutLogging) else { return false }
        return WorkoutHealthKitSync.isWorkoutLoggingAuthorized(service.currentAuthorizationSnapshot())
    }

    /// Builds the workout sync over the injected gateway, or over one of its own.
    ///
    /// The body of ``workoutHealthKitSync``'s `lazy` initializer, spelled as a method only so it
    /// can record that it ran. The `?? HealthKitService()` fallback is the one
    /// `HealthKitLifecycleBoundaryTests` inventories for this file, and it is still not built when
    /// a service was injected.
    ///
    /// - Returns: The sync pipeline.
    private func makeWorkoutHealthKitSync() -> WorkoutHealthKitSync {
        didBuildWorkoutHealthKitSync = true
        return WorkoutHealthKitSync(
            context: host,
            service: providedHealthKitService ?? HealthKitService()
        )
    }

    /// Attaches a gateway to a coordinator that was built without one.
    ///
    /// See `FernletStore.attachHealthKitServiceIfMissing(_:)` for the process-wide store cache this
    /// exists for. Refuses in two cases, both of which would otherwise be silent half-attaches: a
    /// gateway is already held, or the workout sync has already been built without one (it holds
    /// its own gateway from then on, observation query included).
    ///
    /// - Parameter service: The gateway to attach.
    /// - Returns: Whether it was attached.
    @discardableResult
    func attachHealthKitServiceIfMissing(_ service: any HealthKitServicing) -> Bool {
        guard providedHealthKitService == nil, !didBuildWorkoutHealthKitSync else { return false }
        providedHealthKitService = service
        return true
    }

    /// Merges a fresh `HealthDailyContext` into today's record and persists only when health values
    /// changed. `syncedAt` alone is volatile refresh metadata: it never dirties the snapshot.
    func updateHealthContext(_ context: HealthDailyContext) {
        let contextChanged = applyHealthContext(context)
        let sleepChanged = context.body?.sleepHours.map(applyHealthSleepHours) ?? false
        guard contextChanged || sleepChanged else { return }
        host.scheduleSnapshotSave()
    }

    private func applyHealthContext(_ context: HealthDailyContext) -> Bool {
        if var existing = host.day.healthContext {
            existing.merge(context)
            guard !Self.hasSameHealthValues(host.day.healthContext, existing) else { return false }
            host.day.healthContext = existing
            return true
        }
        guard context.hasContent else { return false }
        host.day.healthContext = context
        return true
    }

    private static func hasSameHealthValues(
        _ lhs: HealthDailyContext?,
        _ rhs: HealthDailyContext
    ) -> Bool {
        guard let lhs else { return false }
        return lhs.activity == rhs.activity
            && lhs.body == rhs.body
            && lhs.cycle == rhs.cycle
            && lhs.mindfulness == rhs.mindfulness
            && lhs.intimate == rhs.intimate
    }

    /// The largest sleep total one calendar day can carry. HealthKit sums overlapping samples from
    /// several sources, so an ingested value above a full day is a defect in the sample set, not a
    /// night's sleep — it is dropped rather than scored (R5: validate at the ingestion boundary).
    private static let maxSleepHours: Double = 24

    /// Writes HealthKit-derived sleep hours (rounded to 0.1 h) into today's sleep log, preserving
    /// any user-authored quality/note. Non-finite, non-positive, or above-a-day hours are ignored.
    func setHealthSleepHours(_ hours: Double) {
        guard applyHealthSleepHours(hours) else { return }
        host.scheduleSnapshotSave()
    }

    @discardableResult
    private func applyHealthSleepHours(_ hours: Double) -> Bool {
        guard hours.isFinite, hours > 0, hours <= Self.maxSleepHours else { return false }
        let roundedHours = (hours * 10).rounded() / 10
        let markerChanged = markHealthKitSleepLogHours(roundedHours)
        let current = host.day.sleep
        let updated = SleepLog(
            hours: roundedHours,
            quality: current?.quality ?? .ok,
            note: current?.note ?? ""
        )
        guard updated != current else { return markerChanged }
        host.day.sleep = updated
        return true
    }

    /// Records on today's context that `hours` in the sleep log are HealthKit's — the provenance
    /// the storage strip needs to keep them out of iCloud (see
    /// `HealthDailyContext.healthKitSleepLogHours`, and why `body.sleepHours` alone is not enough
    /// after 18:00). Creates the context when HealthKit wrote sleep before any other reading.
    ///
    /// - Returns: Whether the marker changed (and so the day needs saving).
    private func markHealthKitSleepLogHours(_ hours: Double) -> Bool {
        var context = host.day.healthContext ?? HealthDailyContext()
        guard context.healthKitSleepLogHours != hours else { return false }
        context.healthKitSleepLogHours = hours
        host.day.healthContext = context
        return true
    }

    /// Writes an app-authored workout to Health when sharing is authorized (no-op otherwise).
    func saveWorkoutToHealthIfAuthorized(_ workout: Workout, date: String) async {
        await workoutHealthKitSync.saveIfAuthorized(workout, date: date)
    }

    /// Whether workouts are copied to Apple Health (``copiesWorkouts``), or nil when this coordinator has no
    /// gateway to ask, so nothing may be decided from it (watch plan step 9, E).
    var sharesWorkoutsIfKnown: Bool? {
        providedHealthKitService == nil ? nil : copiesWorkouts
    }

    /// Tries again a save Apple Health did not take, unless Apple Health holds Fernlet's copy already
    /// (watch plan step 9, E).
    func retryWorkoutSaveInHealth(_ workout: Workout, date: String) async -> WorkoutHealthSave {
        await workoutHealthKitSync.retrySave(workout, date: date)
    }

    /// Deletes the app-authored Health sample for a locally-removed workout (tombstone-guarded).
    func removeWorkoutFromHealth(fernletWorkoutID id: UUID) async {
        await workoutHealthKitSync.removeAuthoredWorkoutFromHealth(fernletWorkoutID: id)
    }

    /// Re-syncs an edited authored workout's immutable Health sample (delete-old + save-new), and says whether
    /// the old one went.
    func resyncWorkoutInHealth(_ workout: Workout, date: String) async -> WorkoutHealthResync {
        await workoutHealthKitSync.resyncAuthoredWorkoutInHealth(workout, date: date)
    }

    /// Pulls current Health workouts into the diary (import + dedupe via the sync pipeline).
    func refreshWorkoutsFromHealth() async {
        await workoutHealthKitSync.refreshFromHealth()
    }

    /// Asks Apple Health about workout types added since this person last answered (the workout
    /// effort ratings, 2026-12-01; rowing distance, 2026-12-11), then re-reads the imported workouts' levels so a yes counts at
    /// once. Shows nothing for someone who does not share workouts, or who has already answered.
    func requestNewWorkoutReadsIfNeeded() async {
        guard await workoutHealthKitSync.requestNewWorkoutReadsIfNeeded() else { return }
        await workoutHealthKitSync.refreshImportedWorkoutLevels()
    }

    /// Launch-only workout setup: one-time historical backfill followed by one persistent observer.
    /// The sync's request/opt-in gate makes both operations no-ops before permission is requested.
    func backfillWorkoutsFromHealthIfNeeded(defaults: UserDefaults = .standard) async {
        await workoutHealthKitSync.backfillIfNeeded(defaults: defaults)
        await workoutHealthKitSync.refreshFromHealth()
    }

    /// Stops the live Health workout observer (HealthKit master toggle off, or mid-wipe so the
    /// observer can't re-import samples into a just-emptied store).
    func stopWorkoutObservation() {
        workoutHealthKitSync.stopObservation()
    }
}
