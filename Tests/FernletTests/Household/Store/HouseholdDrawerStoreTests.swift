import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
@testable import FernletHousehold

/// The person's private zones in the household's local store, and Delete Everything's door for a phone
/// with no store open (household step 2b).
@Suite(.serialized) struct HouseholdDrawerStoreTests {
    @Test func aBlockOfEachZoneIsKeptAndReadBack() throws {
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        let store = try fixture.open()
        #expect(try store.loadDrawer(.drawer) == nil)
        try store.saveDrawer(Data([1, 2]), zone: .drawer)
        try store.saveDrawer(Data([3]), zone: .blocks)
        try store.saveDrawer(Data([4, 5, 6]), zone: .drawer)
        let again = try fixture.open()
        #expect(try again.loadDrawer(.drawer) == Data([4, 5, 6]))
        #expect(try again.loadDrawer(.blocks) == Data([3]))
    }

    @Test func aWipeTakesTheDrawerWithTheRest() throws {
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        let store = try fixture.open()
        try store.saveDrawer(Data([1]), zone: .drawer)
        try store.saveDrawer(Data([2]), zone: .blocks)
        try store.wipe()
        #expect(try store.loadDrawer(.drawer) == nil)
        #expect(try store.loadDrawer(.blocks) == nil)
    }

    /// Delete Everything on a phone that never had a household makes no folder.
    @Test func wipingTheOrdinaryPlacesMakesNothingWhereThereWasNothing() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("HouseholdNone-\(UUID().uuidString)", isDirectory: true)
        let service = "com.fernlet.household.test.\(UUID().uuidString)"
        _ = HouseholdLocalStore.wipeOrdinaryPlaces(directory: folder, keychainService: service)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        if HouseholdStoreFixture.keychainWorks {
            #expect(HouseholdLocalStore.wipeOrdinaryPlaces(directory: folder, keychainService: service))
        }
    }

    /// A store that cannot be opened (damaged) goes all the same.
    @Test func wipingTheOrdinaryPlacesRemovesAStoreThatCannotBeOpened() throws {
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        try FileManager.default.createDirectory(at: fixture.directory, withIntermediateDirectories: true)
        try Data("not a store".utf8).write(to: fixture.storeFile)
        _ = HouseholdLocalStore.wipeOrdinaryPlaces(directory: fixture.directory, keychainService: fixture.service)
        #expect(!FileManager.default.fileExists(atPath: fixture.directory.path))
    }

    @Test(.enabled(if: HouseholdStoreFixture.keychainWorks))
    func wipingTheOrdinaryPlacesEmptiesAStoreThatIsThere() async throws {
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        let identity = TestHouseholdIdentity()
        let draft = try HouseholdFoundingDraft(keys: identity.keys, access: nil, now: Date(timeIntervalSince1970: 1_800_000_000))
        var replica = try await identity.found(draft)
        do {
            let store = try fixture.open()
            try store.apply(replica.drainChanges())
            try store.saveDrawer(Data([1]), zone: .drawer)
            try store.savePhoto(Data([9, 9]), digest: HouseholdSealer.photoDigest(Data([9, 9])))
        }
        #expect(HouseholdLocalStore.wipeOrdinaryPlaces(directory: fixture.directory, keychainService: fixture.service))
        #expect(fixture.storedSecrets() == .absent)
        #expect(!FileManager.default.fileExists(atPath: fixture.directory.path), "nothing is left that says a household was here")
        let after = try fixture.open()
        #expect(try after.load() == nil)
        #expect(try after.loadDrawer(.drawer) == nil)
        #expect(after.photo(digest: HouseholdSealer.photoDigest(Data([9, 9]))) == nil)
    }
}
