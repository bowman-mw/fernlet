@testable import CloudKitSync
import Foundation
import Testing
@testable import FernletHousehold

/// One account, one person's devices (plan section 18, J3 and K2): a further device of a person goes in
/// only with the way to their shelf they have now, so that a device later signed in to another account
/// can point nobody anywhere, and every device has the way in on record.
@Suite struct HouseholdOwnDeviceWayInTests {
    @Test func aFurtherDeviceGoesInWithThePersonsCurrentWayInOrNotAtAll() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["sam", "rae"])
        let sam = await house.phone("sam")
        let current = try #require(await sam.replica.roster.view.access(for: sam.member))
        let ipad = TestHouseholdIdentity()
        let at = await house.now

        // None given: the person's current way in is filled in.
        let filled = try await sam.session.edit { try $0.makeAddRequest(member: sam.member, keys: ipad.keys, access: nil, now: at) }
        #expect(filled.access == current)
        // The same one given: accepted.
        let same = try await sam.session.edit { try $0.makeAddRequest(member: sam.member, keys: ipad.keys, access: current, now: at) }
        #expect(same.access == current)
        // Another one (a shelf in another account): refused.
        await #expect(throws: HouseholdEditError.notAllowed) {
            try await sam.session.edit { _ = try $0.makeAddRequest(member: sam.member, keys: ipad.keys, access: Data("elsewhere".utf8), now: at) }
        }
        // Somebody new brings their own way in, as before.
        let mia = TestHouseholdIdentity()
        let newcomer = try await sam.session.edit {
            try $0.makeAddRequest(member: HouseholdMemberID(firstPhone: mia.keys.signing), keys: mia.keys,
                                  access: Data("mia".utf8), now: at)
        }
        #expect(newcomer.access == Data("mia".utf8))
    }

    @Test func aDeviceAddedThatWayHasTheWayInOnRecordAndEveryoneReadsTheSameShelf() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["sam", "rae"])
        let sam = await house.phone("sam")
        try await house.join("ipad", host: "sam", as: sam.member)
        await house.refresh(["ipad", "sam", "rae"], rounds: 2)
        let ipad = await house.phone("ipad")
        for label in ["sam", "ipad", "rae"] {
            let view = await house.phone(label).replica.roster.view
            let added = try #require(view.memberships.first { $0.keys.signing == ipad.identity.keys.signing })
            #expect(added.access == Data("sam".utf8), "\(label): the iPad is on record with the person's way in")
            #expect(view.access(for: sam.member) == Data("sam".utf8))
        }
        // The phone is lost and taken out: the iPad's own word still leads everyone to the shelf (K2).
        try await house.takeOutDevice("sam", signedBy: "rae")
        await house.refresh(["rae", "ipad"], rounds: 2)
        #expect(await house.phone("rae").replica.roster.view.access(for: sam.member) == Data("sam".utf8))
    }

    /// On the real carrier: the iPad signs in to another Apple Account. The roster's way in names the
    /// person's own, so it reads nothing there, writes nothing there and announces no new way in.
    @Test func aFurtherDeviceSignedInToAnotherAccountAnnouncesNothing() async throws {
        let house = await CloudHouse()
        try await house.foundHousehold(["phone", "rae"])
        let phone = await house.phone("phone")
        try await house.join("ipad", host: "phone", as: phone.member, account: phone.account)
        _ = await house.refresh(["ipad", "phone", "rae"], rounds: 2)
        let ipad = await house.phone("ipad")
        let view = await ipad.replica.roster.view
        let added = try #require(view.memberships.first { $0.keys.signing == ipad.identity.keys.signing })
        #expect(added.access != nil)
        #expect(added.access == view.access(for: phone.member))

        let statements = await ipad.replica.roster.statements.count
        await house.cloud.signIn("ipad", as: "_acc-someone-else")
        _ = await house.refresh(["ipad"], rounds: 2)
        #expect(await ipad.replica.roster.statements.count == statements, "no `link` was signed")
        #expect(await ipad.replica.accessToAnnounce == nil)
        #expect(await house.cloud.zones(of: "_acc-someone-else").isEmpty)
        #expect(await ipad.transport.health.waiting == .anotherAccount)
    }
}
