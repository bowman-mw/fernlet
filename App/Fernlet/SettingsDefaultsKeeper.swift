import Foundation
import FernletFoundation

/// Keeps the app's `UserDefaults` from being silently reset by a launch that could not read them.
///
/// **The bug (owner, 2026-12-01).** Look & feel, the World map switches and every other
/// `UserDefaults` setting went back to their defaults after iOS woke Fernlet in the background on a
/// locked phone. The preferences file is a protected file: while it cannot be read, the process sees
/// an empty domain, and the first write that process makes replaces the whole file with only what it
/// wrote. A process that started before the first unlock after a restart can keep seeing the empty
/// view after the unlock too (`OnboardingCompletionMarker` records the same fact). The app's default
/// file protection is now "until first unlock", which makes the file readable on an ordinary locked
/// wake; this type covers what that cannot.
///
/// **How.** Three parts, all keyed on one marker the keeper writes into the domain itself:
/// - **The marker.** ``markerKey`` reads `true` only in a view that holds the real settings. A view
///   that cannot be read reads it missing, so ``isTrustworthy`` is the "may I write here?" check the
///   few writers that run before the records store loads ask first.
/// - **The backup.** ``backUp()`` copies the whole domain to a file of its own (``backupFileName``,
///   "until first unlock" protection, kept out of device backups) whenever the view is trustworthy:
///   when Fernlet goes to the background, and after every settle.
/// - **The restore.** ``settle(protectedDataAvailable:)`` runs before the records store loads, at
///   the unlock edge and at every activation. When the marker reads missing while protected data is
///   readable, it puts back every key the backup holds that the current view lacks, then writes the
///   marker. Keys the view already holds are never overwritten: they were written after the backup.
///
/// **What it cannot do.** Settings changed after the last backup and then lost to a wipe stay lost,
/// and a launch before the first unlock still cannot read the backup; the restore waits for unlock.
///
/// **Privacy.** The backup holds exactly what the preferences file holds, under the same protection
/// class. "Delete everything" replaces it with the cleared domain (``replaceBackupAfterWipe()``).
nonisolated struct SettingsDefaultsKeeper {
    /// The marker key. A token: never localize or rename it, or every install reads as unreadable once.
    static let markerKey = "fernlet.settingsKeeper.readable"
    /// The backup's file name inside its folder. A token, like ``markerKey``.
    static let backupFileName = "settings-backup.plist"
    /// The folder inside Application Support that holds the backup.
    static let backupFolderName = "SettingsBackup"
    /// The largest backup written or read. The domain is a few kilobytes; anything near this is a bug.
    static let maxBackupBytes = 2_000_000
    /// The most keys a restore puts back (Power of 10 R2: every loop bounded).
    static let maxRestoredKeys = 4_000

    /// What ``settle(protectedDataAvailable:)`` found and did.
    enum Outcome: Equatable {
        /// The marker was there: the view holds the real settings.
        case healthy
        /// The marker was missing and the backup filled in this many keys.
        case restored(keys: Int)
        /// The marker was missing and there was no backup (a first launch of this build, or a new install).
        case started
        /// Protected data is sealed: nothing was read or written.
        case waitingForUnlock
    }

    /// The defaults this keeper guards.
    let defaults: UserDefaults
    /// The persistent domain name `defaults` writes to: the bundle identifier for `.standard`.
    let domainName: String
    /// Where the backup lives.
    let backupURL: URL
    /// The preferences plist whose protection class is re-pinned, or nil (tests).
    let preferencesFileURL: URL?

    /// The keeper for `UserDefaults.standard`, or nil when the bundle has no identifier.
    static var standard: SettingsDefaultsKeeper? {
        guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
        let fileManager = FileManager.default
        guard let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
              let library = fileManager.urls(for: .libraryDirectory, in: .userDomainMask).first else { return nil }
        return SettingsDefaultsKeeper(
            defaults: .standard,
            domainName: bundleID,
            backupURL: support.appendingPathComponent(backupFolderName, isDirectory: true)
                .appendingPathComponent(backupFileName, isDirectory: false),
            preferencesFileURL: library.appendingPathComponent("Preferences", isDirectory: true)
                .appendingPathComponent("\(bundleID).plist", isDirectory: false)
        )
    }

    /// Whether `UserDefaults.standard` holds the real settings: the check a writer that can run before
    /// the records store loads makes before it writes. False when the bundle has no identifier.
    static var standardIsTrustworthy: Bool { standard?.isTrustworthy ?? false }

    /// Whether this view of the domain holds the real settings (the marker reads `true`).
    var isTrustworthy: Bool { defaults.bool(forKey: Self.markerKey) }

    /// Settles the standard keeper and audits the outcome. Call it before the records store loads, at
    /// the unlock edge and at every activation; it is cheap when the marker is there.
    static func settleStandard(protectedDataAvailable: Bool, trigger: String) {
        guard let keeper = standard else {
            FernletAuditLog.log("settingsKeeper.noBundleIdentifier", context: ["trigger": trigger])
            return
        }
        switch keeper.settle(protectedDataAvailable: protectedDataAvailable) {
        case .healthy, .waitingForUnlock:
            return
        case .restored(let keys):
            FernletAuditLog.log("settingsKeeper.restored", context: ["trigger": trigger, "keys": "\(keys)"])
        case .started:
            FernletAuditLog.log("settingsKeeper.started", context: ["trigger": trigger])
        }
    }

    /// Makes the view trustworthy if it can: restores from the backup when the marker reads missing,
    /// writes the marker, re-pins the preferences file's protection and refreshes the backup.
    ///
    /// - Parameter protectedDataAvailable: `UIApplication.isProtectedDataAvailable`. While false nothing
    ///   is read or written: the backup may be unreadable too, and a write could replace the domain.
    /// - Returns: What it found and did.
    func settle(protectedDataAvailable: Bool) -> Outcome {
        guard protectedDataAvailable else { return .waitingForUnlock }
        if isTrustworthy {
            pinPreferencesProtection()
            return .healthy
        }
        let restored = restoreMissingKeys()
        defaults.set(true, forKey: Self.markerKey)
        pinPreferencesProtection()
        // A failed backup is audited and retried at the next background edge; the restore stands.
        if !backUp() { FernletAuditLog.log("settingsKeeper.backupAfterSettleFailed") }
        return restored.map { .restored(keys: $0) } ?? .started
    }

    /// Copies the whole domain to the backup file. Refuses while the view is not trustworthy, so an
    /// empty view never replaces a good backup.
    ///
    /// - Returns: Whether the backup now matches the domain.
    func backUp() -> Bool {
        guard isTrustworthy else { return false }
        guard let domain = defaults.persistentDomain(forName: domainName) else { return false }
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: domain, format: .binary, options: 0)
            guard data.count <= Self.maxBackupBytes else {
                FernletAuditLog.log("settingsKeeper.backupTooLarge", context: ["bytes": "\(data.count)"])
                return false
            }
            let folder = backupURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: backupURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutableURL = backupURL
            try mutableURL.setResourceValues(values)
            return true
        } catch {
            FernletAuditLog.log("settingsKeeper.backupFailed", context: ["errorType": "\(type(of: error))"])
            return false
        }
    }

    /// "Delete everything": drops the old backup, which still holds the settings the wipe just cleared,
    /// and writes one of the cleared domain.
    ///
    /// - Returns: Whether no copy of the pre-wipe settings is left.
    func replaceBackupAfterWipe() -> Bool {
        if FileManager.default.fileExists(atPath: backupURL.path) {
            do {
                try FileManager.default.removeItem(at: backupURL)
            } catch {
                FernletAuditLog.log("settingsKeeper.wipeRemoveFailed", context: ["errorType": "\(type(of: error))"])
                return false
            }
        }
        // A failed fresh backup leaves no file at all, which is still no copy of the old settings.
        if !backUp() { FernletAuditLog.log("settingsKeeper.wipeBackupSkipped") }
        return true
    }

    /// Puts back every backed-up key the current view lacks.
    ///
    /// - Returns: How many keys were put back, or nil when there is no usable backup.
    func restoreMissingKeys() -> Int? {
        guard let backup = readBackup() else { return nil }
        let current = defaults.persistentDomain(forName: domainName) ?? [:]
        var restored = 0
        for (key, value) in backup.prefix(Self.maxRestoredKeys) where current[key] == nil && key != Self.markerKey {
            // The one generic setter in the app (`PersistedSurfaceWipeBoundaryTests` seam): it only
            // writes back keys and values this domain already held, each with its own wipe row.
            defaults.set(value, forKey: key)
            restored += 1
        }
        return restored
    }

    /// The backup's contents, or nil when it is missing, too large or unreadable.
    private func readBackup() -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: backupURL.path) else { return nil }
        do {
            let data = try Data(contentsOf: backupURL)
            guard data.count <= Self.maxBackupBytes else {
                FernletAuditLog.log("settingsKeeper.backupTooLargeToRead", context: ["bytes": "\(data.count)"])
                return nil
            }
            let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
            guard let domain = plist as? [String: Any] else {
                FernletAuditLog.log("settingsKeeper.backupNotADictionary")
                return nil
            }
            return domain
        } catch {
            FernletAuditLog.log("settingsKeeper.backupReadFailed", context: ["errorType": "\(type(of: error))"])
            return nil
        }
    }

    /// Re-pins the preferences file to "until first unlock". Files keep the class they were created
    /// with, so a file made under the old Complete default stays unreadable on locked wakes until
    /// something re-pins it.
    private func pinPreferencesProtection() {
        guard let url = preferencesFileURL, FileManager.default.fileExists(atPath: url.path) else { return }
        let wanted = FileProtectionType.completeUntilFirstUserAuthentication
        do {
            let current = try FileManager.default.attributesOfItem(atPath: url.path)[.protectionKey] as? FileProtectionType
            guard current != wanted else { return }
            try FileManager.default.setAttributes([.protectionKey: wanted], ofItemAtPath: url.path)
            FernletAuditLog.log("settingsKeeper.preferencesProtectionPinned")
        } catch {
            FernletAuditLog.log("settingsKeeper.preferencesPinFailed", context: ["errorType": "\(type(of: error))"])
        }
    }
}
