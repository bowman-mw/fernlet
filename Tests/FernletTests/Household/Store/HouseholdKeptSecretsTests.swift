import Foundation
import Testing
@testable import FernletHousehold

/// Keys without a store (plan section 18, "Reinstalled Fernlet keeps its identity"): Fernlet deleted and
/// put back, its keychain still holding the household's secrets. The device begins again from its
/// person's shelf, with no statement, no key change and no line for anyone.
@Suite struct HouseholdKeptSecretsTests {
    @Test func theSecretsSayWhoseTheyAre() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["sam", "rae"])
        let rae = await house.phone("rae")
        let replica = await rae.replica
        let kept = try #require(HouseholdKeptSecrets(replica.persistedState.secrets))
        #expect(kept.household == replica.household)
        #expect(kept.member == rae.member)
        #expect(kept.device == rae.identity.keys.signing, "and which device they belong to")
        // A whole replica still reads back from them.
        #expect(try HouseholdReplica(restoring: replica.persistedState).ring == replica.ring)
        // Secrets written before step 2c do not say whose they are; junk is nothing.
        let whose = HouseholdID.byteCount + HouseholdMemberID.byteCount + HouseholdDeviceKeys.keyByteCount
        let older = replica.persistedState.secrets.dropLast(whose)
        #expect(HouseholdKeptSecrets(Data(older)) == nil)
        #expect(HouseholdKeptSecrets(Data(replica.persistedState.secrets.dropLast(HouseholdDeviceKeys.keyByteCount))) == nil)
        #expect(HouseholdKeptSecrets(Data()) == nil)
        #expect(HouseholdKeptSecrets(replica.persistedState.secrets + Data([0])) == nil)
    }

    @Test func aDeviceWhoseStoreIsGoneBeginsAgainFromItsShelf() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["sam", "rae", "mia"])
        try await house.put("rae", .recipe, .random(), "soup")
        try await house.putJoint("mia", .grocery, .random(), "milk")
        let ipad = try await house.addByCodes("ipad", host: "sam")
        #expect(await house.settle(["sam", "rae", "mia", "ipad"], limit: 12) != nil)
        let sam = await house.phone("sam")
        let statements = await sam.replica.roster.statements.count
        let keys = await house.keyIDs("sam")

        // Put back: the store and the carrier's file are gone; the keychain kept the secrets.
        let kept = try #require(HouseholdKeptSecrets(await ipad.replica.persistedState.secrets))
        let fresh = try HouseholdReplica(beginningAgainFrom: kept, device: ipad.identity.keys, now: await house.now)
        #expect(fresh.rows.isEmpty)
        #expect(fresh.deviceStanding == .joining, "nothing is known until the shelf is read")
        let back = await house.register("ipad-back", member: kept.member, identity: ipad.identity, replica: fresh)
        await house.refresh(["ipad-back"], rounds: 2)
        let everyone = ["sam", "rae", "mia", "ipad-back"]
        #expect(await house.settle(everyone, limit: 12) != nil)
        #expect(await back.replica.deviceStanding == .isIn)
        #expect(await back.replica.hasOwnDeviceRow)
        #expect(await house.keyIDs("ipad-back") == keys)
        #expect(await house.agree(everyone))
        #expect(await sam.replica.roster.statements.count == statements, "no new statement")
        #expect(await house.keyIDs("sam") == keys, "no key change")
    }

    /// Secrets kept for one device are begun again from on that device only: another identity in the
    /// keychain (its keys made again, or another device's secrets copied over) is refused, and a replica
    /// is not read back over secrets of another device either.
    @Test func secretsAreBegunAgainOnlyOnTheirOwnDevice() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["sam", "rae"])
        let rae = await house.phone("rae")
        let state = await rae.replica.persistedState
        let kept = try #require(HouseholdKeptSecrets(state.secrets))
        #expect(throws: HouseholdDecodingError.malformed) {
            _ = try HouseholdReplica(beginningAgainFrom: kept, device: TestHouseholdIdentity().keys, now: Date())
        }
        _ = try HouseholdReplica(beginningAgainFrom: kept, device: rae.identity.keys, now: Date())
        // Rae's own secrets, said to be another device's.
        let anothers = Data(state.secrets.dropLast(HouseholdDeviceKeys.keyByteCount)) + TestHouseholdIdentity().keys.signing
        let relabelled = try #require(HouseholdKeptSecrets(anothers))
        #expect(throws: HouseholdDecodingError.malformed) {
            _ = try HouseholdReplica(beginningAgainFrom: relabelled, device: rae.identity.keys, now: Date())
        }
        let mixed = HouseholdPersistedState(meta: state.meta, secrets: anothers, rows: state.rows, holdings: state.holdings)
        #expect(throws: HouseholdDecodingError.malformed) { _ = try HouseholdReplica(restoring: mixed) }
    }

    @Test func theStoreGivesTheSecretsWhenTheRestOfItIsGone() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["sam", "rae"])
        let state = await house.phone("rae").replica.persistedState
        let keychain = HouseholdMemorySecrets()
        let before = try HouseholdLocalStore(inMemory: true, directory: nil, secrets: keychain)
        var changes = HouseholdStoreChanges()
        changes.meta = state.meta
        changes.secrets = state.secrets
        try before.apply(changes)
        #expect(try before.load() != nil)
        // A new store (Fernlet put back) over the same keychain.
        let after = try HouseholdLocalStore(inMemory: true, directory: nil, secrets: keychain)
        #expect(try after.load() == nil, "the store is gone")
        #expect(try after.keptSecrets() == HouseholdKeptSecrets(state.secrets))
        // No keychain item: nothing.
        let empty = try HouseholdLocalStore(inMemory: true, directory: nil, secrets: HouseholdMemorySecrets())
        #expect(try empty.keptSecrets() == nil)
    }
}
