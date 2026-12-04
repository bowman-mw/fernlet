// HouseholdShelfDeletionTests.swift
// The shelf, 30 days after a person went: deleted once, with the private zones beside it, and never when
// iCloud's own dates say it is in use again (plan section 18 "The shelf's name, and deleting it").

@testable import CloudKitSync
import FernletDomainModel
@testable import FernletHousehold
import Foundation
import Testing

private typealias Home = HouseholdAccountHome

/// Rae went, and her phone has told the account's keeper.
private struct DeletionHome {
    let home: HouseholdAccountHome
    let zones: HouseholdOwnZoneNames
    let access: Data?
    let going: HouseholdGoing

    /// - Parameter toldOfGoing: Whether the keeper hears of the going as it happens.
    init(zones: HouseholdOwnZoneNames = Home.home, settings: HouseholdCloudSettings = HouseholdCloudSettings(),
         toldOfGoing: Bool = true) async throws {
        home = await HouseholdAccountHome(settings: settings)
        self.zones = zones
        for name in Home.all(zones) {
            try await home.make([name])
            await home.put(1, in: name)
        }
        access = home.access(zones.movedShelves.last ?? zones.shelf)
        going = home.going(zones, access: access)
        // The carrier has worked here: it knows the shelf, its birth and its link.
        let plan = HouseholdTransportPlan(ownMember: Data(repeating: 7, count: 16), readers: [], shelves: [], ownZones: zones, ownAccess: access)
        _ = await home.phone.transport.fetch(plan)
        await home.phone.transport.settle()
        await home.advance(Home.hour)
        if toldOfGoing { await home.phone.wentOut(going) }
        home.phone.tap.reset()
    }

    /// The refresh that asks for the deletion, in a process of its own.
    @discardableResult
    func ask() async -> HouseholdFetchResult { await home.phone.restarted().fetchAndDelete(zones, access: access) }

    func left() async -> Set<String> { await home.cloud.zones(of: Home.rae) }
}

@Suite struct HouseholdShelfDeletionTests {

    // MARK: - Deleted

    @Test func thirtyDaysOnTheShelfAndThePrivateZonesGoAndTheGoingIsOver() async throws {
        let it = try await DeletionHome()
        await it.home.advance(31 * Home.day)
        let result = await it.ask()
        #expect(result.own.state == .gone(reason: "deleted"))
        #expect(await it.left().isEmpty)
        let order = await it.home.changes(by: "rae-phone").filter { $0.call == .deleteOwnZone }.compactMap(\.zone?.name)
        #expect(order == Home.all(it.zones))
    }

    @Test func whatIsLeftOfADoneGoingIsItsComingInAndNothingOfAnybodys() async throws {
        let it = try await DeletionHome(toldOfGoing: false)
        let sams = try await it.home.letIn(to: Home.zones("1").shelf, of: Home.sam)
        await it.home.phone.wentOut(it.home.going(it.zones, access: it.access, others: [sams]))
        await it.home.advance(31 * Home.day)
        await it.ask()
        let over = try #require(it.home.phone.files.loadGoing())
        #expect(over == HouseholdGoingRecord(joining: it.going.joining, account: "", shelves: [], drawer: "", blocks: "", owners: [],
                                             learnedAt: .distantPast, isOver: true))
    }

    @Test func itIsNotDeletedUnlessTheCoreAsks() async throws {
        let it = try await DeletionHome()
        await it.home.advance(31 * Home.day)
        let plan = HouseholdTransportPlan(ownMember: Data(repeating: 7, count: 16), readers: [], shelves: [], ownZones: it.zones, ownAccess: it.access)
        _ = await it.home.phone.transport.fetch(plan)
        await it.home.phone.restarted().finish()
        #expect(await it.left().count == 3)
    }

    @Test func rowsFromBeforeTheFirstLookAndBetweenTheTwoLooksDoNotKeepIt() async throws {
        let it = try await DeletionHome()
        await it.home.put(2, in: it.zones.shelf)
        await it.home.advance(2 * Home.hour)
        await it.home.phone.restarted().finish()
        await it.home.advance(31 * Home.day)
        await it.ask()
        #expect(await it.left().isEmpty)
    }

    @Test func aBirthAClockAShareOrARemovalAfterTheGoingDoesNotKeepIt() async throws {
        let it = try await DeletionHome()
        await it.home.advance(10 * Home.day)
        let shelf = it.home.server(it.zones.shelf)
        await it.home.cloud.plant("birth", payload: Data(), in: shelf)
        await it.home.cloud.plant("clock-" + UUID().uuidString.lowercased(), payload: Data(), in: shelf)
        await it.home.cloud.forceDeleteShare(of: shelf)
        _ = try await it.home.maker(Home.rae).makeShare(on: it.zones.shelf, shape: .wholeZone, openToLink: false)
        await it.home.advance(21 * Home.day)
        let answer = await it.ask()
        // A birth record written anew is another making of the zone to the carrier, which says so once.
        #expect(answer.own.state == .gone(reason: "deleted"))
        #expect(await it.left().isEmpty)
    }

    @Test func everyShelfAMoveLeftGoesWithIt() async throws {
        let zones = Home.zones("a", moved: ["c", "d"])
        let it = try await DeletionHome(zones: zones, settings: HouseholdCloudSettings(wayIn: .byLink))
        await it.home.advance(31 * Home.day)
        await it.ask()
        #expect(await it.left().isEmpty)
    }

    @Test func anotherHouseholdsZonesAndEveryOtherZoneStay() async throws {
        let it = try await DeletionHome()
        try await it.home.live(Home.cabin)
        for name in Home.strangers { await it.home.cloud.plantZone(it.home.server(name)) }
        try await it.home.live(Home.home, of: Home.kit)
        let kits = await it.home.end(Home.kit)
        await it.home.advance(31 * Home.day)
        await it.ask()
        #expect(await it.left() == Set(Home.strangers).union(Home.all(Home.cabin)))
        #expect(await it.home.end(Home.kit) == kits)
    }

    @Test func aDeletionCutShortAtAnyRequestIsFinishedByALaterRefresh() async throws {
        for isLost in [false, true] {
            for number in 1 ... 20 {
                let it = try await DeletionHome()
                await it.home.advance(31 * Home.day)
                if isLost { it.home.phone.tap.lose(number) } else { it.home.phone.tap.fail(number) }
                await it.ask()
                it.home.phone.tap.reset()
                for _ in 0 ..< 2 { await it.ask() }
                #expect(await it.left().isEmpty, "request \(number), lost: \(isLost)")
            }
        }
    }

    @Test func aDrawerThatCouldNotBeDeletedWithTheShelfIsDeletedLater() async throws {
        for stuck in [Home.home.drawer, Home.home.blocks] {
            let it = try await DeletionHome()
            await it.home.advance(31 * Home.day)
            await it.home.cloud.setUnreachable(it.home.server(stuck), true)
            await it.ask()
            #expect(await it.left() == [stuck], "one zone that could not be deleted kept another")
            #expect(it.home.phone.files.loadGoing() != nil)
            await it.home.advance(3 * Home.day)
            await it.home.cloud.setUnreachable(it.home.server(stuck), false)
            let answer = await it.ask()
            #expect(answer.own.state == .gone(reason: "deleted"))
            #expect(await it.left().isEmpty)
        }
    }

    @Test func afterTheDeletionNothingIsMadeAgainByTheDeviceThatIsOut() async throws {
        let it = try await DeletionHome()
        await it.home.advance(31 * Home.day)
        await it.ask()
        for _ in 0 ..< 3 {
            await it.home.advance(Home.day)
            let phone = it.home.phone.restarted()
            await phone.finish()
            _ = await phone.fetchAndDelete(it.zones, access: it.access)
            await phone.wentOut(it.going)
        }
        #expect(await it.left().isEmpty)
        #expect(await it.home.subscriptions().isEmpty)
    }

    // MARK: - A household left for another

    /// No core asks for an old household's shelf once this device holds another (finding of the deletion review, 6).
    @Test func theShelfOfAHouseholdLeftForAnotherIsDeletedByTheKeeperAfterThirtyDays() async throws {
        let it = try await DeletionHome()
        try await it.home.live(Home.cabin)
        await it.home.advance(Home.day)
        await it.home.phone.listen(it.home.listening(Home.cabin, joining: "cabin", access: it.home.access(Home.cabin.shelf)))
        #expect(it.home.phone.files.loadGoing()?.deletesItself == true)
        await it.home.advance(20 * Home.day)
        await it.home.phone.restarted().finish()
        #expect(await it.left().count == 6)
        await it.home.advance(10 * Home.day)
        await it.home.phone.restarted().finish()
        #expect(await it.left() == Set(Home.all(Home.cabin)))
        #expect(await it.home.subscriptions().contains(HouseholdCloudLimits.sharedSubscription))
    }

    @Test func theShelfOfAHouseholdLeftForAnotherIsKeptWhenThePersonIsBackInIt() async throws {
        let it = try await DeletionHome()
        try await it.home.live(Home.cabin)
        await it.home.advance(Home.day)
        await it.home.phone.listen(it.home.listening(Home.cabin, joining: "cabin", access: it.home.access(Home.cabin.shelf)))
        await it.home.advance(5 * Home.day)
        await it.home.put(2, in: it.zones.shelf)
        await it.home.advance(30 * Home.day)
        for _ in 0 ..< 2 { await it.home.phone.restarted().finish() }
        #expect(await it.left().count == 6)
    }

    @Test func aSecondGoingKeepsTheFirstsDeletionAndNoMoreThanAFewAreKept() async throws {
        let it = try await DeletionHome()
        var zones: [HouseholdOwnZoneNames] = []
        for digit in ["b", "c", "d", "e", "f"] {
            let next = Home.zones(digit)
            zones.append(next)
            try await it.home.live(next)
            await it.home.advance(Home.hour)
            await it.home.phone.wentOut(it.home.going(next, joining: digit, access: it.home.access(next.shelf)))
        }
        let all = it.home.phone.files.loadGoing().map { [$0] + $0.earlier } ?? []
        #expect(all.count == HouseholdGoingRecord.maxGoings)
        #expect(all.first?.joining == Data("f".utf8))
        await it.home.advance(31 * Home.day)
        await it.home.phone.restarted().finish()
        // The newest is its core's to ask for; the three before it delete themselves.
        #expect(await it.left() == Set(Home.all(it.zones) + Home.all(zones[0]) + Home.all(zones[4])))
    }

    // MARK: - Never deleted

    @Test func withNoGoingWrittenDownNothingIsEverDeleted() async throws {
        let it = try await DeletionHome()
        _ = it.home.phone.files.wipe()
        await it.home.advance(40 * Home.day)
        for _ in 0 ..< 3 { await it.ask() }
        #expect(await it.left().count == 3)
    }

    /// The record was lost and the device is told of the going again, as at every opening while it is out.
    /// What it can look at now says nothing of how things were when the person went.
    @Test func aGoingWrittenDownAgainAfterItWasLostDoesNotDeleteTheSameDay() async throws {
        let it = try await DeletionHome()
        _ = it.home.phone.files.wipe()
        await it.home.advance(31 * Home.day)
        let phone = it.home.phone.restarted()
        await phone.wentOut(it.going)
        _ = await phone.fetchAndDelete(it.zones, access: it.access)
        #expect(await it.left().count == 3, "judged by a look taken a moment ago")
    }

    @Test func datesThatWereNeverReadDeleteNothing() async throws {
        for hasRows in [true, false] {
            let it = try await DeletionHome(toldOfGoing: false)
            if !hasRows { await it.home.cloud.forceDeleteRecord(Home.row(1), in: it.home.server(it.zones.shelf)) }
            it.home.phone.tap.refuse(.page, with: .unreachable)
            await it.home.phone.wentOut(it.going)
            it.home.phone.tap.reset()
            await it.home.advance(31 * Home.day)
            await it.home.phone.restarted().finish()
            for _ in 0 ..< 3 { await it.ask() }
            #expect(await it.left().count == 3, "rows: \(hasRows)")
        }
    }

    @Test func aGoingFromAnotherHouseholdDeletesNothingHere() async throws {
        let it = try await DeletionHome(toldOfGoing: false)
        try await it.home.live(Home.cabin)
        await it.home.phone.wentOut(it.home.going(Home.cabin, joining: "cabin", access: it.access))
        await it.home.advance(31 * Home.day)
        await it.ask()
        #expect(await it.left().count == 6)
    }

    @Test func aRowNewerThanTheLooksKeepsItForGoodAndThePrivateZonesWithIt() async throws {
        for lookedTwice in [false, true] {
            let it = try await DeletionHome()
            await it.home.advance(2 * Home.hour)
            if lookedTwice { await it.home.phone.restarted().finish() }
            await it.home.advance(2 * Home.hour)
            await it.home.put(2, in: it.zones.shelf)
            await it.home.advance(31 * Home.day)
            await it.ask()
            #expect(await it.left().count == 3)
            // Also when the row that told is gone again.
            await it.home.cloud.forceDeleteRecord(Home.row(2), in: it.home.server(it.zones.shelf))
            await it.home.advance(31 * Home.day)
            for _ in 0 ..< 2 { await it.ask() }
            #expect(await it.left().count == 3)
        }
    }

    /// A device of the person's that uses the shelf again writes a record of a fixed name, empty: it counts.
    @Test func aRecordWithNothingInItThatADeviceWritesOnTheShelfIsUseToo() async throws {
        let it = try await DeletionHome()
        await it.home.advance(20 * Home.day)
        await it.home.cloud.plant(String(repeating: "e", count: 64), payload: Data(), in: it.home.server(it.zones.shelf))
        await it.home.advance(11 * Home.day)
        await it.ask()
        #expect(await it.left().count == 3)
    }

    @Test func anOldRowChangedInPlaceIsUseToo() async throws {
        let it = try await DeletionHome()
        await it.home.advance(20 * Home.day)
        await it.home.put(1, in: it.zones.shelf, text: "changed")
        await it.home.advance(11 * Home.day)
        await it.ask()
        #expect(await it.left().count == 3)
    }

    @Test func useOfAnyOfTheShelvesAMoveLeftKeepsThemAll() async throws {
        let zones = Home.zones("a", moved: ["c"])
        for used in [zones.shelf, zones.movedShelves[0]] {
            let it = try await DeletionHome(zones: zones, settings: HouseholdCloudSettings(wayIn: .byLink))
            await it.home.advance(20 * Home.day)
            await it.home.put(9, in: used)
            await it.home.advance(11 * Home.day)
            await it.ask()
            #expect(await it.left().count == 4)
        }
    }

    @Test func aPersonWhoIsBackOnTheSameDeviceTheSameDayLosesNothing() async throws {
        let it = try await DeletionHome()
        await it.home.advance(Home.hour)
        await it.home.phone.listen(it.home.listening(joining: "second", access: it.access))
        await it.home.advance(Home.hour)
        await it.home.phone.restarted().finish()
        await it.home.advance(31 * Home.day)
        for _ in 0 ..< 2 { await it.ask() }
        #expect(await it.left().count == 3)
    }

    @Test func aPersonWhoIsBackAfterThirtyOneDaysBeforeThePhoneIsOpenedLosesNothing() async throws {
        let it = try await DeletionHome()
        await it.home.advance(31 * Home.day)
        await it.home.put(2, in: it.zones.shelf)
        await it.home.advance(Home.hour)
        for _ in 0 ..< 2 { await it.ask() }
        #expect(await it.left().count == 3)
    }

    @Test func aShelfMadeAgainWithRowsWhileTheDeletionIsStillOwedIsKeptAndItsDrawerToo() async throws {
        let it = try await DeletionHome()
        await it.home.advance(31 * Home.day)
        await it.home.cloud.setUnreachable(it.home.server(it.zones.drawer), true)
        await it.ask()
        await it.home.cloud.setUnreachable(it.home.server(it.zones.drawer), false)
        await it.home.advance(Home.day)
        try await it.home.live(it.zones)
        await it.home.advance(Home.hour)
        for _ in 0 ..< 3 { await it.ask() }
        #expect(await it.left().count == 3)
    }

    /// In a hangout the newcomer's shelf is made and shared before any row is on it (section 4, step 4).
    @Test func aShelfMadeAgainThatHasNoRowsYetIsNotDeletedByAnOldDeletionTriedAgain() async throws {
        let it = try await DeletionHome()
        await it.home.advance(31 * Home.day)
        await it.home.cloud.setUnreachable(it.home.server(it.zones.drawer), true)
        await it.ask()
        await it.home.cloud.setUnreachable(it.home.server(it.zones.drawer), false)
        await it.home.advance(Home.day)
        try await it.home.make([it.zones.shelf])
        await it.home.advance(60)
        for _ in 0 ..< 2 { await it.ask() }
        #expect(await it.left().contains(it.zones.shelf), "a shelf born after the going was deleted, the way in to it already handed over")
    }

    @Test func aShelfThatCannotBeReachedIsNotDeleted() async throws {
        let it = try await DeletionHome()
        await it.home.advance(31 * Home.day)
        await it.home.cloud.setUnreachable(it.home.server(it.zones.shelf), true)
        let answer = await it.ask()
        #expect(answer.own.state == .unreachable)
        #expect(await it.left().count == 3)
    }

    @Test func aDecoyThatBeginsBetweenAnyTwoRequestsStopsTheDeletionAndALaterRefreshFinishesIt() async throws {
        for number in 1 ... 20 {
            let it = try await DeletionHome()
            await it.home.advance(31 * Home.day)
            let gate = it.home.phone.gate
            it.home.phone.tap.at(number) { gate.set(false) }
            await it.ask()
            let calls = it.home.phone.tap.calls
            #expect(calls.count <= number, "\(calls.dropFirst(number)) went out after a decoy began at \(number)")
            it.home.phone.tap.reset()
            gate.set(true)
            for _ in 0 ..< 2 { await it.ask() }
            #expect(await it.left().isEmpty)
        }
    }

    @Test func underAnotherAccountNothingIsDeletedInEither() async throws {
        let it = try await DeletionHome()
        try await it.home.live(Home.home, of: Home.kit)
        await it.home.advance(31 * Home.day)
        await it.home.cloud.signIn("rae-phone", as: Home.kit)
        for _ in 0 ..< 2 { await it.ask() }
        #expect(await it.left().count == 3)
        #expect(await it.home.cloud.zones(of: Home.kit).count == 3)
    }

    @Test func anotherAccountSignedInBetweenAnyTwoRequestsLosesNothing() async throws {
        for number in 1 ... 20 {
            let it = try await DeletionHome()
            // Zones of the very same names, to be as unlucky as can be.
            try await it.home.live(Home.home, of: Home.kit)
            await it.home.advance(31 * Home.day)
            let cloud = it.home.cloud
            it.home.phone.tap.at(number) { await cloud.signIn("rae-phone", as: Home.kit) }
            await it.ask()
            let later = it.home.phone.tap.calls.dropFirst(number).filter { $0 == .deleteOwnZone }
            #expect(later.isEmpty, "deleted under another account that came at \(number)")
            it.home.phone.tap.reset()
            await cloud.signIn("rae-phone", as: Home.rae)
            for _ in 0 ..< 2 { await it.ask() }
            #expect(await it.left().isEmpty, "still owed to the first account, another came at \(number)")
        }
    }

    /// A device that is out and has lost its files knows of no shelf, and the roster may never have said how
    /// the person's was reached. It was asked to delete, so it makes none.
    @Test func aRefreshThatIsToDeleteNeverMakesAShelf() async throws {
        let home = await Home()
        _ = await home.phone.fetchAndDelete(Home.home, access: nil)
        #expect(await home.cloud.zones(of: Home.rae).isEmpty)
    }

    /// The deletion is done, the person comes back on their iPad, and the phone, which is still out and
    /// still holds the old household, is told at its next opening that its person is out, as at every one.
    @Test func aGoingThatIsDoneIsNotBegunAgainWhenThePhoneIsToldOfItLater() async throws {
        let it = try await DeletionHome()
        let sams = Home.zones("1").shelf
        await it.home.advance(31 * Home.day)
        await it.ask()
        await it.home.advance(10 * Home.day)
        try await it.home.live(it.zones)
        let way = try await it.home.letIn(to: sams, of: Home.sam)
        await it.home.pad.listen(it.home.listening(joining: "second", access: it.access))
        await it.home.advance(Home.day)
        let phone = it.home.phone.restarted()
        await phone.finish()
        await phone.wentOut(it.home.going(it.zones, access: it.access, others: [way]))
        let over = try #require(it.home.phone.files.loadGoing())
        #expect(over.isOver && over.shares.isEmpty && over.owners.isEmpty && over.shelves.isEmpty && over.newest == nil && over.births.isEmpty)
        #expect(await it.home.subscriptions() == [HouseholdCloudLimits.sharedSubscription], "the iPad's subscription was removed")
        #expect(await it.home.cloud.sharedZones(of: Home.rae).count == 1, "the shelves the iPad reads were left")
        #expect(it.home.phone.files.loadGoing() == over, "begun again")
        await it.home.advance(Home.day)
        await it.ask()
        #expect(await it.left().count == 3, "the shelf the iPad uses was deleted")
    }

    // MARK: - With the core

    /// One opening of a device, as the driver does it: what is pending, a refresh, and telling the account.
    private func open(_ label: String, in house: CloudHouse) async {
        let phone = await house.phone(label)
        await phone.keeper.finishWhatIsPending(now: phone.clock.now)
        await house.refresh([label])
        let replica = await phone.replica
        if replica.personIsOut, replica.hasFinishedGoing(now: phone.clock.now), let going = replica.going {
            await phone.keeper.personWentOut(going, now: phone.clock.now)
        }
        await house.advance(60)
    }

    @Test func aPersonWhoLeavesOnTheirOnlyDeviceHasTheirShelfDeletedAfterThirtyDaysAndNotBefore() async throws {
        let house = await CloudHouse()
        try await house.foundHousehold(["a", "b", "c"])
        try await house.put("b", .recipe, .random(), "soup")
        await house.refresh(["b"])
        try await house.leave("b")
        for _ in 0 ..< 29 {
            await open("b", in: house)
            await house.advance(days: 1)
        }
        #expect(await house.cloud.zones(of: "_acc-b").count == 1)
        #expect(await house.cloud.sharedZones(of: "_acc-b").isEmpty)
        await house.advance(days: 3)
        for _ in 0 ..< 3 { await open("b", in: house) }
        #expect(await house.cloud.zones(of: "_acc-b").isEmpty)
        #expect(await house.cloud.zones(of: "_acc-a").count == 1)
    }

    @Test func aDeviceThatIsOutWhileItsPersonIsInDeletesNothingAndLeavesNobody() async throws {
        let house = await CloudHouse()
        try await house.foundHousehold(["a", "b"])
        let rae = await house.phone("b")
        try await house.join("pad", host: "b", as: rae.member, account: rae.account)
        await house.refresh(["b", "pad", "a"], rounds: 3)
        let pad = await house.phone("pad")
        try await pad.session.removeThisDevice(now: pad.clock.now)
        for _ in 0 ..< 40 {
            await open("pad", in: house)
            await house.advance(days: 1)
        }
        #expect(await house.cloud.zones(of: rae.account).count == 1)
        #expect(await house.cloud.sharedZones(of: rae.account).count == 1)
    }

    @Test func aPersonBackTheSameDayOnANewDeviceKeepsTheirShelfThoughNothingIsWrittenForAMonth() async throws {
        let house = await CloudHouse()
        try await house.foundHousehold(["a", "b"])
        try await house.put("b", .recipe, .random(), "soup")
        await house.refresh(["b"])
        let rae = await house.phone("b")
        try await house.leave("b")
        await open("b", in: house)
        await house.refresh(["a"], rounds: 2)
        await house.advance(3_600)
        try await house.join("pad", host: "a", as: rae.member, account: rae.account)
        await house.refresh(["pad", "a"], rounds: 3)
        // The phone's second look, after the iPad has written.
        await house.advance(3_600)
        await open("b", in: house)
        await house.advance(days: 35)
        for _ in 0 ..< 4 { await open("b", in: house) }
        #expect(await house.cloud.zones(of: rae.account).count == 1, "the shelf the iPad uses was deleted")
        await house.refresh(["pad"])
        #expect(await house.status("pad") == .active)
    }

    /// The iPad was shut while the person left on the phone and came back on a new one with new keys: it reads
    /// the leaving and nothing after it (deletion review, 1).
    @Test func aShutIPadThatLearnsLateOfALeavingLeavesNothingOfAPersonWhoIsBack() async throws {
        let house = await CloudHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let rae = await house.phone("b")
        try await house.join("pad", host: "b", as: rae.member, account: rae.account)
        await house.refresh(["b", "pad", "a", "c"], rounds: 3)
        try await house.leave("b")
        await house.refresh(["a", "c"], rounds: 3)
        await house.advance(days: 2)
        await open("b", in: house)
        await house.refresh(["a", "c"], rounds: 2)
        await house.advance(days: 3)
        try await house.join("b2", host: "a", as: rae.member, account: rae.account)
        await house.refresh(["b2", "a", "c"], rounds: 3)
        try await house.put("b2", .recipe, .random(), "stew")
        await house.refresh(["b2", "a", "c"], rounds: 2)
        for _ in 0 ..< 40 {
            await open("pad", in: house)
            await house.advance(days: 1)
        }
        #expect(await house.cloud.sharedZones(of: rae.account).count == 2, "the shelves the new phone reads were left")
        #expect(await house.cloud.zones(of: rae.account).count == 1, "the shelf the new phone uses was deleted")
        await house.refresh(["b2"])
        #expect(await house.status("b2") == .active)
    }

    @Test func aPersonBackOnANewDeviceAfterTheDeletionKeepsTheirNewShelfFromTheOldPhone() async throws {
        let house = await CloudHouse()
        try await house.foundHousehold(["a", "b"])
        try await house.put("b", .recipe, .random(), "soup")
        await house.refresh(["b"])
        let rae = await house.phone("b")
        try await house.leave("b")
        await open("b", in: house)
        await house.refresh(["a"], rounds: 2)
        await house.advance(days: 31)
        // The opening's own refresh only looks. A household screen is opened, and that one deletes.
        await open("b", in: house)
        await house.refresh(["b"])
        #expect(await house.cloud.zones(of: rae.account).isEmpty)
        await house.refresh(["a"], rounds: 2)
        try await house.join("pad", host: "a", as: rae.member, account: rae.account)
        await house.refresh(["pad", "a"], rounds: 3)
        try await house.put("pad", .recipe, .random(), "stew")
        await house.refresh(["pad", "a"], rounds: 2)
        #expect(await house.cloud.zones(of: rae.account).count == 1)
        await house.advance(days: 1)
        for _ in 0 ..< 4 {
            await open("b", in: house)
            await house.advance(days: 1)
        }
        #expect(await house.cloud.zones(of: rae.account).count == 1, "the old phone deleted the shelf the iPad uses")
        #expect(await house.cloud.sharedZones(of: rae.account).count == 1, "the old phone left the shelf the iPad reads")
        await house.refresh(["pad"])
        #expect(await house.status("pad") == .active)
    }
}
