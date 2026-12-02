// HealthKitLiveCapabilitySwitchTests.swift
// FernletTests
//
// State-map gap `health-access-card#0` (2026-12-01): "Stop sharing" on Settings › Health did not stop the
// app's background Health reads until relaunch. The app-level `HealthKitService` (built in `FernletApp.init`)
// owns its own `StoragePreferencesStore`, loaded once at launch; its `requestedAndEnabledCapabilities` read
// that frozen per-kind map, while the card writes through the app's shared store, a different instance.
// ContentView picks which kinds to re-read on a Health change from that answer, so a kind the person stopped
// sharing kept being read. The master switch was already read live; this suite pins that each kind's switch
// is too, in both directions.
//
// Own keychain services and defaults suite per test, like `HealthKitRequestedCapabilitiesClearTests`: the
// production rows are shared by every suite in the process.

import Foundation
import FernletFoundation
import HealthKit
import HealthKitGateway
import Testing

@MainActor
@Suite(.serialized)
struct HealthKitLiveCapabilitySwitchTests {

    /// The defect: the service's store was loaded with Body signals on; Settings' store turns it off; the
    /// service must stop answering it at once, without a new instance.
    @Test func stopSharingOnAnotherStoreStopsTheServiceReadingThatKind() throws {
        try #require(HKHealthStore.isHealthDataAvailable(), "this suite needs a destination with Health")
        let fixture = try LiveSwitchFixture()
        defer { fixture.cleanup() }
        let launchService = fixture.makeService(enabled: [.bodyContext, .activityContext])
        #expect(launchService.requestedAndEnabledCapabilities(from: [.bodyContext, .activityContext])
                == [.bodyContext, .activityContext], "precondition: both kinds shared at launch")

        // Settings › Health › Body signals › Stop sharing, through the app's own (different) store.
        let settingsStore = StoragePreferencesStore(keychainService: fixture.preferencesService)
        settingsStore.update { $0.healthKitCapabilityEnabled[HealthCapability.bodyContext.rawValue] = false }

        #expect(launchService.requestedAndEnabledCapabilities(from: [.bodyContext, .activityContext]) == [.activityContext],
                "the launch-time service kept reading a kind the person stopped sharing")
        #expect(!launchService.isCapabilityRequestedAndEnabled(.bodyContext))
    }

    /// The other direction: "Give access" on Settings binds the launch-time service at once too.
    @Test func giveAccessOnAnotherStoreIsSeenAtOnce() throws {
        try #require(HKHealthStore.isHealthDataAvailable(), "this suite needs a destination with Health")
        let fixture = try LiveSwitchFixture()
        defer { fixture.cleanup() }
        let launchService = fixture.makeService(enabled: [])
        #expect(!launchService.isCapabilityRequestedAndEnabled(.mindfulness), "precondition: not shared at launch")

        let settingsStore = StoragePreferencesStore(keychainService: fixture.preferencesService)
        settingsStore.update { $0.healthKitCapabilityEnabled[HealthCapability.mindfulness.rawValue] = true }

        #expect(launchService.isCapabilityRequestedAndEnabled(.mindfulness))
    }
}

/// One test's isolated keychain rows (preferences + request ledger) and defaults suite.
@MainActor
private struct LiveSwitchFixture {
    let ledgerService: String
    let preferencesService: String
    let suiteName: String
    let defaults: UserDefaults

    init() throws {
        let token = UUID().uuidString
        ledgerService = "com.fernlet.healthkit-anchors.test.\(token)"
        preferencesService = "com.fernlet.storage-preferences.test.\(token)"
        suiteName = "fernlet.tests.healthkitLiveSwitch.\(token)"
        defaults = try #require(UserDefaults(suiteName: suiteName))
    }

    /// The app's launch-time service: master on, every kind's prompt shown, `enabled` kinds switched on, its
    /// store loaded now and never refreshed.
    func makeService(enabled: Set<HealthCapability>) -> HealthKitService {
        for capability in HealthCapability.allCases {
            HealthCapabilityRequestLedger.record(capability, keychainService: ledgerService, legacyDefaults: defaults)
        }
        let preferences = StoragePreferencesStore(keychainService: preferencesService)
        preferences.update { blob in
            blob.healthKitMasterEnabled = true
            for capability in HealthCapability.allCases {
                blob.healthKitCapabilityEnabled[capability.rawValue] = enabled.contains(capability)
            }
        }
        return HealthKitService(
            preferencesStore: preferences,
            capabilityLedgerKeychainService: ledgerService,
            capabilityLedgerDefaults: defaults
        )
    }

    func cleanup() {
        KeychainItem.deleteAll(service: ledgerService)
        KeychainItem.deleteAll(service: preferencesService)
        defaults.removePersistentDomain(forName: suiteName)
    }
}
