import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// A device's first whole reading of its person's shelf (2c review, finding 2). Everyone who ever went is new to
/// a device added by code, by hand-over in person, or begun again from its kept secrets, and it cannot tell who
/// went a moment ago from who went long ago: it gives nobody a day of reading on, so it never puts back on the
/// share someone the others took off long ago.
@Suite struct HouseholdFirstReadingTests {
    static let people = ["sam", "rae", "kim", "mia"]

    /// A household of four from which Rae went five days ago, off everyone's share since.
    private func raeLongGone(withIPad: Bool) async throws -> (SimHouse, SimPhone?) {
        let house = SimHouse()
        try await house.foundHousehold(Self.people)
        var ipad: SimPhone?
        if withIPad {
            ipad = try await house.addByCodes("ipad", host: "sam")
            #expect(await house.settle(Self.people + ["ipad"], limit: 12) != nil)
        } else {
            await house.refresh(Self.people, rounds: 2)
        }
        try await house.leave("rae")
        let staying = ["sam", "kim", "mia"] + (withIPad ? ["ipad"] : [])
        #expect(await house.settle(staying, limit: 10) != nil)
        await house.advance(days: 5)
        await house.refresh(staying, rounds: 2)
        return (house, ipad)
    }

    @Test func aDeviceAddedByCodeDoesNotPutALongGoneMemberBackOnTheShare() async throws {
        let (house, _) = try await raeLongGone(withIPad: false)
        let rae = await house.phone("rae"), sam = await house.phone("sam")
        #expect(!(await house.cloud.readers(of: sam.member.bytes)).contains(rae.member.bytes), "off Sam's share")

        _ = try await house.addByCodes("ipad", host: "sam")
        await house.refresh(["ipad"], rounds: 3)
        let plan = await house.phone("ipad").replica.transportPlan(now: await house.now)
        #expect(!plan.readers.map(\.member).contains(rae.member.bytes), "the iPad does not list Rae, gone five days")
        #expect(!(await house.cloud.readers(of: sam.member.bytes)).contains(rae.member.bytes), "Rae stays off Sam's share")
    }

    @Test func aDeviceBegunAgainDoesNotPutALongGoneMemberBackOnTheShare() async throws {
        let (house, added) = try await raeLongGone(withIPad: true)
        let ipad = try #require(added)
        let rae = await house.phone("rae"), sam = await house.phone("sam")
        #expect(!(await house.cloud.readers(of: sam.member.bytes)).contains(rae.member.bytes))

        let kept = try #require(HouseholdKeptSecrets(await ipad.replica.persistedState.secrets))
        let fresh = try HouseholdReplica(beginningAgainFrom: kept, device: ipad.identity.keys, now: await house.now)
        _ = await house.register("ipad-back", member: kept.member, identity: ipad.identity, replica: fresh)
        await house.refresh(["ipad-back"], rounds: 3)
        #expect(!(await house.cloud.readers(of: sam.member.bytes)).contains(rae.member.bytes),
                "Rae stays off Sam's share after the reinstall")
    }

    /// The same for a newcomer handed the household in person: its own new shelf is never shared with someone
    /// who went before it joined.
    @Test func aNewcomerDoesNotShareItsShelfWithSomeoneLongGone() async throws {
        let (house, _) = try await raeLongGone(withIPad: false)
        let rae = await house.phone("rae")
        let leo = try await house.join("leo", host: "kim")
        await house.refresh(["leo", "sam", "kim", "mia"], rounds: 3)
        #expect(!(await house.cloud.readers(of: leo.member.bytes)).contains(rae.member.bytes))
        #expect(await house.cloud.readers(of: leo.member.bytes).count == 3, "the others who are in read Leo's shelf")
    }

    /// Rae left an hour before Sam's iPad came in (second 2c review, finding 2). The iPad's first whole reading
    /// gives her what is left of her day, as Sam's phone does, so the two devices that share Sam's shelf agree on
    /// its readers instead of putting Rae on and off it at alternate refreshes for the rest of the day.
    @Test func aDeviceAddedSoonAfterAGoingAgreesWithItsPersonsOtherDevice() async throws {
        let house = SimHouse()
        try await house.foundHousehold(Self.people)
        await house.refresh(Self.people, rounds: 2)
        let rae = await house.phone("rae")
        try await house.leave("rae")
        #expect(await house.settle(["sam", "kim", "mia"], limit: 10) != nil)
        await house.advance(60 * 60)
        _ = try await house.addByCodes("ipad", host: "sam")
        await house.refresh(["ipad"], rounds: 3)
        let now = await house.now
        let onIPad = await house.phone("ipad").replica.transportPlan(now: now).readers.map(\.member)
        let onPhone = await house.phone("sam").replica.transportPlan(now: now).readers.map(\.member)
        #expect(onPhone.contains(rae.member.bytes), "an hour after she went, Rae still has most of her day")
        #expect(onIPad.contains(rae.member.bytes) == onPhone.contains(rae.member.bytes), "Sam's two devices agree")
        await house.advance(HouseholdBounds.allGoneSeconds)
        let later = await house.now
        #expect(!(await house.phone("ipad").replica.transportPlan(now: later).readers.map(\.member)).contains(rae.member.bytes),
                "her day ends on the iPad when it ends on the phone")
    }

    /// The going's date is the last ending of the person's devices, held between a day ago and now.
    @Test func aGoingIsDatedByItsEndingHeldToTheLastDay() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let dayAgo = now.addingTimeInterval(-HouseholdBounds.allGoneSeconds)
        #expect(HouseholdReplica.wentAt(HouseholdMemberID(unchecked: Data(repeating: 9, count: 16)),
                                        in: .empty, now: now) == dayAgo, "no ending: a day ago")
    }

    /// A going this device learns of after its first whole reading still gives that person their day.
    @Test func aGoingLearnedLaterStillGivesItsDay() async throws {
        let house = SimHouse()
        try await house.foundHousehold(Self.people)
        _ = try await house.addByCodes("ipad", host: "sam")
        #expect(await house.settle(Self.people + ["ipad"], limit: 12) != nil)
        let mia = await house.phone("mia")
        try await house.leave("mia")
        await house.refresh(["ipad"], rounds: 1)
        let plan = await house.phone("ipad").replica.transportPlan(now: await house.now)
        #expect(plan.readers.map(\.member).contains(mia.member.bytes), "Mia reads on for her day")
    }
}
