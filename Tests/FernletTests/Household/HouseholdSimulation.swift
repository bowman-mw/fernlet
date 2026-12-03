import CryptoKit
import FernletCrypto
import FernletDomainModel
import Foundation
@testable import FernletHousehold

/// One simulated phone: an identity, a session over the fake cloud, and the member it belongs to.
struct SimPhone: Sendable {
    let label: String
    let member: HouseholdMemberID
    let identity: TestHouseholdIdentity
    let session: HouseholdSession

    var replica: HouseholdReplica { get async { await session.replica } }
}

/// A household of simulated phones over one fake cloud, with a clock the test owns.
actor SimHouse {
    let cloud = HouseholdFakeCloud()
    private(set) var phones: [String: SimPhone] = [:]
    private(set) var now = Date(timeIntervalSince1970: 1_800_000_000)

    func advance(_ seconds: TimeInterval) { now += seconds }
    func advance(days: Double) { now += days * 86_400 }

    func phone(_ label: String) -> SimPhone {
        guard let phone = phones[label] else { preconditionFailure("no phone \(label)") }
        return phone
    }

    /// Founds a household on a new phone.
    @discardableResult
    func found(_ label: String) async throws -> SimPhone {
        let identity = TestHouseholdIdentity()
        let member = HouseholdMemberID.random()
        let draft = try HouseholdFoundingDraft(member: member, keys: identity.keys, access: Data(label.utf8), now: now)
        let replica = try await identity.found(draft)
        return register(label, member: member, identity: identity, replica: replica)
    }

    /// Adds a new phone in person, hosted by `host`: the hand-over, the newcomer's consent, the
    /// signed statement handed back. `as` gives the member id of someone coming back or bringing a
    /// second phone.
    @discardableResult
    func join(_ label: String, host hostLabel: String, as existing: HouseholdMemberID? = nil) async throws -> SimPhone {
        let host = phone(hostLabel)
        let identity = TestHouseholdIdentity()
        let member = existing ?? HouseholdMemberID.random()
        let handover = await host.session.replica.handover()
        var replica = try HouseholdReplica(joining: handover, me: member, device: identity.keys, now: now)
        let at = now
        let request = try await host.session.edit { replica in
            try replica.makeAddRequest(member: member, keys: identity.keys, access: Data(label.utf8), now: at)
        }
        let consent = try await identity.consent(to: request)
        let statement = try await host.session.completeAdd(request, consent: consent)
        replica.take(handedOver: [statement.bytes], now: now)
        return register(label, member: member, identity: identity, replica: replica)
    }

    private func register(_ label: String, member: HouseholdMemberID, identity: TestHouseholdIdentity,
                          replica: HouseholdReplica) -> SimPhone {
        let transport = HouseholdFakeTransport(cloud: cloud, member: member.bytes, client: label)
        let session = HouseholdSession(replica: replica, identity: identity, transport: transport)
        let phone = SimPhone(label: label, member: member, identity: identity, session: session)
        phones[label] = phone
        return phone
    }

    /// Refreshes the named phones in the given order, `rounds` times.
    func refresh(_ labels: [String], rounds: Int = 1) async {
        for _ in 0 ..< rounds {
            for label in labels {
                _ = await phone(label).session.refresh(now: now)
            }
        }
    }

    /// Refreshes every phone, in label order, `rounds` times.
    func refreshAll(rounds: Int = 3) async {
        await refresh(phones.keys.sorted(), rounds: rounds)
    }

    /// What a phone shows: for each known kind, the bytes of every visible row by record name.
    func shown(_ label: String) async -> [String: Data] {
        let replica = await phone(label).session.replica
        var out: [String: Data] = [:]
        for kind in HouseholdKnownKind.allCases where kind != .keyWrap {
            for visible in replica.visibleRows(of: kind) {
                out[visible.name] = visible.row.bytes
            }
        }
        return out
    }

    /// The members a phone believes are in, as hex.
    func members(_ label: String) async -> [String] {
        await phone(label).session.replica.roster.view.currentMembers.map(\.hex)
    }
}
