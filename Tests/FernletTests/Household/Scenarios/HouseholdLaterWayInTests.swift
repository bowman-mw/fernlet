import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// A person who joined with no iCloud (owner's answer 5) was compared with nobody's account when they joined, so
/// the way in their device announces later is compared then (2c review, finding 7): a way in on the account of
/// someone else who is in is never announced, and nobody is pointed at it.
@Suite struct HouseholdLaterWayInTests {
    /// Two ways in name one account when their bytes are the same, as the simulation's ways in are.
    static let matches: @Sendable (Data?, Data?) -> Bool = { lhs, rhs in lhs != nil && lhs == rhs }

    /// A carrier that reports `ownAccess` as the way in to the person's own shelf.
    struct WayInTransport: HouseholdTransporting {
        let inner: HouseholdFakeTransport
        let ownAccess: Data

        func fetch(_ plan: HouseholdTransportPlan) async -> HouseholdFetchResult {
            var result = await inner.fetch(plan)
            result.ownAccess = ownAccess
            return result
        }

        func arrange(_ plan: HouseholdTransportPlan) async -> Bool { await inner.arrange(plan) }

        func save(_ records: [HouseholdSealedRecord], removing names: [String]) async -> HouseholdSaveOutcome {
            await inner.save(records, removing: names)
        }
    }

    /// Sam and Rae, and Kim added with no way in (no iCloud then): Kim's replica.
    private func kimWithNoICloud() async throws -> (SimHouse, TestHouseholdIdentity, HouseholdReplica) {
        let house = SimHouse()
        try await house.foundHousehold(["sam", "rae"])
        let sam = await house.phone("sam")
        let now = await house.now
        let kim = TestHouseholdIdentity()
        let member = HouseholdMemberID(firstPhone: kim.keys.signing)
        var replica = try HouseholdReplica(joining: await sam.session.replica.handover(), me: member, device: kim.keys, now: now)
        let keys = kim.keys
        let request = try await sam.session.edit { replica in
            try replica.makeAddRequest(member: member, keys: keys, access: nil, now: now)
        }
        let statement = try await sam.session.completeAdd(request, consent: try await kim.consent(to: request))
        replica.take(handedOver: [statement.bytes], now: now)
        #expect(replica.roster.view.isCurrent(device: kim.keys.signing, of: member))
        #expect(replica.roster.view.access(for: member) == nil, "no way in yet")
        return (house, kim, replica)
    }

    /// Kim later signs in to Rae's iCloud account: her device does not announce a way in on it, by itself or when
    /// asked; on an account of her own it does.
    @Test func aWayInOnAnotherMembersAccountIsNeverAnnounced() async throws {
        let (house, kim, replica) = try await kimWithNoICloud()
        let now = await house.now
        let onRaes = WayInTransport(inner: HouseholdFakeTransport(cloud: house.cloud, member: replica.me.bytes, client: "kim"),
                                    ownAccess: Data("rae".utf8))
        let session = HouseholdSession(replica: replica, identity: kim, transport: onRaes, accountsMatch: Self.matches)
        _ = await session.refresh(now: now)
        _ = await session.refresh(now: now)
        #expect(await session.replica.roster.view.access(for: replica.me) == nil, "nothing announced on Rae's account")
        await #expect(throws: HouseholdEditError.notAllowed) {
            try await session.announceLink(access: Data("rae".utf8), now: now)
        }
        try await session.announceLink(access: Data("kim-own".utf8), now: now)
        #expect(await session.replica.roster.view.access(for: replica.me) == Data("kim-own".utf8))
    }

    /// Kim and Rae both sign in to one account, and each announces a way in on it before the other's reaches them
    /// (second 2c review, finding 3). At Kim's next reading Rae's way in names her own account: her device stops
    /// writing and sharing, and says so in its report; an edit of hers waits on the device.
    @Test func twoMembersOnOneAccountStopOnceAReadingShowsBoth() async throws {
        let (house, kim, replica) = try await kimWithNoICloud()
        let shared = Data("one-account".utf8)
        let onShared = WayInTransport(inner: HouseholdFakeTransport(cloud: house.cloud, member: replica.me.bytes, client: "kim"),
                                      ownAccess: shared)
        let session = HouseholdSession(replica: replica, identity: kim, transport: onShared, accountsMatch: Self.matches)
        _ = await session.refresh(now: await house.now)
        #expect(await session.replica.roster.view.access(for: replica.me) == shared, "nobody else is on it yet")
        let sharesFirst = await session.sharesAnotherMembersAccount
        #expect(!sharesFirst)

        let rae = await house.phone("rae")
        try await rae.session.announceLink(access: shared, now: await house.now)
        await house.refresh(["sam", "rae"], rounds: 2)
        let report = await session.refresh(now: await house.now)
        #expect(await session.replica.roster.view.access(for: rae.member) == shared, "Rae's way in reached Kim")
        let stopped = await session.sharesAnotherMembersAccount
        #expect(report.sharesAnotherMembersAccount && stopped, "Kim's device stops")

        try await session.put(.member, item: .random(), body: Data("Kim".utf8), now: await house.now)
        _ = await session.refresh(now: await house.now)
        _ = await session.send(now: await house.now)
        var held = await session.replica
        #expect(!held.outbox(now: await house.now, sending: .editsOnly).isEmpty, "nothing of Kim's goes up")
    }

    /// The same device with nothing to compare by (no closure) announces what the carrier reports, as before:
    /// the comparison above is what keeps it from doing so.
    @Test func withNothingToCompareByTheWayInIsAnnounced() async throws {
        let (house, kim, replica) = try await kimWithNoICloud()
        let onRaes = WayInTransport(inner: HouseholdFakeTransport(cloud: house.cloud, member: replica.me.bytes, client: "kim"),
                                    ownAccess: Data("rae".utf8))
        let session = HouseholdSession(replica: replica, identity: kim, transport: onRaes)
        _ = await session.refresh(now: await house.now)
        #expect(await session.replica.roster.view.access(for: replica.me) == Data("rae".utf8))
    }
}
