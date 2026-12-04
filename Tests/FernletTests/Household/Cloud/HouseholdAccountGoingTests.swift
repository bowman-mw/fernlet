// HouseholdAccountGoingTests.swift
// A person who is out on every device: the subscriptions, the others' shares, and the dates that are noted
// for the shelf (plan section 2 "Keeping the subscription", section 18 "The device and the person").

@testable import CloudKitSync
import FernletDomainModel
import Foundation
import Testing

private typealias Home = HouseholdAccountHome

/// Rae's account in full: her home with Sam and Zoe, a share of Kit's from elsewhere, and everything heard of.
private struct GoingHome {
    static let sams = Home.zones("1").shelf, zoes = Home.zones("2").shelf, kits = Home.zones("3").shelf

    let home: HouseholdAccountHome
    let going: HouseholdGoing

    init(settings: HouseholdCloudSettings = HouseholdCloudSettings()) async throws {
        home = await HouseholdAccountHome(settings: settings)
        try await home.live(Home.home)
        let sam = try await home.letIn(to: Self.sams, of: Home.sam)
        let zoe = try await home.letIn(to: Self.zoes, of: Home.zoe)
        try await home.letIn(to: Self.kits, of: Home.kit)
        await home.phone.listen(home.listening(another: true, access: home.access()))
        home.phone.tap.reset()
        going = home.going(access: home.access(), others: [sam, zoe])
    }

    /// What is left of Rae's account once the going is done.
    func isDone() async -> Bool {
        let record = home.phone.files.loadGoing()
        let shares = await home.cloud.sharedZones(of: Home.rae)
        let heard = await home.subscriptions()
        return heard.isEmpty && shares == [home.server(Self.kits, of: Home.kit)] && record?.subscriptionsDone == true
            && record?.sharesDone == true
    }
}

@Suite struct HouseholdAccountGoingTests {
    private let shared = HouseholdCloudLimits.sharedSubscription

    // MARK: - What a going does

    @Test func theSubscriptionsGoFirstAndThenTheShares() async throws {
        let it = try await GoingHome()
        await it.home.phone.wentOut(it.going)
        #expect(await it.isDone())
        let changes = await it.home.changes(by: "rae-phone").filter { $0.call != .saveSubscriptions }
        #expect(changes.map(\.call) == [.removeSubscriptions, .leave, .leave])
        #expect(Set(changes.dropFirst().compactMap(\.zone)) == [it.home.server(GoingHome.sams, of: Home.sam), it.home.server(GoingHome.zoes, of: Home.zoe)])
    }

    @Test func theShelfAndThePrivateZonesStayAsTheyAre() async throws {
        let it = try await GoingHome()
        let before = await it.home.end().records
        await it.home.phone.wentOut(it.going)
        #expect(await it.home.end().records == before)
        #expect(await it.home.cloud.share(of: it.home.server(Home.home.shelf)) != nil)
    }

    @Test func onlyShelvesAreLeftAndNothingElseTheSamePeopleShare() async throws {
        let it = try await GoingHome()
        for name in ["photos", "hh-" + String(repeating: "A", count: 32), "hh-" + String(repeating: "1", count: 31)] {
            await it.home.cloud.plantZone(it.home.server(name, of: Home.sam))
            let share = try await it.home.maker(Home.sam).makeShare(on: name, shape: .wholeZone, openToLink: true)
            try await it.home.maker(Home.rae).join(link: share.link, expecting: it.home.server(name, of: Home.sam))
        }
        await it.home.phone.wentOut(it.going)
        #expect(await it.home.cloud.sharedZones(of: Home.rae).count == 4)
        #expect(await !it.home.cloud.sharedZones(of: Home.rae).contains(it.home.server(GoingHome.sams, of: Home.sam)))
    }

    /// A family that founds its household again has the same people in both.
    @Test func aPersonWhoIsInTwoHouseholdsWithThisOneIsLeftInTheOneThatEndedOnly() async throws {
        let it = try await GoingHome()
        let samsOther = Home.zones("9").shelf
        try await it.home.live(Home.cabin)
        try await it.home.letIn(to: samsOther, of: Home.sam)
        await it.home.phone.wentOut(it.going)
        let shares = await it.home.cloud.sharedZones(of: Home.rae)
        #expect(!shares.contains(it.home.server(GoingHome.sams, of: Home.sam)))
        #expect(shares.contains(it.home.server(samsOther, of: Home.sam)), "Sam's shelf of the other household was left too")
    }

    /// The iPad was shut while everybody began anew: it learns of the old household's end weeks later.
    @Test func theOtherDeviceLearningLateOfAnOldHouseholdsEndLeavesTheNewOneAlone() async throws {
        let it = try await GoingHome()
        await it.home.phone.wentOut(it.going)
        await it.home.advance(14 * Home.day)
        let samsOther = Home.zones("9").shelf
        try await it.home.live(Home.cabin)
        try await it.home.letIn(to: samsOther, of: Home.sam)
        await it.home.phone.listen(it.home.listening(Home.cabin, joining: "cabin", access: it.home.access(Home.cabin.shelf)))
        await it.home.pad.wentOut(it.going)
        #expect(await it.home.subscriptions().contains(shared))
        #expect(await it.home.cloud.sharedZones(of: Home.rae).contains(it.home.server(samsOther, of: Home.sam)))
    }

    @Test func aGoingWhileAnotherHouseholdIsInTheAccountKeepsTheSharedSubscriptionAndThatOnesShares() async throws {
        let it = try await GoingHome()
        try await it.home.live(Home.cabin)
        await it.home.pad.listen(it.home.listening(Home.cabin, joining: "cabin", another: true))
        await it.home.phone.wentOut(it.going)
        let cabin = [HouseholdPush.ownSubscriptionID(forShelf: Home.cabin.shelf), HouseholdPush.drawerSubscriptionID(forDrawer: Home.cabin.drawer)]
        #expect(await it.home.subscriptions() == (cabin + [shared]).sorted())
        #expect(await it.home.cloud.sharedZones(of: Home.rae) == [it.home.server(GoingHome.kits, of: Home.kit)])
    }

    @Test func aShelfLeftOverFromAMoveIsNotAnotherHousehold() async throws {
        let zones = Home.zones("a", moved: ["c", "d"])
        let home = await Home(settings: HouseholdCloudSettings(wayIn: .byLink))
        try await home.make([zones.shelf, zones.movedShelves[0], zones.movedShelves[1], zones.drawer])
        await home.phone.listen(home.listening(zones, another: true))
        await home.phone.wentOut(home.going(zones, access: home.access(zones.movedShelves[1])))
        #expect(await home.subscriptions().isEmpty)
    }

    @Test func zonesThatOnlyLookLikeAShelfDoNotKeepTheSubscription() async throws {
        let it = try await GoingHome()
        for name in Home.strangers { await it.home.cloud.plantZone(it.home.server(name)) }
        await it.home.cloud.plantZone(it.home.server(Home.cabin.drawer))
        await it.home.cloud.plantZone(it.home.server(Home.cabin.blocks))
        await it.home.phone.wentOut(it.going)
        #expect(await it.home.subscriptions().isEmpty)
    }

    @Test func doingItTwiceDoesNothingMore() async throws {
        let it = try await GoingHome()
        await it.home.phone.wentOut(it.going)
        await it.home.cloud.clearLog()
        // Another device of the account's, outside this household, listens for a household of its own.
        try await it.home.maker(Home.rae).saveSubscriptions([HouseholdCloudSubscription(id: shared, scope: .sharedDatabase)])
        try await it.home.letIn(to: GoingHome.sams, of: Home.sam)
        for _ in 0 ..< 3 {
            let phone = it.home.phone.restarted()
            await phone.finish()
            await phone.wentOut(it.going)
        }
        #expect(await it.home.changes(by: "rae-phone").isEmpty)
        #expect(await it.home.subscriptions() == [shared])
    }

    @Test func aDeviceThatWasNeverToldOfAGoingDoesNothingForIt() async throws {
        let it = try await GoingHome()
        await it.home.phone.wentOut(it.going)
        let before = await it.home.end()
        await it.home.pad.finish()
        #expect(it.home.pad.tap.calls.isEmpty)
        #expect(await it.home.end() == before)
    }

    // MARK: - Written down first, and tried until done

    @Test func itIsWrittenDownBeforeAnythingIsAsked() async throws {
        let it = try await GoingHome()
        let files = it.home.phone.files
        let wasWritten = HouseholdTestFlag()
        it.home.phone.tap.at(1) { if files.loadGoing() != nil { wasWritten.set() } }
        await it.home.phone.wentOut(it.going)
        #expect(wasWritten.isSet)
    }

    @Test func withNoWayInOfItsOwnOnlyTheAccountIsAskedBeforeItIsWrittenDown() async throws {
        let it = try await GoingHome()
        let files = it.home.phone.files
        let wasWritten = HouseholdTestFlag()
        it.home.phone.tap.at(2) { if files.loadGoing() != nil { wasWritten.set() } }
        let going = HouseholdGoing(joining: it.going.joining, ownZones: it.going.ownZones, ownAccess: nil, otherShelves: it.going.otherShelves)
        await it.home.phone.wentOut(going)
        #expect(it.home.phone.tap.calls.first == .account)
        #expect(wasWritten.isSet)
        #expect(await it.isDone())
    }

    @Test func offlineItIsWrittenDownAndDoneAtALaterOpeningWithoutBeingToldAgain() async throws {
        let it = try await GoingHome()
        await it.home.cloud.setOffline("rae-phone", true)
        await it.home.phone.wentOut(it.going)
        await it.home.phone.restarted().finish()
        #expect(await it.home.subscriptions().count == 3)
        await it.home.cloud.setOffline("rae-phone", false)
        await it.home.phone.restarted().finish()
        #expect(await it.isDone())
    }

    @Test func aRemovalThatFailsIsTriedAgainAndTheSharesDoNotWaitForIt() async throws {
        let it = try await GoingHome()
        it.home.phone.tap.refuse(.removeSubscriptions, with: .unreachable)
        await it.home.phone.wentOut(it.going)
        #expect(await it.home.cloud.sharedZones(of: Home.rae).count == 1)
        #expect(await it.home.subscriptions().count == 3)
        it.home.phone.tap.reset()
        await it.home.phone.restarted().finish()
        #expect(await it.isDone())
        #expect(!it.home.phone.tap.calls.contains(.leave))
    }

    @Test func sharesThatCouldNotBeLeftAreLeftLaterAndTheSubscriptionsAreNotRemovedAgain() async throws {
        let it = try await GoingHome()
        it.home.phone.tap.refuse(.leave, with: .unreachable)
        await it.home.phone.wentOut(it.going)
        it.home.phone.tap.reset()
        await it.home.phone.restarted().finish()
        #expect(await it.isDone())
        #expect(!it.home.phone.tap.calls.contains(.removeSubscriptions))
    }

    @Test func oneShareThatCanNeverBeLeftDoesNotKeepTheOthersFromBeingLeft() async throws {
        let it = try await GoingHome()
        await it.home.cloud.setUnreachable(it.home.server(GoingHome.sams, of: Home.sam), true)
        await it.home.phone.wentOut(it.going)
        for _ in 0 ..< 3 { await it.home.phone.restarted().finish() }
        #expect(await !it.home.cloud.sharedZones(of: Home.rae).contains(it.home.server(GoingHome.zoes, of: Home.zoe)),
                "a share that cannot be left keeps every later one")
    }

    @Test func failingAtAnySingleRequestItEndsTheSameAtTheNextOpening() async throws {
        for isLost in [false, true] {
            for number in 1 ... 16 {
                let it = try await GoingHome()
                if isLost { it.home.phone.tap.lose(number) } else { it.home.phone.tap.fail(number) }
                await it.home.phone.wentOut(it.going)
                it.home.phone.tap.reset()
                await it.home.advance(Home.hour)
                await it.home.phone.restarted().finish()
                #expect(await it.isDone(), "request \(number), lost: \(isLost)")
                #expect(it.home.phone.files.loadGoing()?.looks ?? 0 >= 1)
            }
        }
    }

    @Test func aPauseICloudAsksForEndsTheTryAndItIsDoneLater() async throws {
        let it = try await GoingHome()
        it.home.phone.tap.fail(2, with: .pause(seconds: 120))
        await it.home.phone.wentOut(it.going)
        #expect(it.home.phone.tap.calls.count == 2, "asked on after a pause: \(it.home.phone.tap.calls)")
        it.home.phone.tap.reset()
        await it.home.advance(Home.hour)
        await it.home.phone.restarted().finish()
        #expect(await it.isDone())
    }

    @Test func aDecoyThatBeginsBetweenAnyTwoRequestsLetsNothingMoreOutAndAnOrdinaryOpeningFinishes() async throws {
        for number in 1 ... 16 {
            let it = try await GoingHome()
            let gate = it.home.phone.gate
            it.home.phone.tap.at(number) { gate.set(false) }
            await it.home.phone.wentOut(it.going)
            #expect(it.home.phone.tap.calls.count <= number, "asked \(it.home.phone.tap.calls) after a decoy began at \(number)")
            it.home.phone.tap.reset()
            gate.set(false)
            await it.home.phone.restarted().finish()
            #expect(it.home.phone.tap.calls.isEmpty)
            gate.set(true)
            await it.home.advance(Home.hour)
            await it.home.phone.restarted().finish()
            #expect(await it.isDone())
        }
    }

    // MARK: - Accounts

    @Test func underAnotherAccountItWaitsAndIsDoneWhenTheFirstIsBack() async throws {
        let it = try await GoingHome()
        await it.home.cloud.signIn("rae-phone", as: Home.kit)
        await it.home.phone.wentOut(it.going)
        await it.home.phone.restarted().finish()
        #expect(Set(it.home.phone.tap.calls) == [.account])
        #expect(await it.home.subscriptions().count == 3)
        await it.home.cloud.signIn("rae-phone", as: Home.rae)
        await it.home.phone.restarted().finish()
        #expect(await it.isDone())
    }

    @Test func signedOutAndWithNoWayInOfItsOwnNothingIsWrittenUnderAnUnknownAccount() async throws {
        let it = try await GoingHome()
        await it.home.cloud.signIn("rae-phone", as: nil)
        let going = HouseholdGoing(joining: it.going.joining, ownZones: it.going.ownZones, ownAccess: nil, otherShelves: it.going.otherShelves)
        await it.home.phone.wentOut(going)
        #expect(it.home.phone.files.loadGoing() == nil)
        await it.home.cloud.signIn("rae-phone", as: Home.rae)
        await it.home.phone.restarted().wentOut(going)
        #expect(await it.isDone())
    }

    /// The app was asleep between two requests and another account is signed in when it wakes.
    @Test func anotherAccountSignedInBetweenAnyTwoRequestsIsNotTouched() async throws {
        for number in 1 ... 16 {
            let it = try await GoingHome()
            try await it.home.maker(Home.kit).saveSubscriptions([HouseholdCloudSubscription(id: shared, scope: .sharedDatabase)])
            try await it.home.letIn(Home.kit, to: GoingHome.sams, of: Home.sam)
            let cloud = it.home.cloud
            it.home.phone.tap.at(number) { await cloud.signIn("rae-phone", as: Home.kit) }
            await it.home.phone.wentOut(it.going)
            // What is under way as it changes cannot be called back. Nothing after it may go out.
            let calls = it.home.phone.tap.calls
            let later = calls.dropFirst(number).filter { $0 == .removeSubscriptions || $0 == .leave }
            #expect(later.isEmpty, "\(later) went out under another account that came at \(number): \(calls)")
        }
    }

    /// The same, and the other account holds nothing of the kind: what "is not there" there is still here.
    @Test func whatWasAskedOfAnotherAccountByMistakeIsStillOwedToTheFirst() async throws {
        for number in 1 ... 16 {
            let it = try await GoingHome()
            let cloud = it.home.cloud
            it.home.phone.tap.at(number) { await cloud.signIn("rae-phone", as: "_acc-nobody") }
            await it.home.phone.wentOut(it.going)
            it.home.phone.tap.reset()
            await cloud.signIn("rae-phone", as: Home.rae)
            await it.home.advance(Home.hour)
            await it.home.phone.restarted().finish()
            #expect(await it.isDone(), "another account came at \(number)")
        }
    }

    /// A way in of a later version names its owner and nothing this build can read.
    private func laterWayIn(owner: String) -> Data {
        var bytes = Data([2])
        for field in [owner, "anything a later build says"] {
            bytes.append(UInt8(field.utf8.count >> 8))
            bytes.append(UInt8(field.utf8.count & 0xff))
            bytes.append(Data(field.utf8))
        }
        return bytes
    }

    @Test func aPersonKnownOnlyByOwnerIsLeftOnlyWhileTheAccountHoldsNoOtherHousehold() async throws {
        for hasAnother in [false, true] {
            let it = try await GoingHome()
            if hasAnother { try await it.home.live(Home.cabin) }
            let going = it.home.going(access: it.home.access(), others: [laterWayIn(owner: Home.sam)])
            await it.home.phone.wentOut(going)
            let samsLeft = await !it.home.cloud.sharedZones(of: Home.rae).contains(it.home.server(GoingHome.sams, of: Home.sam))
            #expect(samsLeft == !hasAnother, "another household: \(hasAnother)")
            #expect(await it.home.cloud.sharedZones(of: Home.rae).contains(it.home.server(GoingHome.zoes, of: Home.zoe)))
        }
    }

    /// Never back on this device in between: what the first going of a household still owes goes on with the next.
    @Test func aSecondGoingOfTheSameHouseholdCarriesWhatTheFirstStillOwes() async throws {
        let it = try await GoingHome()
        it.home.phone.tap.refuse(.leave, with: .unreachable)
        await it.home.phone.wentOut(it.going)
        await it.home.phone.wentOut(it.home.going(joining: "second", access: it.home.access()))
        it.home.phone.tap.reset()
        await it.home.phone.restarted().finish()
        #expect(await it.isDone())
    }

    // MARK: - Two goings, and coming back

    @Test func aSecondGoingDoesNotForgetWhatTheFirstStillOwes() async throws {
        let it = try await GoingHome()
        let kits = try #require(HouseholdCloudWayIn(owner: Home.kit, zone: GoingHome.kits, link: "https://www.icloud.com/share/0k")).bytes
        it.home.phone.tap.refuse(.leave, with: .unreachable)
        await it.home.phone.wentOut(it.going)
        await it.home.phone.listen(it.home.listening(Home.cabin, joining: "cabin", access: it.home.access(Home.cabin.shelf)))
        await it.home.phone.wentOut(it.home.going(Home.cabin, joining: "cabin", access: it.home.access(Home.cabin.shelf), others: [kits]))
        it.home.phone.tap.reset()
        for _ in 0 ..< 3 { await it.home.phone.restarted().finish() }
        #expect(await it.home.cloud.sharedZones(of: Home.rae).isEmpty, "the first household's shares are never left")
    }

    /// Section 18: the record of a going is dropped when a record on the shelf is newer than the newest one
    /// as the person went. Until then it goes on being tried, on a device that cannot see the roster move.
    @Test func sharesStillOwedAreNotLeftOnceThePersonIsBackOnTheirOtherDevice() async throws {
        let it = try await GoingHome()
        it.home.phone.tap.refuse(.leave, with: .unreachable)
        await it.home.phone.wentOut(it.going)
        it.home.phone.tap.reset()
        await it.home.advance(2 * Home.day)
        await it.home.pad.listen(it.home.listening(joining: "second", access: it.home.access()))
        await it.home.put(2, in: Home.home.shelf)
        await it.home.advance(Home.hour)
        let phone = it.home.phone.restarted()
        await phone.finish()
        await phone.wentOut(it.going)
        #expect(await it.home.cloud.sharedZones(of: Home.rae).count == 3, "the phone left the shares the iPad reads")
        #expect(await it.home.subscriptions() == [shared])
    }

    @Test func aSubscriptionStillOwedIsNotRemovedOnceThePersonIsBackOnTheirOtherDevice() async throws {
        let it = try await GoingHome()
        it.home.phone.tap.refuse(.removeSubscriptions, with: .unreachable)
        it.home.phone.tap.refuse(.leave, with: .unreachable)
        await it.home.phone.wentOut(it.going)
        it.home.phone.tap.reset()
        await it.home.advance(2 * Home.day)
        await it.home.pad.listen(it.home.listening(joining: "second", access: it.home.access()))
        await it.home.put(2, in: Home.home.shelf)
        await it.home.advance(Home.hour)
        await it.home.phone.restarted().finish()
        #expect(await it.home.subscriptions().contains(shared), "the phone took away what the iPad listens with")
    }

    // MARK: - The dates

    @Test func theFirstLookNotesTheNewestRowAndNoBirthClockOrShare() async throws {
        let it = try await GoingHome()
        await it.home.advance(Home.hour)
        await it.home.put(2, in: Home.home.shelf)
        let newest = await it.home.cloud.serverNow
        await it.home.advance(Home.hour)
        let shelf = it.home.server(Home.home.shelf)
        await it.home.cloud.plant("birth", payload: Data(), in: shelf)
        await it.home.cloud.plant("clock-" + UUID().uuidString.lowercased(), payload: Data(), in: shelf)
        await it.home.cloud.plant("cloudkit.zoneshare", payload: Data(), in: shelf)
        await it.home.cloud.forceDeleteShare(of: shelf)
        _ = try await it.home.maker(Home.rae).makeShare(on: Home.home.shelf, shape: .wholeZone, openToLink: false)
        await it.home.put(5, in: Home.home.drawer)
        await it.home.phone.wentOut(it.going)
        #expect(it.home.phone.files.loadGoing()?.newest == newest)
        #expect(it.home.phone.files.loadGoing()?.looks == 1)
    }

    @Test func theNewestIsFoundOnWhicheverPageItIsAndOnEveryShelfOfTheirs() async throws {
        let zones = Home.zones("a", moved: ["c"])
        let home = await Home(settings: HouseholdCloudSettings(wayIn: .byLink))
        await home.cloud.set { $0.pageSize = 2 }
        try await home.make([zones.shelf, zones.movedShelves[0], zones.drawer])
        for number in 1 ... 7 { await home.put(number, in: zones.shelf) }
        await home.advance(Home.hour)
        await home.put(1, in: zones.movedShelves[0])
        let newest = await home.cloud.serverNow
        await home.phone.wentOut(home.going(zones, access: home.access(zones.movedShelves[0])))
        #expect(home.phone.files.loadGoing()?.newest == newest)
    }

    @Test func anEmptyShelfIsALookThatFoundNothing() async throws {
        let home = await Home()
        try await home.make([Home.home.shelf])
        await home.phone.wentOut(home.going(access: home.access()))
        #expect(home.phone.files.loadGoing()?.looks == 1)
        #expect(home.phone.files.loadGoing()?.newest == nil)
    }

    @Test func theSecondLookIsAtAnotherOpeningWithinADayAndThereIsNoThird() async throws {
        let it = try await GoingHome()
        let first = await it.home.cloud.serverNow
        await it.home.phone.wentOut(it.going)
        await it.home.advance(30)
        await it.home.put(2, in: Home.home.shelf)
        await it.home.phone.restarted().finish()
        #expect(it.home.phone.files.loadGoing()?.newest == first, "the same opening is no second look")
        await it.home.advance(Home.hour)
        await it.home.phone.restarted().finish()
        #expect(it.home.phone.files.loadGoing()?.newest == first + 30)
        await it.home.put(3, in: Home.home.shelf)
        await it.home.advance(Home.hour)
        await it.home.phone.restarted().finish()
        #expect(it.home.phone.files.loadGoing()?.newest == first + 30, "a third look would take a coming back for a late sending")
    }

    @Test func aSecondLookMoreThanADayOnIsNotTaken() async throws {
        let it = try await GoingHome()
        let first = await it.home.cloud.serverNow
        await it.home.phone.wentOut(it.going)
        await it.home.advance(Home.day + 1)
        await it.home.put(2, in: Home.home.shelf)
        await it.home.phone.restarted().finish()
        #expect(it.home.phone.files.loadGoing()?.newest == first)
    }

    @Test func aFirstLookThatCouldNotBeTakenWithinADayIsNeverTaken() async throws {
        let it = try await GoingHome()
        it.home.phone.tap.refuse(.page, with: .unreachable)
        await it.home.phone.wentOut(it.going)
        it.home.phone.tap.reset()
        await it.home.advance(Home.day + 1)
        for _ in 0 ..< 2 { await it.home.phone.restarted().finish() }
        #expect(it.home.phone.files.loadGoing()?.looks == 0)
        #expect(await it.isDone())
    }

    // MARK: - The file

    /// The carrier forgets its state when its household goes; what a going owes the account outlives that.
    @Test func aGoingSurvivesTheProcessAndTheCarriersOwnWipeAndGoesWithItsOwn() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("household-going-" + UUID().uuidString, isDirectory: true)
        let file = HouseholdCloudStateFile(folder: folder)
        defer {
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: file.goingFile.folder)
        }
        #expect(file.loadGoing() == nil)
        #expect(file.saveGoing(nil))
        let it = try await GoingHome()
        func keeper() -> HouseholdCloudAccountKeeper {
            HouseholdCloudAccountKeeper(database: HouseholdFakeDatabase(cloud: it.home.cloud, device: "rae-phone"), settings: it.home.settings,
                                        goings: HouseholdCloudStateFile(folder: folder), wipes: HouseholdMemoryWipes(), now: { Home.start },
                                        accountTag: { nil }, mayContinue: { true })
        }
        await it.home.cloud.setOffline("rae-phone", true)
        await keeper().personWentOut(it.going, now: it.home.phone.clock.now)
        let record = try #require(file.loadGoing())
        #expect(record.joining == it.going.joining && record.looks == 0 && !record.sharesDone)
        #expect(HouseholdCloudStateFile(folder: folder).loadGoing() == record)
        #expect(file.wipe())
        #expect(file.loadGoing() == record)
        await it.home.cloud.setOffline("rae-phone", false)
        await keeper().finishWhatIsPending(now: it.home.phone.clock.now)
        #expect(file.loadGoing()?.sharesDone == true)
        #expect(await it.home.subscriptions().isEmpty)
        #expect(file.goingFile.wipe())
        #expect(HouseholdCloudStateFile(folder: folder).loadGoing() == nil)
        #expect(file.saveGoing(record))
        #expect(file.saveGoing(nil))
        #expect(file.loadGoing() == nil)
    }

    @Test func aGoingFileThatIsNoGoingOrFarTooLongIsNoGoing() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("household-going-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = HouseholdGoingFile(folder: folder)
        let url = folder.appendingPathComponent(HouseholdGoingFile.fileName)
        for bytes in [Data(), Data("not json".utf8), Data("{}".utf8), Data("[]".utf8), Data(repeating: 32, count: HouseholdGoingFile.maxBytes + 1)] {
            try bytes.write(to: url)
            #expect(file.loadGoing() == nil)
        }
        #expect(file.saveGoing(nil))
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    // MARK: - The account's mark

    @Test func aMarkIsTheAccountsOnlyAndNeverTakenForATagOrTurnedBack() {
        let mark = HouseholdAccountMark.mark(ofAccount: Home.rae)
        #expect(mark.hasPrefix("r-") && mark.utf8.count == 34)
        #expect(!mark.contains("rae"))
        #expect(mark == HouseholdAccountMark.mark(ofAccount: Home.rae))
        #expect(HouseholdAccountMark.matches(mark, tag: nil, account: Home.rae))
        #expect(HouseholdAccountMark.matches(mark, tag: "another tag", account: Home.rae))
        #expect(!HouseholdAccountMark.matches(mark, tag: mark, account: Home.kit))
        #expect(HouseholdAccountMark.matches("0f", tag: "0f", account: Home.kit))
        #expect(!HouseholdAccountMark.matches("0f", tag: nil, account: Home.rae))
        #expect(!HouseholdAccountMark.matches("0f", tag: "0e", account: Home.rae))
    }
}
