import CryptoKit
import FernletConnections
import FernletCrypto
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
@testable import FernletHousehold
@testable import FernletSocial
@testable import ProximityKit

/// Joining in a hangout against the 2c review's findings: two yeses for the last seat at once, a new device of
/// someone who lives there that never consents, and a person with no iCloud.
@Suite(.serialized) @MainActor
struct HouseholdJoiningReviewTests {

    /// Rae has no iCloud: she answers with no account mark and her phone makes no shelf. She is let in as a person
    /// with no iCloud (owner's answer 5), with no way in on record; the way in she announces later is compared by
    /// her own session (`HouseholdLaterWayInTests`), and a mark or a way in she does give is compared here (finding 7).
    @Test func aGuestWithNoICloudJoinsWithNothingToCompareYet() async throws {
        let rig = JoinRig()
        defer { rig.forget() }
        let mike = try rig.phone("mike"), rae = try rig.phone("rae")
        rig.link("mike", "rae")
        _ = try await rig.found("mike", account: "acct-mike")
        rae.wayIn = nil
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        _ = rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil)
        #expect(await rig.settle { rae.joined != nil })
        let joined = try #require(rae.joined)
        #expect(joined.roster.view.access(for: rae.member) == nil, "no way in on record until she has one")
        #expect(mike.refusals.isEmpty)
    }

    /// Mike's household with Sam in on his old phone, and Sam's new phone linked to Mike.
    private func samsNewPhone() async throws -> (JoinRig, HouseholdSession, TestHouseholdIdentity, HouseholdMemberID) {
        let rig = JoinRig()
        try rig.phone("mike")
        let session = try await rig.found("mike", account: "acct-mike")
        let oldPhone = TestHouseholdIdentity()
        try await coreAdd(oldPhone, to: session, account: "acct-sam", at: rig.clock)
        let newPhone = try rig.phone("sam-new")
        rig.link("mike", "sam-new")
        newPhone.wayIn = Data("acct-sam".utf8)
        return (rig, session, oldPhone, HouseholdMemberID(firstPhone: oldPhone.keys.signing))
    }

    /// Mike asks Sam's new phone to join as Sam. It says yes and is sent the request, but its consent never
    /// verifies: Sam's old phone stays in, and nothing was kept on Mike's phone (finding 3).
    @Test func aNewDeviceThatNeverConsentsTakesNobodyOut() async throws {
        let (rig, session, oldPhone, sam) = try await samsNewPhone()
        defer { rig.forget() }
        let mike = rig.the("mike"), newPhone = rig.the("sam-new")
        let statements = await session.replica.roster.statements.count
        rig.tamper = { payload in
            guard payload.kind == .consent, var signature = payload.consent?.signature else { return payload }
            signature[signature.startIndex] ^= 0x01
            return .consent(HouseholdJoinConsent(signature: signature), id: payload.askID)
        }
        let ask = rig.ask(from: "Mike", asMember: HouseholdJoinMember(member: sam, name: "Sam"))
        let id = try #require(mike.exchange.ask(ask, to: [newPhone.fingerprint]))
        #expect(await rig.settle { !newPhone.asked.isEmpty })
        _ = newPhone.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Sam", look: nil), account: nil)
        #expect(await rig.settle { mike.sentCount(.request) == 1 })
        let asked = await session.replica.roster.view
        #expect(asked.currentDevices(of: sam).map(\.signing) == [oldPhone.keys.signing], "a request takes nobody out")
        #expect(await rig.settle { newPhone.endedAsks == [id] })
        #expect(mike.refusals == [.unavailable] && newPhone.joined == nil)
        let view = await session.replica.roster.view
        #expect(view.currentDevices(of: sam).map(\.signing) == [oldPhone.keys.signing], "Sam's old phone is still in")
        #expect(await session.replica.roster.statements.count == statements, "nothing was kept")
    }

    /// Seven people are in Mike's household and he asks Rae and Sam in one round; both say yes at once. Each
    /// request passes the seat check when it is made, but only the first consent takes the eighth seat: the other
    /// person is refused as a household that is full, and nobody is a ninth (finding 4).
    @Test func twoYesesAtOnceForTheLastSeatLetOneIn() async throws {
        let rig = JoinRig()
        defer { rig.forget() }
        let mike = try rig.phone("mike"), rae = try rig.phone("rae"), sam = try rig.phone("sam")
        rig.link("mike", "rae")
        rig.link("mike", "sam")
        let session = try await rig.found("mike", account: "acct-mike")
        // R2: bounded by six people.
        for index in 0 ..< 6 {
            try await coreAdd(TestHouseholdIdentity(), to: session, account: "acct-\(index)", at: rig.clock)
        }
        rae.wayIn = Data("acct-rae".utf8)
        sam.wayIn = Data("acct-sam".utf8)
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint, sam.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty && !sam.asked.isEmpty })
        _ = rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil)
        _ = sam.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Sam", look: nil), account: nil)
        #expect(await rig.settle { mike.refusals == [.householdFull] && (rae.joined != nil || sam.joined != nil) })
        await rig.quiesce()
        #expect((rae.joined == nil) != (sam.joined == nil), "exactly one of them is in")
        #expect(rae.endedAsks.contains(id) || sam.endedAsks.contains(id), "the other sees the ask end")
        let view = await session.replica.roster.view
        #expect(view.currentMembers.count == HouseholdBounds.maxMembers)
    }
}
