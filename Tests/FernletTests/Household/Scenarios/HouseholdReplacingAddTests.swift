import Foundation
import Testing
@testable import FernletHousehold

/// A new device of someone else who is in (a lost phone's replacement), added by another member (2c review,
/// finding 3): the take-outs of the person's devices are signed and held, and kept with the `added` only once
/// the new device's consent comes. Nobody is taken out by a request alone.
@Suite struct HouseholdReplacingAddTests {
    /// Sam, Rae and Kim, settled; Rae's phone will add Sam's replacement.
    private func house() async throws -> (SimHouse, SimPhone, SimPhone) {
        let house = SimHouse()
        try await house.foundHousehold(["sam", "rae", "kim"])
        await house.refresh(["sam", "rae", "kim"], rounds: 2)
        return (house, await house.phone("sam"), await house.phone("rae"))
    }

    @Test func aNewDeviceThatNeverConsentsTakesNobodyOut() async throws {
        let (house, sam, rae) = try await house()
        let statements = await rae.replica.roster.statements.count
        let newPhone = TestHouseholdIdentity()
        let pending = try await rae.session.prepareReplacingAdd(member: sam.member, keys: newPhone.keys, access: nil,
                                                                now: await house.now)
        #expect(!pending.request.after.isEmpty, "the request names the held take-outs")
        let view = await rae.replica.roster.view
        #expect(view.currentDevices(of: sam.member).map(\.signing) == [sam.identity.keys.signing], "Sam is still in")
        #expect(await rae.replica.roster.statements.count == statements, "nothing was kept")
        await house.refresh(["rae", "sam", "kim"], rounds: 2)
        #expect(await sam.replica.deviceStanding == .isIn)
    }

    @Test func aConsentPutsTheNewDeviceInAndTheOldOneOutTogether() async throws {
        let (house, sam, rae) = try await house()
        let newPhone = TestHouseholdIdentity()
        let pending = try await rae.session.prepareReplacingAdd(member: sam.member, keys: newPhone.keys, access: nil,
                                                                now: await house.now)
        let added = try await rae.session.completeReplacingAdd(pending, consent: try await newPhone.consent(to: pending.request))
        let view = await rae.replica.roster.view
        #expect(view.currentDevices(of: sam.member).map(\.signing) == [newPhone.keys.signing])
        // Everyone reads the same: the old phone out, the new one in as Sam.
        await house.refresh(["rae", "kim", "sam"], rounds: 3)
        let kims = await house.phone("kim").replica.roster.view
        #expect(kims.isCurrent(device: newPhone.keys.signing, of: sam.member))
        #expect(!kims.isCurrent(device: sam.identity.keys.signing))
        #expect(HouseholdStatement(row: added)?.addition?.member == sam.member)
    }

    @Test func aConsentThatDoesNotVerifyKeepsNothing() async throws {
        let (house, sam, rae) = try await house()
        let statements = await rae.replica.roster.statements.count
        let newPhone = TestHouseholdIdentity()
        let pending = try await rae.session.prepareReplacingAdd(member: sam.member, keys: newPhone.keys, access: nil,
                                                                now: await house.now)
        var consent = try await newPhone.consent(to: pending.request)
        consent[consent.startIndex] ^= 0x01
        await #expect(throws: HouseholdEditError.invalid) {
            _ = try await rae.session.completeReplacingAdd(pending, consent: consent)
        }
        #expect(await rae.replica.roster.statements.count == statements)
        #expect(await rae.replica.roster.view.isCurrent(device: sam.identity.keys.signing, of: sam.member))
    }

    /// Another device of Sam's put in between the request and the consent would stay in beside the new one: the
    /// replacement is refused, and nothing is kept.
    @Test func aDeviceOfThePersonsPutInMeanwhileRefusesTheReplacement() async throws {
        let (house, sam, rae) = try await house()
        let newPhone = TestHouseholdIdentity()
        let pending = try await rae.session.prepareReplacingAdd(member: sam.member, keys: newPhone.keys, access: nil,
                                                                now: await house.now)
        _ = try await house.addByCodes("ipad", host: "sam")
        await house.refresh(["sam", "ipad", "rae"], rounds: 3)
        #expect(await rae.replica.roster.view.currentDevices(of: sam.member).count == 2)
        let statements = await rae.replica.roster.statements.count
        await #expect(throws: HouseholdEditError.notAllowed) {
            _ = try await rae.session.completeReplacingAdd(pending, consent: try await newPhone.consent(to: pending.request))
        }
        #expect(await rae.replica.roster.statements.count == statements)
    }

    /// A person with three devices in is replaced on one new device: the devices being taken out do not count
    /// against the three.
    @Test func aPersonWithThreeDevicesIsReplacedOnANewOne() async throws {
        let (house, sam, rae) = try await house()
        _ = try await house.addByCodes("ipad", host: "sam")
        await house.refresh(["sam"])
        _ = try await house.addByCodes("phone2", host: "sam", kind: .iPhone)
        #expect(await house.settle(["sam", "rae", "kim", "ipad", "phone2"], limit: 12) != nil)
        #expect(await rae.replica.roster.view.currentDevices(of: sam.member).count == HouseholdBounds.maxDevicesPerMember)
        let newPhone = TestHouseholdIdentity()
        let pending = try await rae.session.prepareReplacingAdd(member: sam.member, keys: newPhone.keys, access: nil,
                                                                now: await house.now)
        _ = try await rae.session.completeReplacingAdd(pending, consent: try await newPhone.consent(to: pending.request))
        #expect(await rae.replica.roster.view.currentDevices(of: sam.member).map(\.signing) == [newPhone.keys.signing])
    }
}
