import Foundation
import FernletFoundation
import HealthKit
import FernletDomainModel

/// The slice of app-store state ``WorkoutHealthKitSync`` needs to reconcile Health workouts with
/// local rows.
///
/// The host-protocol seam that keeps this gateway module off any store dependency: the app's
/// `FernletStore` is the production conformer (its `HealthSyncContext` refinement in
/// `HealthSyncCoordinator` adds app-only members), and tests supply fakes. The pattern is mirrored
/// by several other app coordinators (`ProximityHost`, `MealResolutionService`, etc.). Held `weak`
/// by the sync object, so every call is best-effort against a possibly-deallocated store.
/// `@MainActor` because the conformer is the observable app store.
@MainActor
public protocol WorkoutSyncContext: AnyObject {
    /// Day key (`yyyy-MM-dd`) for "today" as the store defines it.
    var todayKey: String { get }
    /// Whether a local row exists for this Fernlet workout id (on any day).
    func workoutExists(id: UUID) -> Bool
    /// Whether a local row already mirrors this Health sample UUID (prevents duplicate imports).
    func workoutExists(healthKitUUID: UUID) -> Bool
    /// Stamps an existing row with the Health sample UUID it now mirrors (and authored provenance).
    func setWorkoutHealthKitUUID(workoutID: UUID, hkUUID: UUID, date: String)
    /// Inserts or replaces the local row for a workout imported/rebuilt from a Health sample.
    func upsertWorkout(_ workout: Workout, date: String)
    /// True while a locally-removed workout's app-authored Health sample might still resurface (the save
    /// can land seconds after logging, after the row was removed). Consulted by `reconcileWorkouts` so a
    /// resurrected orphan is deleted-and-skipped, not re-imported as a new untagged Health row.
    func isWorkoutTombstoned(fernletWorkoutID: UUID) -> Bool
    /// Clears a tombstone once its Health sample has been confirmed deleted.
    func clearWorkoutTombstone(fernletWorkoutID: UUID)
    /// Removes the local row mirroring a Health sample that was deleted in the Health app. Must NOT
    /// restore a planned row or touch guided/progression bookkeeping — an external deletion is not an undo.
    func removeWorkoutByHealthKitUUID(_ hkUUID: UUID)
    /// The person's weight in kilograms when Fernlet really has one (typed in, or imported from
    /// Apple Health), else nil. Read only to turn an imported workout's active energy into a level;
    /// a default nobody entered must come back as nil.
    var knownBodyWeightKilograms: Double? { get }
    /// Writes the level Apple Health's readings gave an imported workout onto its local mirror row on
    /// `date` (nil puts the "not measured" placeholder back). Only ever touches an Apple Health
    /// import, which lives on this device alone. See `Workout.applyHealthLevel` for `keepingEffortLevel`.
    /// - Returns: Whether a row changed.
    func setImportedWorkoutLevel(
        _ measured: MeasuredHealthWorkoutLevel?, healthKitUUID: UUID, date: String, keepingEffortLevel: Bool
    ) -> Bool
    /// Apple Health refused or lost the save of workout `workoutID` on `date` (watch plan step 9, E): the
    /// host keeps it on its list of saves to try again. Every failed save comes here, a first save's and a
    /// retry's alike.
    func noteWorkoutHealthSaveFailed(workoutID: UUID, date: String)
}

public extension WorkoutSyncContext {
    /// Test-double compatibility: no weight, so the energy fallback is simply not read.
    var knownBodyWeightKilograms: Double? { nil }

    /// Test-double compatibility: a context that keeps no levels changes nothing.
    func setImportedWorkoutLevel(
        _ measured: MeasuredHealthWorkoutLevel?, healthKitUUID: UUID, date: String, keepingEffortLevel: Bool
    ) -> Bool {
        false
    }

    /// Test-double compatibility: a context that keeps no list of saves to try again forgets the failure.
    func noteWorkoutHealthSaveFailed(workoutID: UUID, date: String) {}
}

/// How one save of a workout to Apple Health went.
public nonisolated enum WorkoutHealthSave: Sendable, Equatable {
    /// Apple Health has it now: saved, or found there already.
    case saved
    /// Nothing was sent: Fernlet's workout sharing is off, or Apple's permission is not given.
    case notShared
    /// Apple Health refused it or could not be reached; the workout is on the host's list to try again.
    case failed
}

/// The read-only surface of a Health workout sample that reconciliation needs.
///
/// A testability seam: `HKWorkout` is the production conformer (retroactively, below), and the unit
/// tests conform lightweight fakes so ``WorkoutHealthKitSync/reconcileWorkouts(_:)`` and
/// `WorkoutHealthKitSync.makeWorkout(from:authoredFernletID:)` can run without a real Health store.
public protocol HealthWorkoutSample {
    var uuid: UUID { get }
    var workoutActivityType: HKWorkoutActivityType { get }
    var duration: TimeInterval { get }
    var endDate: Date { get }
    /// Sample metadata; Fernlet-authored samples carry the `fernlet.*` keys written by
    /// `HealthKitService.makeMetadata`.
    var metadata: [String: Any]? { get }
    /// Bundle identifier of the app that WROTE this sample (`sourceRevision.source.bundleIdentifier`).
    /// The only non-forgeable provenance HealthKit offers — every `metadata` key, INCLUDING the standard
    /// `HKMetadataKeySyncIdentifier`, is writable by any co-installed app with workout share access.
    /// `nil` means "unknown", which callers MUST treat as not-ours (fail closed).
    ///
    /// Deliberately has NO protocol-extension default: a default of `nil` would silently re-open the
    /// hole for any future conformer, so the missing-witness compile error is the forcing function.
    var sourceBundleID: String? { get }
    /// Cumulative statistic for one quantity type over the workout (energy, distance).
    func sumQuantity(for type: HKQuantityType) -> HKQuantity?
}

/// Production conformance: a real Health workout answers ``HealthWorkoutSample/sumQuantity(for:)``
/// from its per-type statistics, and reports the writing app from its source revision.
extension HKWorkout: HealthWorkoutSample {
    /// The writing app's bundle identifier, straight off the sample's `sourceRevision` — the one
    /// field HealthKit stamps itself and no other app can forge.
    public var sourceBundleID: String? { sourceRevision.source.bundleIdentifier }

    public func sumQuantity(for type: HKQuantityType) -> HKQuantity? {
        statistics(for: type)?.sumQuantity()
    }
}

/// The Fernlet-specific fields decoded from a Health sample's `fernlet.*` metadata keys.
///
/// Produced by ``WorkoutHealthKitSync/parseFernletMetadata(_:)`` when rebuilding a local row from a
/// Health sample; foreign (non-Fernlet) samples yield empty/nil fields. The inverse of what
/// `HealthKitService.makeMetadata` writes on save.
public struct WorkoutHealthKitMetadata {
    public let muscleGroups: Set<MuscleGroup>
    public let exercises: String
    public let notes: String
    public let effort: Int?
    /// Links a completed workout back to the planned row it fulfilled, so a rebuild keeps the plan
    /// association.
    public let plannedWorkoutID: UUID?

    public init(muscleGroups: Set<MuscleGroup>, exercises: String, notes: String, effort: Int?, plannedWorkoutID: UUID?) {
        self.muscleGroups = muscleGroups
        self.exercises = exercises
        self.notes = notes
        self.effort = effort
        self.plannedWorkoutID = plannedWorkoutID
    }
}

/// What a re-sync did with the Apple Health workout an edited row had.
public nonisolated enum WorkoutHealthResync: Sendable {
    /// The old one is gone (or there was none) and a new one was sent.
    case replaced
    /// Nothing was deleted and nothing saved: sharing is off, not granted, or the delete failed.
    case leftAsItWas
}

/// Two-way reconciler between Fernlet's local workout rows and Apple Health workout samples.
///
/// Owned by the app's `HealthSyncCoordinator` (one long-lived instance per launch). Outbound, it
/// writes app-logged workouts to Health (``saveIfAuthorized(_:date:)``), deletes the app-authored
/// sample when a row is removed (``removeAuthoredWorkoutFromHealth(fernletWorkoutID:)``), and
/// re-syncs edits via delete-then-save (``resyncAuthoredWorkoutInHealth(_:date:)``) because
/// `HKWorkout` samples are immutable. Inbound, it observes Health via
/// ``HealthKitServicing/startObservingWorkouts(handler:)`` and folds additions and deletions into
/// the store (``reconcileWorkouts(_:)`` / ``reconcileDeletedWorkouts(_:)``), plus a one-time 30-day
/// backfill (``backfillIfNeeded(defaults:)``).
///
/// Key invariants:
/// - Provenance takes BOTH halves: the sample's `sourceRevision` bundle identifier must be this app's
///   AND it must carry our private `fernlet.workoutID` key. Metadata is forgeable by any co-installed
///   app with workout share access (the standard `HKMetadataKeySyncIdentifier` included), so the source
///   is the half that decides. Only a proven-own sample rebuilds a row under its original id and stays
///   editable; everything else imports under a fresh id as a read-only row.
/// - Tombstones (via ``WorkoutSyncContext``) close the race where an in-flight save lands after the
///   local row was removed — the resurfacing sample is deleted and skipped, never re-imported.
/// - Health-app-side deletions are honored immediately (no grace window); a cross-device edit's
///   delete therefore transiently removes the row on other devices until the replacement sample
///   heals it (see ``reconcileDeletedWorkouts(_:)``).
///
/// `@MainActor`; holds its ``WorkoutSyncContext`` weakly and treats every Health call as
/// best-effort — failures are logged to `FernletAuditLog`, never thrown to callers.
@MainActor
public final class WorkoutHealthKitSync {
    /// The store seam, weak so a torn-down store silently no-ops reconciliation.
    private weak var context: WorkoutSyncContext?
    /// The HealthKit gateway used for all sample reads/writes/observation.
    private let service: any HealthKitServicing
    /// Workout ids whose tombstone delete is already running.
    ///
    /// R3: bounds task fan-out to one in-flight delete per id, so a batch that redelivers the same
    /// resurrected samples (HealthKit replays until the anchor advances) cannot re-issue deletes.
    private var inFlightTombstoneDeletes: Set<UUID> = []
    /// Whether a pass over the imported workouts' levels is running, and whether another was asked
    /// for meanwhile. R3: at most one pass runs and one waits, however many batches Health delivers.
    private var isRefreshingImportedLevels = false
    private var importedLevelRefreshIsQueued = false
    /// This app's bundle identifier — the value an inbound sample's ``HealthWorkoutSample/sourceBundleID``
    /// must equal before its `fernlet.*` metadata is believed. Injectable so the FOREIGN case is testable
    /// without depending on what `Bundle.main` resolves to under the test host.
    private let ownBundleID: String

    /// - Parameters:
    ///   - context: the store the sync reads and writes local workouts through.
    ///   - service: the HealthKit service workouts are read from and written to.
    ///   - ownBundleID: defaults to `Bundle.main.bundleIdentifier`, falling back to `""` — the
    ///     fail-closed value, since an empty string never equals a real sample's bundle id, so an
    ///     unresolvable `Bundle.main` degrades to "never claim authorship", never to "trust everything".
    public init(
        context: WorkoutSyncContext,
        service: any HealthKitServicing,
        ownBundleID: String = Bundle.main.bundleIdentifier ?? ""
    ) {
        self.context = context
        self.service = service
        self.ownBundleID = ownBundleID
    }

    /// Writes a workout to Apple Health if Fernlet's workout sharing is on AND HealthKit's workout
    /// share grant is in place, then stamps the local row with the returned sample UUID. Silently
    /// no-ops otherwise; save failures are audited, not thrown.
    ///
    /// Both halves, because they answer different questions: the grant is iOS's ("may this app
    /// write workouts?") and it OUTLIVES Fernlet's own switches, which are the user's ("should it?").
    /// Checking the grant alone is how turning Fernlet's Health off kept writing workouts
    /// (DPA-118). The service's own write gate refuses regardless; this check keeps a refused
    /// write from being audited as a failure on every log.
    ///
    /// A failed save goes to the host's list of saves to try again (watch plan step 9, E), for every
    /// workout Fernlet saves: ``retrySave(_:date:)`` is the second try.
    @discardableResult
    public func saveIfAuthorized(_ workout: Workout, date: String) async -> WorkoutHealthSave {
        guard sharesWorkouts else { return .notShared }
        do {
            let hkUUID = try await service.saveWorkout(workout)
            context?.setWorkoutHealthKitUUID(workoutID: workout.id, hkUUID: hkUUID, date: date)
            return .saved
        } catch {
            FernletAuditLog.log("healthkit.workout.save.failed", context: ["error": error.localizedDescription])
            context?.noteWorkoutHealthSaveFailed(workoutID: workout.id, date: date)
            return .failed
        }
    }

    /// Both halves ``saveIfAuthorized(_:date:)`` asks: Fernlet's workout sharing switch and Apple's grant.
    public var sharesWorkouts: Bool {
        service.isWriteSharingEnabled(for: .workoutLogging)
            && Self.isWorkoutLoggingAuthorized(service.currentAuthorizationSnapshot())
    }

    /// Tries again a save that failed (watch plan step 9, E). Apple Health is asked first whether it holds
    /// Fernlet's own copy of the workout after all, under its `fernlet.workoutID`: then the row is stamped
    /// with it and nothing is saved, so a save that landed late is never written twice. When Apple Health
    /// cannot be asked, nothing is saved and the failure counts.
    public func retrySave(_ workout: Workout, date: String) async -> WorkoutHealthSave {
        guard sharesWorkouts else { return .notShared }
        do {
            if let copy = try await service.authoredWorkoutSampleUUID(fernletWorkoutID: workout.id) {
                context?.setWorkoutHealthKitUUID(workoutID: workout.id, hkUUID: copy, date: date)
                FernletAuditLog.log("healthkit.workout.retry.foundInHealth")
                return .saved
            }
        } catch {
            FernletAuditLog.log("healthkit.workout.retry.checkFailed", context: ["errorType": "\(type(of: error))"])
            context?.noteWorkoutHealthSaveFailed(workoutID: workout.id, date: date)
            return .failed
        }
        return await saveIfAuthorized(workout, date: date)
    }

    /// Starts (or restarts) the anchored workout observation, wiring added samples into
    /// ``reconcileWorkouts(_:)`` and deletions into ``reconcileDeletedWorkouts(_:)``. Adds are
    /// reconciled before deletes in each batch, which is what makes a same-batch edit-resync safe.
    public func refreshFromHealth() async {
        guard service.isCapabilityRequestedAndEnabled(.workoutLogging) else {
            service.stopObservingWorkouts()
            return
        }
        do {
            try await service.startObservingWorkouts { [weak self] workouts, deletedHealthKitUUIDs in
                self?.reconcileWorkouts(workouts)
                self?.reconcileDeletedWorkouts(deletedHealthKitUUIDs)
                // Every batch, the first (possibly empty) one included: a rating given after the
                // workout was imported arrives with no new workout to announce it.
                self?.scheduleImportedLevelRefresh()
            }
        } catch {
            FernletAuditLog.log("healthkit.workouts.refresh.failed", context: ["error": error.localizedDescription])
        }
    }

    /// Deletes the app-authored Health sample for a locally-removed workout. Fired by the store's
    /// `removeWorkout` for every removable (authored OR not-yet-stamped) row: an authored row's sample is
    /// deleted now; a row still mid-save has no sample yet, so the delete no-ops and the tombstone catches
    /// the sample once it lands (`reconcileWorkouts` deletes + skips it). Clears the tombstone as soon as
    /// the delete confirms. No-op when workout logging isn't authorized — there is no sample we could own.
    ///
    /// Runs with Fernlet's workout SHARING off, on purpose (2026-09-23): the user removed a workout
    /// whose Health copy Fernlet wrote, the row's dialog promises "This also removes the copy saved
    /// to your Health app", and a delete adds nothing to Health. Only writes are switch-gated.
    public func removeAuthoredWorkoutFromHealth(fernletWorkoutID id: UUID) async {
        guard Self.isWorkoutLoggingAuthorized(service.currentAuthorizationSnapshot()) else { return }
        do {
            let deleted = try await service.deleteWorkout(fernletWorkoutID: id)
            if deleted { context?.clearWorkoutTombstone(fernletWorkoutID: id) }
        } catch {
            FernletAuditLog.log("healthkit.workout.delete.failed", context: ["error": error.localizedDescription])
        }
    }

    /// Re-syncs an edited authored workout's Health copy. `HKWorkout` samples are immutable, so the only
    /// way to reflect an edit is delete-the-old-sample + save-a-new-one. The new sample re-stamps the row
    /// with a fresh `healthKitUUID` + authored flag (via `saveIfAuthorized` → `setWorkoutHealthKitUUID`);
    /// the workout id (== `fernlet.workoutID` metadata) is unchanged, so reconcile keeps matching. The
    /// store clears the local row's `healthKitUUID` BEFORE calling this, so the delete's own deleted-object
    /// echo can't match — and therefore can't remove — the just-edited row.
    ///
    /// With Fernlet's workout sharing OFF this does nothing at all — neither half. The save would be
    /// refused, and running the delete alone would turn an edit into a removal of the workout from
    /// Health. A delete that FAILS saves nothing either: the old sample is still there, and a second one
    /// beside it would count the workout twice. The old sample stays as it was in both cases.
    ///
    /// - Returns: Whether the old sample went. ``WorkoutHealthResync/leftAsItWas`` tells the store to put
    ///   its id back on the row, so the next edit tries again.
    public func resyncAuthoredWorkoutInHealth(_ workout: Workout, date: String) async -> WorkoutHealthResync {
        guard service.isWriteSharingEnabled(for: .workoutLogging) else {
            FernletAuditLog.log("healthkit.workout.resync.skippedSharingOff", context: ["workoutID": workout.id.uuidString])
            return .leftAsItWas
        }
        guard Self.isWorkoutLoggingAuthorized(service.currentAuthorizationSnapshot()) else { return .leftAsItWas }
        do {
            // R7: the Bool is "a prior sample was found and deleted". `false` is legitimate for a
            // row that was never stamped, but it is ALSO what a predicate mismatch on a real old
            // sample returns — after which the save below leaves two samples in Health. Recovery is
            // to proceed (the new sample is the truth), with an audit line so the duplicate is
            // diagnosable instead of unexplained.
            let deleted = try await service.deleteWorkout(fernletWorkoutID: workout.id)
            if !deleted {
                FernletAuditLog.log("healthkit.workout.resync.noPriorSample", context: [
                    "workoutID": workout.id.uuidString
                ])
            }
        } catch {
            FernletAuditLog.log("healthkit.workout.resyncDelete.failed", context: ["error": error.localizedDescription])
            return .leftAsItWas
        }
        await saveIfAuthorized(workout, date: date)
        return .replaced
    }

    /// One-time (per install, tracked in `UserDefaults`) import of the trailing 30 days of Health
    /// workouts, reconciled through the same path as live observation. Marks completion only after
    /// a successful fetch so a failed backfill retries on the next launch.
    public func backfillIfNeeded(defaults: UserDefaults = .standard) async {
        guard service.isCapabilityRequestedAndEnabled(.workoutLogging) else { return }
        guard HealthKitService.shouldRunWorkoutBackfill(defaults: defaults) else { return }

        do {
            let workouts = try await service.backfillWorkoutsFromHealth(referenceDate: .now)
            reconcileWorkouts(workouts)
            HealthKitService.markWorkoutBackfillCompleted(defaults: defaults)
        } catch {
            FernletAuditLog.log("healthkit.workouts.backfill.failed", context: ["error": error.localizedDescription])
        }
    }

    /// Upper bound on an imported sample's duration. A workout longer than a week is a corrupt or hostile
    /// sample, not a workout; clamping keeps the `Int` conversion total (a NaN/infinite `duration` traps).
    static let maxImportedDurationSeconds: TimeInterval = 7 * 24 * 3600

    /// The app's effort scale, as the activity logger's slider defines it (`MoveView` →
    /// `ActivityPickerSection`, `Slider(value:in: 1...10)`). An imported `fernlet.effort` is clamped into
    /// it so a corrupt or hostile sample cannot plant an out-of-scale value in the synced blob.
    static let importedEffortRange: ClosedRange<Int> = 1...10

    /// Builds a local row from a Health sample. `authoredFernletID` is non-nil only when the sample was
    /// WRITTEN BY THIS APP *and* carries our own `fernlet.workoutID` metadata (see
    /// ``ownWorkoutID(from:ownBundleID:)``), which makes it a sample Fernlet wrote: the row is rebuilt
    /// under that same workout id and re-marked `healthKitAuthored`
    /// rather than landing as a fresh random-id Health *import*. That keeps identity stable across
    /// devices — a rebuilt row merges with the same-id row another device holds instead of duplicating
    /// it — and keeps the row editable/removable, which an import is not.
    static func makeWorkout(from sample: some HealthWorkoutSample, authoredFernletID: UUID? = nil) -> Workout {
        // `fernlet.*` is OUR private provenance namespace. On a proven-own sample its contents are the
        // user's own text (Fernlet caps none of it on write, so any length cap here would silently
        // truncate their own notes on a legitimate cross-device rebuild). On any other sample it is
        // 100% attacker-controlled and no legitimate third-party app ever writes it — so it is ignored
        // outright rather than sanitized, which keeps forged names/notes/exercises out of the synced
        // blob and out of the on-device AI prompt entirely.
        let ownMetadata = authoredFernletID != nil ? sample.metadata : nil
        let activityType: WorkoutActivityType = {
            if let rawValue = ownMetadata?["fernlet.activityType"] as? String,
               let type = WorkoutActivityType(rawValue: rawValue) {
                return type
            }
            let base = ActivityTypeCatalog.fernletType(for: sample.workoutActivityType)
            if base == .cycling,
               let indoor = sample.metadata?[HKMetadataKeyIndoorWorkout] as? Bool, indoor {
                return .indoorCycling
            }
            return base
        }()
        // P10 rule 7: `Int(_:)` on a non-finite or absurd `Double` traps. `duration` comes off an
        // untrusted sample, so clamp it into a total range before converting.
        let durationMin = sample.duration.isFinite
            ? Int(min(max(sample.duration, 0), Self.maxImportedDurationSeconds) / 60)
            : 0
        let kcal = sample.sumQuantity(for: HKQuantityType(.activeEnergyBurned))?.doubleValue(for: .kilocalorie())
        let distanceMiles: Double? = {
            let types: [HKQuantityTypeIdentifier] = [.distanceWalkingRunning, .distanceCycling, .distanceSwimming, .distanceRowing]
            for typeID in types {
                if let quantity = sample.sumQuantity(for: HKQuantityType(typeID))?.doubleValue(for: .mile()), quantity > 0 {
                    return quantity
                }
            }
            return nil
        }()
        // `defaultName`, never `displayName`: a foreign sample carries no name of its own, so this
        // one is PERSISTED, and a rebuild must produce the same row on every device whatever its
        // language, or the day-record merge flips the name back and forth between them.
        let name = (ownMetadata?["fernlet.activityName"] as? String) ?? activityType.defaultName
        let mode: WorkoutMode = {
            if sample.workoutActivityType == .traditionalStrengthTraining || sample.workoutActivityType == .functionalStrengthTraining {
                return .strengthTraining
            }
            return .activity
        }()
        let metadata = parseFernletMetadata(ownMetadata)
        // `HealthKitService.makeMetadata` writes the workout's true intensity onto every app-authored
        // sample; read it back so a REBUILT authored row returns as itself rather than reset to
        // `.moderate` — a lossy rebuild can win the day-record last-writer-wins merge and silently
        // revert an edit made on another device. Foreign samples lack the key and keep the default.
        let intensity = (ownMetadata?["fernlet.intensity"] as? String)
            .flatMap(WorkoutIntensity.init(rawValue:)) ?? .moderate
        return Workout(
            id: authoredFernletID ?? UUID(),
            name: name,
            type: activityType.fernletCategory,
            mode: mode,
            activityType: mode == .activity ? activityType : nil,
            exercises: metadata.exercises,
            rpe: nil,
            notes: metadata.notes,
            duration: durationMin,
            distanceMiles: distanceMiles,
            activeEnergyKcal: kcal,
            effort: metadata.effort,
            muscleGroups: metadata.muscleGroups,
            healthKitUUID: sample.uuid,
            healthKitAuthored: authoredFernletID != nil ? true : nil,
            plannedWorkoutID: metadata.plannedWorkoutID,
            intensity: intensity,
            completedAt: sample.endDate
        )
    }

    /// Decodes the `fernlet.*` metadata keys from a Health sample into a typed
    /// ``WorkoutHealthKitMetadata``; missing keys — or the `nil` dictionary callers pass for any sample
    /// whose authorship is not proven — yield empty/nil fields.
    public static func parseFernletMetadata(_ metadata: [String: Any]?) -> WorkoutHealthKitMetadata {
        let muscleGroupsRaw = (metadata?["fernlet.muscleGroups"] as? String) ?? ""
        let muscleGroups = Set(muscleGroupsRaw.split(separator: ",").compactMap { rawValue in
            MuscleGroup(rawValue: String(rawValue).trimmingCharacters(in: .whitespacesAndNewlines))
        })
        let exercises = (metadata?["fernlet.exercises"] as? String) ?? ""
        let notes = (metadata?["fernlet.notes"] as? String) ?? ""
        // Clamped to the logger's own 1...10 scale: the value round-trips through sample metadata, so a
        // corrupt or hostile write must not land an out-of-scale effort in the day record.
        let rawEffort = (metadata?["fernlet.effort"] as? NSNumber)?.intValue
        let effort = rawEffort.map { min(max($0, importedEffortRange.lowerBound), importedEffortRange.upperBound) }
        let plannedWorkoutID = (metadata?["fernlet.plannedWorkoutID"] as? String).flatMap(UUID.init(uuidString:))
        return WorkoutHealthKitMetadata(
            muscleGroups: muscleGroups,
            exercises: exercises,
            notes: notes,
            effort: effort,
            plannedWorkoutID: plannedWorkoutID
        )
    }

    /// Whether the snapshot shows workout sharing granted — keyed by the workout type identifier
    /// (the key the real service reports) or, as a fallback, the capability raw value (a key only
    /// test doubles produce). Gates every outbound write in this class.
    public static func isWorkoutLoggingAuthorized(_ snapshot: AuthorizationSnapshot) -> Bool {
        snapshot.status(for: HKObjectType.workoutType().identifier) == .sharingAuthorized ||
        snapshot.status(for: HealthCapability.workoutLogging.rawValue) == .sharingAuthorized
    }

    /// The workout id a sample may claim as OURS: its `fernlet.workoutID` metadata value, and ONLY when the
    /// sample was written by this app. Metadata is forgeable by any co-installed app with workout write
    /// access — `HKMetadataKeySyncIdentifier` included — so the bundle identifier is the half that decides.
    /// Fails closed: unknown or foreign source ⇒ nil ⇒ the sample imports as a foreign row and can never
    /// repoint or rebuild an existing one.
    static func ownWorkoutID(from sample: some HealthWorkoutSample, ownBundleID: String) -> UUID? {
        guard !ownBundleID.isEmpty, sample.sourceBundleID == ownBundleID else { return nil }
        guard let raw = sample.metadata?["fernlet.workoutID"] as? String else { return nil }
        return UUID(uuidString: raw)
    }

    /// Tears down the long-lived workout observation query (used on disable and by
    /// ``reconcileWorkouts(_:)`` when it notices the integration was switched off elsewhere).
    public func stopObservation() {
        service.stopObservingWorkouts()
    }

    // MARK: - The level of an imported workout (owner's pick 2026-12-01)

    /// R3: the most samples one level pass reads, and the most passes one refresh runs.
    static let maximumLevelSamples = 2_000
    static let maximumLevelPasses = 2

    /// Shows Apple Health's sheet when the "Workouts & activity" kind has gained types this
    /// person was never asked about (the workout effort ratings, read, added 2026-12-01; rowing distance,
    /// read and written, added 2026-12-11; writing their own effort rating, added 2026-12-19). Only for someone
    /// who already shares workouts with Fernlet, and only when HealthKit itself says a sheet would
    /// appear; the sheet then lists just the new rows. A conformer that cannot tell answers
    /// `.unknown`, which never asks.
    ///
    /// - Returns: Whether the sheet was shown and answered (HealthKit never says what the answer was).
    public func requestNewWorkoutReadsIfNeeded() async -> Bool {
        guard service.isCapabilityRequestedAndEnabled(.workoutLogging) else { return false }
        guard await service.authorizationRequestStatus(for: .workoutLogging) == .shouldRequest else { return false }
        do {
            // Nothing is written here, and HealthKit never says whether a read was granted. A declined
            // rowing distance or effort rating is handled where a workout is saved.
            _ = try await service.requestAuthorization(for: .workoutLogging)
            return true
        } catch {
            FernletAuditLog.log("healthkit.workouts.newReadsRequest.failed", context: ["errorType": "\(type(of: error))"])
            return false
        }
    }

    /// Starts a level pass without holding up the batch that asked for it.
    private func scheduleImportedLevelRefresh() {
        Task { [weak self] in await self?.refreshImportedWorkoutLevels() }
    }

    /// Reads, for the workouts of the trailing 30 days, what Apple Health says about how hard each
    /// one was, and writes the level onto the imported rows (``applyImportedWorkoutLevels(_:efforts:)``).
    /// A call made while a pass is running queues one more pass instead of starting a second.
    public func refreshImportedWorkoutLevels(referenceDate: Date = .now) async {
        guard service.isCapabilityRequestedAndEnabled(.workoutLogging) else { return }
        guard !isRefreshingImportedLevels else {
            importedLevelRefreshIsQueued = true
            return
        }
        isRefreshingImportedLevels = true
        defer { isRefreshingImportedLevels = false }
        for _ in 0..<Self.maximumLevelPasses {
            importedLevelRefreshIsQueued = false
            await runImportedLevelPass(referenceDate: referenceDate)
            guard importedLevelRefreshIsQueued else { break }
        }
    }

    /// One pass: the window's workout samples, their effort ratings, then the levels.
    private func runImportedLevelPass(referenceDate: Date) async {
        do {
            let samples = try await service.backfillWorkoutsFromHealth(referenceDate: referenceDate)
            let efforts = await service.recentWorkoutEffortRatings(referenceDate: referenceDate)
            let changed = applyImportedWorkoutLevels(samples, efforts: efforts)
            if changed > 0 {
                FernletAuditLog.log("healthkit.workoutLevels.updated", context: ["count": "\(changed)"])
            }
        } catch {
            FernletAuditLog.log("healthkit.workoutLevels.refresh.failed", context: ["errorType": "\(type(of: error))"])
        }
    }

    /// Gives each imported workout among `samples` the level Apple Health's readings say it had:
    /// the effort rating first, then, for a cardio-type workout, the METs on the sample or its
    /// active energy over the person's weight (`HealthWorkoutLevel`). A workout nothing can be read
    /// for goes back to "not measured". Samples Fernlet wrote are skipped: their level is the one
    /// the person logged.
    ///
    /// - Parameter samples: The workouts read from Apple Health, Fernlet's own among them.
    /// - Parameter efforts: The ratings by sample UUID, or nil when they could not be read, in which
    ///   case a level that came from a rating is left as it is.
    /// - Returns: How many rows changed.
    public func applyImportedWorkoutLevels(
        _ samples: [some HealthWorkoutSample], efforts: [UUID: WorkoutEffortRatings]?
    ) -> Int {
        guard let context else { return 0 }
        guard service.currentAuthorizationSnapshot().isAvailable else { return 0 }
        let weight = context.knownBodyWeightKilograms
        var changed = 0
        for sample in samples.prefix(Self.maximumLevelSamples) {
            guard Self.ownWorkoutID(from: sample, ownBundleID: ownBundleID) == nil else { continue }
            let reading = Self.levelReading(for: sample, effort: efforts?[sample.uuid], bodyWeightKilograms: weight)
            let didChange = context.setImportedWorkoutLevel(
                HealthWorkoutLevel.level(from: reading), healthKitUUID: sample.uuid,
                date: FernletDate.dayKey(for: sample.endDate), keepingEffortLevel: efforts == nil)
            if didChange { changed += 1 }
        }
        return changed
    }

    /// What one Health sample, its effort ratings and the person's weight say about how hard the
    /// workout was. Energy speaks only for the activity types `levelReadsFromEnergy` names.
    static func levelReading(
        for sample: some HealthWorkoutSample, effort: WorkoutEffortRatings?, bodyWeightKilograms: Double?
    ) -> HealthWorkoutLevelReading {
        let activity = ActivityTypeCatalog.fernletType(for: sample.workoutActivityType)
        let energy = sample.sumQuantity(for: HKQuantityType(.activeEnergyBurned))?.doubleValue(for: .kilocalorie())
        return HealthWorkoutLevelReading(
            effortRating: effort?.rating, estimatedEffort: effort?.estimate,
            averageMETs: averageMETs(in: sample.metadata), activeEnergyKilocalories: energy,
            durationMinutes: sample.duration.isFinite ? sample.duration / 60 : nil,
            bodyWeightKilograms: bodyWeightKilograms, energySpeaksForIt: activity.levelReadsFromEnergy)
    }

    /// The average METs a sample's metadata carries (`HKMetadataKeyAverageMETs`, which Apple Watch
    /// writes), or nil. The key rides in metadata any app can write, so a value that is not a
    /// quantity in kcal per kg per hour is ignored: asking a quantity for a unit it cannot give raises.
    static func averageMETs(in metadata: [String: Any]?) -> Double? {
        guard let quantity = metadata?[HKMetadataKeyAverageMETs] as? HKQuantity else { return nil }
        let unit = HKUnit.kilocalorie().unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .hour()))
        guard quantity.is(compatibleWith: unit) else { return nil }
        return quantity.doubleValue(for: unit)
    }

    /// Folds a batch of observed/backfilled Health workout samples into local rows: re-stamps rows
    /// that already exist under a known Fernlet id, skips already-mirrored samples, deletes-and-skips
    /// tombstoned resurrections, rebuilds missing app-authored rows under their original id, and
    /// imports everything else as a fresh read-only row. Also tears the observation down if it
    /// notices the integration was disabled by another service instance.
    public func reconcileWorkouts(_ samples: [some HealthWorkoutSample]) {
        guard let context else { return }
        // The integration can be disabled by a *different* HealthKitService instance
        // (the Privacy screen builds its own), which cannot reach this long-lived
        // observation query. If we observe that it is now disabled, tear the query down
        // here so Apple Health workouts stop importing instead of flowing in until relaunch.
        guard service.currentAuthorizationSnapshot().isAvailable else {
            stopObservation()
            return
        }
        // R3: the tombstoned ids are collected here and deleted by ONE task after the loop, instead
        // of one detached Task per sample (unbounded fan-out on a resurrected batch).
        var tombstoned: [UUID] = []
        for sample in samples {
            // Authorship = OUR source AND our private `fernlet.workoutID` key. Metadata alone decides
            // nothing: any co-installed app with workout share access can write both that key and the
            // standard sync identifier, and a forged id would otherwise repoint or rebuild the user's
            // genuine row. Nothing silent: a foreign sample that claims one of our ids is audited.
            let ownID = Self.ownWorkoutID(from: sample, ownBundleID: ownBundleID)
            if ownID == nil, sample.metadata?["fernlet.workoutID"] != nil {
                FernletAuditLog.log("healthkit.workout.foreignProvenanceClaim", context: [
                    "source": sample.sourceBundleID ?? "unknown"
                ])
            }
            // A tombstoned id is a locally-removed workout whose app-authored Health sample just
            // resurfaced (its in-flight save landed after the row was gone). Delete it from Health and
            // skip the import so it can't come back as a new, untagged, unremovable Health row.
            if let ownID, context.isWorkoutTombstoned(fernletWorkoutID: ownID) {
                if !inFlightTombstoneDeletes.contains(ownID) {
                    inFlightTombstoneDeletes.insert(ownID)
                    tombstoned.append(ownID)
                }
                continue
            }
            if let ownID, context.workoutExists(id: ownID) {
                context.setWorkoutHealthKitUUID(
                    workoutID: ownID,
                    hkUUID: sample.uuid,
                    date: FernletDate.dayKey(for: sample.endDate)
                )
                continue
            }
            if context.workoutExists(healthKitUUID: sample.uuid) {
                continue
            }

            // No local row for this sample. If THIS APP wrote it and it carries our own
            // `fernlet.workoutID` (never `syncID`, which any app may set, and never metadata from a
            // foreign source) then Fernlet authored it and the row is missing — most often because
            // another device edited the workout and this device consumed the resync's *delete* of the old
            // sample before the day record or the replacement sample arrived. Rebuild under the sample's
            // own workout id and authored provenance so the row returns as itself, editable, instead of
            // demoted to an un-editable import under a fresh random id. A foreign sample falls through
            // here and lands as a normal read-only import: it is still a workout the user really did.
            let workout = Self.makeWorkout(from: sample, authoredFernletID: ownID)
            let dayKey = FernletDate.dayKey(for: sample.endDate)
            context.upsertWorkout(workout, date: dayKey)
        }
        guard !tombstoned.isEmpty else { return }
        Task { [weak self] in
            for id in tombstoned {
                await self?.removeAuthoredWorkoutFromHealth(fernletWorkoutID: id)
                self?.inFlightTombstoneDeletes.remove(id)
            }
        }
    }

    /// Consumes the Health-app-side deletions the workout observer delivers: for each deleted sample the
    /// local mirror row (matched by `healthKitUUID`, imports AND authored alike) is removed, making the
    /// row's "manage it in the Health app" advice real. A row removed this way must NOT restore a planned
    /// row or touch guided/progression bookkeeping — an external deletion is not an undo — which the
    /// context method enforces. Self-initiated deletes (our own remove/edit-resync) echo back here too, but
    /// find no matching row (remove already dropped it; edit cleared the row's `healthKitUUID`), so they
    /// no-op.
    ///
    /// That clear-before-resync guard is per-device. A SECOND device still holding the pre-edit row (whose
    /// `healthKitUUID` is the now-deleted old sample) has no way to tell "the user deleted this in the
    /// Health app" from "another device edited it" — the two are the same deletion until the replacement
    /// arrives. We deliberately honour the deletion immediately rather than deferring it behind a grace
    /// window: a deferral that an app kill lands inside would silently swallow a real Health-app deletion,
    /// which is the worse failure. The replacement sample then heals the row — it carries the unchanged
    /// `fernlet.workoutID`, so `reconcileWorkouts` rebuilds it under its own id with authored provenance.
    /// Net effect on the second device is a transient disappearance, not a demotion to an un-editable
    /// import. Deletes delivered in the same batch as (or after) the replacement never remove anything:
    /// `refreshFromHealth` reconciles adds first, which re-stamps the row's `healthKitUUID`.
    public func reconcileDeletedWorkouts(_ deletedHealthKitUUIDs: [UUID]) {
        guard let context else { return }
        for uuid in deletedHealthKitUUIDs {
            context.removeWorkoutByHealthKitUUID(uuid)
        }
    }
}
