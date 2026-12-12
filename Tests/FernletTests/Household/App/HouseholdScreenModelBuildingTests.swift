import CloudKitSync
import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// The household screen model's one builder (household step 2c), over real replicas made by the core's
/// simulated households: who is there, the household's name and setting, the lines, the notices, the counts,
/// and every way a device comes to be out.
@Suite struct HouseholdScreenModelBuildingTests {
    /// The model `label`'s phone shows, with `change` applied to its inputs first.
    private func model(_ house: SimHouse, _ label: String,
                       _ change: (inout HouseholdSnapshotInputs) -> Void = { _ in }) async -> HouseholdScreenModel {
        var inputs = HouseholdSnapshotInputs(replica: await house.phone(label).replica, now: await house.now)
        inputs.local.deviceKind = .iPhone
        change(&inputs)
        return HouseholdScreenModel.build(inputs)
    }

    /// Mike founds Maple Street, Rae and Sam join, each writes their name.
    private func mapleStreet() async throws -> SimHouse {
        let house = SimHouse()
        try await house.foundHousehold(["mike", "rae", "sam"])
        for (label, name) in [("mike", "Mike"), ("rae", "Rae"), ("sam", "Sam")] {
            try await house.put(label, .member, .random(), name)
        }
        try await house.putJoint("mike", .householdName, .random(), "Maple Street")
        await house.refreshAll(rounds: 3)
        return house
    }

    @Test func aHouseholdOfThreeShowsItsPeopleNameAndParts() async throws {
        let house = try await mapleStreet()
        let page = await model(house, "rae")
        #expect(page.standing == .active)
        #expect(page.title == .named("Maple Street"))
        #expect(page.sharing == .mostMeals)
        #expect(page.people.map(\.name) == ["Rae", "Mike", "Sam"], "this person first, then the others by name")
        #expect(page.people.first?.isMe == true)
        #expect(page.people.allSatisfy { !$0.isBlocked })
        #expect(page.parts.map(\.part) == HouseholdPart.allCases && page.parts.allSatisfy(\.isOn))
        #expect(page.myDevices.count == 1 && page.myDevices.first?.isThisDevice == true)
        #expect(page.myDevices.first?.kind == .iPhone)
        #expect(!page.mayRemoveThisDevice, "one device: nothing to remove it in favour of")
        #expect(page.lines.isEmpty && page.notices.isEmpty && !page.showsDateLine)
        #expect(page.tileTitle == .named("Maple Street") && !page.isAlone)
    }

    @Test func aReportedNameShowsAsHouseholdAndAPersonBlockedSaysSo() async throws {
        let house = try await mapleStreet()
        let sam = await house.phone("sam").member
        try await house.phone("rae").session.edit { $0.setBlocked(sam, true) }
        let page = await model(house, "rae") { $0.local.nameIsReported = true }
        #expect(page.title == .household)
        #expect(page.people.first { $0.member == sam }?.isBlocked == true)
    }

    @Test func theSettingTurnedToTheBasicsIsALineUntilItIsClosed() async throws {
        let house = try await mapleStreet()
        try await house.putJoint("sam", .sharingSetting, .random(), "basics")
        await house.refreshAll(rounds: 2)
        let page = await model(house, "mike")
        #expect(page.sharing == .basics)
        guard case .sharesBasics(let id)? = page.lines.first else {
            Issue.record("no basics line: \(page.lines)")
            return
        }
        var marks = HouseholdLineMarks()
        marks.close([id], now: Date())
        let closed = await model(house, "mike") { $0.marks = marks }
        #expect(closed.lines.isEmpty)
    }

    @Test func aNewDeviceForSomeoneIsALineAndTheirFirstPhoneIsNot() async throws {
        let house = try await mapleStreet()
        let sam = await house.phone("sam").member
        await house.setKind("sam-ipad", .iPad)
        try await house.join("sam-ipad", host: "sam", as: sam)
        await house.refresh(["mike", "rae", "sam"], rounds: 3)
        let page = await model(house, "mike")
        #expect(page.lines.count == 1, "only Sam's second device makes a line: \(page.lines)")
        guard case .newDevice(let id, let adder, let owner)? = page.lines.first else { return }
        #expect(id.hasPrefix("added:") && adder == "Sam" && owner == "Sam")
        #expect(HouseholdScreenModel.newDeviceLineIDs(in: await house.phone("rae").replica) == [id],
                "what a newcomer marks seen: every new-device line the hand-over brought")
        #expect(await model(house, "sam-ipad").lines.isEmpty, "on the device it put in, the line counts as seen")
        // Sam's own page lists both devices, this one first; the iPad has not opened the shelf yet, and its
        // own row has not said what it is.
        let samsPage = await model(house, "sam")
        #expect(samsPage.lines.isEmpty, "on the device that signed it, the line counts as seen")
        #expect(samsPage.myDevices.count == 2 && samsPage.myDevices.first?.isThisDevice == true)
        #expect(samsPage.myDevices.last?.kind == .unknown && samsPage.myDevices.last?.hasOpened == false)
        #expect(!samsPage.mayRemoveThisDevice, "the iPad has not opened the household")
        // The iPad reads its person's shelf whole and writes its own row: it has opened, and is an iPad.
        await house.refreshAll(rounds: 3)
        let opened = await model(house, "sam")
        #expect(opened.mayRemoveThisDevice && opened.myDevices.last?.kind == .iPad)
        #expect(opened.myDevices.last?.hasOpened == true)
        let ipadsPage = await model(house, "sam-ipad") { $0.local.deviceKind = .iPad }
        #expect(ipadsPage.myDevices.first?.isThisDevice == true && ipadsPage.myDevices.first?.kind == .iPad)
        #expect(ipadsPage.mayRemoveThisDevice, "the phone opened the household long ago")
    }

    @Test func aLineKeepsTheNamesItWasFirstShownWith() async throws {
        let house = try await mapleStreet()
        let sam = await house.phone("sam").member
        let rae = await house.phone("rae").member
        try await house.join("sam-ipad", host: "sam", as: sam)
        await house.refreshAll(rounds: 3)
        let first = await model(house, "mike") { $0.previousNames = [sam: "Sammy", rae: "Rae"] }
        guard case .newDevice(let id, _, let owner)? = first.lines.first else {
            Issue.record("no line")
            return
        }
        #expect(owner == "Sammy", "names as this device showed them before the device came in")
        var marks = HouseholdLineMarks()
        let noted = marks.noteShown(first.lines, now: Date())
        #expect(noted)
        let later = await model(house, "mike") { $0.marks = marks }
        #expect(later.lines == [.newDevice(id: id, adder: "Sammy", owner: "Sammy")])
    }

    @Test func noticesFollowTheCarrierAndTheReplica() async throws {
        let house = try await mapleStreet()
        func notices(_ wait: HouseholdCloudWait?, syncOn: Bool = true) async -> [HouseholdNotice] {
            await model(house, "rae") { inputs in
                inputs.health.waiting = wait
                inputs.local.iCloudSyncIsOn = syncOn
            }.notices
        }
        #expect(await notices(.noAccount) == [.noICloud])
        #expect(await notices(.restricted) == [.noICloud])
        #expect(await notices(.storageFull) == [.iCloudFull])
        #expect(await notices(.noRoomToShare) == [.noRoomToShare])
        #expect(await notices(.unreachable) == [], "offline is said only while something of one's own waits")
        #expect(await notices(nil, syncOn: false) == [.syncOff])
        var marks = HouseholdLineMarks()
        marks.close([HouseholdLineMarks.syncOffID], now: Date())
        let closed = await model(house, "rae") { $0.local.iCloudSyncIsOn = false; $0.marks = marks }
        #expect(closed.notices.isEmpty, "the sync note shows once")
        try await house.put("rae", .recipe, .random(), "Banana bread")
        let waiting = await model(house, "rae") { $0.health.waiting = .unreachable }
        guard case .changesWaiting(let count)? = waiting.notice else {
            Issue.record("no waiting notice: \(waiting.notices)")
            return
        }
        #expect(count >= 1 && waiting.counts.changesWaiting == count)
        #expect(!waiting.showsDateLine, "nothing is dated ahead")
    }

    @Test func theDateLineShowsWhileThingsDatedAheadComeFromTwoShelves() async throws {
        let house = try await mapleStreet()
        await house.setClockOffset("mike", seconds: 3 * 86_400)
        try await house.put("mike", .recipe, .random(), "Banana bread")
        await house.refresh(["mike", "rae"], rounds: 2)
        let oneShelf = await model(house, "rae")
        #expect(await house.phone("rae").replica.heldAhead.shelves == 1, "precondition: Mike's row waits")
        #expect(!oneShelf.showsDateLine, "only while things dated ahead come from more than one shelf")
        await house.setClockOffset("sam", seconds: 3 * 86_400)
        try await house.put("sam", .recipe, .random(), "Pesto pasta")
        await house.refresh(["sam", "rae"], rounds: 2)
        #expect(await model(house, "rae").showsDateLine)
    }

    @Test func aDeviceThatHasNotReadItsShelfIsGettingReady() async throws {
        let house = SimHouse()
        try await house.found("mike")
        let page = await model(house, "mike")
        #expect(page.notices == [.gettingReady])
        #expect(page.isAlone && page.people.map(\.isMe) == [true])
    }

    @Test func countsAreTheHouseholdsWhateverThisDevicesSwitchesSay() async throws {
        let house = try await mapleStreet()
        try await house.put("mike", .recipe, .random(), "Banana bread")
        try await house.put("mike", .recipe, .random(), "Pesto pasta")
        try await house.put("rae", .recipe, .random(), "Overnight oats")
        try await house.put("mike", .product, .random(), "Oat milk")
        try await house.put("mike", .food, .random(), "Granola")
        await house.refreshAll(rounds: 2)
        try await house.phone("mike").session.edit { $0.setPart(.recipes, on: false) }
        let counts = await model(house, "mike").counts
        #expect(counts.recipesPutIn == 2 && counts.recipesHere == 3 && counts.othersRecipes == 1)
        #expect(counts.productsPutIn == 2)
        let page = await model(house, "mike")
        #expect(page.parts.first { $0.part == .recipes }?.isOn == false)
    }

    @Test func theCarrierAndTheAgePauseSetTheStanding() async throws {
        let house = try await mapleStreet()
        #expect(await model(house, "rae") { $0.health.waiting = .anotherAccount }.standing
            == .anotherAccount(hasAnotherOwnDevice: false))
        let rae = await house.phone("rae").member
        try await house.join("rae-ipad", host: "rae", as: rae)
        await house.refreshAll(rounds: 3)
        #expect(await model(house, "rae") { $0.health.waiting = .anotherAccount }.standing
            == .anotherAccount(hasAnotherOwnDevice: true))
        let paused = await model(house, "rae") { $0.local.agePause = .communicationLimits; $0.health.waiting = .anotherAccount }
        #expect(paused.standing == .pausedByAge(.communicationLimits), "the age pause is said before the account")
        #expect(paused.tileTitle == .named("Maple Street"))
    }

    // MARK: - Out

    @Test func leavingHereAndRemovingThisDeviceHereSayNothing() async throws {
        let house = try await mapleStreet()
        try await house.leave("sam")
        #expect(await model(house, "sam").standing == .out(.leftHere))
        let rae = await house.phone("rae").member
        try await house.join("rae-ipad", host: "rae", as: rae)
        await house.refreshAll(rounds: 3)
        let ipad = await house.phone("rae-ipad")
        try await ipad.session.removeThisDevice(now: await house.now)
        await house.refresh(["rae-ipad"])
        let removed = await model(house, "rae-ipad")
        #expect(removed.standing == .out(.removedHere))
        #expect(removed.tileTitle == nil && removed.lines.isEmpty && removed.notices.isEmpty)
    }

    @Test func takenOutLeftElsewhereAndRemovedElsewhereAreToldApart() async throws {
        let house = try await mapleStreet()
        let sam = await house.phone("sam").member
        let rae = await house.phone("rae").member
        try await house.join("sam-ipad", host: "sam", as: sam)
        try await house.join("rae-ipad", host: "rae", as: rae)
        await house.refreshAll(rounds: 3)
        // Rae removes her iPad from her phone: the iPad is out, Rae is in.
        let raeIPad = await house.phone("rae-ipad").identity.keys.signing
        try await house.phone("rae").session.takeOut(phone: raeIPad, now: await house.now)
        // Sam leaves on his iPad: his phone learns that his own device ended it.
        try await house.leave("sam-ipad")
        await house.refreshAll(rounds: 3)
        #expect(await model(house, "rae-ipad").standing == .out(.removedElsewhere))
        #expect(await model(house, "sam").standing == .out(.leftOnAnotherDevice))
        // Mike takes Rae out.
        try await house.phone("mike").session.takeOut(rae, now: await house.now)
        await house.refreshAll(rounds: 3)
        #expect(await model(house, "rae").standing == .out(.takenOut))
    }
}
