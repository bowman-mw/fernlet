// SettingsDefaultsKeeperTests.swift
// FernletTests
//
// Owner's bug, 2026-12-01: Look & feel, the World map switches and other settings went back to their
// defaults after iOS woke Fernlet in the background on a locked phone. The preferences file could not
// be read, so the process saw an empty domain, and its first write replaced the whole file.
//
// A locked read is modelled the way the app sees it: the domain is emptied (`removePersistentDomain`),
// so the marker and every setting read missing, and a background writer may then write one key.
//
// What these pin:
//   * Nothing is read or written while protected data is sealed.
//   * An empty view gets every backed-up key back, and the marker, once protected data is readable.
//   * A key written after the backup is never overwritten by the restore.
//   * An untrustworthy (empty) view never replaces a good backup.
//   * Delete everything leaves no copy of the cleared settings in the backup.
//
// Filter at SUITE level (`-only-testing:FernletTests/SettingsDefaultsKeeperTests`).

import Foundation
import Testing
@testable import Fernlet

struct SettingsDefaultsKeeperTests {

    /// A keeper over a fresh defaults suite and a fresh backup folder; nil-safe by construction.
    private func makeKeeper() throws -> SettingsDefaultsKeeper {
        let suite = "fernlet.tests.settingsKeeper.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("SettingsKeeperTests-\(UUID().uuidString)", isDirectory: true)
        return SettingsDefaultsKeeper(
            defaults: defaults,
            domainName: suite,
            backupURL: folder.appendingPathComponent(SettingsDefaultsKeeper.backupFileName),
            preferencesFileURL: nil
        )
    }

    /// A locked wake's view: every key and the marker read missing.
    private func simulateUnreadableView(_ keeper: SettingsDefaultsKeeper) {
        keeper.defaults.removePersistentDomain(forName: keeper.domainName)
    }

    /// A keeper holding the owner's settings, a marker and a backup of both.
    private func makeSettledKeeper() throws -> SettingsDefaultsKeeper {
        let keeper = try makeKeeper()
        keeper.defaults.set("dark", forKey: "fernletAppearanceMode")
        keeper.defaults.set(true, forKey: "fernlet.worldMap.showWornPaths")
        keeper.defaults.set(3, forKey: "fernlet.feedback.haptics")
        #expect(keeper.settle(protectedDataAvailable: true) == .started)
        return keeper
    }

    @Test func nothingIsReadOrWrittenWhileProtectedDataIsSealed() throws {
        let keeper = try makeSettledKeeper()
        simulateUnreadableView(keeper)

        #expect(keeper.settle(protectedDataAvailable: false) == .waitingForUnlock)
        #expect(!keeper.isTrustworthy)
        #expect(keeper.defaults.string(forKey: "fernletAppearanceMode") == nil)
    }

    @Test func firstSettleWithNoBackupWritesTheMarkerAndABackup() throws {
        let keeper = try makeKeeper()
        keeper.defaults.set("light", forKey: "fernletAppearanceMode")

        #expect(keeper.settle(protectedDataAvailable: true) == .started)
        #expect(keeper.isTrustworthy)
        #expect(FileManager.default.fileExists(atPath: keeper.backupURL.path))
        #expect(keeper.settle(protectedDataAvailable: true) == .healthy)
    }

    @Test func anEmptyViewGetsEverySettingBackAtUnlock() throws {
        let keeper = try makeSettledKeeper()
        simulateUnreadableView(keeper)
        // The background writer that used to wipe everything: one key, into the empty view.
        keeper.defaults.set(true, forKey: "fernlet.worldMap.calendarFlightsUpgraded")

        #expect(keeper.settle(protectedDataAvailable: true) == .restored(keys: 3))
        #expect(keeper.defaults.string(forKey: "fernletAppearanceMode") == "dark")
        #expect(keeper.defaults.bool(forKey: "fernlet.worldMap.showWornPaths"))
        #expect(keeper.defaults.integer(forKey: "fernlet.feedback.haptics") == 3)
        #expect(keeper.defaults.bool(forKey: "fernlet.worldMap.calendarFlightsUpgraded"))
        #expect(keeper.isTrustworthy)
    }

    @Test func aKeyWrittenAfterTheBackupIsNeverOverwritten() throws {
        let keeper = try makeSettledKeeper()
        simulateUnreadableView(keeper)
        keeper.defaults.set("light", forKey: "fernletAppearanceMode")

        #expect(keeper.settle(protectedDataAvailable: true) == .restored(keys: 2))
        #expect(keeper.defaults.string(forKey: "fernletAppearanceMode") == "light")
    }

    @Test func anEmptyViewNeverReplacesAGoodBackup() throws {
        let keeper = try makeSettledKeeper()
        simulateUnreadableView(keeper)
        keeper.defaults.set(true, forKey: "fernlet.worldMap.calendarFlightsUpgraded")

        #expect(!keeper.backUp())
        // The backup still holds the real settings, so a later settle still restores them.
        #expect(keeper.settle(protectedDataAvailable: true) == .restored(keys: 3))
    }

    @Test func deleteEverythingLeavesNoCopyOfTheClearedSettings() throws {
        let keeper = try makeSettledKeeper()
        keeper.defaults.removeObject(forKey: "fernletAppearanceMode")
        keeper.defaults.removeObject(forKey: "fernlet.worldMap.showWornPaths")

        #expect(keeper.replaceBackupAfterWipe())
        simulateUnreadableView(keeper)
        #expect(keeper.settle(protectedDataAvailable: true) == .restored(keys: 1))
        #expect(keeper.defaults.object(forKey: "fernletAppearanceMode") == nil)
        #expect(keeper.defaults.object(forKey: "fernlet.worldMap.showWornPaths") == nil)
        #expect(keeper.defaults.integer(forKey: "fernlet.feedback.haptics") == 3)
    }

    @Test func aBackupIsKeptOutOfDeviceBackups() throws {
        let keeper = try makeSettledKeeper()
        let values = try keeper.backupURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }
}
