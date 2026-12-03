import FernletFoundation
import Foundation
import Security
import Testing
@testable import FernletHousehold

/// A household store on disk in a folder of its own, with a keychain service of its own.
///
/// Where the keychain answers (the app's test host), the store is opened through its public
/// initialiser and its secrets are a real keychain item. Where it does not (a bare `swift test` has no
/// keychain entitlement), the secrets are held in memory and everything else is the same.
nonisolated struct HouseholdStoreFixture {
    /// Whether this process may use the data-protection keychain.
    static let keychainWorks: Bool = {
        let service = "com.fernlet.household.test.probe.\(UUID().uuidString)"
        let status = KeychainItem.store(Data([1]), account: "probe", service: service,
                                        accessibility: kSecAttrAccessibleWhenUnlockedThisDeviceOnly)
        guard status == errSecSuccess else { return false }
        KeychainItem.deleteAll(service: service)
        return true
    }()

    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("HouseholdStore-\(UUID().uuidString)", isDirectory: true)
    let service = "com.fernlet.household.test.\(UUID().uuidString)"
    let memorySecrets = HouseholdMemorySecrets()

    var storeFile: URL { directory.appendingPathComponent(HouseholdLocalStore.storeFileName) }
    var photosFolder: URL { directory.appendingPathComponent(HouseholdLocalStore.photosFolderName, isDirectory: true) }

    /// Opens a store over the fixture's folder. Each call is a new store object.
    func open() throws -> HouseholdLocalStore {
        if Self.keychainWorks {
            return try HouseholdLocalStore(directory: directory, keychainService: service)
        }
        return try HouseholdLocalStore(inMemory: false, directory: directory, secrets: memorySecrets)
    }

    /// What the secrets' home holds now, read without going through a store.
    func storedSecrets() -> HouseholdSecretsRead {
        Self.keychainWorks ? HouseholdKeychainSecrets(service: service).read() : memorySecrets.read()
    }

    /// Removes the folder and the keychain service.
    func cleanUp() {
        do { try FileManager.default.removeItem(at: directory) } catch {}
        if Self.keychainWorks { KeychainItem.deleteAll(service: service) }
    }

    /// Every byte of every file directly inside the store's folder (the SQLite file and its sidecars).
    func storeFileBytes() throws -> Data {
        var all = Data()
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey])
        for url in urls where try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
            all.append(try Data(contentsOf: url))
        }
        return all
    }

    static func isExcludedFromBackup(_ url: URL) throws -> Bool {
        var fresh = url
        fresh.removeAllCachedResourceValues()
        return try fresh.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
    }
}

/// Secrets that can be told to fail, for the paths a real keychain cannot be pushed down.
nonisolated final class HouseholdStoreFaultySecrets: HouseholdSecretKeeping {
    let inner = HouseholdMemorySecrets()
    let readable: Bool
    let writable: Bool

    init(readable: Bool, writable: Bool) {
        self.readable = readable
        self.writable = writable
    }

    func read() -> HouseholdSecretsRead { readable ? inner.read() : .unreadable }
    func write(_ secrets: Data) -> Bool { writable && inner.write(secrets) }
    func remove() -> Bool { inner.remove() }
}

/// A founder's replica with a few rows in it, and what the tests look for afterwards.
nonisolated struct HouseholdStoreHouse {
    static let recipeBody = Data("leek and potato soup, the store test's own".utf8)
    static let groceryBody = Data("three leeks for the store test".utf8)

    var replica: HouseholdReplica
    let identity: TestHouseholdIdentity
    let recipe = HouseholdItemID.random()
    let grocery = HouseholdItemID.random()
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// Founds a household and writes one own row and one joint row.
    init() async throws {
        let identity = TestHouseholdIdentity()
        let draft = try HouseholdFoundingDraft(member: .random(), keys: identity.keys, access: Data("a".utf8), now: now)
        replica = try await identity.found(draft)
        self.identity = identity
        try await putRecipe(Self.recipeBody)
        try replica.putJoint(.grocery, item: grocery, body: Self.groceryBody, now: now)
    }

    mutating func putRecipe(_ body: Data) async throws {
        let draft = try replica.draftAuthored(.recipe, item: recipe, body: body, now: now)
        try replica.commit(try await identity.sign(draft))
    }

    /// A whole state written as changes: what a first save looks like.
    static func changes(from state: HouseholdPersistedState) -> HouseholdStoreChanges {
        var changes = HouseholdStoreChanges()
        changes.meta = state.meta
        changes.secrets = state.secrets
        for (name, bytes) in state.rows { changes.rows[name] = .some(bytes) }
        for (key, holding) in state.holdings { changes.holdings[key] = .some(holding) }
        return changes
    }

    static func holding(_ seed: UInt8) -> HouseholdHolding {
        HouseholdHolding(digest: Data(repeating: seed, count: 32),
                         stamp: HouseholdStamp(milliseconds: 1_800_000_000_000 + UInt64(seed), counter: 3, tieBreak: .max),
                         keyID: HouseholdKeyID.random(), changeTag: "tag-\(seed)")
    }
}

@Suite struct HouseholdLocalStoreTests {
    @Test func aNewStoreHoldsNothing() throws {
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        #expect(try fixture.open().load() == nil)
    }

    @Test func aWholeReplicaComesBackAsItWas() async throws {
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        var house = try await HouseholdStoreHouse()
        house.replica.setHolding(HouseholdStoreHouse.holding(1), name: "on-my-shelf", shelf: house.replica.me)
        house.replica.setHolding(HouseholdHolding(digest: nil, stamp: nil, keyID: nil, changeTag: nil),
                                 name: "unopened", shelf: .random())
        let state = house.replica.persistedState

        try fixture.open().apply(HouseholdStoreHouse.changes(from: state))
        let loaded = try #require(try fixture.open().load())
        #expect(loaded == state)

        let restored = try HouseholdReplica(restoring: loaded)
        #expect(restored.rows.mapValues(\.bytes) == house.replica.rows.mapValues(\.bytes))
        #expect(restored.roster.view.currentMembers == house.replica.roster.view.currentMembers)
        #expect(restored.status == house.replica.status)
        #expect(restored.holdings == house.replica.holdings)
        #expect(restored.ring == house.replica.ring)
        #expect(restored.visibleRows(of: .recipe).map(\.row.body) == [HouseholdStoreHouse.recipeBody])
        #expect(restored.visibleRows(of: .grocery).map(\.row.body) == [HouseholdStoreHouse.groceryBody])
        #expect(restored.persistedState == state)
    }

    @Test func drainedChangesKeepTheStoreInStep() async throws {
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        let store = try fixture.open()
        var house = try await HouseholdStoreHouse()
        try store.apply(house.replica.drainChanges())
        #expect(try store.load() == house.replica.persistedState)

        // An edit, a removal (a value, not an absence), and a holding that arrives.
        try await house.putRecipe(Data("with more pepper".utf8))
        try house.replica.removeJoint(.grocery, item: house.grocery, now: house.now)
        let shelf = HouseholdMemberID.random()
        house.replica.setHolding(HouseholdStoreHouse.holding(7), name: "theirs", shelf: shelf)
        let second = house.replica.drainChanges()
        #expect(second.secrets == nil)
        try store.apply(second)
        #expect(try fixture.open().load() == house.replica.persistedState)

        // The holding goes again, and a row is dropped outright.
        house.replica.setHolding(nil, name: "theirs", shelf: shelf)
        var third = house.replica.drainChanges()
        let dropped = try #require(house.replica.rows.keys.sorted().first)
        third.rows[dropped] = .some(nil)
        try store.apply(third)
        let loaded = try #require(try fixture.open().load())
        var expected = house.replica.persistedState
        expected.rows[dropped] = nil
        expected.holdings[HouseholdHoldingKey(shelf: shelf, name: "theirs")] = nil
        #expect(loaded == expected)
        #expect(loaded.holdings[HouseholdHoldingKey(shelf: shelf, name: "theirs")] == nil)
        #expect(loaded.rows.count == house.replica.rows.count - 1)
    }

    @Test func manyRowsAndHoldingsCrossTheFetchChunks() throws {
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        let store = try fixture.open()
        let shelves = [HouseholdMemberID.random(), HouseholdMemberID.random()]
        var expected = HouseholdPersistedState(meta: Data([1, 2, 3]), secrets: Data([4, 5, 6]), rows: [:], holdings: [:])
        for index in 0 ..< (HouseholdLocalStore.fetchChunk * 2 + 37) {
            expected.rows["row-\(index)"] = Data("body \(index)".utf8)
            // The same record name on both shelves: a holding is named by its shelf as well.
            for shelf in shelves {
                expected.holdings[HouseholdHoldingKey(shelf: shelf, name: "row-\(index)")] =
                    HouseholdStoreHouse.holding(UInt8(truncatingIfNeeded: index))
            }
        }
        try store.apply(HouseholdStoreHouse.changes(from: expected))
        #expect(try store.load() == expected)

        // Every third row goes, every other one changes, and one shelf loses all it held.
        var changes = HouseholdStoreChanges()
        for index in 0 ..< (HouseholdLocalStore.fetchChunk * 2 + 37) {
            let name = "row-\(index)"
            if index % 3 == 0 {
                changes.rows[name] = .some(nil)
                expected.rows[name] = nil
            } else if index % 2 == 0 {
                changes.rows[name] = .some(Data("changed \(index)".utf8))
                expected.rows[name] = Data("changed \(index)".utf8)
            }
            let key = HouseholdHoldingKey(shelf: shelves[0], name: name)
            changes.holdings[key] = .some(nil)
            expected.holdings[key] = nil
        }
        try store.apply(changes)
        #expect(try fixture.open().load() == expected)

        var tooMany = HouseholdStoreChanges()
        for index in 0 ... HouseholdBounds.maxRowsPerPhone { tooMany.rows["extra-\(index)"] = .some(Data([0])) }
        #expect(throws: HouseholdLocalStoreError.overLimit) { try store.apply(tooMany) }
        #expect(try store.load() == expected)
    }

    @Test func writingARowTwiceKeepsOneRow() async throws {
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        let house = try await HouseholdStoreHouse()
        let changes = HouseholdStoreHouse.changes(from: house.replica.persistedState)
        try fixture.open().apply(changes)
        try fixture.open().apply(changes)
        #expect(try fixture.open().load() == house.replica.persistedState)
    }

    @Test func secretsAreNotInTheStoreFile() async throws {
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        let house = try await HouseholdStoreHouse()
        let state = house.replica.persistedState
        try fixture.open().apply(HouseholdStoreHouse.changes(from: state))

        let bytes = try fixture.storeFileBytes()
        let nameKey = house.replica.namer.nameKey
        let keySecret = try #require(house.replica.ring.keys.values.first?.secret)
        #expect(nameKey.count == 32 && keySecret.count == 32)
        // The rows are there in the clear, so the search would find a secret if one were written.
        #expect(bytes.range(of: HouseholdStoreHouse.recipeBody) != nil)
        #expect(bytes.range(of: nameKey) == nil)
        #expect(bytes.range(of: keySecret) == nil)
        #expect(bytes.range(of: state.secrets) == nil)
        #expect(fixture.storedSecrets() == .found(state.secrets))
    }

    @Test func theFolderTheStoreFileAndThePhotosAreKeptOutOfBackups() async throws {
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        let store = try fixture.open()
        let house = try await HouseholdStoreHouse()
        try store.apply(HouseholdStoreHouse.changes(from: house.replica.persistedState))
        let photo = Data("a photo".utf8)
        let digest = HouseholdSealer.photoDigest(photo)
        try store.savePhoto(photo, digest: digest)
        try store.savePhoto(photo, digest: digest)

        #expect(try HouseholdStoreFixture.isExcludedFromBackup(fixture.directory))
        #expect(try HouseholdStoreFixture.isExcludedFromBackup(fixture.storeFile))
        #expect(try HouseholdStoreFixture.isExcludedFromBackup(fixture.photosFolder))
        let photoFile = fixture.photosFolder.appendingPathComponent(HouseholdHex.string(digest))
        #expect(try HouseholdStoreFixture.isExcludedFromBackup(photoFile))
        // Opening again sets the flags on whatever the first session left without one.
        let again = try fixture.open()
        #expect(try again.load() != nil)
        let wal = URL(fileURLWithPath: fixture.storeFile.path + "-wal")
        if FileManager.default.fileExists(atPath: wal.path) {
            #expect(try HouseholdStoreFixture.isExcludedFromBackup(wal))
        }
    }

    @Test func aPhotoComesBackByItsDigestAndABadOneIsRefused() throws {
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        let onDisk = try fixture.open()
        let inMemory = try HouseholdLocalStore(inMemory: true)
        for store in [onDisk, inMemory] {
            let photo = HouseholdRandom.bytes(HouseholdBounds.maxPhotoBytes)
            let digest = HouseholdSealer.photoDigest(photo)
            #expect(store.photo(digest: digest) == nil)
            try store.savePhoto(photo, digest: digest)
            #expect(store.photo(digest: digest) == photo)

            let tooLarge = photo + Data([0])
            #expect(throws: HouseholdLocalStoreError.photoSize) {
                try store.savePhoto(tooLarge, digest: HouseholdSealer.photoDigest(tooLarge))
            }
            #expect(store.photo(digest: HouseholdSealer.photoDigest(tooLarge)) == nil)
            #expect(throws: HouseholdLocalStoreError.photoSize) { try store.savePhoto(Data(), digest: digest) }
            #expect(throws: HouseholdLocalStoreError.photoDigest) {
                try store.savePhoto(Data("another".utf8), digest: digest)
            }
            #expect(throws: HouseholdLocalStoreError.photoDigest) { try store.savePhoto(photo, digest: Data()) }
            #expect(store.photo(digest: digest) == photo)
        }
        #expect(try fixture.open().photo(digest: HouseholdSealer.photoDigest(Data("never saved".utf8))) == nil)
        let names = try FileManager.default.contentsOfDirectory(atPath: fixture.photosFolder.path)
        #expect(names.count == 1)
        #expect(names.allSatisfy { $0.count == 64 && $0 == $0.lowercased() })
    }

    @Test func aWipeLeavesNothingBehind() async throws {
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        let store = try fixture.open()
        var house = try await HouseholdStoreHouse()
        house.replica.setHolding(HouseholdStoreHouse.holding(2), name: "held", shelf: house.replica.me)
        let state = house.replica.persistedState
        try store.apply(HouseholdStoreHouse.changes(from: state))
        let photo = Data("a photo to wipe".utf8)
        try store.savePhoto(photo, digest: HouseholdSealer.photoDigest(photo))
        #expect(try fixture.storeFileBytes().range(of: HouseholdStoreHouse.recipeBody) != nil)

        try store.wipe()

        #expect(try store.load() == nil)
        #expect(try fixture.open().load() == nil)
        #expect(store.photo(digest: HouseholdSealer.photoDigest(photo)) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.photosFolder.path).isEmpty)
        #expect(fixture.storedSecrets() == .absent)
        // The rows are gone from the file itself, not only from what a fetch returns.
        let bytes = try fixture.storeFileBytes()
        #expect(bytes.range(of: HouseholdStoreHouse.recipeBody) == nil)
        #expect(bytes.range(of: HouseholdStoreHouse.groceryBody) == nil)
        #expect(try HouseholdStoreFixture.isExcludedFromBackup(fixture.storeFile))
        #expect(try HouseholdStoreFixture.isExcludedFromBackup(fixture.photosFolder))

        // The same store object is usable afterwards, and a wipe of an empty store is not an error.
        try store.wipe()
        try store.apply(HouseholdStoreHouse.changes(from: state))
        #expect(try store.load() == state)
    }

    @Test func aWipeOfAnInMemoryStoreEmptiesIt() async throws {
        let store = try HouseholdLocalStore(inMemory: true)
        let house = try await HouseholdStoreHouse()
        let state = house.replica.persistedState
        try store.apply(HouseholdStoreHouse.changes(from: state))
        #expect(try store.load() == state)
        let photo = Data("held in memory".utf8)
        try store.savePhoto(photo, digest: HouseholdSealer.photoDigest(photo))
        try store.wipe()
        #expect(try store.load() == nil)
        #expect(store.photo(digest: HouseholdSealer.photoDigest(photo)) == nil)
        try store.apply(HouseholdStoreHouse.changes(from: state))
        #expect(try store.load() == state)
    }

    @Test func twoStoresOverOneFolderSeeEachOthersSaves() async throws {
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        var house = try await HouseholdStoreHouse()
        let first = try fixture.open()
        try first.apply(house.replica.drainChanges())

        let second = try fixture.open()
        #expect(try second.load() == house.replica.persistedState)
        try await house.putRecipe(Data("the second store's edit".utf8))
        try second.apply(house.replica.drainChanges())

        #expect(try fixture.open().load() == house.replica.persistedState)
        #expect(try first.load() == house.replica.persistedState)
    }

    @Test func noSecretsMeansNoHouseholdAndUnreadableSecretsIsAnError() async throws {
        let house = try await HouseholdStoreHouse()
        let changes = HouseholdStoreHouse.changes(from: house.replica.persistedState)

        let absent = HouseholdStoreFaultySecrets(readable: true, writable: true)
        let store = try HouseholdLocalStore(inMemory: true, directory: nil, secrets: absent)
        try store.apply(changes)
        #expect(try store.load() != nil)
        #expect(absent.remove())
        #expect(try store.load() == nil)

        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        let working = HouseholdStoreFaultySecrets(readable: true, writable: true)
        try HouseholdLocalStore(inMemory: false, directory: fixture.directory, secrets: working).apply(changes)
        let locked = HouseholdStoreFaultySecrets(readable: false, writable: true)
        let lockedStore = try HouseholdLocalStore(inMemory: false, directory: fixture.directory, secrets: locked)
        #expect(throws: HouseholdLocalStoreError.secretsUnavailable) { try lockedStore.load() }
    }

    @Test func whenTheSecretsCannotBeWrittenNothingIsWritten() async throws {
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        let house = try await HouseholdStoreHouse()
        let state = house.replica.persistedState
        let refusing = HouseholdStoreFaultySecrets(readable: true, writable: false)
        let store = try HouseholdLocalStore(inMemory: false, directory: fixture.directory, secrets: refusing)
        #expect(throws: HouseholdLocalStoreError.secretsNotSaved) {
            try store.apply(HouseholdStoreHouse.changes(from: state))
        }
        #expect(refusing.inner.read() == .absent)

        // Nothing reached the file: a store with working secrets finds no household there.
        let working = HouseholdStoreFaultySecrets(readable: true, writable: true)
        #expect(working.inner.write(state.secrets))
        let reopened = try HouseholdLocalStore(inMemory: false, directory: fixture.directory, secrets: working)
        #expect(try reopened.load() == nil)

        // Changes without secrets are still written by the store that cannot write secrets.
        var withoutSecrets = HouseholdStoreHouse.changes(from: state)
        withoutSecrets.secrets = nil
        try store.apply(withoutSecrets)
        #expect(try reopened.load() == state)
    }

    /// Runs only where the keychain answers: the app's test host, not a bare `swift test`.
    @Test(.enabled(if: HouseholdStoreFixture.keychainWorks))
    func theKeychainItemIsThisDeviceOnlyAndOnlyWhenUnlocked() throws {
        let service = "com.fernlet.household.test.\(UUID().uuidString)"
        defer { KeychainItem.deleteAll(service: service) }
        let secrets = HouseholdKeychainSecrets(service: service)
        #expect(secrets.read() == .absent)
        #expect(secrets.write(Data("first".utf8)))
        #expect(secrets.write(Data("second".utf8)))
        #expect(secrets.read() == .found(Data("second".utf8)))

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: HouseholdKeychainSecrets.account,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnAttributes as String: true,
            kSecUseDataProtectionKeychain as String: true
        ]
        var result: AnyObject?
        #expect(SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess)
        let items = try #require(result as? [[String: Any]])
        #expect(items.count == 1)
        #expect(items.first?[kSecAttrAccessible as String] as? String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        #expect((items.first?[kSecAttrSynchronizable as String] as? NSNumber)?.boolValue != true)

        #expect(secrets.remove())
        #expect(secrets.read() == .absent)
        #expect(secrets.remove())
        #expect(HouseholdLocalStore.keychainService == "com.fernlet.household")
    }
}
