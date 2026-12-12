// HouseholdCloudReadingTests.swift
// How the carrier reads, by itself: this person's own shelf and when it is made, what others' shelves are
// said to be, sharing again, and long readings in parts.

@testable import CloudKitSync
import FernletDomainModel
import Foundation
import Testing

private let everyError: [HouseholdCloudError] = [.unreachable, .pause(seconds: 30), .noAccount, .restricted, .storageFull,
                                                 .zoneLost(.deleted), .zoneLost(.missing), .notFound, .positionExpired, .tooLarge,
                                                 .changedOnServer, .refused(code: 10)]
private let everyLoss: [HouseholdCloudLoss] = [.deleted, .purged, .encryptedReset, .shareEnded, .missing]
private let afterGrace = HouseholdCloudLimits.sharedAgainGrace

// MARK: - This person's own shelf

@Suite struct HouseholdCloudOwnShelfTests {
    @Test(arguments: HouseholdShelfShape.allCases)
    func theFirstShelfIsMadeWithABirthRecordAndSharedWithNobody(shape: HouseholdShelfShape) async throws {
        let home = await CarrierHome(HouseholdCloudSettings(shape: shape))
        let rae = await home.device("rae-phone", 1)
        let result = await rae.read()
        #expect(result.own.state == .readable && result.own.isComplete && result.own.changed.isEmpty)
        #expect(await home.cloud.zones(of: rae.account) == [rae.zones.shelf])
        #expect(await home.cloud.records(in: rae.shelf).map(\.name) == ["birth"])
        let share = try #require(await home.cloud.share(of: rae.shelf))
        #expect(share.participants.isEmpty && !share.isOpen && share.shape == shape)
        #expect(await result.ownAccess == rae.wayIn())
    }

    @Test func noFirstShelfIsMadeWhereTheRosterSaysThereWasOne() async {
        let home = await CarrierHome()
        let rae = await home.device("rae-phone", 1)
        let said = HouseholdCloudWayIn(owner: rae.account, zone: rae.zones.shelf, link: "https://www.icloud.com/share/0old")?.bytes
        for _ in 0 ..< 3 {
            let result = await rae.read { $0.ownAccess = said }
            #expect(result.own.isGone)
            #expect(result.ownAccess == nil)
        }
        #expect(await home.cloud.zones(of: rae.account).isEmpty)
        #expect(await home.cloud.count(.makeOwnZone, from: rae.label) == 0)
    }

    @Test func aShelfTheOtherDeviceMadeIsTakenUpAndNotMadeAgain() async throws {
        let home = await CarrierHome()
        let phone = await home.device("rae-phone", 1), pad = await home.device("rae-pad", 1)
        await phone.read()
        _ = await phone.transport.save([CarrierHome.record(1, "soup")], removing: [])
        let made = await home.cloud.incarnation(of: phone.shelf)
        let link = await phone.wayIn()
        let result = await pad.read()
        #expect(result.own.state == .readable && result.own.texts == ["soup"])
        #expect(result.ownAccess == link)
        #expect(await home.cloud.incarnation(of: phone.shelf) == made)
        #expect(await home.cloud.count(.makeOwnZone, from: pad.label) == 0)
        #expect(await home.cloud.count(.makeShare, from: pad.label) == 0)
    }

    @Test func bothDevicesMakingTheFirstShelfAtOnceMakeOne() async {
        let home = await CarrierHome()
        let phone = await home.device("rae-phone", 1), pad = await home.device("rae-pad", 1)
        await home.cloud.before(.makeOwnZone, on: phone.label) { await pad.read() }
        await phone.read()
        let result = await phone.read()
        #expect(result.own.state == .readable)
        #expect(await result.ownAccess == phone.wayIn())
        #expect(await home.cloud.incarnation(of: phone.shelf) == 1)
        #expect(await pad.read().ownAccess == result.ownAccess)
    }

    @Test func bothDevicesSharingAtOnceEndWithOneShare() async {
        let home = await CarrierHome()
        let phone = await home.device("rae-phone", 1), pad = await home.device("rae-pad", 1)
        await home.cloud.before(.makeShare, on: phone.label) { await pad.read() }
        await phone.read()
        let result = await phone.read()
        #expect(result.own.state == .readable)
        #expect(result.ownAccess != nil)
        #expect(await result.ownAccess == phone.wayIn())
        #expect(await pad.read().ownAccess == result.ownAccess)
    }

    @Test(arguments: everyLoss) func aShelfThatWentIsToldEveryTimeAndNeverMadeAgainByItself(reason: HouseholdCloudLoss) async {
        let home = await CarrierHome()
        var (rae, sam) = await home.pair()
        let others = [await sam.peer()]
        await home.cloud.forceDeleteZone(rae.shelf, reason: reason)
        await home.cloud.clearLog()
        for round in 0 ..< 6 {
            let result = await rae.read(shelves: others) { $0.needsEverything = round == 3 }
            #expect(result.own.isGone, "round \(round)")
            #expect(result.ownAccess == nil)
            #expect(result.of(sam)?.state == .readable)
            let outcome = await rae.transport.save([CarrierHome.record(1, "soup")], removing: [CarrierHome.name(2)])
            #expect(outcome == HouseholdSaveOutcome(failure: .shelfGone))
            await rae.transport.arrange(rae.plan(readers: others))
            if round == 2 { rae = rae.restarted() }
            await home.advance(86_400)
        }
        let made = await home.cloud.log(of: rae.label).filter { [.makeOwnZone, .save, .makeShare, .changeShare].contains($0.call) }
        #expect(made.isEmpty)
        #expect(await home.cloud.zones(of: rae.account).isEmpty)
    }

    @Test func aShelfASaveFindsGoneIsToldAtTheNextReading() async {
        let home = await CarrierHome()
        let (rae, _) = await home.pair()
        await home.cloud.forceDeleteZone(rae.shelf, reason: .purged)
        #expect(await rae.transport.save([CarrierHome.record(1, "soup")], removing: []).failure == .shelfGone)
        #expect(await rae.transport.health.waiting == .shelfGone)
        #expect(await rae.read().own.isGone)
        #expect(await home.cloud.zones(of: rae.account).isEmpty)
    }

    @Test func sharingAgainMakesItOnceUnderItsNameWithANewWayIn() async {
        let home = await CarrierHome()
        let (rae, _) = await home.pair()
        let before = await rae.wayIn()
        await home.cloud.forceDeleteZone(rae.shelf, reason: .purged)
        await rae.read()
        let again = await rae.read { $0.recreateOwnShelf = true }
        #expect(again.own.state == .readable && again.own.isComplete && again.own.changed.isEmpty)
        #expect(again.ownAccess != nil && again.ownAccess != before)
        #expect(await home.cloud.records(in: rae.shelf).map(\.name) == ["birth"])
        let made = await home.cloud.incarnation(of: rae.shelf)
        await rae.read { $0.recreateOwnShelf = true }
        #expect(await home.cloud.incarnation(of: rae.shelf) == made)
        #expect(await home.cloud.count(.makeOwnZone, from: rae.label) == 2)
    }

    @Test(arguments: [true, false], HouseholdShelfShape.allCases)
    func aShelfTheOtherDeviceMadeAgainIsToldGoneOnceAndThenReadWhole(expires: Bool, shape: HouseholdShelfShape) async {
        let home = await CarrierHome(HouseholdCloudSettings(shape: shape)) { $0.remadeZoneExpiresPositions = expires }
        let phone = await home.device("rae-phone", 1), pad = await home.device("rae-pad", 1)
        await phone.read()
        _ = await phone.transport.save([CarrierHome.record(1, "soup")], removing: [])
        await pad.read()
        await phone.read()
        let before = await phone.wayIn()
        await home.cloud.forceDeleteZone(phone.shelf)
        await home.advance(60)
        await pad.read()
        await pad.read { $0.recreateOwnShelf = true }
        _ = await pad.transport.save([CarrierHome.record(2, "bread"), CarrierHome.record(3, "jam")], removing: [])

        let told = await phone.read()
        #expect(told.own.isGone && told.own.changed.isEmpty && told.own.removedNames.isEmpty)
        #expect(told.ownAccess == nil)
        let next = await phone.read()
        #expect(next.own.state == .readable && next.own.isComplete)
        #expect(Set(next.own.numbers) == [2, 3] && next.own.namesInEarlierParts.isEmpty)
        #expect(next.ownAccess != nil && next.ownAccess != before)
        #expect(await next.ownAccess == phone.wayIn())
        for _ in 0 ..< 3 { #expect(await phone.read().own.state == .readable) }
        #expect(await home.cloud.count(.makeOwnZone, from: phone.label) == 1)
    }

    @Test(arguments: [true, false])
    func beingMadeAgainIsToldAgainWhenItWasNotWrittenDown(expires: Bool) async {
        let home = await CarrierHome { $0.remadeZoneExpiresPositions = expires }
        var phone = await home.device("rae-phone", 1)
        let pad = await home.device("rae-pad", 1)
        await phone.read()
        await phone.read()
        await home.cloud.forceDeleteZone(phone.shelf)
        await home.advance(60)
        await pad.read()
        await pad.read { $0.recreateOwnShelf = true }
        #expect(await phone.transport.fetch(phone.plan()).own.isGone)
        // Stopped before anything of it was taken in, so it is handed over again (the seam, `settle()`).
        #expect(await phone.transport.fetch(phone.plan()).own.isGone)
        phone = phone.restarted()
        #expect(await phone.read().own.isGone)
        #expect(await phone.read().own.state == .readable)
    }

    @Test func aShelfToldGoneThatTheOtherDeviceThenMakesAgainAnswersByItself() async {
        let home = await CarrierHome()
        let phone = await home.device("rae-phone", 1), pad = await home.device("rae-pad", 1)
        await phone.read()
        await pad.read()
        await home.cloud.forceDeleteZone(phone.shelf)
        #expect(await phone.read().own.isGone)
        await pad.read()
        await pad.read { $0.recreateOwnShelf = true }
        _ = await pad.transport.save([CarrierHome.record(1, "soup")], removing: [])
        // It was told once already.
        let result = await phone.read()
        #expect(result.own.state == .readable && result.own.isComplete && result.own.numbers == [1])
        #expect(await result.ownAccess == phone.wayIn())
    }

    @Test func sharingAgainWhereTheOtherDeviceHasAlreadyDoneSoTakesUpItsShelf() async {
        let home = await CarrierHome()
        let phone = await home.device("rae-phone", 1), pad = await home.device("rae-pad", 1)
        await phone.read()
        await pad.read()
        await home.cloud.forceDeleteZone(phone.shelf)
        #expect(await phone.read().own.isGone)
        await pad.read()
        await pad.read { $0.recreateOwnShelf = true }
        let made = await home.cloud.incarnation(of: phone.shelf), link = await phone.wayIn()
        let result = await phone.read { $0.recreateOwnShelf = true }
        #expect(result.own.state == .readable && result.ownAccess == link)
        #expect(await home.cloud.incarnation(of: phone.shelf) == made)
    }

    @Test(arguments: HouseholdShelfShape.allCases)
    func aZoneThatWasMadeWithoutItsBirthRecordGetsOne(shape: HouseholdShelfShape) async {
        let home = await CarrierHome(HouseholdCloudSettings(shape: shape))
        let rae = await home.device("rae-phone", 1)
        await home.cloud.plantZone(rae.shelf)
        #expect(await rae.read().own.state == .readable)
        #expect(await home.cloud.records(in: rae.shelf).map(\.name) == ["birth"])
        #expect(await rae.read().own.state == .readable)
    }

    @Test func aBirthRecordSavedOverKeepsTheShelf() async {
        // Sharing a root record saves the root with the share, which gives it a new mark and leaves its date.
        let home = await CarrierHome(HouseholdCloudSettings(shape: .rootRecord))
        let (rae, _) = await home.pair()
        await home.cloud.plant("birth", payload: Data(), in: rae.shelf)
        #expect(await rae.read().own.state == .readable)
        #expect(await rae.read { $0.needsOwnShelfWhole = true }.own.state == .readable)
    }

    @Test(arguments: HouseholdShelfShape.allCases)
    func nothingOfTheCarriersOwnReachesTheCore(shape: HouseholdShelfShape) async {
        let home = await CarrierHome(HouseholdCloudSettings(shape: shape))
        let (rae, sam) = await home.pair()
        for person in [rae, sam] {
            await home.cloud.plant("clock-1", payload: Data([1]), parent: CarrierHome.parent(home.settings), in: person.shelf)
            await home.put(1, "soup", on: person)
            // A change to the share is a change of the zone.
            await home.cloud.setMayWrite("_acc-9", true, in: person.shelf)
        }
        let first = await rae.read(shelves: [await sam.peer()]) { _ in }
        for report in [first.own, first.of(sam)] {
            #expect(report?.numbers == [1] && report?.changed.count == 1)
            #expect(report?.removedNames.isEmpty == true && report?.namesInEarlierParts.isEmpty == true)
        }
        let whole = await rae.read(shelves: [await sam.peer()]) { $0.needsEverything = true }
        #expect(whole.own.changed.map(\.name) == [CarrierHome.name(1)] && whole.own.namesInEarlierParts.isEmpty)
        #expect(whole.of(sam)?.changed.map(\.name) == [CarrierHome.name(1)] && whole.of(sam)?.namesInEarlierParts.isEmpty == true)
    }

    @Test func aThrowawayRecordTakenOutIsNotSaidToBeGone() async {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        for person in [rae, sam] {
            await home.cloud.plant("clock-1", payload: Data(), in: person.shelf)
        }
        await rae.read(shelves: [await sam.peer()]) { _ in }
        for person in [rae, sam] { await home.cloud.forceDeleteRecord("clock-1", in: person.shelf) }
        let result = await rae.read(shelves: [await sam.peer()]) { _ in }
        #expect(result.own.removedNames.isEmpty)
        #expect(result.of(sam)?.removedNames.isEmpty == true)
    }

    @Test func theWayInIsSaidAtEveryReadingThatReachesASharedShelfAndAtNoOther() async {
        let home = await CarrierHome()
        let (rae, _) = await home.pair()
        let way = await rae.wayIn()
        for _ in 0 ..< 3 { #expect(await rae.read().ownAccess == way) }
        await home.cloud.setOffline(rae.label, true)
        #expect(await rae.read().ownAccess == nil)
        await home.cloud.setOffline(rae.label, false)
        await home.cloud.setUnreachable(rae.shelf, true)
        #expect(await rae.read().ownAccess == nil)
        await home.cloud.setUnreachable(rae.shelf, false)
        #expect(await rae.restarted().read().ownAccess == way)
    }

    @Test func aShareEndedOutsideIsMadeAgainByArrangingAndTheNewWayInIsSaid() async {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        let before = await rae.wayIn()
        await home.cloud.forceDeleteShare(of: rae.shelf)
        await home.advance(601)
        #expect(await rae.read().own.state == .readable)
        await rae.transport.arrange(rae.plan(readers: [await sam.peer()]))
        let after = await rae.read().ownAccess
        #expect(after != nil && after != before)
        #expect(await after == rae.wayIn())
        #expect(await home.cloud.participants(of: rae.shelf)?.keys.sorted() == [sam.account])
    }

    @Test func noRoomForTheShareHoldsNothingElseUp() async {
        let home = await CarrierHome()
        let rae = await home.device("rae-phone", 1), sam = await home.device("sam-phone", 2)
        await home.cloud.setCannotMakeShares(rae.account, true)
        await rae.read()
        await sam.read()
        await sam.transport.arrange(sam.plan(readers: [HouseholdShelfPeer(member: rae.member, access: fakeWay(rae))]))
        await home.put(5, "Sam's", on: sam)
        let result = await rae.read(shelves: [await sam.peer()]) { _ in }
        // Said with no link: others can let this account in by its record id, and nobody can read it yet.
        #expect(result.own.state == .readable && HouseholdCloudWayIn(result.ownAccess)?.link == "")
        #expect(result.of(sam)?.texts == ["Sam's"])
        #expect(await rae.transport.health.waiting == .noRoomToShare)
        #expect(await rae.transport.save([CarrierHome.record(1, "soup")], removing: []).saved.count == 1)
        await home.cloud.setCannotMakeShares(rae.account, false)
        let later = await rae.read()
        #expect(later.own.state == .readable && later.ownAccess != nil)
        #expect(await rae.transport.health.waiting == nil)
        #expect(await later.ownAccess == rae.wayIn())
    }

    @Test func noRoomForTheShareIsNotSaidToBeAFullICloudByArranging() async {
        let home = await CarrierHome()
        let rae = await home.device("rae-phone", 1)
        await home.cloud.setCannotMakeShares(rae.account, true)
        await rae.read()
        await rae.transport.arrange(rae.plan())
        #expect(await rae.transport.health.waiting == .noRoomToShare)
    }

    @Test func aFullICloudMakesTheFirstShelfWaitAndOthersAreReadAllTheSame() async {
        let home = await CarrierHome()
        let rae = await home.device("rae-phone", 1), sam = await home.device("sam-phone", 2)
        await home.cloud.setFull(rae.account, true)
        await sam.read()
        await sam.transport.arrange(sam.plan(readers: [HouseholdShelfPeer(member: rae.member, access: fakeWay(rae))]))
        await home.put(5, "Sam's", on: sam)
        let result = await rae.read(shelves: [await sam.peer()]) { _ in }
        #expect(!result.own.isGone && result.ownAccess == nil)
        #expect(result.of(sam)?.texts == ["Sam's"])
        await home.cloud.setFull(rae.account, false)
        let later = await rae.read()
        #expect(later.own.state == .readable && later.ownAccess != nil)
        #expect(await home.cloud.records(in: rae.shelf).map(\.name) == ["birth"])
    }

    @Test func aSecondDeviceOfAFullAccountStillLearnsTheWayIn() async {
        let home = await CarrierHome()
        let phone = await home.device("rae-phone", 1), pad = await home.device("rae-pad", 1)
        await phone.read()
        await home.cloud.setFull(phone.account, true)
        let result = await pad.read()
        #expect(result.own.state == .readable)
        #expect(await result.ownAccess == phone.wayIn())
    }

    @Test func theShelfIsDeletedOnlyWhenTheKeeperAgreesAndThenNotMadeAgain() async {
        let home = await CarrierHome()
        let (rae, _) = await home.pair()
        var plan = rae.plan()
        plan.deleteOwnShelf = true
        plan.ownAccess = await rae.wayIn()
        #expect(await rae.read(plan).own.state == .readable)
        #expect(rae.deleter.asked == [rae.zones.shelf])
        // It could not be read, so nobody is asked.
        await home.cloud.setUnreachable(rae.shelf, true)
        #expect(await rae.read(plan).own.state == .unreachable)
        await home.cloud.setUnreachable(rae.shelf, false)
        #expect(rae.deleter.asked.count == 1)
        rae.deleter.setAgrees(true)
        #expect(await rae.read(plan).own.isGone)
        await home.cloud.forceDeleteZone(rae.shelf)
        plan.deleteOwnShelf = false
        #expect(await rae.read(plan).own.isGone)
        #expect(await home.cloud.zones(of: rae.account).isEmpty)
        // And where it is gone already the keeper is asked all the same.
        plan.deleteOwnShelf = true
        _ = await rae.read(plan)
        #expect(rae.deleter.asked.count == 3)
    }

    private func fakeWay(_ device: CarrierDevice) -> Data? {
        HouseholdCloudWayIn(owner: device.account, zone: device.zones.shelf, link: "https://www.icloud.com/share/0none")?.bytes
    }
}

// MARK: - Others' shelves

@Suite struct HouseholdCloudOthersTests {
    @Test(arguments: [HouseholdFakeCall.ownZoneNames, .makeOwnZone, .page, .save, .share, .makeShare, .join, .sharedZoneChanges])
    func oneAnswerForEveryShelfAskedForWhateverFails(call: HouseholdFakeCall) async {
        for error in everyError {
            let home = await CarrierHome()
            let (rae, sam) = await home.pair()
            let kit = await home.device("kit-phone", 3), fresh = await home.device("new-phone", 4)
            await kit.read()
            let shelves = [await sam.peer(), await kit.peer(), HouseholdShelfPeer(member: CarrierHome.member(7)),
                           HouseholdShelfPeer(member: CarrierHome.member(8), access: Data([1, 2, 3]))]
            await home.cloud.answer(error, next: 1_000, to: call)
            for device in [rae, fresh] {
                let result = await device.transport.fetch(device.plan(shelves: shelves))
                #expect(result.answered == shelves.map(\.member), "\(call) \(error)")
                #expect(result.own.member == device.member)
                // Nobody who was never read is ever gone.
                #expect(result.others.dropFirst().allSatisfy { $0.state == .unreachable }, "\(call) \(error)")
                if device.label == fresh.label { #expect(result.others.allSatisfy { !$0.isGone }) }
            }
        }
    }

    @Test func moreShelvesThanAPersonMayReadAreAnsweredToo() async {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        let shelves = [await sam.peer()] + (0 ..< 100).map { HouseholdShelfPeer(member: Data(repeating: 9, count: 15) + [UInt8($0)]) }
        let result = await rae.read(rae.plan(shelves: shelves))
        #expect(result.answered == shelves.map(\.member))
        #expect(result.of(sam)?.state == .readable)
    }

    @Test func aPlanWithoutNamesOrWithNamesThatAreNotZonesAsksNothing() async {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        let good = rae.zones
        let bad: [HouseholdOwnZoneNames?] = [
            nil,
            HouseholdOwnZoneNames(shelf: "household", drawer: good.drawer, blocks: good.blocks),
            HouseholdOwnZoneNames(shelf: good.drawer, drawer: good.drawer, blocks: good.blocks),
            HouseholdOwnZoneNames(shelf: good.shelf, movedShelves: ["_defaultZone"], drawer: good.drawer, blocks: good.blocks),
            HouseholdOwnZoneNames(shelf: good.shelf, drawer: good.shelf, blocks: good.blocks),
            HouseholdOwnZoneNames(shelf: good.shelf, drawer: good.drawer, blocks: good.blocks.uppercased()),
        ]
        await home.cloud.clearLog()
        for zones in bad {
            var plan = rae.plan(readers: [await sam.peer()], shelves: [await sam.peer()])
            plan.ownZones = zones
            let result = await rae.transport.fetch(plan)
            #expect(result.own.state == .unreachable && result.others.map(\.state) == [.unreachable])
            await rae.transport.arrange(plan)
            if let zones { #expect(await rae.transport.prepareShelf(zones) == nil) }
        }
        #expect(await home.cloud.log(of: rae.label).isEmpty)
    }

    @Test func aShelfNotLetIntoYetIsOnlyUnreachableHoweverItIsRefused() async {
        for refusal in [HouseholdCloudError.refused(code: 10), .notFound, .zoneLost(.missing), .zoneLost(.shareEnded)] {
            let home = await CarrierHome { $0.uninvitedJoin = refusal }
            let rae = await home.device("rae-phone", 1), sam = await home.device("sam-phone", 2)
            await sam.read()
            let others = [await sam.peer()]
            for _ in 0 ..< 3 { #expect(await rae.read(shelves: others) { _ in }.of(sam)?.state == .unreachable) }
            // And read as soon as the owner lets this person in.
            await sam.transport.arrange(sam.plan(readers: [HouseholdShelfPeer(member: rae.member, access: await rae.wayIn())]))
            let result = await rae.read(shelves: others) { _ in }
            #expect(result.of(sam)?.state == .readable && result.of(sam)?.isComplete == true)
        }
    }

    @Test(arguments: everyLoss) func aShelfNeverReadIsNeverGone(reason: HouseholdCloudLoss) async {
        let home = await CarrierHome()
        let rae = await home.device("rae-phone", 1), sam = await home.device("sam-phone", 2)
        await rae.read()
        await sam.read()
        await sam.transport.arrange(sam.plan(readers: [await rae.peer()]))
        let others = [await sam.peer()]
        // Joined, and not read: its pages cannot be had.
        await home.cloud.setUnreachable(sam.shelf, true, for: rae.label)
        await rae.read(shelves: others) { _ in }
        await home.cloud.setUnreachable(sam.shelf, false, for: rae.label)
        await home.cloud.forceDeleteZone(sam.shelf, reason: reason)
        for _ in 0 ..< 3 { #expect(await rae.read(shelves: others) { _ in }.of(sam)?.state == .unreachable) }
    }

    @Test func whatMayPassIsUnreachableAndTheNextReadingGoesOn() async throws {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        let others = [await sam.peer()]
        await home.put(1, "late", on: sam)
        let cloud = home.cloud
        let passing: [(String, @Sendable () async -> Void, @Sendable () async -> Void)] = [
            ("network", { await cloud.setOffline(rae.label, true) }, { await cloud.setOffline(rae.label, false) }),
            ("restricted", { await cloud.setRestricted(rae.account, true) }, { await cloud.setRestricted(rae.account, false) }),
            ("unknown", { await cloud.setAccountUnknown(rae.label, true) }, { await cloud.setAccountUnknown(rae.label, false) }),
            ("signed out", { await cloud.signIn(rae.label, as: nil) }, { await cloud.signIn(rae.label, as: rae.account) }),
            ("another account", { await cloud.signIn(rae.label, as: "_acc-other") }, { await cloud.signIn(rae.label, as: rae.account) }),
            ("zone", { await cloud.setUnreachable(sam.shelf, true) }, { await cloud.setUnreachable(sam.shelf, false) }),
            ("paused", { await cloud.pauseNext(1, seconds: 60, from: rae.label) }, { await home.advance(61) }),
        ]
        for (what, begin, end) in passing {
            await begin()
            let during = await rae.read(shelves: others) { _ in }
            #expect(during.of(sam)?.state == .unreachable, "\(what)")
            #expect(during.of(sam)?.changed.isEmpty == true, "\(what)")
            #expect(!during.own.isGone, "\(what)")
            await end()
        }
        let after = await rae.read(shelves: others) { _ in }
        #expect(after.of(sam)?.state == .readable && after.of(sam)?.texts == ["late"])
    }

    @Test(arguments: everyLoss, [true, false])
    func aShelfOnceReadThatWentIsGoneWhateverTheReason(reason: HouseholdCloudLoss, saysOnlyMissing: Bool) async {
        let home = await CarrierHome { $0.readingSaysOnlyMissing = saysOnlyMissing }
        var (rae, sam) = await home.pair()
        let others = [await sam.peer()]
        await home.put(1, "soup", on: sam)
        await rae.read(shelves: others) { _ in }
        await home.cloud.forceDeleteZone(sam.shelf, reason: reason)
        for round in 0 ..< 4 {
            let report = await rae.read(shelves: others) { $0.needsEverything = round == 2 }.of(sam)
            #expect(report?.isGone == true, "round \(round)")
            // Nothing missing is read as a removal.
            #expect(report?.changed.isEmpty == true && report?.removedNames.isEmpty == true && report?.isComplete == false)
            if round == 1 { rae = rae.restarted() }
        }
    }

    @Test(arguments: [true, false]) func aShareThatEndedOrOneTakenOffItIsGone(ended: Bool) async {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        let others = [await sam.peer()]
        if ended { await home.cloud.forceDeleteShare(of: sam.shelf) } else { await home.cloud.forceRemoveParticipant(rae.account, from: sam.shelf) }
        for _ in 0 ..< 3 { #expect(await rae.read(shelves: others) { _ in }.of(sam)?.isGone == true) }
    }

    @Test(arguments: HouseholdFakeRemadeNews.allCases)
    func oneTakenOffAndLetInAgainBetweenTwoReadingsReadsOn(news: HouseholdFakeRemadeNews) async {
        let home = await CarrierHome { $0.remadeZoneNews = news }
        let phone = await home.device("rae-phone", 1), pad = await home.device("rae-pad", 1), sam = await home.device("sam-phone", 2)
        await home.introduce([phone, sam])
        await pad.read()
        let others = [await sam.peer()]
        await home.cloud.forceRemoveParticipant(phone.account, from: sam.shelf)
        await sam.read()
        await home.advance(601)
        await sam.transport.arrange(sam.plan(readers: [await phone.peer()]))
        // The person's other device comes in first.
        #expect(await pad.read(shelves: others) { _ in }.of(sam)?.state == .readable)
        #expect(await phone.read(shelves: others) { _ in }.of(sam)?.state == .readable)
        await home.put(1, "after", on: sam)
        #expect(await phone.read(shelves: others) { _ in }.of(sam)?.texts == ["after"])
    }

    @Test(arguments: HouseholdFakeRemadeNews.allCases, [true, false])
    func aShelfItsOwnerMadeAgainIsReadAgain(news: HouseholdFakeRemadeNews, expires: Bool) async {
        let home = await CarrierHome {
            $0.remadeZoneNews = news
            $0.remadeZoneExpiresPositions = expires
        }
        let phone = await home.device("rae-phone", 1), pad = await home.device("rae-pad", 1), sam = await home.device("sam-phone", 2)
        await home.introduce([phone, sam])
        await pad.read()
        await home.put(1, "old", on: sam)
        await phone.read(shelves: [await sam.peer()]) { _ in }
        await home.cloud.forceDeleteZone(sam.shelf)
        await sam.read()
        await sam.read { $0.recreateOwnShelf = true }
        await sam.transport.arrange(sam.plan(readers: [await phone.peer()]))
        let others = [await sam.peer()]
        await pad.read(shelves: others) { _ in }
        await phone.read(shelves: others) { _ in }
        await home.put(2, "new", on: sam)
        let report = await phone.read(shelves: others) { _ in }.of(sam)
        #expect(report?.state == .readable)
        #expect(report?.numbers.contains(2) == true)
        let whole = await phone.read(shelves: others) { $0.needsEverything = true }.of(sam)
        #expect(whole?.isComplete == true && whole?.numbers == [2] && whole?.namesInEarlierParts.isEmpty == true)
    }

    @Test func aShareEndedAndThePersonLetInAgainByANewLinkComesBack() async {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        let old = await sam.peer()
        await home.put(1, "before", on: sam)
        await rae.read(shelves: [old]) { _ in }
        await home.cloud.forceDeleteShare(of: sam.shelf)
        #expect(await rae.read(shelves: [old]) { _ in }.of(sam)?.isGone == true)
        await home.advance(601)
        await sam.read()
        await sam.transport.arrange(sam.plan(readers: [await rae.peer()]))
        // The old link still leads nowhere.
        #expect(await rae.read(shelves: [old]) { _ in }.of(sam)?.isGone == true)
        await home.put(2, "after", on: sam)
        let new = await sam.peer()
        #expect(new.access != old.access)
        let report = await rae.read(shelves: [new]) { _ in }.of(sam)
        #expect(report?.state == .readable && report?.texts.contains("after") == true)
        #expect(await rae.read(shelves: [new]) { _ in }.of(sam)?.state == .readable)
    }

    @Test func aGoneShelfThatCannotBeAskedForJustNowIsUnreachableThatTimeOnly() async {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        let others = [await sam.peer()]
        await home.cloud.forceDeleteShare(of: sam.shelf)
        #expect(await rae.read(shelves: others) { _ in }.of(sam)?.isGone == true)
        await home.cloud.answer(.unreachable, next: 1, to: .join, from: rae.label)
        #expect(await rae.read(shelves: others) { _ in }.of(sam)?.state == .unreachable)
        #expect(await rae.read(shelves: others) { _ in }.of(sam)?.isGone == true)
    }

    @Test func aWayInThatIsNotOneIsUnreachableAndNothingIsAsked() async throws {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        let good = try #require(await sam.wayIn())
        let own = try #require(await rae.wayIn())
        let shelves = [nil, Data(), Data([9]), good.dropLast(), Data([2]) + good.dropFirst(), own].enumerated().map {
            HouseholdShelfPeer(member: CarrierHome.member(20 + $0.offset), access: $0.element)
        }
        await home.cloud.clearLog()
        let result = await rae.read(rae.plan(shelves: shelves))
        #expect(result.others.count == shelves.count && result.others.allSatisfy { $0.state == .unreachable })
        #expect(await home.cloud.count(.join, from: rae.label) == 0)
    }

    @Test func aLinkThatLeadsElsewhereIsNotJoined() async throws {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        let kit = await home.device("kit-phone", 3)
        await kit.read()
        await kit.transport.arrange(kit.plan(readers: [await rae.peer()]))
        let link = try #require(await home.cloud.share(of: kit.shelf)?.link)
        // A way in that names Sam's shelf and Kit's link.
        let mixed = HouseholdCloudWayIn(owner: sam.account, zone: "hh-" + String(repeating: "7", count: 32), link: link)?.bytes
        let result = await rae.read(rae.plan(shelves: [HouseholdShelfPeer(member: CarrierHome.member(30), access: mixed)]))
        #expect(result.others.map(\.state) == [.unreachable])
        #expect(await home.cloud.sharedZones(of: rae.account) == [sam.shelf])
    }

    @Test func onlyWhatChangedIsReadAgain() async {
        let home = await CarrierHome()
        let rae = await home.device("rae-phone", 1), sam = await home.device("sam-phone", 2), kit = await home.device("kit-phone", 3)
        await home.introduce([rae, sam, kit])
        let others = [await sam.peer(), await kit.peer()]
        await rae.read(shelves: others) { _ in }
        await home.put(1, "kit's", on: kit)
        await home.cloud.clearLog()
        let result = await rae.read(shelves: others) { _ in }
        #expect(result.of(sam)?.state == .readable && result.of(sam)?.isComplete == false)
        #expect(result.of(kit)?.texts == ["kit's"])
        let pages = await home.cloud.log(of: rae.label).filter { $0.call == .page }.map(\.zone)
        #expect(pages == [rae.shelf, kit.shelf])
        #expect(await home.cloud.count(.join, from: rae.label) == 0)
    }

    @Test func aListOfSharedShelvesTooOldToFollowStillFindsTheLossAndTheRest() async {
        let home = await CarrierHome()
        let rae = await home.device("rae-phone", 1), sam = await home.device("sam-phone", 2), kit = await home.device("kit-phone", 3)
        await home.introduce([rae, sam, kit])
        let others = [await sam.peer(), await kit.peer()]
        await home.cloud.forceDeleteZone(sam.shelf)
        await home.put(1, "kit's", on: kit)
        await home.cloud.expireSharedPositions(of: rae.account)
        let result = await rae.read(shelves: others) { _ in }
        #expect(result.of(sam)?.isGone == true)
        #expect(result.of(kit)?.texts == ["kit's"])
    }

    @Test func oldLossesToldFromTheStartAreNotNews() async {
        let home = await CarrierHome { $0.firstChangesTellOldLosses = true }
        let (rae, sam) = await home.pair()
        await home.cloud.forceRemoveParticipant(rae.account, from: sam.shelf)
        await sam.read()
        await home.advance(601)
        await sam.transport.arrange(sam.plan(readers: [await rae.peer()]))
        let others = [await sam.peer()]
        await rae.read(shelves: others) { _ in }
        // This device forgot everything. What it is told first includes a loss that has been made good.
        _ = await rae.transport.wipe()
        #expect(await rae.read(shelves: others) { _ in }.of(sam)?.state == .readable)
    }

    @Test func aMovedShelfIsJoinedAndReadFromItsStart() async throws {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        await home.put(1, "old", on: sam)
        await rae.read(shelves: [await sam.peer()]) { _ in }
        let next = HouseholdCloudZone(name: CarrierHome.zones(2, moved: 1).movedShelves[0], owner: sam.account)
        let database = await home.cloud.database(sam.label, account: sam.account)
        try await database.makeOwnZone(next.name)
        _ = try await database.save([HouseholdCloudSave(name: CarrierHome.name(1), payload: Data("old".utf8))], removing: [], in: next.name, parent: nil)
        let share = try await database.makeShare(on: next.name, shape: .wholeZone, openToLink: true)
        let way = HouseholdCloudWayIn(owner: sam.account, zone: next.name, link: share.link)?.bytes
        let report = await rae.read(shelves: [HouseholdShelfPeer(member: sam.member, access: way)]) { _ in }.of(sam)
        #expect(report?.state == .readable && report?.isComplete == true && report?.numbers == [1])
    }
}

// MARK: - Sharing again

@Suite struct HouseholdCloudSharingAgainTests {
    /// Rae's other device deleted everything: her shelf is gone and so is every way into the others', and
    /// this device has been told.
    private func wiped(_ home: CarrierHome) async -> (phone: CarrierDevice, sam: CarrierDevice, kit: CarrierDevice) {
        let phone = await home.device("rae-phone", 1), sam = await home.device("sam-phone", 2), kit = await home.device("kit-phone", 3)
        await home.introduce([phone, sam, kit])
        for other in [sam, kit] { await home.cloud.forceRemoveParticipant(phone.account, from: other.shelf) }
        await home.cloud.forceDeleteZone(phone.shelf)
        let told = await phone.read(phone.plan(shelves: await peers(sam, kit)))
        #expect(told.own.isGone && told.others.allSatisfy(\.isGone))
        return (phone, sam, kit)
    }

    private func peers(_ devices: CarrierDevice...) async -> [HouseholdShelfPeer] {
        var out: [HouseholdShelfPeer] = []
        for device in devices { out.append(await device.peer()) }
        return out
    }

    @Test func untilThenTheyAreGoneAndAfterwardsUnreachableFor30Days() async {
        let home = await CarrierHome()
        let (phone, sam, kit) = await wiped(home)
        let others = await peers(sam, kit)
        #expect(await phone.read(shelves: others) { _ in }.others.allSatisfy(\.isGone))
        let again = await phone.read(shelves: others) { $0.recreateOwnShelf = true }
        #expect(again.own.state == .readable)
        #expect(again.others.allSatisfy { $0.state == .unreachable })
        await home.advance(afterGrace - 1)
        #expect(await phone.read(shelves: others) { _ in }.others.allSatisfy { $0.state == .unreachable })
        await home.advance(1)
        #expect(await phone.read(shelves: others) { _ in }.others.allSatisfy(\.isGone))
    }

    @Test func itHoldsAcrossARestart() async {
        let home = await CarrierHome()
        let (phone, sam, kit) = await wiped(home)
        let others = await peers(sam, kit)
        await phone.read(shelves: others) { $0.recreateOwnShelf = true }
        let next = phone.restarted()
        #expect(await next.read(shelves: others) { _ in }.others.allSatisfy { $0.state == .unreachable })
        await home.advance(afterGrace)
        #expect(await next.restarted().read(shelves: others) { _ in }.others.allSatisfy(\.isGone))
    }

    @Test func itHoldsWhenWhatWasReadWasNotWrittenDown() async {
        let home = await CarrierHome()
        let (phone, sam, kit) = await wiped(home)
        let others = await peers(sam, kit)
        var plan = phone.plan(shelves: others)
        plan.recreateOwnShelf = true
        #expect(await phone.transport.fetch(plan).others.allSatisfy { $0.state == .unreachable })
        // Stopped. The core still asks for the shelf to be made, as it did not take in that it was.
        let next = phone.restarted()
        #expect(await next.read(plan).others.allSatisfy { $0.state == .unreachable })
        #expect(await next.read(shelves: others) { _ in }.others.allSatisfy { $0.state == .unreachable })
    }

    @Test func itHoldsWhenTheProcessEndedBeforeTheReadingWasSettled() async {
        let home = await CarrierHome()
        let (phone, sam, kit) = await wiped(home)
        let others = await peers(sam, kit)
        var plan = phone.plan(shelves: others)
        plan.recreateOwnShelf = true
        _ = await phone.transport.fetch(plan)
        // The core wrote it down and asks no more; the carrier was not told any more.
        #expect(await phone.restarted().read(shelves: others) { _ in }.others.allSatisfy { $0.state == .unreachable })
    }

    @Test func oneThatLetsThePersonInAgainAnswersAndTheRestGoOnWaiting() async {
        let home = await CarrierHome()
        let (phone, sam, kit) = await wiped(home)
        let others = await peers(sam, kit)
        await phone.read(shelves: others) { $0.recreateOwnShelf = true }
        await sam.read()
        await home.advance(601)
        await sam.transport.arrange(sam.plan(readers: await peers(phone)))
        let back = await phone.read(shelves: others) { _ in }
        #expect(back.of(sam)?.state == .readable)
        #expect(back.of(kit)?.state == .unreachable)
        // Its grace is over: what happens to it now is told as it is.
        await home.cloud.forceDeleteZone(sam.shelf)
        let later = await phone.read(shelves: others) { _ in }
        #expect(later.of(sam)?.isGone == true)
        #expect(later.of(kit)?.state == .unreachable)
    }

    @Test func oneThatICloudSaysIsNoMoreFromThenOnIsGoneAtOnce() async {
        let home = await CarrierHome()
        let (phone, sam, kit) = await wiped(home)
        let pad = await home.device("rae-pad", 1)
        let others = await peers(sam, kit)
        await phone.read(shelves: others) { $0.recreateOwnShelf = true }
        await sam.read()
        await home.advance(601)
        await sam.transport.arrange(sam.plan(readers: await peers(phone)))
        // Let in again, and come in on the other device; before this one looked, Sam's shelf went.
        await pad.read(shelves: others) { _ in }
        await home.cloud.forceDeleteZone(sam.shelf, reason: .purged)
        let report = await phone.read(shelves: others) { _ in }
        #expect(report.of(sam)?.isGone == true)
        #expect(report.of(kit)?.state == .unreachable)
    }

    @Test func aGraceThatEndedIsNotBegunAgainWhileTheShelfWaitsToBeMade() async {
        let home = await CarrierHome()
        let (phone, sam, kit) = await wiped(home)
        let others = await peers(sam, kit)
        // Sharing again is asked for and cannot be done: the person's iCloud is full.
        await home.cloud.setFull(phone.account, true)
        await phone.read(shelves: others) { $0.recreateOwnShelf = true }
        await sam.read()
        await home.advance(601)
        await sam.transport.arrange(sam.plan(readers: [HouseholdShelfPeer(member: phone.member, access: HouseholdCloudWayIn(
            owner: phone.account, zone: phone.zones.shelf, link: "https://www.icloud.com/share/0old")?.bytes)]))
        #expect(await phone.read(shelves: others) { $0.recreateOwnShelf = true }.of(sam)?.state == .readable)
        await home.cloud.forceDeleteZone(sam.shelf)
        for _ in 0 ..< 3 { #expect(await phone.read(shelves: others) { $0.recreateOwnShelf = true }.of(sam)?.isGone == true) }
    }

    @Test func sharingAgainASecondTimeWaitsForThemAnew() async {
        let home = await CarrierHome()
        let (phone, sam, kit) = await wiped(home)
        let others = await peers(sam, kit)
        await phone.read(shelves: others) { $0.recreateOwnShelf = true }
        await home.advance(2 * afterGrace)
        #expect(await phone.read(shelves: others) { _ in }.others.allSatisfy(\.isGone))
        await home.cloud.forceDeleteZone(phone.shelf)
        #expect(await phone.read(shelves: others) { _ in }.own.isGone)
        #expect(await phone.read(shelves: others) { $0.recreateOwnShelf = true }.others.allSatisfy { $0.state == .unreachable })
        await home.advance(afterGrace - 1)
        #expect(await phone.read(shelves: others) { _ in }.others.allSatisfy { $0.state == .unreachable })
        await home.advance(1)
        #expect(await phone.read(shelves: others) { _ in }.others.allSatisfy(\.isGone))
    }

    @Test func thoseStillReadableAreReadOn() async {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        let others = [await sam.peer()]
        // Only Rae's own data went (Delete Data in Settings): she is still on Sam's share.
        await home.cloud.purge(rae.account)
        #expect(await rae.read(shelves: others) { _ in }.own.isGone)
        await home.put(1, "soup", on: sam)
        let result = await rae.read(shelves: others) { $0.recreateOwnShelf = true }
        #expect(result.own.state == .readable && result.of(sam)?.texts == ["soup"])
        await home.cloud.forceDeleteZone(sam.shelf)
        #expect(await rae.read(shelves: others) { _ in }.of(sam)?.isGone == true)
    }
}

// MARK: - Long readings

@Suite struct HouseholdCloudPartsTests {
    /// A payload as large as a record may carry, and 40 to a page: ten megabytes.
    private static let big = Data(repeating: 7, count: HouseholdCloudLimits.maxPayloadBytes)

    /// A home whose pages are small, with people who read each other.
    private func home(pageSize: Int = 20, _ people: Int = 2) async -> (home: CarrierHome, people: [CarrierDevice]) {
        let home = await CarrierHome { $0.pageSize = pageSize }
        var out: [CarrierDevice] = []
        for number in 1 ... people { out.append(await home.device("phone-\(number)", number)) }
        await home.introduce(out)
        return (home, out)
    }

    private func fill(_ numbers: ClosedRange<Int>, _ payload: Data = big, on device: CarrierDevice) async {
        for number in numbers { await device.cloud.plant(CarrierHome.name(number), payload: payload, in: device.shelf) }
    }

    /// Reads, written down each time, until nothing more is coming.
    private func follow(_ device: CarrierDevice, _ plan: HouseholdTransportPlan, limit: Int = 20) async -> [HouseholdFetchResult] {
        var out: [HouseholdFetchResult] = []
        for _ in 0 ..< limit {
            let result = await device.read(plan)
            out.append(result)
            if !result.own.moreComing, result.others.allSatisfy({ !$0.moreComing }) { break }
        }
        return out
    }

    @Test func smallPagesMakeOneReading() async {
        let (_, people) = await home(pageSize: 3)
        let (rae, sam) = (people[0], people[1])
        await fill(1 ... 50, Data([1]), on: sam)
        await fill(1 ... 50, Data([1]), on: rae)
        let result = await rae.read(shelves: [await sam.peer()]) { $0.needsEverything = true }
        for report in [result.own, result.of(sam)] {
            #expect(report?.isComplete == true && report?.moreComing == false)
            #expect(report.map { Set($0.numbers) } == Set(1 ... 50))
            #expect(report?.namesInEarlierParts.isEmpty == true)
        }
    }

    @Test func aLongListComesInPartsAndIsWholeOnlyAtItsEnd() async {
        let (_, people) = await home()
        let (rae, sam) = (people[0], people[1])
        await fill(1 ... 200, on: sam)
        let others = [await sam.peer()]
        var plan = rae.plan(shelves: others)
        plan.needsEverything = true
        let reports = await follow(rae, plan).compactMap { $0.of(sam) }
        #expect(reports.count == 3)
        #expect(reports.dropLast().allSatisfy { $0.moreComing && !$0.isComplete && $0.namesInEarlierParts.isEmpty })
        #expect(reports.last?.isComplete == true && reports.last?.moreComing == false)
        // Every record once, and together with the last part's the earlier names are everything.
        let all = reports.flatMap(\.numbers)
        #expect(all.count == 200 && Set(all) == Set(1 ... 200))
        let last = Set(reports.last?.numbers ?? [])
        #expect(!last.isEmpty)
        #expect(Set(reports.last?.earlierNumbers ?? []) == Set(1 ... 200).subtracting(last))
        // Photos count too: nothing handed over in one part is larger than it may be by more than a page.
        #expect(reports.allSatisfy { $0.changed.map(\.payload.count).reduce(0, +) < HouseholdCloudLimits.maxBytesPerReading + 20 * Self.big.count })
    }

    @Test func thePersonsOwnLongShelfComesInPartsToo() async {
        let (_, people) = await home()
        let rae = people[0]
        await fill(1 ... 100, on: rae)
        var plan = rae.plan()
        plan.needsOwnShelfWhole = true
        let reports = await follow(rae, plan).map(\.own)
        #expect(reports.count == 2)
        #expect(reports.first?.moreComing == true && reports.first?.isComplete == false)
        #expect(reports.last?.isComplete == true)
        #expect(Set(reports.flatMap(\.numbers)) == Set(1 ... 100))
        #expect(Set(reports.last.map { $0.numbers + $0.earlierNumbers } ?? []) == Set(1 ... 100))
    }

    @Test func aLongListOfNewsComesInPartsAndIsNeverCalledWhole() async {
        let (_, people) = await home()
        let (rae, sam) = (people[0], people[1])
        await rae.read(shelves: [await sam.peer()]) { _ in }
        await fill(1 ... 100, on: sam)
        let reports = await follow(rae, rae.plan(shelves: [await sam.peer()])).compactMap { $0.of(sam) }
        #expect(reports.map(\.moreComing) == [true, false])
        #expect(reports.allSatisfy { !$0.isComplete && $0.namesInEarlierParts.isEmpty })
        #expect(Set(reports.flatMap(\.numbers)) == Set(1 ... 100) && reports.flatMap(\.numbers).count == 100)
    }

    @Test func aNameTakenOffBetweenTwoPartsIsNotAmongTheEarlierNames() async {
        let (home, people) = await home()
        let (rae, sam) = (people[0], people[1])
        await fill(1 ... 100, on: sam)
        var plan = rae.plan(shelves: [await sam.peer()])
        plan.needsEverything = true
        let first = await rae.read(plan).of(sam)
        #expect(first?.numbers.contains(1) == true && first?.moreComing == true)
        await home.takeOff(1, from: sam)
        let last = await rae.read(plan).of(sam)
        #expect(last?.isComplete == true)
        #expect(last?.removedNumbers == [1])
        #expect(Set((last?.numbers ?? []) + (last?.earlierNumbers ?? [])) == Set(2 ... 100))
    }

    @Test func aNameTakenOffAndPutBackInsideOneReadingIsThere() async {
        let (home, people) = await home(pageSize: 1)
        let (rae, sam) = (people[0], people[1])
        await fill(1 ... 3, Data([1]), on: sam)
        await rae.read(shelves: [await sam.peer()]) { _ in }
        // While the first page is being asked for, the record goes; it is back before the last one.
        await home.cloud.plant(CarrierHome.name(9), payload: Data([9]), in: sam.shelf)
        await home.takeOff(2, from: sam)
        await home.cloud.plant(CarrierHome.name(8), payload: Data([8]), in: sam.shelf)
        let cloud = home.cloud, shelf = sam.shelf
        await cloud.before(.page, on: rae.label) {}
        await cloud.before(.page, on: rae.label) {}
        await cloud.before(.page, on: rae.label) {}
        await cloud.before(.page, on: rae.label) { await cloud.plant(CarrierHome.name(2), payload: Data([2]), in: shelf) }
        let report = await rae.read(shelves: [await sam.peer()]) { _ in }.of(sam)
        #expect(Set(report?.numbers ?? []) == [2, 8, 9])
        #expect(report?.removedNames.isEmpty == true)
    }

    @Test func aNamePutOnAndTakenOffInsideOneReadingIsNotThere() async {
        let (home, people) = await home(pageSize: 1)
        let (rae, sam) = (people[0], people[1])
        await rae.read(shelves: [await sam.peer()]) { _ in }
        await fill(1 ... 3, Data([1]), on: sam)
        let cloud = home.cloud
        let taker = home
        // Own page, then Sam's first two; then the first one goes.
        await cloud.before(.page, on: rae.label) {}
        await cloud.before(.page, on: rae.label) {}
        await cloud.before(.page, on: rae.label) {}
        await cloud.before(.page, on: rae.label) { await taker.takeOff(1, from: sam) }
        let report = await rae.read(shelves: [await sam.peer()]) { $0.needsEverything = false }.of(sam)
        #expect(Set(report?.numbers ?? []) == [2, 3])
        #expect(report?.removedNumbers == [1])
    }

    @Test func aWholeReadingIsNotBegunAgainForAShelfThatFinished() async {
        let (home, people) = await home(3)
        let (rae, sam, kit) = (people[0], people[1], people[2])
        await fill(1 ... 130, on: sam)
        await fill(1 ... 30, Data([1]), on: kit)
        var plan = rae.plan(shelves: [await sam.peer(), await kit.peer()])
        plan.needsEverything = true
        let results = await follow(rae, plan)
        #expect(results.count >= 2)
        #expect(results.map { $0.of(kit)?.isComplete } == results.map { _ in true })
        #expect(Set(results[0].of(kit)?.numbers ?? []) == Set(1 ... 30))
        for later in results.dropFirst() {
            #expect(later.of(kit)?.changed.isEmpty == true)
            #expect(Set(later.of(kit)?.earlierNumbers ?? []) == Set(1 ... 30))
        }
        #expect(results.last?.of(sam)?.isComplete == true)
        _ = home
    }

    @Test func aShelfThatFinishedStillBringsWhatCameSince() async {
        let (home, people) = await home(3)
        let (rae, sam, kit) = (people[0], people[1], people[2])
        await fill(1 ... 130, on: sam)
        await fill(1 ... 5, Data([1]), on: kit)
        var plan = rae.plan(shelves: [await sam.peer(), await kit.peer()])
        plan.needsEverything = true
        await rae.read(plan)
        await home.put(6, "new", on: kit)
        await home.takeOff(2, from: kit)
        let report = await rae.read(plan).of(kit)
        #expect(report?.numbers == [6] && report?.removedNumbers == [2])
        #expect(report?.isComplete == true)
        #expect(Set(report?.earlierNumbers ?? []) == [1, 3, 4, 5])
    }

    @Test func everythingAskedForTwiceInARowIsHandedOverTwice() async {
        let (_, people) = await home()
        let (rae, sam) = (people[0], people[1])
        await fill(1 ... 10, Data([1]), on: sam)
        await fill(1 ... 5, Data([1]), on: rae)
        for _ in 0 ..< 3 {
            let result = await rae.read(shelves: [await sam.peer()]) { $0.needsEverything = true }
            #expect(Set(result.of(sam)?.numbers ?? []) == Set(1 ... 10) && result.of(sam)?.isComplete == true)
            #expect(Set(result.own.numbers) == Set(1 ... 5) && result.own.isComplete)
        }
    }

    @Test func everythingAskedForAgainIsHandedOverAgainAfterAReadingInParts() async {
        let (_, people) = await home()
        let (rae, sam) = (people[0], people[1])
        await fill(1 ... 100, on: sam)
        var plan = rae.plan(shelves: [await sam.peer()])
        plan.needsEverything = true
        for _ in 0 ..< 2 {
            let reports = await follow(rae, plan).compactMap { $0.of(sam) }
            #expect(reports.flatMap(\.numbers).count == 100)
            #expect(reports.last?.isComplete == true)
        }
    }

    @Test func whileTheOwnShelfIsGoneEverythingIsAskedForAtEveryRefreshAndNotDownloadedAtEachOne() async {
        let (home, people) = await home()
        let (rae, sam) = (people[0], people[1])
        await fill(1 ... 10, Data([1]), on: sam)
        await home.cloud.forceDeleteZone(rae.shelf)
        let others = [await sam.peer()]
        for round in 0 ..< 3 {
            let report = await rae.read(shelves: others) { $0.needsEverything = true }.of(sam)
            #expect(report?.isComplete == true)
            #expect(report?.changed.count == (round == 0 ? 10 : 0))
            #expect(Set((report?.numbers ?? []) + (report?.earlierNumbers ?? [])) == Set(1 ... 10))
        }
        // Nothing more is asked for, and then everything again.
        await rae.read(shelves: others) { _ in }
        #expect(await rae.read(shelves: others) { $0.needsEverything = true }.of(sam)?.changed.count == 10)
    }

    @Test func onlyTheOwnShelfIsReadWholeWhenOnlyThatIsAskedFor() async {
        let (_, people) = await home()
        let (rae, sam) = (people[0], people[1])
        await fill(1 ... 4, Data([1]), on: rae)
        await fill(1 ... 4, Data([1]), on: sam)
        await rae.read(shelves: [await sam.peer()]) { _ in }
        for _ in 0 ..< 2 {
            let result = await rae.read(shelves: [await sam.peer()]) { $0.needsOwnShelfWhole = true }
            #expect(result.own.isComplete && result.own.numbers.count == 4)
            #expect(result.of(sam)?.isComplete == false && result.of(sam)?.changed.isEmpty == true)
        }
    }

    @Test func whatWasNotWrittenDownIsHandedOverAgain() async {
        let (home, people) = await home()
        var rae = people[0]
        let sam = people[1]
        let others = [await sam.peer()]
        await rae.read(shelves: others) { _ in }
        await home.put(1, "sam's", on: sam)
        await home.put(2, "rae's", on: rae)
        for round in 0 ..< 4 {
            let result = await rae.transport.fetch(rae.plan(shelves: others))
            #expect(result.of(sam)?.texts == ["sam's"], "round \(round)")
            #expect(result.own.texts == ["rae's"], "round \(round)")
            if round == 1 { rae = rae.restarted() }
        }
        await rae.transport.settle()
        let after = await rae.restarted().read(shelves: others) { _ in }
        #expect(after.of(sam)?.changed.isEmpty == true && after.own.changed.isEmpty)
    }

    @Test func aPartNotWrittenDownIsHandedOverAgain() async {
        let (_, people) = await home()
        let (rae, sam) = (people[0], people[1])
        await fill(1 ... 100, on: sam)
        var plan = rae.plan(shelves: [await sam.peer()])
        plan.needsEverything = true
        let lost = await rae.transport.fetch(plan).of(sam)
        let reports = await follow(rae, plan).compactMap { $0.of(sam) }
        #expect(reports.first?.numbers == lost?.numbers)
        #expect(Set(reports.flatMap(\.numbers)) == Set(1 ... 100))
        #expect(Set((reports.last?.numbers ?? []) + (reports.last?.earlierNumbers ?? [])) == Set(1 ... 100))
    }

    @Test func aRestartInTheMiddleOfAWholeReadingBeginsItAgain() async {
        let (_, people) = await home()
        let (rae, sam) = (people[0], people[1])
        await fill(1 ... 100, on: sam)
        var plan = rae.plan(shelves: [await sam.peer()])
        plan.needsEverything = true
        let first = await rae.read(plan).of(sam)
        #expect(first?.moreComing == true)
        let reports = await follow(rae.restarted(), plan).compactMap { $0.of(sam) }
        #expect(Set(reports.flatMap(\.numbers)) == Set(1 ... 100))
        #expect(reports.last?.isComplete == true)
        #expect(Set((reports.last?.numbers ?? []) + (reports.last?.earlierNumbers ?? [])) == Set(1 ... 100))
    }

    @Test func aRestartInTheMiddleOfAWholeReadingNobodyAsksForAgainStillBringsTheRest() async {
        let (_, people) = await home()
        let (rae, sam) = (people[0], people[1])
        await fill(1 ... 100, on: sam)
        let others = [await sam.peer()]
        let first = await rae.read(shelves: others) { $0.needsEverything = true }.of(sam)
        let reports = await follow(rae.restarted(), rae.plan(shelves: others)).compactMap { $0.of(sam) }
        // Never called whole unless it is: the names this process did not hear are not known.
        for report in reports where report.isComplete {
            #expect(Set(report.numbers + report.earlierNumbers) == Set(1 ... 100))
        }
        #expect(Set((first?.numbers ?? []) + reports.flatMap(\.numbers)) == Set(1 ... 100))
    }

    @Test func positionsThatCouldNotBeKeptAreReadAgainByTheNextProcess() async {
        let (home, people) = await home()
        let (rae, sam) = (people[0], people[1])
        let others = [await sam.peer()]
        await rae.read(shelves: others) { _ in }
        await home.put(1, "soup", on: sam)
        rae.files.setRefusesToSave(true)
        #expect(await rae.read(shelves: others) { _ in }.of(sam)?.texts == ["soup"])
        // This process has handed it over and goes on.
        #expect(await rae.read(shelves: others) { _ in }.of(sam)?.changed.isEmpty == true)
        rae.files.setRefusesToSave(false)
        #expect(await rae.restarted().read(shelves: others) { _ in }.of(sam)?.texts == ["soup"])
        // And the next one written holds everything.
        await rae.read(shelves: others) { _ in }
        #expect(await rae.restarted().read(shelves: others) { _ in }.of(sam)?.changed.isEmpty == true)
    }

    @Test func aPositionTooOldIsReadWholeFromTheStart() async {
        let (home, people) = await home()
        let (rae, sam) = (people[0], people[1])
        await fill(1 ... 3, Data([1]), on: sam)
        await fill(1 ... 2, Data([1]), on: rae)
        let others = [await sam.peer()]
        await rae.read(shelves: others) { _ in }
        await home.takeOff(3, from: sam)
        await home.put(4, "new", on: sam)
        for zone in [sam.shelf, rae.shelf] { await home.cloud.expirePositions(of: zone) }
        let result = await rae.read(shelves: others) { _ in }
        #expect(result.of(sam)?.isComplete == true && Set(result.of(sam)?.numbers ?? []) == [1, 2, 4])
        #expect(result.own.state == .readable && result.own.isComplete && Set(result.own.numbers) == [1, 2])
    }

    @Test func aReadingThatStopsPartOfTheWayHandsOverNothingOfItAndIsReadAgain() async {
        let (home, people) = await home(pageSize: 2)
        let (rae, sam) = (people[0], people[1])
        let others = [await sam.peer()]
        await rae.read(shelves: others) { _ in }
        await fill(1 ... 9, Data([1]), on: sam)
        let cloud = home.cloud, shelf = sam.shelf
        for _ in 0 ..< 3 { await cloud.before(.page, on: rae.label) {} }
        await cloud.before(.page, on: rae.label) { await cloud.setUnreachable(shelf, true) }
        let stopped = await rae.read(shelves: others) { _ in }.of(sam)
        #expect(stopped?.state == .unreachable && stopped?.changed.isEmpty == true)
        await cloud.setUnreachable(shelf, false)
        let report = await rae.read(shelves: others) { _ in }.of(sam)
        #expect(Set(report?.numbers ?? []) == Set(1 ... 9))
    }

    @Test(arguments: [true, false]) func recordsDeliveredTwiceOrAnOlderOneLateLoseNothing(twice: Bool) async {
        let home = await CarrierHome {
            $0.pageSize = 4
            $0.deliversTwice = twice
            $0.deliversOldVersionsLate = !twice
        }
        let (rae, sam) = await home.pair()
        let others = [await sam.peer()]
        for number in 1 ... 10 { await home.put(number, "old", on: sam) }
        for number in 1 ... 10 { await home.put(number, "new", on: sam) }
        let report = await rae.read(shelves: others) { $0.needsEverything = true }.of(sam)
        #expect(report?.isComplete == true && Set(report?.numbers ?? []) == Set(1 ... 10))
        #expect(report?.texts.filter { $0 == "new" }.count == (twice ? 20 : 10))
        #expect(report?.namesInEarlierParts.isEmpty == true)
        #expect(await rae.read(shelves: others) { _ in }.of(sam)?.changed.isEmpty == true)
    }

    @Test func aPayloadTooLargeOrEmptyIsNamedAndNotHandedOver() async {
        let (home, people) = await home()
        let (rae, sam) = (people[0], people[1])
        for device in [rae, sam] {
            await home.cloud.plant(CarrierHome.name(1), payload: Self.big, in: device.shelf)
            await home.cloud.plant(CarrierHome.name(2), payload: Self.big + [1], in: device.shelf)
            await home.cloud.plant(CarrierHome.name(3), payload: Data(), in: device.shelf)
        }
        let others = [await sam.peer()]
        let news = await rae.read(shelves: others) { _ in }
        #expect(news.own.numbers == [1] && news.of(sam)?.numbers == [1])
        #expect(news.own.removedNames.isEmpty && news.of(sam)?.removedNames.isEmpty == true)
        let whole = await rae.read(shelves: others) { $0.needsEverything = true }
        for report in [whole.own, whole.of(sam)] {
            #expect(report?.numbers == [1] && report?.isComplete == true)
            #expect(report?.earlierNumbers == [2, 3])
        }
    }

    @Test func noMoreThan5000RecordsOfAShelfAreReadInOneWholeReading() async {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        for number in 1 ... 5_010 { await home.cloud.plant(CarrierHome.name(number), payload: Data([1]), in: sam.shelf) }
        let report = await rae.read(shelves: [await sam.peer()]) { $0.needsEverything = true }.of(sam)
        #expect(report?.isComplete == true)
        #expect(report?.changed.count == 5_000)
        #expect(report.map { Set($0.numbers + $0.earlierNumbers).count } == 5_000)
    }

    @Test func oneReadingHandsOverNoMoreThanItMayOverAllShelvesTogether() async {
        let (_, people) = await home(pageSize: 4, 6)
        let rae = people[0]
        var others: [HouseholdShelfPeer] = []
        for person in people.dropFirst() { others.append(await person.peer()) }
        await rae.read(shelves: others) { _ in }
        await fill(1 ... 40, on: people[1])
        for person in people[2 ... 5] { await fill(1 ... 100, on: person) }
        var handed = 0
        var counts: [Int] = []
        for result in await follow(rae, rae.plan(shelves: others)) {
            let bytes = result.others.flatMap(\.changed).map(\.payload.count).reduce(0, +)
            #expect(bytes <= HouseholdCloudTransport.maxBytesPerFetch + 4 * Self.big.count)
            handed += bytes
            counts.append(result.others.filter(\.moreComing).count)
        }
        #expect(handed == 440 * Self.big.count)
        #expect(counts.last == 0 && counts.count > 1)
    }

    @Test func someoneWhoKeepsWritingDoesNotHoldUpArrangingForEver() async {
        let (_, people) = await home(pageSize: 35)
        let (rae, sam) = (people[0], people[1])
        let others = [await sam.peer()]
        await rae.read(shelves: others) { _ in }
        var stopped: Int?
        for round in 0 ..< 70 where stopped == nil {
            await fill(1 ... 71, on: sam)
            let report = await rae.read(shelves: others) { _ in }.of(sam)
            #expect(report?.state == .readable && report?.isComplete == false)
            if report?.moreComing == false { stopped = round }
        }
        #expect((HouseholdCloudTransport.maxPartialReadings ..< 70).contains(stopped ?? -1))
    }

    @Test func threeWhoKeepWritingDoNotHoldUpArrangingByAShelfThatIsNeverReached() async {
        let (_, people) = await home(pageSize: 35, 5)
        let rae = people[0], kit = people[4]
        var others: [HouseholdShelfPeer] = []
        for person in people.dropFirst() { others.append(await person.peer()) }
        await rae.read(shelves: others) { _ in }
        await kit.cloud.plant(CarrierHome.name(900), payload: Data("kit's".utf8), in: kit.shelf)
        var stopped: Int?
        var reached = false
        for round in 0 ..< 72 where stopped == nil {
            for person in people[1 ... 3] { await fill(1 ... 71, on: person) }
            let result = await rae.read(shelves: others) { _ in }
            if result.of(kit)?.texts == ["kit's"] { reached = true }
            if result.others.allSatisfy({ !$0.moreComing }) { stopped = round }
        }
        #expect(stopped != nil)
        #expect(reached)
    }
}
