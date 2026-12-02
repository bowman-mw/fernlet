//
//  FernletStoreAccess.swift
//  Fernlet
//
//  The one process-global store-acquisition cache, lifted out of `ExchangeIntentService.swift`
//  by P10 item 1: same `shared` singleton, same single-in-flight `loadingStore`, same
//  protected-data guard. That item's fix round then retired the one member that had come across
//  with no caller — it was born callerless and its only reachable path was itself dead — so
//  `load()` is the sole writer of `store`, and no future caller may hand this cache a
//  `FernletStore` it did not build.
//
//  WHY IT LIVES ALONE. It was already shared by two callers that are not each other's dependency —
//  the scene loader (`FernletStoreLoader` -> `ExchangeIntentService.loadStoreForUI`) and the
//  background App Intents — and a later P10 item adds a third, the companion background-refresh
//  handler, whose first step is to acquire the store that already exists. A lifecycle service that
//  three unrelated entry points coalesce through should not be reachable only by opening the App
//  Intents file, or the next caller writes its own instead of sharing this one — and two
//  `FernletStore`s over one set of repositories is exactly what the coalescing prevents.
//

import CloudKitSync
import FernletFoundation
import Foundation
import HealthKitGateway
import PrivateStoreCore
import UIKit

/// The only store acquisition path used by both the UI loader and background exchange intents.
///
/// Main-actor isolation serializes exchange mutations with normal UI mutations. It also coalesces a
/// cold background launch and the scene loader, so they cannot build competing `FernletStore`s over
/// the same repositories.
@MainActor
final class FernletStoreAccess: @unchecked Sendable {
    /// The process-wide cache every caller shares. A second instance would defeat the coalescing,
    /// so there is deliberately no other way to get one.
    static let shared = FernletStoreAccess()

    /// The store once a `load()` has built one, and the only thing this type caches. `load()` is
    /// its sole writer: nothing can seed it with an instance built elsewhere.
    private var store: FernletStore?

    /// The store a `load()` already built, read without the protected-data check: for a caller that only needs what
    /// is already in memory while the phone is locked (a drive hint reaching the running map, owner 2026-11-09). Never
    /// builds one; nil before the first `load()`.
    var loaded: FernletStore? { store }

    /// The single in-flight `load()`, held only while that load is running so later callers await
    /// it instead of starting a second one. `nil` whenever no load is in flight.
    private var loadingStore: Task<FernletStore, Error>?

    /// Returns the one `FernletStore`, building it on the first call and handing back that same
    /// instance on every call after it.
    ///
    /// Four clauses, in the order the body applies them:
    /// - It throws `ExchangeIntentServiceError.deviceLocked` before touching anything else when
    ///   protected data is unavailable, so a background intent that woke before first unlock fails
    ///   fast instead of opening files it cannot read.
    /// - It returns the cached store when one already exists, without rebuilding.
    /// - Concurrent callers coalesce onto the one in-flight load and await its result, so a cold
    ///   background launch and the scene loader cannot build competing stores over the same
    ///   repositories.
    /// - `loadingStore` is cleared on BOTH the success and the throwing path, so a failed load
    ///   leaves no handle behind and the next caller starts a fresh one.
    ///
    /// The last two clauses are the ML1 invariant `MemoryLifecycleBoundaryTests` allowlists this
    /// file under; keep the two wordings saying the same thing.
    ///
    /// A fifth clause since P10 item 4, on the two paths that hand back a store this call did not
    /// build: a caller that brought a `healthKitService` gets it LATE-ATTACHED to that store — see
    /// `attaching(_:to:)`.
    func load(
        healthKitService: (any HealthKitServicing)? = nil,
        statusUpdate: @escaping @MainActor (String) -> Void = { _ in }
    ) async throws -> FernletStore {
        try requireProtectedData()
        if let store { return attaching(healthKitService, to: store) }
        if let loadingStore { return attaching(healthKitService, to: try await loadingStore.value) }
        let task = Task { @MainActor [weak self] () throws -> FernletStore in
            guard let self else { throw ExchangeIntentServiceError.storeUnavailable }
            // Before anything the load runs can write a setting: a view of `UserDefaults` that came
            // back empty on a locked wake gets its settings back first (owner bug 2026-12-01).
            SettingsDefaultsKeeper.settleStandard(
                protectedDataAvailable: UIApplication.shared.isProtectedDataAvailable, trigger: "storeLoad"
            )
            await Self.reopenStoresRefusedWhileLocked()
            let store = try await FernletStore.load(
                healthKitService: healthKitService,
                statusUpdate: statusUpdate
            )
            await store.loadBundledFoodItemsForLaunch()
            self.store = store
            return store
        }
        loadingStore = task
        do {
            let loaded = try await task.value
            loadingStore = nil
            return loaded
        } catch {
            loadingStore = nil
            throw error
        }
    }

    /// Hands back `store`, having attached `service` to it when it was built without one.
    ///
    /// **The defect this closes (P10 item 4, decision D-10.4.1).** This cache is process-wide and
    /// `load()` returns whatever it already holds, ignoring the arguments of every call after the
    /// first. The scene loader passes the app's one long-lived `HealthKitService`; every background
    /// caller passes `nil`. So a background wake that builds the store first left the foreground
    /// using a store with no gateway attached for the rest of the process — true of the App Intents
    /// since they were written, and moved from "rare Shortcut" to "every fifteen minutes" by the
    /// companion refresh, which is what made it worth fixing rather than noting.
    ///
    /// It is a no-op in the ordinary case: the foreground usually wins the race, and
    /// `FernletStore.attachHealthKitServiceIfMissing(_:)` refuses a store that already has one.
    ///
    /// - Parameters:
    ///   - service: The gateway this caller brought, or nil for a background caller that has none.
    ///   - store: The cached store.
    /// - Returns: `store`.
    private func attaching(_ service: (any HealthKitServicing)?, to store: FernletStore) -> FernletStore {
        guard let service else { return store }
        guard store.attachHealthKitServiceIfMissing(service) else { return store }
        // R7: never silent. A late attach means a background wake built this process's store, which
        // is the condition worth being able to read off a device console — not an error, but not a
        // thing to discover by inference either.
        FernletAuditLog.log("storeAccess.healthKitServiceLateAttached")
        return store
    }

    /// Reopens either Core Data store whose first open this process failed, before a load reads them.
    ///
    /// A background relaunch on a locked phone (location, HealthKit, a refresh task) can open the
    /// stores before anything reaches this cache: `FernletApp.init()` builds the HealthKit cache
    /// cleaner, and more launch work may follow. Their `FileProtectionType.complete` files cannot be
    /// read then, and each controller remembers the failure. Without this, the load after unlocking
    /// still found the main store "unavailable" and showed the failure screen, and Try again could
    /// not clear it: only a force-quit did. `load()` has just passed `requireProtectedData()`, so the
    /// files are readable now. Both calls are no-ops when the store is already open.
    private static func reopenStoresRefusedWhileLocked() async {
        await PersistenceController.shared.retryFailedInitialLoadIfNeeded(
            protectedDataAvailable: UIApplication.shared.isProtectedDataAvailable
        )
        do {
            try PrivatePersistenceController.shared.reloadStoreIfNeeded()
        } catch {
            // R7: never silent. Sealed writes fail until the next scene activation retries this.
            FernletAuditLog.log("privatePersistence.reloadStoreIfNeeded.failed", context: [
                "trigger": "storeLoad",
                "errorType": "\(type(of: error))"
            ])
        }
    }

    /// The gate `load()` runs first: throws `ExchangeIntentServiceError.deviceLocked` while
    /// protected data is sealed — a background wake before first unlock, or a locked device — which
    /// is a "try again once unlocked" condition, not a broken store.
    private func requireProtectedData() throws {
        guard UIApplication.shared.isProtectedDataAvailable else {
            throw ExchangeIntentServiceError.deviceLocked
        }
    }
}
