import CloudKitSync
import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// Opening the household on this device (household step 2c, integration): the replica the store holds; with
/// none, the one begun again from the secrets the keychain kept (Fernlet deleted and put back); and the keychain
/// probe that tells "needs the household's keys" from "no household", which reads FernletHousehold's own item.
@MainActor
@Suite(.serialized)
struct HouseholdOpeningTests {
    @Test func aStoreThatHoldsTheReplicaGivesItBack() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["sam", "rae"])
        let rae = await house.phone("rae")
        let store = try HouseholdLocalStore(inMemory: true)
        var replica = await rae.replica
        try store.apply(replica.drainChanges())
        let opened = try #require(try HouseholdRuntime.restoredReplica(from: store, identity: rae.identity, now: Date()))
        #expect(opened.household == replica.household && opened.me == rae.member)
    }

    @Test func keysWithoutAStoreBeginAgainAndAreWrittenDown() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["sam", "rae"])
        let rae = await house.phone("rae")
        let state = await rae.replica.persistedState
        let keychain = HouseholdMemorySecrets()
        let before = try HouseholdLocalStore(inMemory: true, directory: nil, secrets: keychain)
        var changes = HouseholdStoreChanges()
        changes.meta = state.meta
        changes.secrets = state.secrets
        try before.apply(changes)
        // Fernlet put back: a new store over the same keychain.
        let after = try HouseholdLocalStore(inMemory: true, directory: nil, secrets: keychain)
        #expect(try after.load() == nil)
        let begun = try #require(try HouseholdRuntime.restoredReplica(from: after, identity: rae.identity, now: Date()))
        #expect(begun.me == rae.member && begun.device == rae.identity.keys)
        #expect(begun.deviceStanding == .joining, "nothing is known until its person's shelf is read")
        #expect(try after.load() != nil, "begun again, and written down at once")
        let empty = try HouseholdLocalStore(inMemory: true, directory: nil, secrets: HouseholdMemorySecrets())
        #expect(try HouseholdRuntime.restoredReplica(from: empty, identity: rae.identity, now: Date()) == nil)
    }

    @Test func theKeychainProbeReadsTheItemTheStoreWrites() async throws {
        let service = "com.fernlet.household.test.\(UUID().uuidString)"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hh-probe-\(UUID().uuidString)")
        defer {
            _ = HouseholdLocalStore.wipeOrdinaryPlaces(directory: folder, keychainService: service)
        }
        #expect(!HouseholdKeptKeys.holdsAnItem(service: service))
        let house = SimHouse()
        try await house.foundHousehold(["sam"])
        var replica = await house.phone("sam").replica
        let store = try HouseholdLocalStore(directory: folder, keychainService: service)
        try store.apply(replica.drainChanges())
        #expect(HouseholdKeptKeys.holdsAnItem(service: service), "the probe asks for FernletHousehold's own item")
        try store.wipe()
        #expect(!HouseholdKeptKeys.holdsAnItem(service: service))
    }

    @Test func needsKeysIsInAndNothingRealReplacesItUntilForgotten() {
        let state = HouseholdState()
        state.showNeedsKeys(device: .iPhone, canMeetPeople: true)
        #expect(state.model.standing == .needsKeys && state.model.standing.isIn)
        #expect(state.model.tileTitle == .household, "the name is not known here")
        state.forget()
        #expect(state.model.standing == .noHousehold)
        #expect(!state.keychainMayHoldKeys(probe: false), "not asked before households are switched on")
    }
}
