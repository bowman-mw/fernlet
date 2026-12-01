//
//  StoragePreferencesLiveWriteTests.swift
//  FernletTests
//
//  Two state-map risks about writes to the one storage-preferences record (2026-11-30):
//  - `storage-preferences-blob#0`: `HealthKitService` keeps its own store, loaded once and never
//    refreshed, and its enable/disable wrote that frozen copy back over the app's later choices.
//  - `storage-preferences-blob#1`: the iCloud switches wrote a whole-record snapshot taken before a
//    slow Core Data reload, dropping any other write made during the reload.
//

import FernletFoundation
import Foundation
import HealthKit
import HealthKitGateway
import Testing
@testable import Fernlet

@MainActor
@Suite(.serialized)
struct StoragePreferencesLiveWriteTests {

    private func isolatedService() -> String {
        "com.fernlet.tests.storagePreferences.liveWrite.\(UUID().uuidString)"
    }

    /// A second store's write lands over the record as it stands now, keeping the first store's
    /// change made after the second store loaded.
    @Test func updateOverPersistedKeepsAnotherStoresLaterWrite() {
        let service = isolatedService()
        defer { _ = StoragePreferencesStore(keychainService: service).resetToDefaults() }
        let appStore = StoragePreferencesStore(keychainService: service)
        let frozenCopy = StoragePreferencesStore(keychainService: service)

        appStore.update { $0.sealedBackupPeriodEnabled = true }
        frozenCopy.updateOverPersisted { $0.healthKitMasterEnabled = true }

        let live = StoragePreferencesStore.currentPreferences(service: service)
        #expect(live.healthKitMasterEnabled)
        #expect(live.sealedBackupPeriodEnabled, "the frozen copy wrote its stale record over the app's change")
    }

    /// With no record stored (a wipe deleted it), the write starts from defaults, never from the
    /// pre-wipe copy the second store still holds.
    @Test func updateOverPersistedAfterAWipeStartsFromDefaults() {
        let service = isolatedService()
        defer { _ = StoragePreferencesStore(keychainService: service).resetToDefaults() }
        let appStore = StoragePreferencesStore(keychainService: service)
        appStore.update { $0.iCloudSyncEnabled = true }
        let frozenCopy = StoragePreferencesStore(keychainService: service)
        #expect(appStore.resetToDefaults())

        frozenCopy.updateOverPersisted { $0.healthKitMasterEnabled = true }

        #expect(!StoragePreferencesStore.currentPreferences(service: service).iCloudSyncEnabled,
                "the wiped iCloud choice came back from the second store's copy")
    }

    /// End to end through the real gateway: turning Health on from the service's own store keeps a
    /// choice the app made after the service was built.
    @Test func healthEnableKeepsTheAppsLaterChoice() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let service = isolatedService()
        defer { _ = StoragePreferencesStore(keychainService: service).resetToDefaults() }
        let appStore = StoragePreferencesStore(keychainService: service)
        let health = HealthKitService(preferencesStore: StoragePreferencesStore(keychainService: service))

        appStore.update { $0.sealedBackupJournalReuploadDeferred = true }
        try await health.enableIntegration()

        let live = StoragePreferencesStore.currentPreferences(service: service)
        #expect(live.healthKitMasterEnabled)
        #expect(live.sealedBackupJournalReuploadDeferred, "Health's enable dropped the app's later write")
    }

    /// The iCloud switch's save keeps a write made while its reload was running, and writes nothing
    /// when the reload fails.
    @Test func storageToggleKeepsAWriteMadeDuringTheReload() async throws {
        let service = isolatedService()
        defer { _ = StoragePreferencesStore(keychainService: service).resetToDefaults() }
        let store = StoragePreferencesStore(keychainService: service)

        try await StoragePreferenceToggle.apply({ $0.iCloudSyncEnabled = true }, to: store) { target in
            #expect(target.iCloudSyncEnabled, "the reload was not configured with the switch's change")
            store.update { $0.sealedBackupPeriodReuploadDeferred = true }
        }

        #expect(store.preferences.iCloudSyncEnabled)
        #expect(store.preferences.sealedBackupPeriodReuploadDeferred,
                "the switch's save wrote a pre-reload snapshot over the catch-up flag")
        #expect(StoragePreferencesStore.currentPreferences(service: service).sealedBackupPeriodReuploadDeferred)

        struct ReloadFailed: Error {}
        await #expect(throws: ReloadFailed.self) {
            try await StoragePreferenceToggle.apply({ $0.iCloudSyncEnabled = false }, to: store) { _ in
                throw ReloadFailed()
            }
        }
        #expect(store.preferences.iCloudSyncEnabled, "a failed reload still wrote the switch")
    }
}

/// State-map risk `storage-preferences-blob#2` (owner's pick 2026-12-01): a privacy choice the keychain
/// refused is flagged for Settings, which shows "may switch back" with Try again; a reset is never
/// flagged, because Try again there would write the row "delete everything" removed.
@MainActor
@Suite(.serialized)
struct StoragePreferencesUnsavedChangeTests {
    /// An empty service is refused by the keychain helper (`errSecParam`) — a write that cannot land.
    @Test func aRefusedWriteIsFlaggedAndTryAgainReportsIt() {
        let refusing = StoragePreferencesStore(keychainService: "")
        #expect(!refusing.hasUnsavedChange)

        refusing.update { $0.healthKitMasterEnabled = true }

        #expect(refusing.hasUnsavedChange)
        #expect(refusing.preferences.healthKitMasterEnabled, "the switch keeps the choice made")
        #expect(!refusing.retryPersist(), "Try again reports a write that still failed")
        #expect(refusing.hasUnsavedChange)
    }

    @Test func aSavedWriteAndTryAgainClearTheFlag() {
        let service = "com.fernlet.tests.storagePreferences.unsaved.\(UUID().uuidString)"
        let store = StoragePreferencesStore(keychainService: service)
        defer { _ = store.resetToDefaults() }

        store.update { $0.healthKitMasterEnabled = true }
        #expect(!store.hasUnsavedChange)
        #expect(store.retryPersist())
        #expect(StoragePreferencesStore.currentPreferences(service: service).healthKitMasterEnabled)
    }

    @Test func aResetNeverAsksForTryAgain() {
        let refusing = StoragePreferencesStore(keychainService: "")
        refusing.update { $0.healthKitMasterEnabled = true }

        _ = refusing.resetToDefaults()

        #expect(!refusing.hasUnsavedChange)
    }

    /// Both settings pages whose switches write the record carry the note.
    @Test func bothSettingsPagesShowTheNote() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for page in ["App/Fernlet/PrivacyDataSettingsView.swift", "App/Fernlet/HealthAccessSettingsView.swift"] {
            let source = try String(contentsOf: root.appendingPathComponent(page), encoding: .utf8)
            #expect(source.contains("StoragePreferencesUnsavedNote()"), "\(page) lost the unsaved-choice note")
        }
    }
}
