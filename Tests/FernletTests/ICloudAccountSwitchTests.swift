//
//  ICloudAccountSwitchTests.swift
//  FernletTests
//
//  The iCloud account switch (state-map risks `persistence-icloud-reload#2` and `own-photo-backup#2`,
//  plan Docs/iCloud-Account-Switch-Plan-2026-11-30.md, owner picks 2026-12-01). The simulator cannot
//  switch Apple IDs, so every account here is an injected tag:
//  1. The pure gate's whole truth table, and the tag's shape.
//  2. The synced store's reload taking `.pauseForChoice` on the in-memory path, and the two answers
//     ("Sync to this account", "Keep on this iPhone only").
//  3. The photo backup over a mock record database per account: the same account keeps its ledgers;
//     a different one resets them and deletes nothing; a restore into a non-empty corpus runs after
//     the reset; the hold uploads nothing until "Back up"; "Turn off" deletes nothing.
//  4. The Sealed backup v2 engine: held while sync is paused, reset (not deleted) under the new account.
//

import CloudKit
import CloudKitSync
import CoreData
import CryptoKit
import FernletCrypto
import FernletFoundation
import Foundation
import PrivateMediaStore
import ProximityKit
import Security
import Testing
import UIKit
@testable import Fernlet

@MainActor
@Suite(.serialized)
struct ICloudAccountSwitchTests {

    // MARK: - 1. The gate

    /// Every row of the gate: sync off is local-only whatever the accounts; with sync on only a stored
    /// tag that differs from a signed-in one pauses — signed out and a first launch attach as today.
    @Test(arguments: [
        (nil, nil, false, AccountSwitchDecision.localOnly),
        (nil, "A", false, .localOnly),
        ("A", nil, false, .localOnly),
        ("A", "A", false, .localOnly),
        ("A", "B", false, .localOnly),
        (nil, "B", false, .localOnly),
        (nil, nil, true, .attach),
        (nil, "A", true, .attach),
        ("A", nil, true, .attach),
        ("A", "A", true, .attach),
        ("A", "B", true, .pauseForChoice),
        ("B", "A", true, .pauseForChoice)
    ] as [(String?, String?, Bool, AccountSwitchDecision)])
    func theGateDecidesEveryRow(row: (String?, String?, Bool, AccountSwitchDecision)) {
        #expect(AccountSwitchGate.decide(storedTag: row.0, currentTag: row.1, syncChosen: row.2) == row.3)
    }

    /// The comparison under the gate and the photo and v2 passes.
    @Test func theComparisonNamesEachCase() {
        #expect(ICloudAccountTag.compare(stored: "A", current: nil) == .signedOut)
        #expect(ICloudAccountTag.compare(stored: nil, current: nil) == .signedOut)
        #expect(ICloudAccountTag.compare(stored: nil, current: "A") == .firstSeen)
        #expect(ICloudAccountTag.compare(stored: "A", current: "A") == .same)
        #expect(ICloudAccountTag.compare(stored: "A", current: "B") == .different)
    }

    /// The tag is the first 16 bytes of SHA-256 of the archive, as hex: stable for one archive,
    /// different for another, and nothing of the archive shows through.
    @Test func theTagIsSixteenBytesOfSHA256AsHex() {
        let archive = Data("token-one".utf8)
        let tag = ICloudAccountTag.tag(forArchivedToken: archive)
        let expected = SHA256.hash(data: archive).prefix(16).map { String(format: "%02x", $0) }.joined()
        #expect(tag == expected)
        #expect(tag.count == 32)
        #expect(tag == ICloudAccountTag.tag(forArchivedToken: Data("token-one".utf8)))
        #expect(tag != ICloudAccountTag.tag(forArchivedToken: Data("token-two".utf8)))
    }

    // MARK: - 2. The synced store's reload

    private static let syncOn = StoragePreferences(iCloudSyncEnabled: true)
    private static let syncOff = StoragePreferences(iCloudSyncEnabled: false)

    /// An in-memory controller whose signed-in account is `account.value`.
    private func controller(_ account: AccountBox) -> PersistenceController {
        PersistenceController(inMemory: true, preferences: Self.syncOff, currentAccountTag: { account.value })
    }

    /// A first launch records the account and attaches; the same account attaches again; a different
    /// one loads local-only with sync still chosen, and the stored tag still names the first account.
    @Test func aReloadUnderADifferentAccountPausesForAChoice() async throws {
        let account = AccountBox("A")
        let persistence = controller(account)

        try await persistence.reload(with: Self.syncOn)
        #expect(persistence.lastAccountDecision == .attach)
        #expect(!persistence.accountSwitchPaused)
        #expect(persistence.storedAccountTag == "A", "a first launch records the account, with no pause")

        try await persistence.reload(with: Self.syncOn)
        #expect(persistence.lastAccountDecision == .attach, "the same account behaves as today")

        account.value = "B"
        try await persistence.reload(with: Self.syncOn)
        #expect(persistence.lastAccountDecision == .pauseForChoice)
        #expect(persistence.accountSwitchPaused)
        #expect(persistence.loadedPreferences.iCloudSyncEnabled, "sync stays chosen while paused")
        #expect(persistence.activeStoreDescription?.cloudKitContainerOptions == nil, "nothing is attached")
        #expect(persistence.storedAccountTag == "A", "the pause records nothing")
        #expect(!persistence.syncSwitchUnfinished(chosen: Self.syncOn), "a pause is not a failed switch")
    }

    /// A signed-out phone behaves as today: no pause, and the stored account is kept for its return.
    @Test func aSignedOutPhoneNeitherPausesNorForgets() async throws {
        let account = AccountBox("A")
        let persistence = controller(account)
        try await persistence.reload(with: Self.syncOn)
        account.value = nil
        try await persistence.reload(with: Self.syncOn)
        #expect(persistence.lastAccountDecision == .attach)
        #expect(!persistence.accountSwitchPaused)
        #expect(persistence.storedAccountTag == "A")
        account.value = "A"
        try await persistence.reload(with: Self.syncOn)
        #expect(!persistence.accountSwitchPaused, "signing back in to the same account resumes as today")
    }

    /// "Sync to this account": the new account is recorded and the reload attaches.
    @Test func syncToThisAccountRecordsItAndAttaches() async throws {
        let account = AccountBox("A")
        let persistence = controller(account)
        try await persistence.reload(with: Self.syncOn)
        account.value = "B"
        try await persistence.reload(with: Self.syncOn)
        #expect(persistence.accountSwitchPaused)

        try await persistence.syncToCurrentAccount { Self.syncOn }
        #expect(persistence.storedAccountTag == "B")
        #expect(persistence.lastAccountDecision == .attach)
        #expect(!persistence.accountSwitchPaused)
    }

    /// "Keep on this iPhone only": the new account is recorded and sync goes off — the reload loads
    /// local-only, the pause clears, and turning sync back on later attaches without asking again.
    @Test func keepOnThisIPhoneOnlyRecordsItAndLoadsLocalOnly() async throws {
        let account = AccountBox("A")
        let persistence = controller(account)
        try await persistence.reload(with: Self.syncOn)
        account.value = "B"
        try await persistence.reload(with: Self.syncOn)

        persistence.recordCurrentAccountTag()
        try await persistence.reload(with: Self.syncOff)
        #expect(persistence.storedAccountTag == "B")
        #expect(persistence.lastAccountDecision == .localOnly)
        #expect(!persistence.accountSwitchPaused)
        #expect(!persistence.loadedPreferences.iCloudSyncEnabled)

        try await persistence.reload(with: Self.syncOn)
        #expect(persistence.lastAccountDecision == .attach)
    }

    /// Delete everything's leg: the tag goes, so the next reload records the account it finds.
    @Test func theWipeLegForgetsTheAccount() async throws {
        let account = AccountBox("A")
        let persistence = controller(account)
        try await persistence.reload(with: Self.syncOn)
        persistence.clearAccountTagForWipe()
        #expect(persistence.storedAccountTag == nil)
        account.value = "B"
        try await persistence.reload(with: Self.syncOn)
        #expect(persistence.lastAccountDecision == .attach)
        #expect(persistence.storedAccountTag == "B")
    }

    /// Review finding 1: the account tag is recorded only where a person CHOOSES sync — onboarding's
    /// storage card, Privacy & Data's switch, the pause note — never from the preference watcher, where
    /// a false→true change can be `refreshFromPersistedBlob()` after first unlock, not a choice.
    @Test func onlyAChoiceRecordsTheAccountNeverARefresh() throws {
        let allowed: Set<String> = [
            "App/Fernlet/OnboardingStorageChoiceView.swift",
            "App/Fernlet/PrivacyDataSettingsView.swift",
            "App/Fernlet/ICloudAccountSwitchNotes.swift"
        ]
        let root = RepoRoot.url("App")
        let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var callers: Set<String> = []
        for case let url as URL in files where url.pathExtension == "swift" {
            let source = try String(contentsOf: url, encoding: .utf8)
            guard source.contains("recordCurrentAccountTag()") else { continue }
            callers.insert(String(url.standardizedFileURL.path.dropFirst(RepoRoot.url.standardizedFileURL.path.count + 1)))
        }
        #expect(callers == allowed, "the account tag is recorded outside a choice site: \(callers.subtracting(allowed))")
        let app = try String(contentsOf: RepoRoot.url("App/Fernlet/FernletApp.swift"), encoding: .utf8)
        #expect(!app.contains("recordCurrentAccountTag()"), "the preference watcher must not record the account")
    }

    /// Review finding 1, the behaviour: sync read as on only after a refresh (no choice made) under a
    /// different account still pauses — the reload never records the account by itself.
    @Test func aRefreshDrivenSyncOnUnderANewAccountStillPauses() async throws {
        let account = AccountBox("A")
        let persistence = controller(account)
        try await persistence.reload(with: Self.syncOn)
        // A relaunch before first unlock reads defaults (sync off); unlock refreshes the blob to sync on.
        account.value = "B"
        try await persistence.reload(with: Self.syncOff)
        try await persistence.reload(with: Self.syncOn)
        #expect(persistence.accountSwitchPaused)
        #expect(persistence.storedAccountTag == "A")
    }

    /// Review finding 2: Delete everything keeps sync on, so during a pause the wipe leg keeps the tag —
    /// the wipe's own reload, and every later one, still pauses instead of attaching under the new
    /// account. The leg's answer does not depend on the purge: rows a failed purge left are never
    /// exported to an account nobody chose. Signed out keeps it too; the same account clears it.
    @Test func theWipeLegKeepsThePauseWhetherOrNotThePurgeLanded() async throws {
        let account = AccountBox("A")
        let persistence = controller(account)
        try await persistence.reload(with: Self.syncOn)
        account.value = "B"
        try await persistence.reload(with: Self.syncOn)
        #expect(persistence.accountSwitchPaused)

        persistence.clearAccountTagForWipe()
        #expect(persistence.storedAccountTag == "A", "the pause outlives the wipe")
        try await persistence.reload(with: Self.syncOn)
        #expect(persistence.lastAccountDecision == .pauseForChoice)
        #expect(persistence.activeStoreDescription?.cloudKitContainerOptions == nil)

        account.value = nil
        persistence.clearAccountTagForWipe()
        #expect(persistence.storedAccountTag == "A", "signed out: kept, so the next sign-in is compared")
    }

    // MARK: - 3. The photo backup

    /// One account per mock database; `account.value` says which is signed in.
    @MainActor
    private final class Accounts {
        let a = AccountSwitchPhotoDatabase()
        let b = AccountSwitchPhotoDatabase()
        let account = AccountBox("A")
        var current: AccountSwitchPhotoDatabase { account.value == "B" ? b : a }
    }

    private func plantedIdentity() throws -> (identity: IdentityService, service: String) {
        let service = "com.fernlet.identity.test.accountswitch.\(UUID().uuidString)"
        let identity = IdentityService(keychainService: service)
        try identity.ensureProvisioned()
        #expect(KeychainItem.store(
            Data((0..<32).map { UInt8($0 &+ 7) }),
            account: "backupEscrowPrivateKey",
            service: service,
            accessibility: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            synchronizable: false
        ) == errSecSuccess)
        #expect(identity.loadBackupEscrowKeyForOpen())
        return (identity, service)
    }

    private func makeCloud(_ database: AccountSwitchPhotoDatabase) -> CloudKitDataService {
        CloudKitDataService(
            accountProvider: AlwaysAvailableAccountProvider(),
            database: database,
            zoneID: CKRecordZone.ID(zoneName: "test-zone", ownerName: CKCurrentUserDefaultName),
            isCloudKitSyncEnabled: { true }
        )
    }

    private func temporaryDocumentsDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AccountSwitchDocs-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func mealStore(in documentsDirectory: URL) -> MealPhotoStore {
        MealPhotoStore(
            directory: OwnPhotoCorpusLayout.mealPhotosDirectory(in: documentsDirectory),
            keyProvider: KeychainPrivateMediaKeyProvider(role: .ownPhotos)
        )
    }

    private func jpeg(_ color: UIColor) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 48), format: format)
        return renderer.image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        }.jpegData(compressionQuality: 0.7) ?? Data()
    }

    /// The ids a corpus's committed manifest names in `database`.
    private func manifestIDs(
        _ database: AccountSwitchPhotoDatabase,
        identity: IdentityService
    ) async throws -> Set<UUID> {
        let service = SealedPhotoBackupService(
            cloudDataService: makeCloud(database),
            identityService: identity,
            generationStore: SealedBackupGenerationStore(defaults: isolatedDefaults())
        )
        var ids: Set<UUID> = []
        _ = try await service.restore(corpus: .meal) { id, _ in
            ids.insert(id)
            return true
        }
        return ids
    }

    private func isolatedDefaults() -> UserDefaults {
        UserDefaults(suiteName: "fernlet.tests.accountSwitch.\(UUID().uuidString)") ?? .standard
    }

    /// One phone: a coordinator over `device`, its own defaults, the planted identity and the
    /// signed-in account's database.
    private func phone(
        _ accounts: Accounts,
        device: URL,
        identity: IdentityService,
        defaults: UserDefaults,
        host: AccountHoldHost
    ) -> OwnPhotoBackupCoordinator {
        OwnPhotoBackupCoordinator(
            host: host,
            documentsDirectory: device,
            identityFactory: { identity },
            cloudFactory: { self.makeCloud(accounts.current) },
            defaults: defaults,
            accountTag: { accounts.account.value }
        )
    }

    /// The same account: the pass keeps its ledgers, records the account at the manifest commit and
    /// holds nothing.
    @Test func theSameAccountKeepsTheLedgers() async throws {
        let (identity, keychain) = try plantedIdentity()
        defer { KeychainItem.deleteAll(service: keychain) }
        let accounts = Accounts()
        let device = temporaryDocumentsDirectory()
        defer { try? FileManager.default.removeItem(at: device) }
        let photo = try #require(mealStore(in: device).save(jpeg(.systemTeal)))
        let defaults = isolatedDefaults()
        let host = AccountHoldHost()
        let coordinator = phone(accounts, device: device, identity: identity, defaults: defaults, host: host)

        #expect(await coordinator.setEnabled(true))
        #expect(OwnPhotoAccountBinding(defaults: defaults).storedTag == "A", "recorded beside the ledger at commit")
        _ = await coordinator.synchronize(preferenceOverride: true)

        #expect(OwnPhotoUploadLedger(defaults: defaults).uploadedIDs(for: .meal) == [photo])
        #expect(coordinator.hasUploadedAnyCorpus)
        #expect(!OwnPhotoAccountBinding(defaults: defaults).isHeld)
        #expect(host.holds.allSatisfy { !$0 })
        #expect(accounts.a.deleteCount == 0)
    }

    /// A different account: before any CloudKit call the ledgers, the photo generation marks, the
    /// commit proof and the format latch reset as teardown resets them — and NOTHING is deleted in
    /// either account. Uploads are held, and the host hears it.
    @Test func aDifferentAccountResetsTheLedgersAndDeletesNothing() async throws {
        let (identity, keychain) = try plantedIdentity()
        defer { KeychainItem.deleteAll(service: keychain) }
        let accounts = Accounts()
        let device = temporaryDocumentsDirectory()
        defer { try? FileManager.default.removeItem(at: device) }
        _ = try #require(mealStore(in: device).save(jpeg(.systemTeal)))
        let defaults = isolatedDefaults()
        let host = AccountHoldHost()
        let coordinator = phone(accounts, device: device, identity: identity, defaults: defaults, host: host)
        #expect(await coordinator.setEnabled(true))
        SealedPhotoBackupMigrationLatch(defaults: defaults).markComplete()
        let recordsInA = accounts.a.records.count
        #expect(SealedBackupGenerationStore(defaults: defaults).lastSeenPhoto(for: .meal) > 0)

        accounts.account.value = "B"
        _ = await coordinator.synchronize(preferenceOverride: true)

        #expect(!coordinator.hasUploadedAnyCorpus, "the upload ledger was reset")
        #expect(OwnPhotoRestoreRepairLedger(defaults: defaults).pendingIDs(for: .meal).isEmpty)
        #expect(!OwnPhotoEscrowCommitLedger(defaults: defaults).isCommitted)
        #expect(!SealedPhotoBackupMigrationLatch(defaults: defaults).isComplete)
        #expect(SealedBackupGenerationStore(defaults: defaults).lastSeenPhoto(for: .meal) == 0)
        #expect(OwnPhotoAccountBinding(defaults: defaults).storedTag == "B")
        #expect(OwnPhotoAccountBinding(defaults: defaults).isHeld)
        #expect(host.holds.last == true)
        #expect(accounts.a.deleteCount == 0 && accounts.b.deleteCount == 0, "nothing deleted in either account")
        #expect(accounts.a.records.count == recordsInA, "the first account's backup is untouched")
        #expect(accounts.b.records.isEmpty, "nothing uploaded to the new account while held")
    }

    /// The new account's own set comes down after the reset, around this phone's own photo — and the
    /// hold uploads nothing until "Back up", after which the phone's photo joins that account's set.
    @Test func aRestoreRunsAfterTheResetAndTheHoldUploadsNothingUntilBackUp() async throws {
        let (identity, keychain) = try plantedIdentity()
        defer { KeychainItem.deleteAll(service: keychain) }
        let accounts = Accounts()

        // Account B already holds a photo from another iPhone.
        let otherPhone = temporaryDocumentsDirectory()
        defer { try? FileManager.default.removeItem(at: otherPhone) }
        let theirs = try #require(mealStore(in: otherPhone).save(jpeg(.systemPink)))
        let theirBytes = try #require(mealStore(in: otherPhone).imageData(for: theirs))
        accounts.account.value = "B"
        let otherHost = AccountHoldHost()  // the coordinator holds its host unowned
        let other = phone(accounts, device: otherPhone, identity: identity, defaults: isolatedDefaults(), host: otherHost)
        #expect(await other.setEnabled(true))
        let savesInB = accounts.b.saveCount

        // This iPhone backed up its own photo to account A.
        accounts.account.value = "A"
        let device = temporaryDocumentsDirectory()
        defer { try? FileManager.default.removeItem(at: device) }
        let mine = try #require(mealStore(in: device).save(jpeg(.systemTeal)))
        let myBytes = try #require(mealStore(in: device).imageData(for: mine))
        let defaults = isolatedDefaults()
        let host = AccountHoldHost()
        let coordinator = phone(accounts, device: device, identity: identity, defaults: defaults, host: host)
        #expect(await coordinator.setEnabled(true))

        // Signed in to B: reset, restore B's set into the non-empty corpus, upload nothing.
        accounts.account.value = "B"
        _ = await coordinator.synchronizeFullyVerified(preferenceOverride: true)
        #expect(mealStore(in: device).imageData(for: theirs) == theirBytes, "B's set restored after the reset")
        #expect(mealStore(in: device).imageData(for: mine) == myBytes, "this phone's own photo is kept")
        #expect(accounts.b.saveCount == savesInB, "the hold uploaded nothing")
        #expect(try await manifestIDs(accounts.b, identity: identity) == [theirs])
        _ = await coordinator.synchronize(preferenceOverride: true)
        #expect(accounts.b.saveCount == savesInB, "nor does the next ambient pass")
        #expect(!OwnPhotoEscrowCommitLedger(defaults: defaults).isCommitted, "a held route is not a committed one")

        // "Back up": the hold lifts and this phone's photo joins B's set.
        coordinator.acceptCurrentAccount()
        #expect(host.holds.last == false)
        _ = await coordinator.synchronizeFullyVerified(preferenceOverride: true)
        #expect(try await manifestIDs(accounts.b, identity: identity) == [theirs, mine])
        #expect(OwnPhotoAccountBinding(defaults: defaults).storedTag == "B")
        #expect(!OwnPhotoAccountBinding(defaults: defaults).isHeld)
        #expect(accounts.a.deleteCount == 0 && accounts.b.deleteCount == 0)
        #expect(try await manifestIDs(accounts.a, identity: identity) == [mine], "A's backup is untouched")
    }

    /// "Turn off" from the prompt drops this phone's bookkeeping and the hold, and deletes nothing in
    /// either account — unlike the switch's own turn-off, which deletes the backup it can reach.
    @Test func turningOffAfterTheSwitchDeletesNothing() async throws {
        let (identity, keychain) = try plantedIdentity()
        defer { KeychainItem.deleteAll(service: keychain) }
        let accounts = Accounts()
        let device = temporaryDocumentsDirectory()
        defer { try? FileManager.default.removeItem(at: device) }
        _ = try #require(mealStore(in: device).save(jpeg(.systemTeal)))
        let defaults = isolatedDefaults()
        let host = AccountHoldHost()
        let coordinator = phone(accounts, device: device, identity: identity, defaults: defaults, host: host)
        #expect(await coordinator.setEnabled(true))
        accounts.account.value = "B"
        _ = await coordinator.synchronize(preferenceOverride: true)
        let recordsInA = accounts.a.records.count

        await coordinator.turnOffAfterAccountSwitch()

        #expect(OwnPhotoAccountBinding(defaults: defaults).storedTag == nil)
        #expect(!OwnPhotoAccountBinding(defaults: defaults).isHeld)
        #expect(host.holds.last == false)
        #expect(accounts.a.deleteCount == 0 && accounts.b.deleteCount == 0)
        #expect(accounts.a.records.count == recordsInA)
    }

    /// The new account's database holding another iPhone's photo, so a delete there would be seen.
    private func seedAccountB(_ accounts: Accounts, identity: IdentityService) async throws -> (OwnPhotoBackupCoordinator, AccountHoldHost, URL) {
        let otherPhone = temporaryDocumentsDirectory()
        _ = try #require(mealStore(in: otherPhone).save(jpeg(.systemPink)))
        accounts.account.value = "B"
        let otherHost = AccountHoldHost()
        let other = phone(accounts, device: otherPhone, identity: identity, defaults: isolatedDefaults(), host: otherHost)
        #expect(await other.setEnabled(true))
        return (other, otherHost, otherPhone)
    }

    /// Review finding 3: while uploads are held, the switch's own turn-off and Delete everything's
    /// photo leg (both `tearDownForDeleteAll`) delete NOTHING in the new account — they end as the
    /// prompt's "Turn off".
    @Test func turningOffOrWipingWhileHeldDeletesNothingInTheNewAccount() async throws {
        let (identity, keychain) = try plantedIdentity()
        defer { KeychainItem.deleteAll(service: keychain) }
        for wipe in [false, true] {
            let accounts = Accounts()
            let seeded = try await seedAccountB(accounts, identity: identity)
            defer { try? FileManager.default.removeItem(at: seeded.2) }
            accounts.account.value = "A"
            let device = temporaryDocumentsDirectory()
            defer { try? FileManager.default.removeItem(at: device) }
            _ = try #require(mealStore(in: device).save(jpeg(.systemTeal)))
            let defaults = isolatedDefaults()
            let host = AccountHoldHost()
            let coordinator = phone(accounts, device: device, identity: identity, defaults: defaults, host: host)
            #expect(await coordinator.setEnabled(true))
            accounts.account.value = "B"
            _ = await coordinator.synchronize(preferenceOverride: true)
            #expect(coordinator.isHoldingUploadsForAccount)
            let recordsInB = accounts.b.records.count

            let cleared = wipe ? await coordinator.tearDownForDeleteAll() : await coordinator.setEnabled(false)
            #expect(cleared)
            #expect(accounts.b.deleteCount == 0 && accounts.b.records.count == recordsInB,
                    "the new account's photos were deleted (wipe: \(wipe))")
            #expect(accounts.a.deleteCount == 0)
            #expect(!coordinator.isHoldingUploadsForAccount)
            #expect(OwnPhotoAccountBinding(defaults: defaults).storedTag == nil)
        }
    }

    /// Review finding 4: Retry after an unfinished enable under A, now signed in to B, resets and holds
    /// — it does not lift the hold or upload to B. Only turning the switch on and "Back up" accept.
    @Test func retryOfAnUnfinishedEnableUnderANewAccountHoldsAndUploadsNothing() async throws {
        let (identity, keychain) = try plantedIdentity()
        defer { KeychainItem.deleteAll(service: keychain) }
        let accounts = Accounts()
        let defaults = isolatedDefaults()
        let store = makeTestStore()
        store.ownPhotoBackupCoordinatorFactory = { host in
            OwnPhotoBackupCoordinator(
                host: host,
                documentsDirectory: host.photoDocumentsDirectory,
                identityFactory: { identity },
                cloudFactory: { self.makeCloud(accounts.current) },
                defaults: defaults,
                accountTag: { accounts.account.value }
            )
        }
        defer { try? FileManager.default.removeItem(at: store.photoDocumentsDirectory) }
        _ = try #require(mealStore(in: store.photoDocumentsDirectory).save(jpeg(.systemTeal)))
        // The enable committed under A but the switch was never saved on: an unfinished enable.
        #expect(await store.setOwnPhotoBackupEnabled(true))
        #expect(!StoragePreferencesStore.currentPreferences().sealedBackupOwnPhotosEnabled, "precondition: switch off")
        #expect(store.ownPhotoBackupEnableUnfinished(switchOn: false), "precondition: Retry would re-run the enable")

        accounts.account.value = "B"
        #expect(await store.retrySealedBackups() == nil, "Retry ran the enable under the new account")
        #expect(accounts.b.saveCount == 0, "Retry uploaded to the new account without asking")
        #expect(store.ownPhotoBackupHeldForAccount)
        #expect(OwnPhotoAccountBinding(defaults: defaults).isHeld)
        #expect(!store.ownPhotoBackupEnableFailed, "the account question speaks, not an enable failure")
    }

    /// The owner's pick (2026-12-01): with the switch OFF (a Retry met a new account) the prompt asks
    /// without "Your photo backup is on"; with it on, the original line stays.
    @Test func theSwitchOffStatePicksItsOwnLine() throws {
        #expect(OwnPhotoAccountSwitchPrompt.wording(switchOn: false) == .switchOff)
        #expect(OwnPhotoAccountSwitchPrompt.wording(switchOn: true) == .switchOn)
        let source = try RepoRoot.source("App/Fernlet/ICloudAccountSwitchNotes.swift")
        let off = try #require(source.range(of: "case .switchOff:\n"))
        let line = String(source[off.upperBound...].prefix(200))
        #expect(line.contains("Text(\"This iPhone is now signed in to a different iCloud account. Back up your photos to this account?\""))
    }

    /// A signed-out phone changes nothing: the ledgers and the recorded account stay.
    @Test func aSignedOutPassChangesNothing() async throws {
        let (identity, keychain) = try plantedIdentity()
        defer { KeychainItem.deleteAll(service: keychain) }
        let accounts = Accounts()
        let device = temporaryDocumentsDirectory()
        defer { try? FileManager.default.removeItem(at: device) }
        _ = try #require(mealStore(in: device).save(jpeg(.systemTeal)))
        let defaults = isolatedDefaults()
        let host = AccountHoldHost()  // the coordinator holds its host unowned
        let coordinator = phone(accounts, device: device, identity: identity, defaults: defaults, host: host)
        #expect(await coordinator.setEnabled(true))
        accounts.account.value = nil
        _ = coordinator.reconcileAccount()
        #expect(coordinator.hasUploadedAnyCorpus)
        #expect(OwnPhotoAccountBinding(defaults: defaults).storedTag == "A")
        #expect(!OwnPhotoAccountBinding(defaults: defaults).isHeld)
        #expect(host.holds.isEmpty, "nothing changed, so the host heard nothing")
    }

    // MARK: - 4. Sealed backup v2

    /// While sync is paused for the account choice, a v2 pass stops at its gate with nothing written.
    /// Once the person chose "Sync to this account", the pass resets the bookkeeping kept under the old
    /// account — the restore reopens, the accepted head goes — deletes nothing, records the new
    /// account, and restores before it exports.
    @Test func theV2EngineHoldsWhilePausedThenResetsUnderTheNewAccount() async throws {
        let cloud = try PeriodBackupDevice.makeCloud()
        defer { cloud.tearDown() }
        let account = AccountBox("A")
        let paused = FlagBox()
        let phone = PeriodBackupDevice(
            cloud: cloud, writer: "phone", resolved: true,
            accountTag: { account.value }, accountSyncPaused: { paused.value }
        )
        try phone.seed([PeriodBackupDevice.record(day: 1)])
        _ = await phone.engine.perform(.periodData, trigger: .enable, phases: .export)
        #expect(phone.host.sealedBackupBookkeeping.accountTag == "A", "recorded at the head commit")
        #expect(phone.acceptedStamp != nil)
        let recordsInCloud = cloud.sealedRecords.count

        account.value = "B"
        paused.value = true
        let held = await phone.engine.perform(.periodData, trigger: .hubSettle, phases: .both)
        #expect(held.gateFailure == .syncPausedForAccount)
        #expect(phone.host.sealedBackupBookkeeping.accountTag == "A", "nothing reset before the choice")

        paused.value = false
        let pass = await phone.engine.perform(.periodData, trigger: .hubSettle, phases: .restore)
        #expect(phone.host.sealedBackupBookkeeping.accountTag == "B")
        #expect(pass.restoreOutcome != nil, "the reopened restore ran first")
        #expect(cloud.sealedRecords.count >= recordsInCloud, "nothing deleted")
    }
}

// MARK: - Test doubles

/// The signed-in account, settable mid-test (nil = signed out).
@MainActor
final class AccountBox {
    var value: String?
    init(_ value: String?) { self.value = value }
}

/// A settable flag (sync paused for the account choice).
@MainActor
final class FlagBox {
    var value = false
}

/// Records the account holds the photo coordinator reports.
@MainActor
final class AccountHoldHost: OwnPhotoBackupContext {
    private(set) var holds: [Bool] = []
    func recordOwnPhotoBackupOutcome(_ outcome: SealedBackupRestoreOutcome) {}
    func recordOwnPhotoBackupUploadFailed(_ failed: Bool) {}
    func recordOwnPhotoBackupVerifiedUnreadable(_ count: Int) {}
    func recordOwnPhotoBackupAccountHold(_ held: Bool) { holds.append(held) }
}

/// One iCloud account's private database for the photo route, counting saves and deletes. An incoming
/// `CKAsset` is copied to a stable URL, because the real service deletes its temp file after the save.
final class AccountSwitchPhotoDatabase: CloudKitRecordDatabase {
    private(set) var records: [CKRecord] = []
    private(set) var saveCount = 0
    private(set) var deleteCount = 0

    func recordZoneIDs() async throws -> [CKRecordZone.ID] {
        var seen = Set<String>()
        return records.compactMap { record in
            let zoneID = record.recordID.zoneID
            return seen.insert("\(zoneID.ownerName):\(zoneID.zoneName)").inserted ? zoneID : nil
        }
    }

    func recordIDs(matching recordType: String, in zoneID: CKRecordZone.ID) async throws -> [CKRecord.ID] {
        records.filter { $0.recordType == recordType && $0.recordID.zoneID == zoneID }.map(\.recordID)
    }

    func records(for recordIDs: [CKRecord.ID]) async throws -> [CKRecord] {
        let requested = Set(recordIDs.map(\.recordName))
        return records.filter { requested.contains($0.recordID.recordName) }
    }

    func saveRecords(_ incoming: [CKRecord]) async throws {
        saveCount += 1
        for record in incoming {
            if let asset = record["encryptedBlob"] as? CKAsset, let sourceURL = asset.fileURL {
                let stableURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension("fernlet-account-switch-test")
                try FileManager.default.copyItem(at: sourceURL, to: stableURL)
                record["encryptedBlob"] = CKAsset(fileURL: stableURL)
            }
            records.removeAll { $0.recordID == record.recordID }
            records.append(record)
        }
    }

    func deleteRecords(with recordIDs: [CKRecord.ID]) async throws {
        deleteCount += 1
        let names = Set(recordIDs.map(\.recordName))
        records.removeAll { names.contains($0.recordID.recordName) }
    }
}
