import Foundation
import Testing
@testable import FernletHousehold

/// How this device ended (household step 2c, screens `o_left`, `o_out`, `o_dev`): read from who signed
/// the endings of its `added` and whether the person is still in elsewhere, never from a stamp, and never
/// saying who did it.
@Suite struct HouseholdDeviceStandingTests {
    /// Sam on a phone and an iPad (hosted by the phone), Rae and Mia: all settled.
    private func house() async throws -> SimHouse {
        let house = SimHouse()
        try await house.foundHousehold(["sam", "rae", "mia"])
        let sam = await house.phone("sam")
        try await house.join("ipad", host: "sam", as: sam.member)
        await house.refresh(Self.everyone, rounds: 3)
        return house
    }

    static let everyone = ["sam", "ipad", "rae", "mia"]

    private func standing(_ house: SimHouse, _ label: String) async -> HouseholdDeviceStanding {
        await house.phone(label).replica.deviceStanding
    }

    @Test func aDeviceThatIsInIsInAndOneStillJoiningIsJoining() async throws {
        let house = try await house()
        for label in Self.everyone { #expect(await standing(house, label) == .isIn, "\(label)") }
        let sam = await house.phone("sam")
        let newcomer = TestHouseholdIdentity()
        let handover = await sam.replica.handover()
        let waiting = try HouseholdReplica(joining: handover, me: HouseholdMemberID(firstPhone: newcomer.keys.signing),
                                           device: newcomer.keys, now: await house.now)
        #expect(waiting.deviceStanding == .joining)
    }

    @Test func leavingOnThePhoneIsLeftHereThereAndOnTheOtherDeviceOnTheIPad() async throws {
        let house = try await house()
        try await house.leave("sam")
        await house.refresh(["rae", "mia", "ipad", "sam"], rounds: 2)
        #expect(await standing(house, "sam") == .out(.leftHere))
        #expect(await standing(house, "ipad") == .out(.leftOnAnotherDevice))
        #expect(await house.phone("ipad").replica.personIsOut)
    }

    @Test func removingOnlyThisDeviceSaysThePersonIsStillIn() async throws {
        let house = try await house()
        try await house.phone("ipad").session.removeThisDevice(now: await house.now)
        await house.refresh(["ipad", "sam", "rae", "mia", "ipad"])
        #expect(await standing(house, "ipad") == .out(.removedHere))
        #expect(await standing(house, "sam") == .isIn)
        #expect(HouseholdDeviceEnding.removedHere.personIsOut == false)
    }

    @Test func theOtherDeviceRemovingThisOneIsRemovedOnAnotherDevice() async throws {
        let house = try await house()
        let ipad = await house.phone("ipad")
        try await house.phone("sam").session.takeOut(phone: ipad.identity.keys.signing, now: await house.now)
        await house.refresh(["sam", "rae", "mia", "ipad"], rounds: 2)
        #expect(await standing(house, "ipad") == .out(.removedOnAnotherDevice))
    }

    @Test func somebodyElseRemovingOneDeviceIsRemovedBySomeoneElse() async throws {
        let house = try await house()
        let ipad = await house.phone("ipad")
        try await house.phone("rae").session.takeOut(phone: ipad.identity.keys.signing, now: await house.now)
        await house.refresh(["rae", "mia", "sam", "ipad"], rounds: 2)
        #expect(await standing(house, "ipad") == .out(.removedBySomeoneElse))
        #expect(await standing(house, "sam") == .isIn)
    }

    @Test func beingTakenOutIsTakenOutOnEveryDeviceWhateverTheCountersigns() async throws {
        let house = try await house()
        let sam = await house.phone("sam")
        try await house.phone("rae").session.takeOut(sam.member, now: await house.now)
        await house.refresh(["rae", "mia", "rae", "sam", "ipad"], rounds: 2)
        let ended = await house.phone("rae").replica.roster.view.memberships.filter { $0.member == sam.member }
        #expect(ended.allSatisfy { $0.endedBy.count == 2 }, "Rae took Sam out and Mia countersigned")
        #expect(await standing(house, "sam") == .out(.takenOut))
        #expect(await standing(house, "ipad") == .out(.takenOut))
    }

    /// A countersign dated before the leaving it answers changes nothing: no stamp is asked.
    @Test func aBackDatedCountersignDoesNotTurnALeavingIntoATakingOut() async throws {
        let house = try await house()
        await house.setClockOffset("rae", seconds: -10 * 86_400)
        await house.setClockOffset("mia", seconds: -10 * 86_400)
        try await house.leave("sam")
        await house.refresh(["rae", "mia", "ipad", "sam"], rounds: 2)
        let view = await house.phone("ipad").replica.roster.view
        let ipad = await house.phone("ipad")
        let mine = try #require(view.memberships.first { $0.keys.signing == ipad.identity.keys.signing })
        #expect(mine.endings.count == 3, "Sam's phone's leaving and two countersigns")
        #expect(await standing(house, "ipad") == .out(.leftOnAnotherDevice))
        #expect(await standing(house, "sam") == .out(.leftHere))
    }

    /// Someone taken out and added again on a new phone: what ended their earlier phone is an earlier time.
    @Test func comingBackOnANewPhoneIsJudgedByTheNewPhonesOwnEnding() async throws {
        let house = try await house()
        let sam = await house.phone("sam")
        try await house.phone("rae").session.takeOut(sam.member, now: await house.now)
        await house.refresh(["rae", "mia", "sam", "ipad"], rounds: 2)
        try await house.join("sam2", host: "rae", as: sam.member)
        await house.refresh(["sam2", "rae", "mia"], rounds: 2)
        #expect(await standing(house, "sam2") == .isIn)
        try await house.leave("sam2")
        await house.refresh(["rae", "mia", "sam2"], rounds: 2)
        #expect(await standing(house, "sam2") == .out(.leftHere))
    }
}
