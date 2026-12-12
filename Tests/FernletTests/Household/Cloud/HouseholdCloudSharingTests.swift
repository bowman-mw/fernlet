// HouseholdCloudSharingTests.swift
// Who may read a person's shelf, by the carrier itself: people added by record id, the open link and the
// moving of a shelf that goes with it, and the two shapes.

@testable import CloudKitSync
import FernletDomainModel
import Foundation
import Testing

// MARK: - By record id

@Suite struct HouseholdCloudReadersTests {
    /// Rae with a shelf, and people's devices beside her who have theirs.
    private func household(_ count: Int, _ settings: HouseholdCloudSettings = HouseholdCloudSettings()) async
        -> (home: CarrierHome, rae: CarrierDevice, others: [CarrierDevice]) {
        let home = await CarrierHome(settings)
        let rae = await home.device("rae-phone", 1)
        await rae.read()
        var others: [CarrierDevice] = []
        for number in 0 ..< count {
            let other = await home.device("phone-\(number + 2)", number + 2)
            await other.read()
            others.append(other)
        }
        return (home, rae, others)
    }

    private func arrange(_ device: CarrierDevice, for readers: [CarrierDevice]) async {
        var peers: [HouseholdShelfPeer] = []
        for reader in readers { peers.append(await reader.peer()) }
        await device.transport.arrange(device.plan(readers: peers))
    }

    private func readers(of device: CarrierDevice) async -> Set<String> {
        Set((await device.cloud.participants(of: device.shelf) ?? [:]).keys)
    }

    /// A way in, whoever's, as it would be handed over.
    private func way(_ account: String, _ who: Int = 99, version: UInt8 = 1) -> Data? {
        guard let bytes = HouseholdCloudWayIn(owner: account, zone: CarrierHome.zones(who).shelf, link: "https://www.icloud.com/share/0z")?.bytes
        else { return nil }
        return Data([version]) + bytes.dropFirst()
    }

    @Test(arguments: HouseholdShelfShape.allCases)
    func exactlyThoseListedMayRead(shape: HouseholdShelfShape) async {
        let (home, rae, others) = await household(3, HouseholdCloudSettings(shape: shape))
        await arrange(rae, for: others)
        #expect(await readers(of: rae) == Set(others.map(\.account)))
        await arrange(rae, for: [others[0]])
        #expect(await readers(of: rae) == [others[0].account])
        await arrange(rae, for: [others[1], others[2]])
        #expect(await readers(of: rae) == [others[1].account, others[2].account])
        await arrange(rae, for: [])
        #expect(await readers(of: rae).isEmpty)
        // Nobody may do more than read, and the link is closed.
        #expect(await home.cloud.share(of: rae.shelf)?.isOpen == false)
    }

    @Test func aReadingNeverChangesWhoMayRead() async {
        let (home, rae, others) = await household(2)
        await arrange(rae, for: [others[0]])
        await home.cloud.clearLog()
        var plan = rae.plan(readers: [await others[1].peer()])
        plan.needsEverything = true
        await rae.read(plan)
        plan.readers = []
        await rae.read(plan)
        #expect(await home.cloud.count(.changeShare, from: rae.label) == 0)
        #expect(await readers(of: rae) == [others[0].account])
    }

    @Test func nobodyIsAddedTwiceAndNothingIsAskedWhenNothingHasToChange() async {
        let (home, rae, others) = await household(2)
        await arrange(rae, for: others)
        await home.advance(601)
        await home.cloud.clearLog()
        await arrange(rae, for: others)
        #expect(await home.cloud.log(of: rae.label).map(\.call) == [.account, .share])
    }

    @Test func theSameListIsNotAskedAboutAgainWithinTenMinutesAndIsAfterwards() async {
        let (home, rae, others) = await household(1)
        await arrange(rae, for: others)
        await home.cloud.forceRemoveParticipant(others[0].account, from: rae.shelf)
        await home.cloud.clearLog()
        await home.advance(599)
        await arrange(rae, for: others)
        #expect(await home.cloud.log(of: rae.label).map(\.call) == [.account])
        #expect(await readers(of: rae).isEmpty)
        await home.advance(1)
        await arrange(rae, for: others)
        #expect(await readers(of: rae) == [others[0].account])
    }

    @Test func anotherListIsArrangedAtOnceAndSoIsAnyAfterARestart() async {
        let (home, rae, others) = await household(2)
        await arrange(rae, for: others)
        await arrange(rae, for: [others[0]])
        #expect(await readers(of: rae) == [others[0].account])
        await home.cloud.forceRemoveParticipant(others[0].account, from: rae.shelf)
        await arrange(rae.restarted(), for: [others[0]])
        #expect(await readers(of: rae) == [others[0].account])
    }

    @Test func aClockSetBackDoesNotPutArrangingOff() async {
        let (home, rae, others) = await household(1)
        await arrange(rae, for: others)
        await home.cloud.forceRemoveParticipant(others[0].account, from: rae.shelf)
        rae.clock.advance(-86_400)
        await arrange(rae, for: others)
        #expect(await readers(of: rae) == [others[0].account])
    }

    @Test func anArrangingThatDidNotGoThroughIsTriedAtTheNextRefresh() async {
        let (home, rae, others) = await household(1)
        await home.cloud.answer(.unreachable, next: 1, to: .changeShare)
        await arrange(rae, for: others)
        #expect(await readers(of: rae).isEmpty)
        await arrange(rae, for: others)
        #expect(await readers(of: rae) == [others[0].account])
    }

    @Test func somebodyWhoMayWriteIsSetBackToReading() async {
        let (home, rae, others) = await household(2)
        await arrange(rae, for: others)
        await home.cloud.setMayWrite(others[0].account, true, in: rae.shelf)
        await home.advance(601)
        await home.cloud.clearLog()
        await arrange(rae, for: others)
        let changes = await home.cloud.log(of: rae.label).filter { $0.call == .changeShare }
        #expect(changes.map(\.names) == [[others[0].account]])
        #expect(changes.allSatisfy { $0.removed.isEmpty })
    }

    @Test func somebodyWhoMayWriteAndIsNotListedIsTakenOff() async {
        let (home, rae, others) = await household(2)
        await arrange(rae, for: others)
        await home.cloud.setMayWrite(others[0].account, true, in: rae.shelf)
        await arrange(rae, for: [others[1]])
        #expect(await readers(of: rae) == [others[1].account])
    }

    @Test func aLookupThatIsRefusedKeepsNobodyElseOn() async {
        let (home, rae, others) = await household(3)
        await arrange(rae, for: [others[0], others[1]])
        await home.cloud.set { $0.lookupsAreRefused = true }
        await arrange(rae, for: [others[1], others[2]])
        #expect(await readers(of: rae) == [others[1].account])
        #expect(await rae.transport.health.readersNotFound == 1)
    }

    @Test func onePersonWhoCannotBeFoundKeepsNobodyElseOut() async {
        let (home, rae, others) = await household(2)
        let peers = [HouseholdShelfPeer(member: CarrierHome.member(50), access: way("_acc-nobody")), await others[0].peer(), await others[1].peer()]
        await rae.transport.arrange(rae.plan(readers: peers))
        #expect(await readers(of: rae) == Set(others.map(\.account)))
        #expect(await rae.transport.health.readersNotFound == 1)
        // They can be looked up later, and then they are in.
        await home.cloud.addAccount("_acc-nobody")
        await home.advance(601)
        await rae.transport.arrange(rae.plan(readers: peers))
        #expect(await readers(of: rae).contains("_acc-nobody"))
        #expect(await rae.transport.health.readersNotFound == 0)
    }

    @Test func theyAreStillSaidNotToHaveBeenFoundUntilThatIsLookedAtAgain() async {
        let (_, rae, _) = await household(0)
        let peers = [HouseholdShelfPeer(member: CarrierHome.member(50), access: way("_acc-nobody"))]
        for _ in 0 ..< 3 {
            await rae.read()
            await rae.transport.arrange(rae.plan(readers: peers))
            #expect(await rae.transport.health.readersNotFound == 1)
        }
    }

    /// An unreadable way in names nobody (the owner is the first field of every later form), so it keeps
    /// nobody on: a member who signs a malformed one must not stop a block or a going (review finding 4).
    @Test func aWayInThisBuildCannotReadKeepsNobodyOnAndTheRestAreAdded() async {
        let (_, rae, others) = await household(3)
        await arrange(rae, for: [others[0]])
        let peers = [HouseholdShelfPeer(member: CarrierHome.member(50), access: Data([0, 1, 2])), await others[1].peer()]
        await rae.transport.arrange(rae.plan(readers: peers))
        #expect(await readers(of: rae) == [others[1].account])
        #expect(await rae.transport.health.readersUnknown == 1)
        // Read again, and the one who is not listed goes.
        await arrange(rae, for: [others[1]])
        #expect(await readers(of: rae) == [others[1].account])
        #expect(await rae.transport.health.readersUnknown == 0)
    }

    @Test func aLaterFormOfWayInStillLetsItsOwnerIn() async {
        let (_, rae, others) = await household(2)
        await arrange(rae, for: others)
        let later = HouseholdShelfPeer(member: others[0].member, access: way(others[0].account, 2, version: 2))
        await rae.transport.arrange(rae.plan(readers: [later]))
        #expect(await readers(of: rae) == [others[0].account])
        #expect(await rae.transport.health.readersUnknown == 0)
    }

    @Test func somebodyWithNoWayInYetIsNotWaitedFor() async {
        let (_, rae, others) = await household(2)
        await arrange(rae, for: others)
        await rae.transport.arrange(rae.plan(readers: [HouseholdShelfPeer(member: CarrierHome.member(50)), await others[1].peer()]))
        #expect(await readers(of: rae) == [others[1].account])
        #expect(await rae.transport.health.readersUnknown == 0)
    }

    @Test func somebodyOnTheSameAccountIsNeverAdded() async {
        let (home, rae, others) = await household(1)
        await home.cloud.clearLog()
        let peers = [HouseholdShelfPeer(member: CarrierHome.member(60), access: await rae.wayIn()), await others[0].peer()]
        await rae.transport.arrange(rae.plan(readers: peers))
        #expect(await readers(of: rae) == [others[0].account])
        #expect(await home.cloud.log(of: rae.label).allSatisfy { !$0.names.contains(rae.account) })
        #expect(await rae.transport.health.readersNotFound == 0)
    }

    @Test func aLinkOpenedByHandIsClosedAndWhoCameByItGoes() async throws {
        let (home, rae, others) = await household(2)
        await arrange(rae, for: [others[0]])
        let byHand = await home.cloud.database("rae-mac", account: rae.account)
        _ = try await byHand.changeShare(on: rae.zones.shelf, shape: .wholeZone, HouseholdCloudShareChange(openToLink: true))
        let link = try #require(await home.cloud.share(of: rae.shelf)?.link)
        let stranger = await home.cloud.database("stranger", account: "_acc-stranger")
        try await stranger.join(link: link, expecting: rae.shelf)
        await home.advance(601)
        await arrange(rae, for: others)
        #expect(await home.cloud.share(of: rae.shelf)?.isOpen == false)
        #expect(await readers(of: rae) == Set(others.map(\.account)))
    }

    @Test func aLinkOpenedByHandIsClosedAlsoWhenNobodyHasToChange() async throws {
        let (home, rae, others) = await household(1)
        await arrange(rae, for: others)
        let byHand = await home.cloud.database("rae-mac", account: rae.account)
        _ = try await byHand.changeShare(on: rae.zones.shelf, shape: .wholeZone, HouseholdCloudShareChange(openToLink: true))
        await home.advance(601)
        await arrange(rae, for: others)
        #expect(await home.cloud.share(of: rae.shelf)?.isOpen == false)
        #expect(await readers(of: rae) == Set(others.map(\.account)))
    }

    @Test func aShareTheOtherDeviceChangedIsLookedAtAgain() async {
        let (home, rae, others) = await household(2)
        await home.cloud.answer(.changedOnServer, next: 2, to: .changeShare, from: rae.label)
        await home.cloud.clearLog()
        await arrange(rae, for: others)
        #expect(await readers(of: rae) == Set(others.map(\.account)))
        #expect(await home.cloud.count(.share, from: rae.label) == 3)
    }

    @Test func aShareThatKeepsChangingIsNotTriedForEver() async {
        let (home, rae, others) = await household(1)
        await home.cloud.answer(.changedOnServer, next: 1_000, to: .changeShare, from: rae.label)
        await home.cloud.clearLog()
        await arrange(rae, for: others)
        #expect(await home.cloud.count(.changeShare, from: rae.label) == HouseholdCloudLimits.maxTries)
    }

    @Test func bothDevicesArrangingAtOnceEndWithTheSameReaders() async {
        let (home, phone, others) = await household(2)
        let pad = await home.device("rae-pad", 1)
        await pad.read()
        let peers = [await others[0].peer(), await others[1].peer()]
        await home.cloud.before(.changeShare, on: phone.label) { await pad.transport.arrange(pad.plan(readers: peers)) }
        await phone.transport.arrange(phone.plan(readers: peers))
        #expect(await readers(of: phone) == Set(others.map(\.account)))
    }

    @Test func bothDevicesMakingAnEndedShareAgainAtOnceMakeOneAndBothLearnIt() async {
        let (home, phone, others) = await household(1)
        let pad = await home.device("rae-pad", 1)
        await pad.read()
        await home.cloud.forceDeleteShare(of: phone.shelf)
        let peers = [await others[0].peer()]
        await home.cloud.before(.makeShare, on: phone.label) { await pad.transport.arrange(pad.plan(readers: peers)) }
        await phone.transport.arrange(phone.plan(readers: peers))
        #expect(await readers(of: phone) == [others[0].account])
        let way = await phone.wayIn()
        #expect(await phone.read().ownAccess == way)
        #expect(await pad.read().ownAccess == way)
    }

    @Test func aShelfThatWentIsNotArrangedAndTheNextReadingSaysSo() async {
        let (home, rae, others) = await household(1)
        await home.cloud.forceDeleteZone(rae.shelf)
        await arrange(rae, for: others)
        #expect(await home.cloud.zones(of: rae.account).isEmpty)
        #expect(await rae.read().own.isGone)
    }

    @Test func nothingIsArrangedBeforeThisDeviceHasSeenTheShelf() async {
        let (home, rae, others) = await household(1)
        let pad = await home.device("rae-pad", 1)
        await home.cloud.clearLog()
        await arrange(pad, for: others)
        #expect(await home.cloud.log(of: pad.label).isEmpty)
        #expect(await readers(of: rae).isEmpty)
    }

    @Test func aShelfThatCouldNotBeSharedIsSharedByArranging() async {
        let home = await CarrierHome()
        let rae = await home.device("rae-phone", 1), sam = await home.device("sam-phone", 2)
        await sam.read()
        await home.cloud.setCannotMakeShares(rae.account, true)
        await rae.read()
        await home.cloud.setCannotMakeShares(rae.account, false)
        await arrange(rae, for: [sam])
        #expect(await readers(of: rae) == [sam.account])
        #expect(await rae.read().ownAccess != nil)
    }

    @Test func preparingAShelfForJoiningMakesItOrTakesUpWhatIsThere() async {
        let home = await CarrierHome()
        let rae = await home.device("rae-phone", 1), pad = await home.device("rae-pad", 1)
        #expect(await rae.transport.accountHoldsAShelf() == false)
        let way = await rae.transport.prepareShelf(rae.zones)
        #expect(way != nil)
        #expect(await way == rae.wayIn())
        #expect(await home.cloud.participants(of: rae.shelf)?.isEmpty == true)
        #expect(await home.cloud.records(in: rae.shelf).map(\.name) == ["birth"])
        #expect(await pad.transport.accountHoldsAShelf() == true)
        #expect(await pad.transport.prepareShelf(pad.zones) == way)
        #expect(await home.cloud.incarnation(of: rae.shelf) == 1)
        #expect(await rae.read().ownAccess == way)
    }

    @Test func preparingWithoutICloudIsNothingAndJoiningGoesOnWithoutIt() async {
        let home = await CarrierHome()
        let rae = await home.device("rae-phone", 1)
        await home.cloud.setOffline(rae.label, true)
        #expect(await rae.transport.prepareShelf(rae.zones) == nil)
        #expect(await rae.transport.accountHoldsAShelf() == nil)
        await home.cloud.setOffline(rae.label, false)
        await home.cloud.setFull(rae.account, true)
        // Full: the person is let into the others' shelves by record id, and nobody can read theirs yet.
        let unshared = HouseholdCloudWayIn(await rae.transport.prepareShelf(rae.zones))
        #expect(unshared?.owner == rae.account && unshared?.link == "")
        await home.cloud.setFull(rae.account, false)
        // It follows by itself.
        #expect(await rae.read().ownAccess != nil)
    }
}

// MARK: - By link

@Suite struct HouseholdCloudLinkTests {
    private static let byLink = HouseholdCloudSettings(wayIn: .byLink)

    /// Rae with an open shelf that holds these records, and somebody who reads it.
    private func household(_ settings: HouseholdCloudSettings = byLink, records: Int = 5) async
        -> (home: CarrierHome, rae: CarrierDevice, sam: CarrierDevice) {
        let home = await CarrierHome(settings)
        let rae = await home.device("rae-phone", 1), sam = await home.device("sam-phone", 2)
        await rae.read()
        await sam.read()
        await rae.transport.arrange(rae.plan())
        if records > 0 {
            let all = (1 ... records).map { CarrierHome.record($0, "row \($0)", photo: $0 == 1 ? "photo" : nil) }
            _ = await rae.transport.save(all, removing: [])
        }
        await rae.read()
        return (home, rae, sam)
    }

    private func movedPlan(_ device: CarrierDevice, moved: Int = 1) -> HouseholdTransportPlan {
        var plan = device.plan()
        plan.ownZones = CarrierHome.zones(1, moved: moved)
        plan.rotationIsDue = true
        return plan
    }

    private func zone(_ device: CarrierDevice, _ generation: Int) -> HouseholdCloudZone {
        HouseholdCloudZone(name: CarrierHome.zones(1, moved: generation).movedShelves.last ?? device.zones.shelf, owner: device.account)
    }

    private func contents(_ zone: HouseholdCloudZone, _ home: CarrierHome) async -> [String: Data] {
        Dictionary(uniqueKeysWithValues: await home.cloud.records(in: zone).map { ($0.name, $0.payload) })
    }

    @Test func theShareIsOpenAndNobodyIsOnIt() async {
        let (home, rae, _) = await household()
        #expect(await home.cloud.share(of: rae.shelf)?.isOpen == true)
        #expect(await home.cloud.participants(of: rae.shelf)?.isEmpty == true)
    }

    @Test func anybodyWithTheWayInReadsAndNeedsNoAdding() async {
        let (home, rae, sam) = await household()
        let report = await sam.read(shelves: [await rae.peer()]) { _ in }.of(rae)
        #expect(report?.state == .readable && Set(report?.numbers ?? []) == Set(1 ... 5))
        #expect(await home.cloud.count(.changeShare, from: rae.label) == 0)
    }

    @Test func aShareThatWasClosedIsOpenedAgain() async throws {
        let (home, rae, _) = await household()
        let byHand = await home.cloud.database("rae-mac", account: rae.account)
        _ = try await byHand.changeShare(on: rae.zones.shelf, shape: .wholeZone, HouseholdCloudShareChange(openToLink: false))
        await rae.transport.arrange(rae.plan())
        #expect(await home.cloud.share(of: rae.shelf)?.isOpen == true)
    }

    @Test(arguments: HouseholdShelfShape.allCases)
    func movingCopiesEverythingToANewLinkAndLeavesTheOldZoneAsItWas(shape: HouseholdShelfShape) async {
        let (home, rae, _) = await household(HouseholdCloudSettings(shape: shape, wayIn: .byLink), records: 250)
        let before = await contents(rae.shelf, home)
        let oldLink = await home.cloud.share(of: rae.shelf)?.link
        await rae.transport.arrange(movedPlan(rae))
        let next = zone(rae, 1)
        #expect(await contents(next, home) == before)
        #expect(await contents(rae.shelf, home) == before)
        #expect(await home.cloud.record(CarrierHome.name(1), in: next)?.photo == Data("photo".utf8))
        let share = await home.cloud.share(of: next)
        #expect(share?.isOpen == true && share?.link != oldLink)
        #expect(await home.cloud.share(of: rae.shelf)?.link == oldLink)
        if shape == .rootRecord {
            #expect(await home.cloud.parents(in: next).count == 250)
            #expect(await Set(home.cloud.parents(in: next).values) == ["birth"])
        }
        var plan = movedPlan(rae)
        plan.rotationIsDue = false
        let result = await rae.read(plan)
        #expect(result.own.state == .readable && result.own.isComplete && result.own.changed.count == 250)
        #expect(await result.ownAccess == rae.wayIn(next))
    }

    @Test func nothingMovesUntilItIsDueOrWhereThereIsNowhereToMove() async {
        let (home, rae, _) = await household()
        var plan = movedPlan(rae)
        plan.rotationIsDue = false
        await rae.transport.arrange(plan)
        await rae.transport.arrange(movedPlan(rae, moved: 0))
        #expect(await home.cloud.zones(of: rae.account) == [rae.zones.shelf])
    }

    @Test func aShelfThatWasMovedIsNotMovedAgain() async {
        let (home, rae, _) = await household()
        await rae.transport.arrange(movedPlan(rae))
        await home.cloud.clearLog()
        await rae.transport.arrange(movedPlan(rae))
        #expect(await home.cloud.log(of: rae.label).map(\.call) == [.account, .share])
        // Nor back: this device's roster may be the older.
        await rae.transport.arrange(movedPlan(rae, moved: 0))
        #expect(await home.cloud.zones(of: rae.account).count == 2)
        #expect(await rae.read(movedPlan(rae)).own.state == .readable)
    }

    @Test func movingGoesOnAfterItWasStoppedHalfWayAndSoItDoesAfterARestart() async {
        for restarts in [false, true] {
            let (home, start, _) = await household(records: 250)
            var rae = start
            let before = await contents(rae.shelf, home)
            // The birth record, then the first batch; the second is stopped part of the way.
            let cloud = home.cloud
            for _ in 0 ..< 2 { await cloud.before(.save, on: rae.label) {} }
            await cloud.before(.save, on: rae.label) { await cloud.stopNextSave(after: 40, with: .unreachable) }
            await rae.transport.arrange(movedPlan(rae))
            #expect(await home.cloud.share(of: zone(rae, 1)) == nil)
            #expect(await contents(zone(rae, 1), home).count < before.count)
            // Meanwhile the old one is the one in use.
            #expect(await rae.read(movedPlan(rae)).ownAccess == rae.wayIn())
            #expect(await rae.transport.save([CarrierHome.record(900, "meanwhile")], removing: []).saved.count == 1)
            #expect(await home.cloud.record(CarrierHome.name(900), in: rae.shelf) != nil)
            if restarts { rae = rae.restarted() }
            await rae.read(movedPlan(rae))
            await rae.transport.arrange(movedPlan(rae))
            let moved = await contents(zone(rae, 1), home)
            #expect(Set(moved.keys) == Set(before.keys).union([CarrierHome.name(900)]), "restarts \(restarts)")
            #expect(await rae.read(movedPlan(rae)).ownAccess == rae.wayIn(zone(rae, 1)))
        }
    }

    @Test func whatWasChangedBetweenTwoTriesArrivesAsItIsNow() async throws {
        let (home, rae, _) = await household(records: 150)
        let cloud = home.cloud
        for _ in 0 ..< 2 { await cloud.before(.save, on: rae.label) {} }
        await cloud.before(.save, on: rae.label) { await cloud.stopNextSave(after: 0, with: .unreachable) }
        await rae.transport.arrange(movedPlan(rae))
        #expect(await cloud.record(CarrierHome.name(1), in: zone(rae, 1))?.payload == Data("row 1".utf8))
        let tag = try #require(await cloud.record(CarrierHome.name(1), in: rae.shelf)?.changeTag)
        let outcome = await rae.transport.save([CarrierHome.record(1, "edited", tag: tag)], removing: [CarrierHome.name(2)])
        #expect(outcome.saved.count == 1 && outcome.removedNames.count == 1)
        await rae.transport.arrange(movedPlan(rae))
        #expect(await home.cloud.share(of: zone(rae, 1)) != nil)
        #expect(await cloud.record(CarrierHome.name(1), in: zone(rae, 1))?.payload == Data("edited".utf8))
        #expect(await cloud.record(CarrierHome.name(2), in: zone(rae, 1)) == nil)
    }

    @Test func theOtherDeviceTakesUpTheMovedShelfAndCopiesNothingAgain() async {
        let (home, phone, _) = await household()
        let pad = await home.device("rae-pad", 1)
        await pad.read()
        await phone.transport.arrange(movedPlan(phone))
        await home.cloud.clearLog()
        await pad.read(movedPlan(pad))
        await pad.transport.arrange(movedPlan(pad))
        #expect(await home.cloud.count(.save, from: pad.label) == 0)
        #expect(await home.cloud.count(.makeShare, from: pad.label) == 0)
        #expect(await pad.transport.save([CarrierHome.record(50, "pad")], removing: []).saved.count == 1)
        #expect(await home.cloud.record(CarrierHome.name(50), in: zone(phone, 1)) != nil)
        // It says once that the zone it wrote to is gone, so that what it wrote there goes up again.
        #expect(await pad.read(movedPlan(pad)).own.isGone)
        let after = await pad.read(movedPlan(pad))
        #expect(after.own.state == .readable && after.own.isComplete)
        #expect(await after.ownAccess == phone.wayIn(zone(phone, 1)))
    }

    @Test func beingMovedByTheOtherDeviceIsToldAgainWhenItWasNotWrittenDown() async {
        let (home, phone, _) = await household()
        let pad = await home.device("rae-pad", 1)
        await pad.read()
        await phone.transport.arrange(movedPlan(phone))
        await pad.read(movedPlan(pad))
        await pad.transport.arrange(movedPlan(pad))
        #expect(await pad.transport.fetch(movedPlan(pad)).own.isGone)
        // Stopped before anything of it was taken in.
        #expect(await pad.restarted().read(movedPlan(pad)).own.isGone)
        #expect(await home.cloud.zones(of: pad.account).count == 2)
    }

    @Test func aFreshDeviceTakesUpTheNewestZone() async {
        let (home, phone, _) = await household()
        await phone.transport.arrange(movedPlan(phone))
        let pad = await home.device("rae-pad", 1)
        let result = await pad.read(movedPlan(pad))
        #expect(await result.ownAccess == phone.wayIn(zone(phone, 1)))
        #expect(Set(result.own.numbers) == Set(1 ... 5))
        #expect(await home.cloud.count(.makeOwnZone, from: pad.label) == 0)
    }

    @Test(arguments: [true, false])
    func aZoneTheOtherDeviceIsOnlyHalfWayThroughIsNotTheOneInUse(isFresh: Bool) async throws {
        let (home, phone, _) = await household(records: 150)
        let pad = await home.device("rae-pad", 1)
        if !isFresh { await pad.read() }
        let cloud = home.cloud
        for _ in 0 ..< 2 { await cloud.before(.save, on: phone.label) {} }
        await cloud.before(.save, on: phone.label) { await cloud.stopNextSave(after: 0, with: .unreachable) }
        await phone.transport.arrange(movedPlan(phone))
        let before = await contents(phone.shelf, home)
        await pad.read(movedPlan(pad))
        await pad.transport.arrange(movedPlan(pad))
        // Wherever the pad now says the shelf is reached, all of it is there.
        _ = await pad.read(movedPlan(pad))
        let way = try #require(HouseholdCloudWayIn(await pad.read(movedPlan(pad)).ownAccess))
        let inUse = await contents(HouseholdCloudZone(name: way.zone, owner: pad.account), home)
        #expect(Set(inUse.keys).isSuperset(of: before.keys))
        // And the phone goes on to its end all the same.
        await phone.read(movedPlan(phone))
        await phone.transport.arrange(movedPlan(phone))
        #expect(await Set(contents(zone(phone, 1), home).keys).isSuperset(of: before.keys))
    }

    @Test func rosterAndWrapsReachTheFormerZoneTooAndNothingElseDoes() async throws {
        let (home, rae, _) = await household()
        await rae.transport.arrange(movedPlan(rae))
        let records = [CarrierHome.record(60, "a wrap", way: true), CarrierHome.record(61, "a recipe")]
        let outcome = await rae.transport.save(records, removing: [])
        #expect(outcome.saved.count == 2 && outcome.failure == nil)
        #expect(await home.cloud.record(CarrierHome.name(60), in: rae.shelf)?.payload == Data("a wrap".utf8))
        #expect(await home.cloud.record(CarrierHome.name(61), in: rae.shelf) == nil)
        // Saved again, it replaces what is there.
        let tag = try #require(outcome.saved.first { $0.name == CarrierHome.name(60) }?.changeTag)
        _ = await rae.transport.save([CarrierHome.record(60, "a wrap again", tag: tag, way: true)], removing: [])
        #expect(await home.cloud.record(CarrierHome.name(60), in: rae.shelf)?.payload == Data("a wrap again".utf8))
        #expect(await home.cloud.record(CarrierHome.name(60), in: zone(rae, 1))?.payload == Data("a wrap again".utf8))
    }

    @Test func whatStopsTheFormerZoneStopsNothingElse() async {
        let (home, rae, _) = await household()
        await rae.transport.arrange(movedPlan(rae))
        await home.cloud.setUnreachable(rae.shelf, true)
        let outcome = await rae.transport.save([CarrierHome.record(60, "a wrap", way: true)], removing: [])
        #expect(outcome.saved.count == 1 && outcome.failure == nil)
    }

    @Test func theFormerZoneIsDeletedAfter60DaysAndNotBefore() async {
        let (home, rae, _) = await household()
        await rae.transport.arrange(movedPlan(rae))
        await home.advance(HouseholdCloudLimits.formerShelfKeep - 1)
        await rae.transport.arrange(movedPlan(rae))
        #expect(await home.cloud.zones(of: rae.account).contains(rae.zones.shelf))
        await home.advance(1)
        await rae.restarted().transport.arrange(movedPlan(rae))
        #expect(await home.cloud.zones(of: rae.account) == [zone(rae, 1).name])
        #expect(await rae.restarted().read(movedPlan(rae)).own.state == .readable)
    }

    @Test func twoMovesKeepBothFormerZonesForTheirOwn60Days() async {
        let (home, rae, _) = await household()
        await rae.transport.arrange(movedPlan(rae, moved: 1))
        await home.advance(40 * 86_400)
        await rae.transport.arrange(movedPlan(rae, moved: 2))
        #expect(await home.cloud.zones(of: rae.account).count == 3)
        await home.advance(20 * 86_400)
        await rae.transport.arrange(movedPlan(rae, moved: 2))
        #expect(await home.cloud.zones(of: rae.account) == [zone(rae, 1).name, zone(rae, 2).name])
        await home.advance(40 * 86_400)
        await rae.transport.arrange(movedPlan(rae, moved: 2))
        #expect(await home.cloud.zones(of: rae.account) == [zone(rae, 2).name])
        #expect(await contents(zone(rae, 2), home).count == 6)
    }

    @Test func aReaderFollowsTheMoveByTheNewWayInAndTheOldOneStillAnswers() async {
        let (home, rae, sam) = await household()
        let old = await rae.peer()
        await sam.read(shelves: [old]) { _ in }
        await rae.transport.arrange(movedPlan(rae))
        #expect(await sam.read(shelves: [old]) { _ in }.of(rae)?.state == .readable)
        let new = HouseholdShelfPeer(member: rae.member, access: await rae.wayIn(zone(rae, 1)))
        let report = await sam.read(shelves: [new]) { _ in }.of(rae)
        #expect(report?.state == .readable && report?.isComplete == true && Set(report?.numbers ?? []) == Set(1 ... 5))
        _ = home
    }

    @Test func aMovedShelfThatWentIsMadeAgainUnderItsNewestName() async {
        let (home, rae, _) = await household()
        await rae.transport.arrange(movedPlan(rae))
        await home.cloud.purge(rae.account)
        var plan = movedPlan(rae)
        #expect(await rae.read(plan).own.isGone)
        plan.recreateOwnShelf = true
        #expect(await rae.read(plan).own.state == .readable)
        #expect(await home.cloud.zones(of: rae.account) == [zone(rae, 1).name])
        #expect(await home.cloud.share(of: zone(rae, 1))?.isOpen == true)
    }

    @Test func preparingAShelfForJoiningMakesItUnderItsNewestNameAndOpen() async {
        let home = await CarrierHome(Self.byLink)
        let rae = await home.device("rae-phone", 1)
        let zones = CarrierHome.zones(1, moved: 2)
        let way = await rae.transport.prepareShelf(zones)
        #expect(way != nil)
        #expect(await way == rae.wayIn(zone(rae, 2)))
        #expect(await home.cloud.zones(of: rae.account) == [zones.movedShelves[1]])
        #expect(await home.cloud.share(of: zone(rae, 2))?.isOpen == true)
        var plan = rae.plan()
        plan.ownZones = zones
        #expect(await rae.read(plan).ownAccess == way)
    }

    @Test func byRecordIDNothingIsEverMoved() async {
        let home = await CarrierHome()
        let rae = await home.device("rae-phone", 1)
        await rae.read()
        await rae.transport.arrange(movedPlan(rae))
        await rae.read(movedPlan(rae))
        #expect(await home.cloud.zones(of: rae.account) == [rae.zones.shelf])
        #expect(await home.cloud.share(of: rae.shelf)?.isOpen == false)
    }
}

// MARK: - The two shapes

@Suite struct HouseholdCloudShapeTests {
    @Test func inTheRootShapeEveryRecordIsAChildOfTheBirthRecord() async {
        let home = await CarrierHome(HouseholdCloudSettings(shape: .rootRecord))
        let (rae, sam) = await home.pair()
        _ = await rae.transport.save((1 ... 120).map { CarrierHome.record($0, "row") }, removing: [])
        let parents = await home.cloud.parents(in: rae.shelf)
        #expect(parents.count == 120 && Set(parents.values) == ["birth"])
        #expect(parents["birth"] == nil)
        let report = await sam.read(shelves: [await rae.peer()]) { _ in }.of(rae)
        #expect(Set(report?.numbers ?? []) == Set(1 ... 120))
    }

    @Test func inTheWholeZoneShapeNothingHasAParent() async {
        let home = await CarrierHome()
        let (rae, _) = await home.pair()
        _ = await rae.transport.save([CarrierHome.record(1, "row")], removing: [])
        #expect(await home.cloud.parents(in: rae.shelf).isEmpty)
    }

    @Test(arguments: HouseholdShelfShape.allCases)
    func aZoneThatVanishesWhenASecondPersonComesInIsGoneAndMadeAgainOnlyByChoice(shape: HouseholdShelfShape) async {
        let home = await CarrierHome(HouseholdCloudSettings(shape: shape)) { $0.zoneVanishesOnSecondAccept = true }
        let rae = await home.device("rae-phone", 1), sam = await home.device("sam-phone", 2), kit = await home.device("kit-phone", 3)
        for person in [rae, sam, kit] { await person.read() }
        await rae.transport.arrange(rae.plan(readers: [await sam.peer(), await kit.peer()]))
        let peer = [await rae.peer()]
        await sam.read(shelves: peer) { _ in }
        await kit.read(shelves: peer) { _ in }
        let own = await rae.read().own
        #expect(own.isGone == (shape == .wholeZone))
        #expect(await sam.read(shelves: peer) { _ in }.of(rae)?.isGone == (shape == .wholeZone))
        #expect(await home.cloud.count(.makeOwnZone, from: rae.label) == 1)
    }
}
