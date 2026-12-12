import FernletCrypto
import FernletDomainModel
import Foundation
import Synchronization
import Testing
@testable import FernletHousehold

/// What step 2b added to the core for its carrier: the names of a person's own zones, what the plan says
/// besides who reads and what is read, and when reading positions may move.
@Suite struct HouseholdUnitCarrierPlanTests {
    private let member = HouseholdMemberID(unchecked: Data(0 ..< 16))

    /// Frozen: a build that names zones another way would make a second shelf beside the first.
    @Test func zoneNamesAreFrozen() throws {
        let namer = try #require(HouseholdRecordNamer(nameKey: Data(repeating: 0x11, count: 32)))
        #expect(namer.zoneName(.shelf, of: member) == "hh-da7fa1607efe1b38b9852ba10e154460")
        #expect(namer.zoneName(.shelf, of: member, generation: 1) == "hh-9bbf7e8844e34367bc57643039bfe1c8")
        #expect(namer.zoneName(.drawer, of: member) == "ho-ea669c7186061f12da00e5e988440300")
        #expect(namer.zoneName(.blocks, of: member) == "hb-7623d24c2089b27d27854879b6e6b93c")
    }

    @Test func zoneNamesDifferByZonePersonGenerationAndHousehold() throws {
        let first = try #require(HouseholdRecordNamer(nameKey: Data(repeating: 1, count: 32)))
        let second = try #require(HouseholdRecordNamer(nameKey: Data(repeating: 2, count: 32)))
        let other = HouseholdMemberID(unchecked: Data(repeating: 9, count: 16))
        var names: Set<String> = []
        var count = 0
        for namer in [first, second] {
            for person in [member, other] {
                for zone in HouseholdOwnZone.allCases {
                    for generation: UInt32 in [0, 1, 2] {
                        names.insert(String(namer.zoneName(zone, of: person, generation: generation).dropFirst(3)))
                        count += 1
                    }
                }
            }
        }
        #expect(names.count == count)
        #expect(names.allSatisfy { $0.count == 32 && $0.allSatisfy { "0123456789abcdef".contains($0) } })
    }

    /// Every device of a person works out the same names, and nobody else's are theirs.
    @Test func twoDevicesOfOnePersonNameTheSameZones() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        let person = await house.phone("a").member
        try await house.join("a2", host: "a", as: person)
        let first = await house.phone("a").session.replica.ownZoneNames
        #expect(await house.phone("a2").session.replica.ownZoneNames == first)
        #expect(await house.phone("b").session.replica.ownZoneNames != first)
        #expect(first.movedShelves.isEmpty)
    }

    /// The names a moved shelf would have are one for each going, oldest first, the same on every phone,
    /// and no more than the cap.
    @Test func aMovedShelfIsNamedByTheGoings() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c", "d"])
        try await house.leave("c")
        await house.refresh(["a", "b", "d"], rounds: 3)
        let once = await house.phone("a").session.replica.ownZoneNames
        #expect(once.movedShelves.count == 1)
        try await house.leave("d")
        await house.refresh(["a", "b"], rounds: 3)
        let replica = await house.phone("a").session.replica
        #expect(replica.ownZoneNames.movedShelves.count == 2)
        #expect(replica.ownZoneNames.movedShelves.first == once.movedShelves.first)
        #expect(replica.roster.view.goingCount == 2)
        #expect(replica.ownZoneNames.shelf == once.shelf)
    }

    /// A moved shelf waits for the day in which someone who went still reads.
    @Test func movingIsDueOnlyWhenTheLastReadersDayIsOver() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        var now = await house.now
        #expect(await house.phone("a").session.replica.transportPlan(now: now).rotationIsDue == false)
        try await house.leave("c")
        await house.refresh(["a", "b"], rounds: 2)
        now = await house.now
        #expect(await house.phone("a").session.replica.transportPlan(now: now).rotationIsDue == false)
        await house.advance(days: 1.1)
        now = await house.now
        #expect(await house.phone("a").session.replica.transportPlan(now: now).rotationIsDue == true)
    }

    /// Only records that say who is in and how to go on reading may be shown to a zone that was left.
    @Test func onlyRosterStatementsAndWrapsShowTheWay() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        try await house.put("a", .recipe, .random(), "soup")
        try await house.putJoint("a", .grocery, .random(), "milk")
        var replica = await house.phone("a").session.replica
        // Everything again, as after Share again.
        replica.ownShelfWentAway()
        replica.status = .active
        let outbox = replica.outbox(now: await house.now)
        #expect(outbox.items.count >= 4)
        for item in outbox.items {
            let kind = item.row.header.kind.known
            #expect(try replica.seal(item, photo: nil).showsTheWay == (kind == .roster || kind == .keyWrap))
        }
    }

    /// The plan says how this person's shelf is reached, so a carrier can compare accounts.
    @Test func thePlanCarriesTheWayToTheOwnShelf() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        let now = await house.now
        #expect(await house.phone("b").session.replica.transportPlan(now: now).ownAccess == Data("b".utf8))
    }

    // MARK: - Sharing again

    /// What was noted about the others being gone is dropped when the person shares again, and stays
    /// dropped after a restart: nothing is asked, nothing is kept for them, and what is theirs goes up.
    @Test func sharingAgainDropsTheOthersGoneNotesForGood() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        try await house.put("a", .recipe, .random(), "soup")
        await house.refresh(["a", "b", "c"], rounds: 2)
        // The person's other device deleted everything: every share is left, then the shelf goes.
        let me = await house.phone("a").member
        await house.cloud.revokeEverywhere(me.bytes)
        await house.refresh(["a"])
        await house.cloud.deleteShelf(me.bytes)
        await house.refresh(["a"])
        #expect(await house.phone("a").session.replica.status == .ownShelfGone)
        try await house.phone("a").session.edit { $0.shareAgain() }
        let written = await house.phone("a").session.replica.persistedState
        let restored = try HouseholdReplica(restoring: written)
        #expect(restored.recreateOwnShelf)
        for (member, standing) in restored.shelves where member != me {
            if case .gone = standing { Issue.record("a gone note outlived sharing again") }
        }
        // The others cannot be reached yet. Days later everything of this person's is still going up.
        await house.cloud.setUnreachable(Set(await [house.phone("b").member.bytes, house.phone("c").member.bytes]))
        await house.refresh(["a"], rounds: 2)
        await house.advance(days: 3)
        try await house.put("a", .recipe, .random(), "stew")
        await house.refresh(["a"], rounds: 2)
        #expect(await house.phone("a").session.replica.status == .active)
        #expect(await house.cloud.recordNames(on: me.bytes).count >= 3)
    }

    // MARK: - Settling

    /// A carrier's reading positions may move only once what was read has been written down.
    @Test func theCarrierIsToldToSettleOnlyWhenTheStoreHasTakenIt() async throws {
        let identity = TestHouseholdIdentity()
        let draft = try HouseholdFoundingDraft(keys: identity.keys, access: nil, now: Date(timeIntervalSince1970: 1_800_000_000))
        let replica = try await identity.found(draft)
        let carrier = SettleCounting()
        let store = RefusingStore()
        let session = HouseholdSession(replica: replica, identity: identity, transport: carrier, store: store)
        store.refuses.withLock { $0 = true }
        _ = await session.refresh(now: Date(timeIntervalSince1970: 1_800_000_010))
        #expect(await carrier.settled == 0)
        #expect(await carrier.saved == 0, "nothing goes up before it is written down")
        store.refuses.withLock { $0 = false }
        _ = await session.refresh(now: Date(timeIntervalSince1970: 1_800_000_020))
        #expect(await carrier.settled == 1)
        #expect(await carrier.saved > 0)
    }

    /// A complete report may have come in parts: what earlier parts handed over is still there.
    @Test func namesOfEarlierPartsAreNotTakenForAbsent() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        try await house.put("b", .recipe, .random(), "one")
        try await house.put("b", .recipe, .random(), "two")
        await house.refresh(["a", "b"], rounds: 2)
        var replica = await house.phone("a").session.replica
        let them = await house.phone("b").member
        let held = Set(replica.holdings[them]?.keys.map { $0 } ?? [])
        #expect(held.count >= 2)
        let own = HouseholdShelfChanges(member: replica.me.bytes, state: .readable)
        let last = HouseholdShelfChanges(member: them.bytes, state: .readable, isComplete: true, namesInEarlierParts: held.sorted())
        _ = replica.ingest(HouseholdFetchResult(own: own, others: [last]), now: await house.now)
        #expect(Set(replica.holdings[them]?.keys.map { $0 } ?? []) == held)
        let empty = HouseholdShelfChanges(member: them.bytes, state: .readable, isComplete: true)
        _ = replica.ingest(HouseholdFetchResult(own: own, others: [empty]), now: await house.now)
        #expect(replica.holdings[them]?.isEmpty != false)
    }
}

/// A carrier that answers with nothing and counts.
private actor SettleCounting: HouseholdTransporting {
    var settled = 0
    var saved = 0

    func fetch(_ plan: HouseholdTransportPlan) async -> HouseholdFetchResult {
        HouseholdFetchResult(own: HouseholdShelfChanges(member: plan.ownMember, state: .readable, isComplete: true), others: [])
    }

    func settle() async { settled += 1 }
    func arrange(_ plan: HouseholdTransportPlan) async -> Bool { true }
    func save(_ records: [HouseholdSealedRecord], removing names: [String]) async -> HouseholdSaveOutcome {
        saved += records.count
        return HouseholdSaveOutcome(saved: records.map { HouseholdSealedRecord(name: $0.name, payload: $0.payload, changeTag: "t") })
    }
}

/// A store that can be made to refuse, as it does while the phone is locked.
private final class RefusingStore: HouseholdStoring {
    struct Refused: Error {}
    let refuses = Mutex(false)

    func load() throws -> HouseholdPersistedState? { nil }
    func apply(_ changes: HouseholdStoreChanges) throws {
        if refuses.withLock({ $0 }) { throw Refused() }
    }

    func photo(digest: Data) -> Data? { nil }
    func savePhoto(_ photo: Data, digest: Data) throws {}
}

/// Blocking holds back what goes up until the readers are arranged; leaving still ends (review N1).
@Suite struct HouseholdUnitBlockingHoldsBackTests {
    @Test func nothingGoesUpAfterABlockUntilTheReadersAreArranged() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let c = await house.phone("c").member
        try await house.phone("a").session.edit { $0.setBlocked(c, true) }
        try await house.put("a", .recipe, .random(), "secret")
        let me = await house.phone("a").member
        let before = await house.cloud.recordNames(on: me.bytes)
        _ = await house.phone("a").session.send(now: await house.now, sending: .editsOnly)
        #expect(await house.cloud.recordNames(on: me.bytes) == before, "nothing went up while c could still read")
        await house.refresh(["a"])
        #expect(await house.phone("a").session.replica.readersAreOwed == false)
        #expect(await !house.cloud.readers(of: me.bytes).contains(c.bytes))
        #expect(await house.cloud.recordNames(on: me.bytes).count > before.count)
    }

    @Test func leavingRightAfterABlockStillEnds() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let c = await house.phone("c").member
        try await house.phone("a").session.edit { $0.setBlocked(c, true) }
        try await house.leave("a")
        await house.refresh(["a"], rounds: 2)
        if case .left = await house.phone("a").session.replica.status {} else {
            Issue.record("still \(await house.phone("a").session.replica.status)")
        }
    }
}
