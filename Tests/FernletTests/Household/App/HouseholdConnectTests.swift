import CloudKitSync
import FernletDomainModel
import Foundation
import ProximityKit
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// What connecting step 2c adds on the store: the review fixes' app half (every session compares accounts,
/// leaving asks the carrier about the account).
@MainActor
@Suite(.serialized)
struct HouseholdConnectTests {
    /// A carrier that says this person's shelf is reached by `ownAccess`.
    struct OwnAccessTransport: HouseholdTransporting {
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

    /// A way in on the account `owner`, to a shelf zone ending in `digit`.
    private func wayIn(_ owner: String, zone digit: Character) throws -> Data {
        try #require(HouseholdCloudWayIn(owner: owner, zone: "hh-" + String(repeating: digit, count: 32), link: "")).bytes
    }

    // MARK: - The review fixes, on the app's side

    /// Kim joined with no iCloud and later signed in to Sam's account: the session the app makes for her compares
    /// the way in with Sam's (`HouseholdCloudWayIn.isSameAccount`), announces nothing, and stops (review fix 7, and
    /// the second review's finding 3).
    @Test func theRuntimesSessionComparesAccounts() async throws {
        let cloud = HouseholdFakeCloud()
        let now = Date()
        let sam = TestHouseholdIdentity()
        let draft = try HouseholdFoundingDraft(keys: sam.keys, access: try wayIn("_acc-sam", zone: "a"), now: now)
        let samSession = HouseholdSession(replica: try await sam.found(draft), identity: sam,
                                          transport: HouseholdFakeTransport(cloud: cloud, member: draft.member.bytes, client: "sam"))
        let kim = TestHouseholdIdentity()
        let member = HouseholdMemberID(firstPhone: kim.keys.signing)
        var replica = try HouseholdReplica(joining: await samSession.replica.handover(), me: member, device: kim.keys, now: now)
        let keys = kim.keys
        let request = try await samSession.edit { try $0.makeAddRequest(member: member, keys: keys, access: nil, now: now) }
        let statement = try await samSession.completeAdd(request, consent: try await kim.consent(to: request))
        replica.take(handedOver: [statement.bytes], now: now)

        let onSams = OwnAccessTransport(inner: HouseholdFakeTransport(cloud: cloud, member: member.bytes, client: "kim"),
                                        ownAccess: try wayIn("_acc-sam", zone: "b"))
        let gate = HouseholdRunGate()
        let runtime = HouseholdRuntime(replica: replica, identity: kim, transport: onSams, carrier: .quiet, store: nil,
                                       place: nil, account: nil, gate: gate)
        gate.open()
        _ = await runtime.session.refresh(now: now)
        #expect(await runtime.session.replica.roster.view.access(for: member) == nil, "nothing announced on Sam's account")
        let stopped = await runtime.session.sharesAnotherMembersAccount
        #expect(stopped)
    }

    /// Rae's iPad is in, and the carrier says another Apple Account is signed in on her phone: Leave would end the
    /// iPad too, so it is refused and nothing is signed (review fix 6).
    @Test func leavingAsksTheCarrierAboutTheAccount() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["rae", "sam"])
        await house.refresh(["rae", "sam"], rounds: 2)
        _ = try await house.addByCodes("ipad", host: "rae")
        #expect(await house.settle(["rae", "sam", "ipad"], limit: 12) != nil)
        let rae = await house.phone("rae")
        let app = HouseholdAppRig.store(identity: rae.identity, cloud: house.cloud, client: "rae-app", member: rae.member)
        let fresh = HouseholdAppRig.carrier(cloud: house.cloud, member: rae.member, client: "rae-app")
        let anotherAccount = HouseholdCarrierHandle(health: {
            var health = HouseholdCloudHealth()
            health.waiting = .anotherAccount
            return health
        }, wipe: { true })
        let carrier = HouseholdFreshCarrier(gate: fresh.gate, transport: fresh.transport, handle: anotherAccount)
        let runtime = try await app.beginHouseholdHere(await rae.replica, identity: rae.identity, carrier: carrier)
        #expect(await app.household.actions.leave() == false, "the carrier says another account, and the iPad is in")
        #expect(await !runtime.session.replica.personIsOut)
    }
}
