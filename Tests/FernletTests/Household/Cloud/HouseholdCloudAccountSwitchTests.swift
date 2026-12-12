// HouseholdCloudAccountSwitchTests.swift
// The wrong account, and being stopped. A device signed in to somebody else's account writes nothing
// there, reads nothing and announces nothing; a decoy session, a pause or a wipe stops the carrier between
// any two requests, and it goes on afterwards as if nothing had been.

@testable import CloudKitSync
import FernletDomainModel
import Foundation
import Testing

private let otherAccount = "_acc-other"

// MARK: - Another account

@Suite struct HouseholdCloudAccountSwitchTests {
    /// Rae and Sam, whose devices have tags as real ones do, with some rows up.
    private func pair(_ settings: HouseholdCloudSettings = HouseholdCloudSettings()) async -> (home: CarrierHome, rae: CarrierDevice, sam: CarrierDevice) {
        let home = await CarrierHome(settings)
        let rae = await home.device("rae-phone", 1), sam = await home.device("sam-phone", 2)
        rae.tag.set("tag-rae")
        sam.tag.set("tag-sam")
        await home.introduce([rae, sam])
        _ = await rae.transport.save([CarrierHome.record(1, "soup")], removing: [])
        await rae.read(shelves: [await sam.peer()]) { _ in }
        await home.cloud.clearLog()
        return (home, rae, sam)
    }

    /// Signs the device in to another account, as iOS does: the tag changes with it.
    private func change(_ device: CarrierDevice) -> @Sendable () async -> Void {
        {
            await device.cloud.signIn(device.label, as: otherAccount)
            device.tag.set("tag-other")
        }
    }

    private func changeBack(_ device: CarrierDevice) async {
        await device.cloud.signIn(device.label, as: device.account)
        device.tag.set("tag-rae")
    }

    /// Everything a device can be asked, under whatever account is signed in.
    private func tryEverything(_ device: CarrierDevice, _ others: [HouseholdShelfPeer]) async {
        for change in [{ (_: inout HouseholdTransportPlan) in }, { $0.recreateOwnShelf = true }, { $0.needsEverything = true }, { $0.deleteOwnShelf = true }] {
            let result = await device.read(shelves: others, change)
            #expect(result.own.state == .unreachable && result.own.changed.isEmpty)
            #expect(result.others.map(\.state) == others.map { _ in .unreachable })
            #expect(result.ownAccess == nil)
        }
        await device.transport.arrange(device.plan(readers: []))
        let outcome = await device.transport.save([CarrierHome.record(9, "x")], removing: [CarrierHome.name(1)])
        #expect(outcome == HouseholdSaveOutcome(failure: .unreachable))
        #expect(await device.transport.prepareShelf(device.zones) == nil)
        let plan = HouseholdDrawerPlan(ownZones: device.zones, mayMakeAgain: true)
        #expect(await device.transport.fetchDrawer(.drawer, plan: plan) == HouseholdDrawerChanges(state: .unreachable))
        let drawer = await device.transport.saveDrawer([HouseholdSealedDrawerRecord(name: CarrierHome.name(1), payload: Data([1]))], removing: [],
                                                       zone: .drawer, plan: plan)
        #expect(drawer == HouseholdDrawerSaveOutcome(failure: .unreachable))
    }

    /// What was asked of iCloud under the other account, other than whose it is.
    private func asked(_ home: CarrierHome, _ device: CarrierDevice) async -> [HouseholdFakeCall] {
        await home.cloud.log(of: device.label).filter { $0.account == otherAccount && $0.call != .account }.map(\.call)
    }

    private func written(_ home: CarrierHome, _ device: CarrierDevice) async -> [HouseholdFakeCall] {
        await asked(home, device).filter(carrierWrites.contains)
    }

    /// Back on its own account, everything is as it was.
    private func expectAsBefore(_ home: CarrierHome, _ device: CarrierDevice, _ others: [HouseholdShelfPeer]) async {
        let result = await device.read(shelves: others) { _ in }
        #expect(result.own.state == .readable && result.others.allSatisfy { $0.state == .readable })
        #expect(await result.ownAccess == device.wayIn())
        #expect(await home.cloud.zones(of: device.account) == [device.zones.shelf])
        #expect(await home.cloud.zones(of: otherAccount).isEmpty)
        #expect(await home.cloud.sharedZones(of: otherAccount).isEmpty)
        #expect(await device.transport.health.waiting == nil)
    }

    @Test func anotherRecordIDStopsEverythingAfterAskingWhoseItIs() async {
        let (home, rae, sam) = await pair()
        await home.cloud.signIn(rae.label, as: otherAccount)
        let others = [await sam.peer()]
        await tryEverything(rae, others)
        #expect(await asked(home, rae).isEmpty)
        #expect(await rae.read().own.state == .unreachable)
        #expect(await rae.transport.health.waiting == .anotherAccount)
        await changeBack(rae)
        await expectAsBefore(home, rae, others)
    }

    /// The record id decides whose account it is; a tag that changed while it is the same one is taken
    /// up (review finding: the right account must not be refused for good).
    @Test func anotherTagWithTheSameRecordIDIsTakenUp() async {
        let (home, rae, sam) = await pair()
        rae.tag.set("tag-other")
        let others = [await sam.peer()]
        let result = await rae.read(shelves: others) { _ in }
        #expect(result.own.state == .readable && result.others.allSatisfy { $0.state == .readable })
        #expect(await result.ownAccess == rae.wayIn())
        #expect(await home.cloud.zones(of: otherAccount).isEmpty)
        // The new tag is the one now: another account behind it is stopped.
        await home.cloud.signIn(rae.label, as: otherAccount)
        rae.tag.set("tag-third")
        await tryEverything(rae, others)
        #expect(await asked(home, rae).isEmpty)
    }

    /// A tag that changes in the middle of a call stops that call at once, without asking.
    @Test func aTagThatChangesInTheMiddleOfACallStopsIt() async {
        let (home, rae, sam) = await pair()
        let cloud = home.cloud
        await cloud.before(.sharedZoneChanges, on: rae.label) { rae.tag.set("tag-other") }
        let result = await rae.read(shelves: [await sam.peer()]) { _ in }
        #expect(result.own.state == .unreachable && result.ownAccess == nil)
        #expect(await home.cloud.log(of: rae.label).map(\.call).filter { $0 != .account } == [.sharedZoneChanges])
    }

    @Test func itIsRememberedAcrossARestart() async {
        for byTag in [true, false] {
            let (home, rae, sam) = await pair()
            if byTag { await home.cloud.signIn(rae.label, as: otherAccount) } else { await home.cloud.signIn(rae.label, as: otherAccount); rae.tag.set("tag-other") }
            let others = [await sam.peer()]
            await tryEverything(rae.restarted(), others)
            #expect(await asked(home, rae).isEmpty)
            await changeBack(rae)
            await expectAsBefore(home, rae.restarted(), others)
        }
    }

    @Test func aTagThatCannotBeReadJustNowStopsNothingAndOneReadLaterIsRemembered() async {
        let home = await CarrierHome()
        let rae = await home.device("rae-phone", 1)
        await rae.read()
        rae.tag.set("tag-rae")
        #expect(await rae.read().own.state == .readable)
        rae.tag.set(nil)
        #expect(await rae.read().own.state == .readable)
        // Another tag with the same record id is the same account.
        rae.tag.set("tag-other")
        #expect(await rae.read().own.state == .readable)
        rae.tag.set("tag-rae")
        #expect(await rae.restarted().read().own.state == .readable)
    }

    @Test func theRostersWayInNamingAnotherAccountStopsADeviceThatRemembersNothing() async throws {
        let (home, rae, sam) = await pair()
        let said = try #require(await rae.wayIn())
        let fresh = await home.device("rae-new", 1, account: otherAccount)
        let others = [await sam.peer()]
        for access in [said, Data([2]) + said.dropFirst()] {
            var plan = fresh.plan(readers: others, shelves: others)
            plan.ownAccess = access
            plan.recreateOwnShelf = true
            let result = await fresh.read(plan)
            #expect(result.own.state == .unreachable && result.ownAccess == nil)
            await fresh.transport.arrange(plan)
            let drawer = HouseholdDrawerPlan(ownZones: fresh.zones, ownAccess: access)
            #expect(await fresh.transport.fetchDrawer(.drawer, plan: drawer).state == .unreachable)
            #expect(await fresh.transport.health.waiting == .anotherAccount)
        }
        #expect(await asked(home, fresh).isEmpty)
        // Under the account it names, it goes on. A device that remembers nothing of a shelf the roster
        // says there is cannot tell whether it was made again meanwhile, so it says once that it is gone
        // (review finding 7), and reads it at the next refresh.
        await home.cloud.signIn(fresh.label, as: rae.account)
        var plan = fresh.plan(shelves: others)
        plan.ownAccess = said
        #expect(await fresh.read(plan).own.isGone)
        await fresh.transport.settle()
        let result = await fresh.read(plan)
        #expect(result.own.state == .readable && result.ownAccess == said)
    }

    @Test func theRostersWayInNamingAnotherAccountStopsADeviceThatRemembersToo() async throws {
        let (home, rae, sam) = await pair()
        var plan = rae.plan(readers: [await sam.peer()], shelves: [await sam.peer()])
        plan.ownAccess = await sam.wayIn()
        #expect(await rae.read(plan).own.state == .unreachable)
        await rae.transport.arrange(plan)
        #expect(await home.cloud.log(of: rae.label).map(\.call) == [.account, .account])
    }

    @Test func signedOutIsWaitedOutAndNothingIsLost() async {
        let (home, rae, sam) = await pair()
        await home.cloud.signIn(rae.label, as: nil)
        let others = [await sam.peer()]
        await tryEverything(rae, others)
        #expect(await home.cloud.log(of: rae.label).allSatisfy { $0.call == .account })
        #expect(await rae.read().own.state == .unreachable)
        #expect(await rae.transport.health.waiting == .noAccount)
        await home.put(5, "while away", on: sam)
        await changeBack(rae)
        #expect(await rae.read(shelves: others) { _ in }.of(sam)?.texts == ["while away"])
        await expectAsBefore(home, rae, others)
        #expect(await home.cloud.records(in: rae.shelf).map(\.name) == [CarrierHome.name(1), "birth"])
    }

    @Test func signedOutThenInAsAnotherThenBackLeavesEverythingAsItWas() async {
        let (home, rae, sam) = await pair()
        let others = [await sam.peer()]
        await home.cloud.signIn(rae.label, as: nil)
        await rae.read(shelves: others) { _ in }
        await change(rae)()
        await tryEverything(rae, others)
        await home.cloud.signIn(rae.label, as: nil)
        rae.tag.set(nil)
        await rae.read(shelves: others) { _ in }
        await changeBack(rae)
        #expect(await asked(home, rae).isEmpty)
        await expectAsBefore(home, rae, others)
    }

    @Test func changedBetweenReadingAndArrangingWritesNothing() async {
        let (home, rae, sam) = await pair()
        let others = [await sam.peer()]
        _ = await rae.transport.fetch(rae.plan(shelves: others))
        await change(rae)()
        await rae.transport.arrange(rae.plan())
        #expect(await rae.transport.save([CarrierHome.record(2, "bread")], removing: [CarrierHome.name(1)]) == HouseholdSaveOutcome(failure: .unreachable))
        await rae.transport.settle()
        #expect(await asked(home, rae).isEmpty)
        await changeBack(rae)
        await expectAsBefore(home, rae, others)
        #expect(await home.cloud.participants(of: rae.shelf)?.keys.sorted() == [sam.account])
    }

    @Test func changedBetweenTwoBatchesOfASaveSendsNoMoreAndSaysNothingIsGone() async {
        let (home, rae, sam) = await pair()
        rae.line.after(.save, change(rae))
        let outcome = await rae.transport.save((10 ... 250).map { CarrierHome.record($0, "row") }, removing: [CarrierHome.name(1)])
        #expect(outcome.saved.count == 100 && outcome.removedNames.isEmpty)
        #expect(outcome.failure == .unreachable)
        #expect(await written(home, rae).isEmpty)
        await changeBack(rae)
        await expectAsBefore(home, rae, [await sam.peer()])
        #expect(await rae.transport.save([CarrierHome.record(300, "after")], removing: []).saved.count == 1)
    }

    @Test func changedBetweenTheSavesAndTheRemovalsSendsNoMore() async {
        let (home, rae, sam) = await pair()
        rae.line.after(.save, change(rae))
        let outcome = await rae.transport.save([CarrierHome.record(10, "row")], removing: [CarrierHome.name(1)])
        #expect(outcome.saved.count == 1 && outcome.removedNames.isEmpty && outcome.failure == .unreachable)
        #expect(await written(home, rae).isEmpty)
        await changeBack(rae)
        await expectAsBefore(home, rae, [await sam.peer()])
    }

    @Test func changedWhileTheFirstShelfIsBeingMadeMakesNoneInTheOtherAccount() async {
        for call in [HouseholdFakeCall.account, .sharedZoneChanges, .ownZoneNames] {
            let home = await CarrierHome()
            let rae = await home.device("rae-phone", 1)
            rae.tag.set("tag-rae")
            rae.line.after(call, change(rae))
            let result = await rae.read()
            #expect(!result.own.isGone && result.ownAccess == nil, "after \(call)")
            #expect(await written(home, rae).isEmpty, "after \(call)")
            #expect(await home.cloud.zones(of: otherAccount).isEmpty, "after \(call)")
        }
    }

    @Test func changedWhileTheShelfIsBeingSharedAnnouncesNoWayIn() async {
        let home = await CarrierHome()
        let rae = await home.device("rae-phone", 1)
        rae.tag.set("tag-rae")
        rae.line.after(.makeOwnZone, change(rae))
        let result = await rae.read()
        #expect(!result.own.isGone && result.ownAccess == nil)
        #expect(await written(home, rae).isEmpty)
        await changeBack(rae)
        let after = await rae.read()
        #expect(after.own.state == .readable)
        #expect(await after.ownAccess == rae.wayIn())
    }

    @Test func changedInTheMiddleOfAReadingIsNotTakenForALoss() async {
        for call in [HouseholdFakeCall.account, .sharedZoneChanges, .page] {
            let (home, rae, sam) = await pair()
            let others = [await sam.peer()]
            await home.put(5, "Sam's", on: sam)
            rae.line.after(call, change(rae))
            let result = await rae.read(shelves: others) { _ in }
            #expect(!result.own.isGone && result.others.allSatisfy { !$0.isGone }, "after \(call)")
            #expect(await written(home, rae).isEmpty, "after \(call)")
            await changeBack(rae)
            await expectAsBefore(home, rae, others)
        }
    }

    @Test func changedWhileARequestIsUnderWayIsNotTakenForALossEither() async {
        for (call, skipping) in [(HouseholdFakeCall.sharedZoneChanges, 0), (.page, 0), (.page, 1)] {
            let (home, rae, sam) = await pair()
            let others = [await sam.peer()]
            await home.put(5, "Sam's", on: sam)
            for _ in 0 ..< skipping { await home.cloud.before(call, on: rae.label) {} }
            await home.cloud.before(call, on: rae.label, change(rae))
            let result = await rae.read(shelves: others) { _ in }
            #expect(!result.own.isGone && result.others.allSatisfy { !$0.isGone }, "\(call) \(skipping)")
            await changeBack(rae)
            #expect(await rae.read(shelves: others) { _ in }.of(sam)?.state == .readable, "\(call) \(skipping)")
            await expectAsBefore(home, rae, others)
        }
    }

    @Test func changedWhileASaveIsUnderWayDoesNotSayTheShelfIsGone() async {
        let (home, rae, sam) = await pair()
        await home.cloud.before(.save, on: rae.label, change(rae))
        #expect(await rae.transport.save([CarrierHome.record(10, "row")], removing: []) == HouseholdSaveOutcome(failure: .unreachable))
        await changeBack(rae)
        await expectAsBefore(home, rae, [await sam.peer()])
    }

    @Test func changedInTheMiddleOfArrangingChangesNothingInTheOtherAccount() async {
        for call in [HouseholdFakeCall.account, .share, .changeShare] {
            let (home, rae, sam) = await pair()
            let kit = await home.device("kit-phone", 3)
            await kit.read()
            let peers = [await kit.peer()]
            rae.line.after(call, change(rae))
            await rae.transport.arrange(rae.plan(readers: peers))
            #expect(await written(home, rae).isEmpty, "after \(call)")
            await changeBack(rae)
            await home.advance(601)
            await rae.transport.arrange(rae.plan(readers: peers))
            #expect(await home.cloud.participants(of: rae.shelf)?.keys.sorted() == [kit.account])
            _ = sam
        }
    }

    @Test func changedInTheMiddleOfAMoveCopiesNothingIntoTheOtherAccount() async {
        for (call, skipping) in [(HouseholdFakeCall.ownZoneNames, 0), (.makeOwnZone, 0), (.page, 0), (.save, 1)] {
            let home = await CarrierHome(HouseholdCloudSettings(wayIn: .byLink))
            let rae = await home.device("rae-phone", 1)
            rae.tag.set("tag-rae")
            await rae.read()
            _ = await rae.transport.save((1 ... 150).map { CarrierHome.record($0, "row") }, removing: [])
            var plan = rae.plan()
            plan.ownZones = CarrierHome.zones(1, moved: 1)
            plan.rotationIsDue = true
            rae.line.after(call, skipping: skipping, change(rae))
            await rae.transport.arrange(plan)
            #expect(await written(home, rae).isEmpty, "after \(call)")
            #expect(await home.cloud.zones(of: otherAccount).isEmpty, "after \(call)")
            await changeBack(rae)
            await rae.read(plan)
            await rae.transport.arrange(plan)
            let next = HouseholdCloudZone(name: CarrierHome.zones(1, moved: 1).movedShelves[0], owner: rae.account)
            #expect(await home.cloud.records(in: next).count == 151, "after \(call)")
        }
    }

    @Test func changedBetweenTwoBatchesOfAPrivateSaveSendsNoMoreAndSaysNothingIsGone() async {
        let (home, rae, _) = await pair()
        let plan = HouseholdDrawerPlan(ownZones: rae.zones)
        let rows = (1 ... 150).map { HouseholdSealedDrawerRecord(name: CarrierHome.name($0), payload: Data([1])) }
        // The birth record, then the first batch.
        rae.line.after(.save, skipping: 1, change(rae))
        let outcome = await rae.transport.saveDrawer(rows, removing: [], zone: .drawer, plan: plan)
        #expect(outcome.saved.count == 100 && outcome.failure == .unreachable)
        #expect(await written(home, rae).isEmpty)
    }

    @Test func theOtherDeviceOfThePersonIsNotDisturbed() async {
        let (home, rae, sam) = await pair()
        let pad = await home.device("rae-pad", 1)
        pad.tag.set("tag-rae")
        await pad.read()
        await change(rae)()
        let others = [await sam.peer()]
        await tryEverything(rae, others)
        let result = await pad.read(shelves: others) { _ in }
        #expect(result.own.state == .readable && result.of(sam)?.state == .readable)
        #expect(await pad.transport.save([CarrierHome.record(2, "bread")], removing: []).saved.count == 1)
    }
}

// MARK: - Being stopped

@Suite struct HouseholdCloudStoppedTests {
    /// Runs a piece of work stopped after each number of requests in turn, and then to its end. Returns what
    /// was asked after a stop, and how many stops were tried.
    private func stopEverywhere(_ make: () async -> (device: CarrierDevice, work: @Sendable () async -> Void),
                                then check: (CarrierDevice, Int) async -> Void) async -> (late: Set<String>, stops: Int) {
        let whole = await make()
        whole.device.line.stop(after: .max)
        await whole.work()
        let total = whole.device.line.made.count
        var late: Set<String> = []
        for count in 0 ... total {
            let (device, work) = await make()
            device.line.stop(after: count)
            await work()
            late.formUnion(device.line.late)
            device.line.goOn()
            await device.cloud.advance(601)
            device.clock.advance(601)
            await work()
            await check(device, count)
        }
        return (late, total)
    }

    @Test(arguments: HouseholdShelfShape.allCases)
    func betweenAnyTwoRequestsOfAReadingAnArrangingAndASave(shape: HouseholdShelfShape) async {
        let records = (1 ... 130).map { CarrierHome.record($0, "row") }
        let gone = (200 ... 320).map(CarrierHome.name)
        let result = await stopEverywhere({
            let home = await CarrierHome(HouseholdCloudSettings(shape: shape))
            let rae = await home.device("rae-phone", 1), sam = await home.device("sam-phone", 2), kit = await home.device("kit-phone", 3)
            await sam.read()
            await kit.read()
            let way = HouseholdCloudWayIn(owner: rae.account, zone: rae.zones.shelf, link: "https://www.icloud.com/share/0z")?.bytes
            for other in [sam, kit] {
                await other.transport.arrange(other.plan(readers: [HouseholdShelfPeer(member: rae.member, access: way)]))
                await home.put(1, "theirs", on: other)
            }
            let others = [await sam.peer(), await kit.peer()]
            let work: @Sendable () async -> Void = {
                await rae.read(rae.plan(shelves: others))
                await rae.transport.arrange(rae.plan(readers: [others[0]]))
                // Another list, so that one is added and one taken off, over a link somebody opened.
                _ = try? await home.cloud.database("rae-mac", account: rae.account)
                    .changeShare(on: rae.zones.shelf, shape: shape, HouseholdCloudShareChange(openToLink: true))
                await rae.transport.arrange(rae.plan(readers: [others[1]]))
                _ = await rae.transport.save(records, removing: gone)
                await rae.read(rae.plan(shelves: others))
            }
            return (rae, work)
        }, then: { rae, count in
            let names = await rae.cloud.records(in: rae.shelf).map(\.name)
            #expect(Set(names) == Set(records.map(\.name) + ["birth"]), "stopped after \(count)")
            #expect(await rae.cloud.participants(of: rae.shelf)?.keys.sorted() == ["_acc-3"], "stopped after \(count)")
            #expect(await rae.cloud.share(of: rae.shelf)?.isOpen == false, "stopped after \(count)")
            #expect(await rae.cloud.zones(of: rae.account) == [rae.zones.shelf], "stopped after \(count)")
            let last = await rae.read { _ in }
            #expect(last.own.state == .readable, "stopped after \(count)")
            #expect(await last.ownAccess == rae.wayIn(), "stopped after \(count)")
        })
        #expect(result.stops > 20)
        #expect(result.late.isEmpty)
    }

    @Test func betweenAnyTwoRequestsByLinkWithAMove() async {
        let result = await stopEverywhere({
            let home = await CarrierHome(HouseholdCloudSettings(wayIn: .byLink))
            let rae = await home.device("rae-phone", 1)
            await rae.read()
            _ = await rae.transport.save((1 ... 130).map { CarrierHome.record($0, "row") }, removing: [])
            let work: @Sendable () async -> Void = {
                _ = try? await home.cloud.database("rae-mac", account: rae.account)
                    .changeShare(on: rae.zones.shelf, shape: .wholeZone, HouseholdCloudShareChange(openToLink: false))
                var plan = rae.plan()
                plan.ownZones = CarrierHome.zones(1, moved: 1)
                plan.rotationIsDue = true
                await rae.read(plan)
                await rae.transport.arrange(plan)
                _ = await rae.transport.save([CarrierHome.record(500, "a wrap", way: true), CarrierHome.record(501, "a row")], removing: [])
                await rae.read(plan)
            }
            return (rae, work)
        }, then: { rae, count in
            let next = HouseholdCloudZone(name: CarrierHome.zones(1, moved: 1).movedShelves[0], owner: rae.account)
            let names = Set(await rae.cloud.records(in: next).map(\.name))
            #expect(names == Set((Array(1 ... 130) + [500, 501]).map(CarrierHome.name) + ["birth"]), "stopped after \(count)")
            #expect(await rae.cloud.share(of: next)?.isOpen == true, "stopped after \(count)")
            #expect(await rae.cloud.records(in: rae.shelf).count >= 131, "stopped after \(count)")
            var plan = rae.plan()
            plan.ownZones = CarrierHome.zones(1, moved: 1)
            let last = await rae.read(plan)
            #expect(last.own.state == .readable, "stopped after \(count)")
            #expect(await last.ownAccess == rae.wayIn(next), "stopped after \(count)")
        })
        #expect(result.stops > 10)
        #expect(result.late.isEmpty)
    }

    @Test func betweenAnyTwoRequestsOfCatchingUpAfterALongTime() async {
        let result = await stopEverywhere({
            let home = await CarrierHome()
            let (rae, sam) = await home.pair()
            await home.put(1, "theirs", on: sam)
            await home.put(2, "hers", on: rae)
            for zone in [rae.shelf, sam.shelf] { await home.cloud.expirePositions(of: zone) }
            await home.cloud.expireSharedPositions(of: rae.account)
            await home.cloud.forceDeleteShare(of: rae.shelf)
            let others = [await sam.peer()]
            let work: @Sendable () async -> Void = {
                await rae.read(shelves: others) { $0.needsEverything = true }
                rae.clock.advance(601)
                await rae.transport.arrange(rae.plan(readers: others))
            }
            return (rae, work)
        }, then: { rae, count in
            #expect(await rae.cloud.participants(of: rae.shelf)?.keys.sorted() == ["_acc-2"], "stopped after \(count)")
            #expect(await rae.read().own.state == .readable, "stopped after \(count)")
        })
        #expect(result.stops > 6)
        #expect(result.late.isEmpty)
    }

    @Test func betweenAnyTwoRequestsOfThePrivateZones() async {
        let rows = (1 ... 130).map { HouseholdSealedDrawerRecord(name: CarrierHome.name($0), payload: Data([1])) }
        let result = await stopEverywhere({
            let home = await CarrierHome()
            let rae = await home.device("rae-phone", 1)
            let plan = HouseholdDrawerPlan(ownZones: rae.zones)
            let work: @Sendable () async -> Void = {
                _ = await rae.transport.fetchDrawer(.drawer, plan: plan)
                _ = await rae.transport.saveDrawer(rows, removing: (200 ... 320).map(CarrierHome.name), zone: .drawer, plan: plan)
                _ = await rae.transport.fetchDrawer(.drawer, plan: plan)
                await rae.transport.settleDrawer(.drawer)
            }
            return (rae, work)
        }, then: { rae, count in
            #expect(await rae.cloud.records(in: rae.drawer).count == 131, "stopped after \(count)")
            #expect(await rae.transport.fetchDrawer(.drawer, plan: HouseholdDrawerPlan(ownZones: rae.zones)).state == .readable)
        })
        #expect(result.stops > 8)
        #expect(result.late.isEmpty)
    }

    @Test func betweenAnyTwoRequestsOfPreparingAShelfForJoining() async {
        let result = await stopEverywhere({
            let home = await CarrierHome()
            let rae = await home.device("rae-phone", 1)
            let work: @Sendable () async -> Void = {
                _ = await rae.transport.accountHoldsAShelf()
                _ = await rae.transport.prepareShelf(rae.zones)
            }
            return (rae, work)
        }, then: { rae, count in
            #expect(await rae.transport.prepareShelf(rae.zones) == rae.wayIn(), "stopped after \(count)")
            #expect(await rae.wayIn() != nil, "stopped after \(count)")
        })
        #expect(result.stops > 5)
        #expect(result.late.isEmpty)
    }

    @Test func whileStoppedNothingIsAskedAtAllAndEveryShelfIsAnswered() async {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        let others = [await sam.peer()]
        await home.cloud.clearLog()
        rae.line.gate.set(false)
        let result = await rae.read(shelves: others) { $0.needsEverything = true }
        #expect(result.own.state == .unreachable && result.others.map(\.state) == [.unreachable] && result.ownAccess == nil)
        await rae.transport.arrange(rae.plan())
        #expect(await rae.transport.save([CarrierHome.record(1, "x")], removing: [CarrierHome.name(2)]) == HouseholdSaveOutcome(failure: .unreachable))
        #expect(await rae.transport.prepareShelf(rae.zones) == nil)
        #expect(await rae.transport.accountHoldsAShelf() == nil)
        #expect(await home.cloud.log(of: rae.label).isEmpty)
        rae.line.gate.set(true)
        #expect(await rae.read(shelves: others) { _ in }.of(sam)?.state == .readable)
    }

    @Test func aStopNeverMakesAShelfLookGone() async {
        // Own shelf, and one other, read as they are after a stop at every point of a reading.
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        let others = [await sam.peer()]
        for count in 0 ... 6 {
            await home.put(count + 1, "more", on: sam)
            rae.line.stop(after: count)
            let stopped = await rae.read(shelves: others) { _ in }
            #expect(!stopped.own.isGone && stopped.of(sam)?.isGone == false, "stopped after \(count)")
            rae.line.goOn()
        }
        let whole = await rae.read(shelves: others) { $0.needsEverything = true }
        #expect(whole.own.state == .readable && whole.of(sam).map { Set($0.numbers) } == Set(1 ... 7))
    }
}
