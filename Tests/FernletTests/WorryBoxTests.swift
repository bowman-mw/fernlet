//
//  WorryBoxTests.swift
//  FernletTests
//
//  Batch B Worry Box: sealed round-trip through WorryNarrativeRepository (ciphertext at
//  rest, key-gated reads), deletion, the device-key → user-key migration, inclusion in
//  purgeEncryptedEntities, and the WorryBoxService lock-lifecycle behavior.
//

import CoreData
import CryptoKit
import Foundation
import Testing
import FernletFoundation
import FernletLock
import PrivateStoreCore
import PrivateMemoryStore
@testable import Fernlet

struct WorryBoxRepositoryTests {

    private func makeRepository() -> (controller: PrivatePersistenceController, repository: WorryNarrativeRepository) {
        let controller = PrivatePersistenceController(inMemory: true)
        return (controller, WorryNarrativeRepository(controller: controller))
    }

    private func rawWorryObjects(in controller: PrivatePersistenceController) throws -> [NSManagedObject] {
        let context = controller.container.viewContext
        return try context.performAndWait {
            try context.fetch(NSFetchRequest<NSManagedObject>(entityName: "WorryNarrative"))
        }
    }

    // MARK: - Seal / round-trip

    @Test func sealRoundTripReturnsPlaintext() throws {
        let (_, repository) = makeRepository()
        let key = SymmetricKey(size: .bits256)
        let worry = WorryNarrative(text: "What if the presentation goes badly tomorrow")

        try repository.insert(worry, contentKey: key)
        let loaded = try repository.worries(contentKey: key)

        #expect(loaded.count == 1)
        #expect(loaded.first?.id == worry.id)
        #expect(loaded.first?.text == worry.text)
    }

    @Test func storedCiphertextDoesNotContainPlaintext() throws {
        let (controller, repository) = makeRepository()
        let key = SymmetricKey(size: .bits256)
        let secret = "very-identifiable-worry-text-9241"
        try repository.insert(WorryNarrative(text: secret), contentKey: key)

        let objects = try rawWorryObjects(in: controller)
        #expect(objects.count == 1)
        let ciphertext = objects.first?.value(forKey: "textCiphertext") as? Data
        #expect(ciphertext != nil)
        if let ciphertext {
            #expect(!ciphertext.isEmpty)
            #expect(ciphertext.range(of: Data(secret.utf8)) == nil, "worry text must be sealed, never plaintext at rest")
        }
    }

    @Test func insertWithoutKeyThrowsLocked() {
        let (_, repository) = makeRepository()
        #expect(throws: FernletLockError.self) {
            try repository.insert(WorryNarrative(text: "held"), contentKey: nil)
        }
    }

    @Test func readWithoutKeyReturnsEmpty() throws {
        let (_, repository) = makeRepository()
        let key = SymmetricKey(size: .bits256)
        try repository.insert(WorryNarrative(text: "held"), contentKey: key)

        #expect(try repository.worries(contentKey: nil).isEmpty)
    }

    @Test func readWithWrongKeySkipsUndecryptableRows() throws {
        let (_, repository) = makeRepository()
        try repository.insert(WorryNarrative(text: "held"), contentKey: SymmetricKey(size: .bits256))

        let loaded = try repository.worries(contentKey: SymmetricKey(size: .bits256))
        #expect(loaded.isEmpty)
    }

    @Test func worriesListNewestFirst() throws {
        let (_, repository) = makeRepository()
        let key = SymmetricKey(size: .bits256)
        let older = WorryNarrative(createdAt: Date(timeIntervalSinceNow: -3600), text: "older")
        let newer = WorryNarrative(createdAt: Date(), text: "newer")
        try repository.insert(older, contentKey: key)
        try repository.insert(newer, contentKey: key)

        let loaded = try repository.worries(contentKey: key)
        #expect(loaded.map(\.text) == ["newer", "older"])
    }

    // MARK: - Release (delete)

    @Test func deleteRemovesRow() throws {
        let (controller, repository) = makeRepository()
        let key = SymmetricKey(size: .bits256)
        let worry = WorryNarrative(text: "released")
        try repository.insert(worry, contentKey: key)

        try repository.delete(id: worry.id)

        #expect(try repository.worries(contentKey: key).isEmpty)
        #expect(try rawWorryObjects(in: controller).isEmpty)
    }

    // MARK: - Device-key → user-key migration

    @Test func reencryptAllMigratesOldKeyRows() throws {
        let (_, repository) = makeRepository()
        let deviceKey = SymmetricKey(size: .bits256)
        let userKey = SymmetricKey(size: .bits256)
        try repository.insert(WorryNarrative(text: "written while locked"), contentKey: deviceKey)
        // A row already under the user key must survive the migration untouched.
        try repository.insert(WorryNarrative(text: "already migrated"), contentKey: userKey)

        #expect(try repository.reencryptAll(from: deviceKey, to: userKey) == 0, "every row moved")

        let underUserKey = try repository.worries(contentKey: userKey)
        #expect(Set(underUserKey.map(\.text)) == ["written while locked", "already migrated"])
        #expect(try repository.worries(contentKey: deviceKey).isEmpty)
    }

    // MARK: - Purge ("delete all private data" must include worries)

    @Test func purgeEncryptedEntitiesIncludesWorryNarrative() throws {
        let (controller, repository) = makeRepository()
        let key = SymmetricKey(size: .bits256)
        try repository.insert(WorryNarrative(text: "to be purged"), contentKey: key)
        #expect(try rawWorryObjects(in: controller).count == 1)

        try controller.purgeEncryptedEntities()

        #expect(try rawWorryObjects(in: controller).isEmpty, "purgeEncryptedEntities must cover the WorryNarrative entity")
    }

    @Test func privateModelContainsWorryEntityWithSealedColumnOnly() {
        let model = PrivatePersistenceController(inMemory: true).container.managedObjectModel
        let entity = model.entitiesByName["WorryNarrative"]
        #expect(entity != nil)
        // Plaintext columns stay minimal by design: id + createdAt; text only as ciphertext.
        let propertyNames = Set(entity?.propertiesByName.keys.map { $0 } ?? [])
        #expect(propertyNames == ["id", "createdAt", "textCiphertext"])
    }
}

@MainActor
struct WorryBoxServiceTests {

    private func makeService() -> (service: WorryBoxService, repository: WorryNarrativeRepository) {
        let repository = WorryNarrativeRepository(controller: PrivatePersistenceController(inMemory: true))
        // Ephemeral, per-test UserDefaults so the device-local lifetime count never leaks across tests
        // (or the shared `.standard` domain).
        let defaults = UserDefaults(suiteName: "worry-tests-\(UUID().uuidString)")!
        return (WorryBoxService(repository: repository, defaults: defaults), repository)
    }

    /// The Private tab opened by the no-passcode tap (period-data design 2026-09-30, §9.17): the
    /// same `.privateHub` scope, so the same key and the same fold as a passcode unlock.
    private static let tapOpened = FernletLockState.openedWithoutPasscode(scope: .privateHub)

    /// With no passcode the tab is CLOSED until the tap: a worry written from First Aid seals under
    /// the device key and is NOT readable (no device-key read mode any more); the tap opens it,
    /// folded under the hub key.
    @Test func aClosedNoPasscodeTabHidesWorriesAndTheTapFoldsThem() throws {
        let (service, repository) = makeService()
        service.updateActivation(lockState: .notConfigured, contentKey: nil)

        try service.addWorry("  a small worry  ")
        #expect(service.worries.isEmpty, "with no passcode and the tab closed, nothing is decrypted")

        let hubKey = SymmetricKey(size: .bits256)
        service.updateActivation(lockState: Self.tapOpened, contentKey: hubKey)

        #expect(service.worries.map(\.text) == ["a small worry"])
        #expect(try repository.worries(contentKey: hubKey).map(\.text) == ["a small worry"],
                "the tap-open folds device-key worries under the hub key, as a passcode unlock does")
    }

    @Test func lockedModeHidesWorriesButStillAcceptsWrites() throws {
        let (service, _) = makeService()
        let hubKey = SymmetricKey(size: .bits256)
        service.updateActivation(lockState: Self.tapOpened, contentKey: hubKey)
        try service.addWorry("kept before closing")

        service.updateActivation(lockState: .notConfigured, contentKey: nil)
        #expect(service.worries.isEmpty, "a closed tab must not hold plaintext worries in memory")

        // Writing from First Aid while closed still lands sealed (device-key fallback)...
        try service.addWorry("written while closed")
        #expect(service.worries.isEmpty)

        // ...and both are readable once the tab opens again (the closed-tab write is folded in).
        service.updateActivation(lockState: Self.tapOpened, contentKey: hubKey)
        #expect(Set(service.worries.map(\.text)) == ["kept before closing", "written while closed"])
    }

    @Test func unlockMigratesDeviceKeyWorriesToUserKey() throws {
        let (service, repository) = makeService()
        service.updateActivation(lockState: .notConfigured, contentKey: nil)
        try service.addWorry("from before the lock existed")

        let userKey = SymmetricKey(size: .bits256)
        service.updateActivation(lockState: .unlocked(scope: .privateHub), contentKey: userKey)

        #expect(service.worries.map(\.text) == ["from before the lock existed"])
        // The row is genuinely under the user key now (direct repository read).
        #expect(try repository.worries(contentKey: userKey).map(\.text) == ["from before the lock existed"])
    }

    /// A tap-open held by another scope is a closed hub: only `.privateHub` opens the Worry Box.
    @Test func aForeignScopeNeverOpensTheWorryBox() throws {
        let (service, _) = makeService()
        let hubKey = SymmetricKey(size: .bits256)
        service.updateActivation(lockState: Self.tapOpened, contentKey: hubKey)
        try service.addWorry("private")

        service.updateActivation(lockState: .openedWithoutPasscode(scope: .progressPhotos), contentKey: hubKey)
        #expect(service.worries.isEmpty, "a foreign scope lands in the closed branch whatever key it hands over")
    }

    @Test func sectionDeactivationReleasesPlaintextAndReactivationReloads() throws {
        let (service, _) = makeService()
        let hubKey = SymmetricKey(size: .bits256)
        service.updateActivation(lockState: Self.tapOpened, contentKey: hubKey)
        try service.addWorry("bounded to the selected section")
        #expect(service.worries.count == 1)

        service.deactivate()
        #expect(service.worries.isEmpty)

        service.updateActivation(lockState: Self.tapOpened, contentKey: hubKey)
        #expect(service.worries.map(\.text) == ["bounded to the selected section"])
    }

    @Test func releaseDeletesAndUpdatesList() throws {
        let (service, _) = makeService()
        service.updateActivation(lockState: Self.tapOpened, contentKey: SymmetricKey(size: .bits256))
        try service.addWorry("let this one go")
        let id = try #require(service.worries.first?.id)

        #expect(service.release(id))

        #expect(service.worries.isEmpty)
        service.reload()
        #expect(service.worries.isEmpty)
    }

    @Test func emptyWorryIsIgnored() throws {
        let (service, _) = makeService()
        service.updateActivation(lockState: Self.tapOpened, contentKey: SymmetricKey(size: .bits256))

        try service.addWorry("   \n ")

        #expect(service.worries.isEmpty)
        #expect(service.lifetimeLetGoCount == 0, "an ignored empty worry doesn't count as a letting-go")
    }

    @Test func letGoCountGrowsAtWriteNotAtRelease() throws {
        // Finding #23: the "let it go" gesture (addWorry, First Aid's primary flow) is what counts —
        // once per worry, keyed to the write — so a later hub "Release" of the same worry doesn't
        // double-count it. And the count is DEVICE-LOCAL (never the synced milestone ledger, #6).
        let (service, _) = makeService()
        service.updateActivation(lockState: Self.tapOpened, contentKey: SymmetricKey(size: .bits256))

        try service.addWorry("one")
        try service.addWorry("two")
        #expect(service.lifetimeLetGoCount == 2)

        let id = try #require(service.worries.first?.id)
        #expect(service.release(id))
        #expect(service.lifetimeLetGoCount == 2, "releasing a kept worry is not a new letting-go")
    }

    @Test func releaseAllPurgesWorriesAndZeroesCount() throws {
        // Finding #4: "Reset everything" must purge the sealed worry rows AND the device-local count —
        // even while locked (rows are dropped by id, not decrypted).
        let (service, _) = makeService()
        service.updateActivation(lockState: Self.tapOpened, contentKey: SymmetricKey(size: .bits256))
        try service.addWorry("kept a")
        try service.addWorry("kept b")
        #expect(service.lifetimeLetGoCount == 2)

        #expect(service.releaseAll())

        #expect(service.worries.isEmpty)
        #expect(service.lifetimeLetGoCount == 0)
        // The sealed rows are physically gone: a fresh read under the still-active hub key finds
        // nothing.
        service.reload()
        #expect(service.worries.isEmpty)
    }
}

/// State-map risk `worry-box-service#1` (2026-12-01): a fold that moved only some worries stays
/// pending, so the next opening of the Private tab tries the rest again instead of leaving them hidden
/// until a relaunch.
@MainActor
struct WorryBoxPartialFoldTests {
    @Test func aPartlyFailedFoldIsRetriedAtTheNextOpen() throws {
        let real = WorryNarrativeRepository(controller: PrivatePersistenceController(inMemory: true))
        let repository = PartlyFailingWorryFold(real: real, failingPasses: 1)
        let defaults = try #require(UserDefaults(suiteName: "worry-fold-tests-\(UUID().uuidString)"))
        let service = WorryBoxService(repository: repository, defaults: defaults)
        service.updateActivation(lockState: .notConfigured, contentKey: nil)
        try service.addWorry("written from First aid")
        let hubKey = SymmetricKey(size: .bits256)

        service.updateActivation(lockState: .unlocked(scope: .privateHub), contentKey: hubKey)
        #expect(repository.foldPasses == 1)
        #expect(service.worries.isEmpty, "the worry that did not move is not readable under the hub key yet")

        service.updateActivation(lockState: .locked(cooldownDeadline: nil), contentKey: nil)
        service.updateActivation(lockState: .unlocked(scope: .privateHub), contentKey: hubKey)
        #expect(repository.foldPasses == 2, "the fold must still be pending after a partial pass")
        #expect(service.worries.map(\.text) == ["written from First aid"])

        service.updateActivation(lockState: .locked(cooldownDeadline: nil), contentKey: nil)
        service.updateActivation(lockState: .unlocked(scope: .privateHub), contentKey: hubKey)
        #expect(repository.foldPasses == 2, "a complete pass clears the pending fold")
    }
}

/// A real worry repository whose first `failingPasses` folds move nothing and report one row left
/// behind, as a re-seal that failed part-way would.
private final class PartlyFailingWorryFold: WorryStoring {
    let real: WorryNarrativeRepository
    private var failingPasses: Int
    private(set) var foldPasses = 0

    init(real: WorryNarrativeRepository, failingPasses: Int) {
        self.real = real
        self.failingPasses = failingPasses
    }

    func insert(_ worry: WorryNarrative, contentKey: SymmetricKey?) throws { try real.insert(worry, contentKey: contentKey) }
    func worries(contentKey: SymmetricKey?) throws -> [WorryNarrative] { try real.worries(contentKey: contentKey) }
    func delete(id: UUID) throws { try real.delete(id: id) }
    func deleteAll() throws { try real.deleteAll() }

    func reencryptAll(from oldKey: SymmetricKey, to newKey: SymmetricKey) throws -> Int {
        foldPasses += 1
        guard failingPasses > 0 else { return try real.reencryptAll(from: oldKey, to: newKey) }
        failingPasses -= 1
        return 1
    }
}
