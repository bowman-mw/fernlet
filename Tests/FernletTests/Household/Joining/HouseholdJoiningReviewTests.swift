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

/// Joining in a hangout against the 2c review's findings: two yeses for the last seat at once.
@Suite(.serialized) @MainActor
struct HouseholdJoiningReviewTests {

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
