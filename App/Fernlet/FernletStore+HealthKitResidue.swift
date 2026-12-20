import Foundation
import CloudKitSync
import DiaryStore
import FernletDomainModel
import FernletFoundation
import FernletPersistence
import LocalPersistence

/// The app-side half of "HealthKit information is not stored in iCloud" (owner decision
/// 2026-09-23, App Review 5.1.3(ii)): recording today's HealthKit residue on this device, and the
/// one-time scrub of HealthKit values out of rows an older build synced.
///
/// The strip itself lives in `FernletPersistence` and runs on every synced write; the overlay that
/// gives the values back on read lives in `DiaryStore`. What is left for the facade is WHEN today's
/// residue is recorded: at the HealthKit ingestion points only (`updateHealthContext`, the
/// workout-sync upsert/removal, and a guided workout logged with a heart-rate mark, which needs sharing on) — never on an ordinary save. That is deliberate: after a HealthKit
/// opt-out the in-memory day still holds the readings until relaunch, and a save-time capture would
/// write them straight back into the cache the opt-out just emptied. Ingestion stops with the
/// opt-out, so the cache stays empty.
extension FernletStore {
    /// Records today's HealthKit residue — the values the synced save is about to strip — in this
    /// device's cache. A failed write is audited; nothing leaks either way (the strip does not
    /// depend on it), the cost is today's readings missing after a relaunch until the next refresh.
    func captureTodayHealthKitResidue() {
        guard deviceHealthResidueStore.record(day.healthKitResidue, for: todayKey) else {
            PersistenceFailureAudit.record("healthResidue.captureToday.failed")
            return
        }
    }

    /// Keeps what a guided cardio part showed about the person's maximum heart rate, on this device only
    /// (watch plan step 5). It changes nothing by itself: a higher maximum is taken only with the notice on
    /// the finish screen (``noteMaxHeartRate(after:now:defaults:)``).
    ///
    /// A part can end with the phone locked, when the cache file cannot be written. The cache then holds it
    /// in memory and its next write carries it, so the cost of a relaunch before that is one observation.
    func keepHeartRateEvidence(_ seen: CardioHeartRateEvidence, now: Date = Date()) {
        var learned = deviceHealthResidueStore.learnedMaxHeartRate
        learned.add(seen, now: now)
        guard deviceHealthResidueStore.recordLearnedMaxHeartRate(learned) else {
            PersistenceFailureAudit.record("healthResidue.heartRateEvidence.failed")
            return
        }
    }

    /// Installs the device-local Tier-2 refresh on the Core Data repository (tracker §2.6,
    /// 2026-10-18): after each save, the window the repository hands over (stripped of every
    /// HealthKit value) gets this device's residue put back before `TierTwoMemoryEngine` reads it, so
    /// Tier-2 counts Apple Health workouts and sleep as it did before the strip.
    ///
    /// The restored window goes only into the device-local, never-synced, backup-excluded Tier-2
    /// sidecar; the repository itself never receives a HealthKit value (see
    /// `CoreDataFernletRepository.tierTwoRefresher`). A local-JSON repository has no hook and keeps its
    /// own refresh. Reads the residue at refresh time, so the HealthKit opt-out (which empties the
    /// cache) takes effect at the next save.
    ///
    /// The same refresh reads this iPhone's travel days (G7 follow-on, 2026-11-15) from
    /// ``tierTwoTravel``, the snapshot ``publishTierTwoTravel(now:defaults:)`` last published, never the map's
    /// vault itself. The gate is re-checked here at refresh time, so a decoy or "Airports and
    /// flights" turned off reads no travel at the very next save even before a new snapshot is
    /// published; a store that has gone away reads none.
    func attachTierTwoHealthKitResidue() {
        guard let coreData = diary.repository as? CoreDataFernletRepository else { return }
        let sidecar = coreData.tierTwoMemoryStore
        coreData.tierTwoRefresher = { [weak self, residueStore = deviceHealthResidueStore] window, goals, learning in
            // G9-3: `learning` filters AFTER the residue is restored, so a HealthKit-only day before the
            // learn-from date cannot slip back in, and "Let Fernlet remember" off deletes the sidecar.
            let restored = TierTwoMemoryStore.deviceWindow(restoringHealthKitTo: window,
                                                           from: residueStore.allResidues())
            sidecar.refresh(from: restored, goals: goals, travel: self?.tierTwoTravelForRefresh() ?? .none,
                            learning: learning)
        }
    }

    /// The one-time launch scrub: rewrites every `DayRecord` row and the aggregate blob that an
    /// older build left HealthKit values in, so they leave iCloud without waiting for each day to be
    /// edited. When `captureEnabled`, each scrubbed day's values are kept in this device's cache
    /// first, so this device's history keeps its HealthKit context.
    ///
    /// Runs once per device (the marker lives in the device cache, so a wipe or an opt-out re-arms
    /// it — harmless, the scrub is idempotent). Skipped, and retried next launch, while the
    /// repository is in read-only recovery or the scrub fails; a local-JSON repository has no
    /// iCloud copy to scrub and is marked done.
    ///
    /// - Parameter captureEnabled: Whether HealthKit is currently enabled. Pass the live master
    ///   toggle: with HealthKit off, values found in old rows are discarded, never cached — the
    ///   opt-out's promise covers them too.
    func scrubLegacySyncedHealthKitValuesIfNeeded(captureEnabled: Bool) {
        let cache = deviceHealthResidueStore
        guard !cache.legacySyncedRowsScrubbed else { return }
        guard let coreData = diary.repository as? CoreDataFernletRepository else {
            markLegacyScrubCompleted(in: cache)
            return
        }
        guard !coreData.isInReadOnlyRecovery else { return }
        let cleaner = CoreDataHealthKitCacheCleaner(controller: coreData.persistenceController, residueStore: cache)
        do {
            try cleaner.scrubSyncedHealthKitValues(capturingInto: captureEnabled ? cache : nil)
        } catch {
            FernletAuditLog.log("healthResidue.legacyScrub.failed", context: ["errorType": "\(type(of: error))"])
            return
        }
        markLegacyScrubCompleted(in: cache)
        // The scrub wrote around the repository's memo; drop it so the next read sees the scrubbed
        // rows (the invalidation's reload re-overlays today from the cache).
        coreData.invalidateCache()
    }

    /// Records the scrub marker, auditing a failure (the cost is one more idempotent pass).
    private func markLegacyScrubCompleted(in cache: any DeviceHealthResidueStoring) {
        guard cache.markLegacySyncedRowsScrubbed() else {
            PersistenceFailureAudit.record("healthResidue.legacyScrubMark.failed")
            return
        }
    }
}
