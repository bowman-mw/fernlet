import Foundation
import Observation
import UIKit
import FernletDomainModel
import FernletFoundation
import HealthKitGateway

/// The observable launch state machine that loads ``FernletStore`` off the first frame.
///
/// Owned by ``FernletApp`` and driven from the scene's `.task`: `startIfNeeded()` first reaps any
/// proximity Live Activity a killed previous process stranded (``ProximityLiveActivityReaper``, the
/// app's own — this is the once-per-process seam, before any manager can exist), then runs
/// `FernletStore.load` (async Core Data snapshot + per-row service loads) exactly once per
/// process, streaming human-readable progress into `statusMessage` for `LaunchScreen`, then opens
/// the bundled food catalog and kicks the detached best-effort sealed-backup restore before
/// flipping `phase` to `.ready`. A thrown load lands in `.failed`, which `LaunchFailureView`
/// surfaces with a `retry()` that resets the one-shot guard and runs the pipeline again — except a
/// load the locked phone refused or cut short (``failurePhase(for:protectedDataAvailable:)``), which
/// the unlock retries by itself.
/// @MainActor + @Observable: all state is main-actor UI state.
@MainActor
@Observable
final class FernletStoreLoader {
    /// The three launch states ``FernletApp`` switches its scene content on.
    ///
    /// `.preparing` renders the launch screen, `.ready` carries the loaded ``FernletStore`` into
    /// the main content, and `.failed` carries the error `LaunchFailureView` surfaces with a retry.
    enum Phase {
        case preparing
        case ready(FernletStore)
        case failed(Error)
    }

    /// Current launch state; starts `.preparing` and only ever advances via `loadStore`/`retry`.
    private(set) var phase: Phase = .preparing

    /// Whether `phase` is a load the locked phone refused (`FernletStoreAccess`'s protected-data check), which the
    /// unlock retries by itself (owner 2026-11-09); any other failure waits for the failure screen's Retry.
    static func wasRefusedWhileLocked(_ phase: Phase) -> Bool {
        guard case .failed(let error) = phase, case ExchangeIntentServiceError.deviceLocked = error else { return false }
        return true
    }

    /// The phase a thrown load lands in (state-map risk `app-launch-loader#0`, 2026-12-01).
    ///
    /// `FernletStoreAccess` refuses up front while protected data is sealed, but the phone can lock
    /// AFTER that check, while the Core Data files are being read: the read then fails with a file
    /// error, not ``ExchangeIntentServiceError/deviceLocked``, and used to land in a plain failure
    /// that only the Try again tap retried. A failure while protected data is unavailable is the
    /// same "refused while locked" case, so it is recorded as one and the unlock retries it by itself.
    static func failurePhase(for error: Error, protectedDataAvailable: Bool) -> Phase {
        guard !protectedDataAvailable else { return .failed(error) }
        if case ExchangeIntentServiceError.deviceLocked = error { return .failed(error) }
        FernletAuditLog.log("launch.loadFailedWhileLocked", context: ["errorType": "\(type(of: error))"])
        return .failed(ExchangeIntentServiceError.deviceLocked)
    }
    /// The progress line `LaunchScreen` shows while `phase == .preparing`.
    private(set) var statusMessage: String = LaunchPreparationService.initialStatusMessage

    @ObservationIgnored private var didStart = false

    /// Starts the load exactly once per process; safe to call from a re-fired `.task`.
    func startIfNeeded(healthKitService: any HealthKitServicing) async {
        guard !didStart else { return }
        didStart = true
        // Before the store (and its lazily-created proximity managers) exists: end any proximity
        // Live Activity a killed previous process stranded. This is the once-per-process seam
        // (`didStart`), so the reaper can never run while a manager in this process is live —
        // `retry()` re-enters only from `.failed`, when no store was ever built.
        await ProximityLiveActivityReaper.endOrphans()
        await loadStore(healthKitService: healthKitService)
    }

    /// Resets the one-shot guard and status, returns to `.preparing`, and re-runs the load.
    func retry(healthKitService: any HealthKitServicing) async {
        didStart = false
        phase = .preparing
        statusMessage = LaunchPreparationService.initialStatusMessage
        await startIfNeeded(healthKitService: healthKitService)
    }

    private func loadStore(healthKitService: any HealthKitServicing) async {
        do {
            let store = try await ExchangeIntentService.shared.loadStoreForUI(
                healthKitService: healthKitService
            ) { [weak self] message in
                self?.statusMessage = message
            }
            statusMessage = "Getting Fernlet ready..."
            phase = .ready(store)
            // The Apple Watch may have sent something while the app was closed (watch plan step 8).
            store.startWatchLink(over: WatchConnectivityLink(), mindful: healthKitService as? any WatchMindfulSaving)
            // Apple Health hands over the watch's mirrored workout session only to a handler already set.
            store.watchHeartRate.listen()
            // World W-09 B1: background mapping, when the person turned it on, is armed at launch.
            store.armWorldBackgroundMappingAtLaunch()
            // Pull any sealed iCloud backup into local stores on a fresh install. Detached and
            // best-effort so a slow/absent CloudKit fetch never delays launch; restored data
            // surfaces as soon as it lands (and retries next launch on failure).
            Task { await store.restoreSealedBackupsIfNeeded() }
        } catch {
            phase = Self.failurePhase(for: error, protectedDataAvailable: UIApplication.shared.isProtectedDataAvailable)
        }
    }
}
