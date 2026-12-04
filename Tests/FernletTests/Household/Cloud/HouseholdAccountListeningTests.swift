// HouseholdAccountListeningTests.swift
// What an account is asked to hear of, when it is taken back, and what coming in does to an earlier going
// (plan section 2 "Keeping the subscription", section 18 "The device and the person").

@testable import CloudKitSync
import FernletDomainModel
import Foundation
import Testing

private typealias Home = HouseholdAccountHome

@Suite struct HouseholdAccountListeningTests {
    private let shared = HouseholdCloudLimits.sharedSubscription
    private let ownShelf = HouseholdPush.ownSubscriptionID(forShelf: Home.home.shelf)
    private let ownDrawer = HouseholdPush.drawerSubscriptionID(forDrawer: Home.home.drawer)

    // MARK: - What is saved

    @Test func aPersonWithOneDeviceListensToTheSharedDatabaseOnly() async throws {
        let home = await Home()
        try await home.live(Home.home)
        await home.phone.listen(home.listening())
        #expect(await home.cloud.subscriptions(of: Home.rae) == [HouseholdCloudSubscription(id: shared, scope: .sharedDatabase)])
    }

    @Test func withAnotherDeviceInTheOwnShelfAndDrawerAreListenedToAsWellAndTheBlocksAreNot() async throws {
        let home = await Home()
        try await home.live(Home.home)
        await home.phone.listen(home.listening(another: true))
        #expect(await home.cloud.subscriptions(of: Home.rae) == [
            HouseholdCloudSubscription(id: ownDrawer, scope: .ownZone(Home.home.drawer)),
            HouseholdCloudSubscription(id: ownShelf, scope: .ownZone(Home.home.shelf)),
            HouseholdCloudSubscription(id: shared, scope: .sharedDatabase),
        ].sorted { $0.id < $1.id })
    }

    @Test func aDrawerThatIsNotThereYetDoesNotCostTheShelfsSubscription() async throws {
        let home = await Home()
        try await home.make([Home.home.shelf])
        await home.phone.listen(home.listening(another: true))
        #expect(await home.subscriptions() == [ownShelf, shared].sorted())
        #expect(await !home.phone.keeper.wasRefused)
    }

    @Test func aShelfThatIsNotThereDoesNotCostTheDrawersSubscription() async throws {
        let home = await Home()
        try await home.make([Home.home.drawer])
        await home.phone.listen(home.listening(another: true))
        #expect(await home.subscriptions() == [ownDrawer, shared].sorted())
    }

    @Test func askingAtEveryLaunchLeavesOneOfEach() async throws {
        let home = await Home()
        try await home.live(Home.home)
        for device in [home.phone, home.pad, home.phone.restarted(), home.pad.restarted()] {
            await device.listen(home.listening(another: true))
        }
        #expect(await home.subscriptions() == [ownDrawer, ownShelf, shared].sorted())
    }

    @Test func eachLaunchSavesAgainWhatTheOtherDeviceMayHaveRemoved() async throws {
        let home = await Home()
        try await home.live(Home.home)
        await home.phone.listen(home.listening())
        try await home.maker(Home.rae).removeSubscriptions(shared: [shared], own: [])
        await home.phone.restarted().listen(home.listening())
        #expect(await home.subscriptions() == [shared])
    }

    @Test func movedNamesAreListenedToWhereShelvesMoveAndNowhereElse() async throws {
        let zones = Home.zones("a", moved: ["c", "d"])
        for wayIn in HouseholdWayInKind.allCases {
            let home = await Home(settings: HouseholdCloudSettings(wayIn: wayIn))
            try await home.make([zones.shelf, zones.movedShelves[0], zones.movedShelves[1], zones.drawer])
            await home.phone.listen(home.listening(zones, another: true))
            let newest = HouseholdPush.ownSubscriptionID(forShelf: zones.movedShelves[1])
            let wanted = wayIn == .byLink ? [ownShelf, newest, ownDrawer, shared] : [ownShelf, ownDrawer, shared]
            #expect(await home.subscriptions() == wanted.sorted())
        }
    }

    // MARK: - Refused, and not asked

    @Test func aRefusalIsRecordedAndNeverThrownAndALaterSaveClearsIt() async throws {
        let home = await Home()
        try await home.live(Home.home)
        home.phone.tap.refuse(.saveSubscriptions)
        await home.phone.listen(home.listening(another: true))
        #expect(await home.phone.keeper.wasRefused)
        #expect(await home.subscriptions().isEmpty)
        home.phone.tap.reset()
        await home.phone.listen(home.listening(another: true))
        #expect(await !home.phone.keeper.wasRefused)
        #expect(await home.subscriptions().count == 3)
    }

    @Test func theSharedOneRefusedStillLeavesTheOwnOnes() async throws {
        let home = await Home()
        try await home.live(Home.home)
        home.phone.tap.fail(2, with: .refused(code: 15))
        await home.phone.listen(home.listening(another: true))
        #expect(await home.subscriptions() == [ownDrawer, ownShelf].sorted())
    }

    @Test func aNetworkThatIsNotThereIsNoRefusal() async throws {
        let home = await Home()
        try await home.live(Home.home)
        home.phone.tap.refuse(.saveSubscriptions, with: .unreachable)
        await home.phone.listen(home.listening())
        #expect(await !home.phone.keeper.wasRefused)
    }

    @Test func underAnotherAccountNothingIsSavedInEither() async throws {
        let home = await Home()
        try await home.live(Home.home)
        await home.cloud.signIn("rae-phone", as: Home.kit)
        await home.phone.listen(home.listening(another: true, access: home.access()))
        #expect(await home.subscriptions(Home.kit).isEmpty)
        #expect(await home.subscriptions(Home.rae).isEmpty)
        #expect(home.phone.tap.calls == [.account])
    }

    @Test func signedOutRestrictedOrUnknownNothingIsSavedAndNothingIsHeldAgainstIt() async throws {
        let home = await Home()
        try await home.live(Home.home)
        await home.cloud.signIn("rae-phone", as: nil)
        await home.phone.listen(home.listening(another: true))
        await home.cloud.signIn("rae-phone", as: Home.rae)
        await home.cloud.setRestricted(Home.rae, true)
        await home.phone.listen(home.listening(another: true))
        await home.cloud.setRestricted(Home.rae, false)
        await home.cloud.setAccountUnknown("rae-phone", true)
        await home.phone.listen(home.listening(another: true))
        #expect(home.phone.tap.calls == [.account, .account, .account])
        #expect(await home.subscriptions().isEmpty)
        #expect(await !home.phone.keeper.wasRefused)
    }

    @Test func inADecoyNothingIsAskedAtAll() async throws {
        let home = await Home()
        try await home.live(Home.home)
        home.phone.gate.set(false)
        await home.phone.listen(home.listening(another: true))
        #expect(home.phone.tap.calls.isEmpty)
    }

    @Test func namesThatAreNoHouseholdZonesAreNeverAskedAbout() async throws {
        let home = await Home()
        for name in Home.strangers {
            let zones = HouseholdOwnZoneNames(shelf: name, drawer: Home.home.drawer, blocks: Home.home.blocks)
            await home.phone.listen(home.listening(zones, another: true))
            await home.phone.wentOut(home.going(zones, access: home.access()))
        }
        #expect(home.phone.tap.calls.isEmpty)
        #expect(home.phone.files.loadGoing() == nil)
    }

    @Test func aDeviceOutsideAnyHouseholdAsksNothingAtItsOpenings() async throws {
        let home = await Home()
        try await home.live(Home.home)
        await home.pad.listen(home.listening(another: true))
        let before = await home.end()
        for _ in 0 ..< 3 { await home.phone.restarted().finish() }
        #expect(await home.phone.runWipe() == .nothingPending)
        #expect(home.phone.tap.calls.isEmpty)
        #expect(await home.end() == before)
    }

    /// The decoy rule is "neither saved nor removed": from the moment the gate closes nothing more goes out.
    @Test func oneThatBecomesADecoyBetweenAnyTwoRequestsAsksNothingMore() async throws {
        for goes in [false, true] {
            for number in 1 ... 8 {
                let home = await Home()
                try await home.live(Home.home)
                let gate = home.phone.gate
                home.phone.tap.at(number) { gate.set(false) }
                await home.phone.keeper.listen(home.listening(another: true), isStillIn: { !goes })
                #expect(home.phone.tap.calls.count <= number, "asked \(home.phone.tap.calls) after a decoy began at \(number), goes: \(goes)")
            }
        }
    }

    // MARK: - Going while the save is under way

    @Test func aPersonWhoGoesWhileTheSaveIsUnderWayIsTakenBack() async throws {
        let home = await Home()
        try await home.live(Home.home)
        await home.phone.keeper.listen(home.listening(another: true), isStillIn: { false })
        #expect(await home.subscriptions().isEmpty)
    }

    @Test func whetherThePersonIsStillInIsAskedAfterTheSaveAndNotBefore() async throws {
        let home = await Home()
        try await home.live(Home.home)
        let wasSavedFirst = HouseholdTestFlag()
        let cloud = home.cloud
        await home.phone.keeper.listen(home.listening(another: true), isStillIn: {
            if await cloud.subscriptions(of: Home.rae).count == 3 { wasSavedFirst.set() }
            return true
        })
        #expect(wasSavedFirst.isSet)
        #expect(await home.subscriptions().count == 3)
    }

    @Test func takenBackWhileAnotherHouseholdIsInTheAccountTheSharedOneStays() async throws {
        let home = await Home()
        try await home.live(Home.home)
        try await home.live(Home.cabin)
        await home.pad.listen(home.listening(Home.cabin, joining: "cabin", another: true))
        await home.phone.keeper.listen(home.listening(another: true), isStillIn: { false })
        let cabin = [HouseholdPush.ownSubscriptionID(forShelf: Home.cabin.shelf), HouseholdPush.drawerSubscriptionID(forDrawer: Home.cabin.drawer)]
        #expect(await home.subscriptions() == (cabin + [shared]).sorted())
    }

    @Test func aSaveWhoseAnswerIsLostIsTakenBackTooWhenThePersonWent() async throws {
        let home = await Home()
        try await home.live(Home.home)
        home.phone.tap.lose(2)
        await home.phone.keeper.listen(home.listening(another: true), isStillIn: { false })
        #expect(await home.subscriptions().isEmpty)
    }

    @Test func aListeningAndAGoingAskedAtOnceNeverMixTheirRequests() async throws {
        let home = await Home()
        try await home.live(Home.home)
        let sams = try await home.letIn(to: "hh-" + String(repeating: "1", count: 32), of: Home.sam)
        home.phone.tap.at(2) { for _ in 0 ..< 50 { await Task.yield() } }
        let keeper = home.phone.keeper
        let wish = home.listening(another: true)
        let going = home.going(joining: "gone", access: home.access(), others: [sams])
        async let listening: Void = keeper.listen(wish, isStillIn: { true })
        async let leaving: Void = keeper.personWentOut(going, now: Home.start)
        _ = await (listening, leaving)
        let calls = home.phone.tap.calls
        let saves = calls.indices.filter { calls[$0] == .saveSubscriptions }
        let removal = try #require(calls.firstIndex(of: .removeSubscriptions))
        #expect(saves.count == 3)
        #expect(saves.allSatisfy { $0 < removal } || saves.allSatisfy { $0 > removal })
        let first = try #require(saves.first), last = try #require(saves.last)
        #expect(last - first == 2, "another request got in between two saves: \(calls)")
    }

    // MARK: - Coming in ends an earlier going

    @Test func comingBackIntoTheSameHouseholdEndsTheOldGoing() async throws {
        let home = await Home()
        try await home.live(Home.home)
        let sams = try await home.letIn(to: Home.zones("1").shelf, of: Home.sam)
        home.phone.tap.refuse(.removeSubscriptions)
        home.phone.tap.refuse(.leave)
        await home.phone.wentOut(home.going(access: home.access(), others: [sams]))
        #expect(home.phone.files.loadGoing()?.sharesDone == false)
        home.phone.tap.reset()
        await home.advance(Home.hour)
        await home.phone.listen(home.listening(joining: "second", another: true, access: home.access()))
        #expect(home.phone.files.loadGoing() == nil)
        for _ in 0 ..< 2 { await home.phone.restarted().finish() }
        #expect(await home.subscriptions().count == 3)
        #expect(await home.cloud.sharedZones(of: Home.rae) == [home.server(Home.zones("1").shelf, of: Home.sam)])
    }

    /// Which roster a going came from can still change (plan section 4, rules 2 and 3): the coming-in that
    /// was thought ended is listened for again, under the same id. Then the person is in, and nothing is owed.
    @Test func listeningForTheVeryComingInThatWasThoughtEndedEndsTheGoingToo() async throws {
        let home = await Home()
        try await home.live(Home.home)
        let sams = try await home.letIn(to: Home.zones("1").shelf, of: Home.sam)
        home.phone.tap.refuse(.leave)
        home.phone.tap.refuse(.removeSubscriptions)
        await home.phone.wentOut(home.going(access: home.access(), others: [sams]))
        home.phone.tap.reset()
        await home.phone.listen(home.listening(access: home.access()))
        await home.phone.restarted().finish()
        #expect(await home.subscriptions() == [shared])
        #expect(await home.cloud.sharedZones(of: Home.rae).count == 1)
    }

    /// Added again in person where there is no network. The next opening tries what is pending before anything
    /// else, so a going that coming in has not ended by then leaves the shares of somebody who is in.
    @Test func comingBackWithNoNetworkEndsTheOldGoingBeforeAnythingOfItIsTriedAgain() async throws {
        let home = await Home()
        try await home.live(Home.home)
        let sams = try await home.letIn(to: Home.zones("1").shelf, of: Home.sam)
        home.phone.tap.refuse(.leave)
        await home.phone.wentOut(home.going(access: home.access(), others: [sams]))
        home.phone.tap.reset()
        await home.cloud.setOffline("rae-phone", true)
        await home.advance(Home.hour)
        await home.phone.listen(home.listening(joining: "second", access: home.access()))
        await home.cloud.setOffline("rae-phone", false)
        await home.phone.restarted().finish()
        #expect(await home.cloud.sharedZones(of: Home.rae).count == 1, "the shares of a person who is in were left")
    }

    /// The same shelf's name, joined again under another Apple Account: what the first account is owed stays owed.
    @Test func comingBackUnderAnotherAccountDoesNotEndWhatTheFirstIsOwed() async throws {
        let home = await Home()
        try await home.live(Home.home)
        let sams = try await home.letIn(to: Home.zones("1").shelf, of: Home.sam)
        home.phone.tap.refuse(.leave)
        await home.phone.wentOut(home.going(access: home.access(), others: [sams]))
        home.phone.tap.reset()
        await home.cloud.signIn("rae-phone", as: Home.kit)
        await home.phone.listen(home.listening(joining: "second", access: home.access(of: Home.kit)))
        #expect(home.phone.files.loadGoing() != nil)
        await home.cloud.signIn("rae-phone", as: Home.rae)
        await home.phone.restarted().finish()
        #expect(await home.cloud.sharedZones(of: Home.rae).isEmpty)
    }

    @Test func joiningAnotherHouseholdTakesTheOldOnesOwnZoneSubscriptionsAway() async throws {
        let home = await Home()
        try await home.live(Home.home)
        await home.phone.listen(home.listening(another: true))
        home.phone.tap.refuse(.removeSubscriptions)
        await home.phone.wentOut(home.going(access: home.access()))
        home.phone.tap.reset()
        try await home.live(Home.cabin)
        await home.phone.listen(home.listening(Home.cabin, joining: "cabin", access: home.access(Home.cabin.shelf)))
        #expect(await home.subscriptions() == [shared])
    }

    @Test func joiningAnotherHouseholdFirstFinishesLeavingTheOldOnesShares() async throws {
        let home = await Home()
        try await home.live(Home.home)
        let sams = try await home.letIn(to: Home.zones("1").shelf, of: Home.sam)
        home.phone.tap.refuse(.leave)
        await home.phone.wentOut(home.going(access: home.access(), others: [sams]))
        home.phone.tap.reset()
        try await home.live(Home.cabin)
        try await home.letIn(to: Home.zones("2").shelf, of: Home.kit)
        await home.phone.listen(home.listening(Home.cabin, joining: "cabin", another: true, access: home.access(Home.cabin.shelf)))
        #expect(await home.cloud.sharedZones(of: Home.rae) == [home.server(Home.zones("2").shelf, of: Home.kit)])
        #expect(await home.subscriptions().contains(shared))
        let calls = home.phone.tap.calls
        let left = try #require(calls.firstIndex(of: .leave)), saved = try #require(calls.firstIndex(of: .saveSubscriptions))
        #expect(left < saved)
    }

    @Test func joiningAnotherHouseholdLeavesItsSubscriptionAloneAtEveryLaterOpening() async throws {
        let home = await Home()
        try await home.make([Home.home.drawer])
        home.phone.tap.refuse(.removeSubscriptions)
        await home.phone.wentOut(home.going(access: home.access()))
        home.phone.tap.reset()
        await home.phone.listen(home.listening(Home.cabin, joining: "cabin", access: home.access(Home.cabin.shelf)))
        for _ in 0 ..< 3 {
            await home.advance(Home.hour)
            await home.phone.restarted().finish()
        }
        #expect(await home.subscriptions() == [shared])
    }

    @Test func oldSharesThatCouldNotBeLeftOnJoiningAnotherHouseholdAreLeftAtALaterOpening() async throws {
        let home = await Home()
        let sams = try await home.letIn(to: Home.zones("1").shelf, of: Home.sam)
        home.phone.tap.refuse(.leave)
        await home.phone.wentOut(home.going(access: home.access(), others: [sams]))
        await home.phone.listen(home.listening(Home.cabin, joining: "cabin", access: home.access(Home.cabin.shelf)))
        #expect(await home.cloud.sharedZones(of: Home.rae).count == 1)
        home.phone.tap.reset()
        await home.phone.restarted().finish()
        #expect(await home.cloud.sharedZones(of: Home.rae).isEmpty)
        #expect(await home.subscriptions() == [shared])
    }

    @Test func listeningUnderOneAccountSettlesNothingThatIsOwedToAnother() async throws {
        let home = await Home()
        try await home.make([Home.home.shelf])
        await home.phone.listen(home.listening(access: home.access()))
        home.phone.tap.refuse(.removeSubscriptions)
        await home.phone.wentOut(home.going(access: home.access()))
        home.phone.tap.reset()
        // The phone is signed in to Kit's account and joins a household there.
        await home.cloud.signIn("rae-phone", as: Home.kit)
        await home.phone.listen(home.listening(Home.cabin, joining: "cabin", access: home.access(Home.cabin.shelf, of: Home.kit)))
        #expect(await home.subscriptions(Home.kit) == [shared])
        await home.cloud.signIn("rae-phone", as: Home.rae)
        await home.phone.restarted().finish()
        #expect(await home.subscriptions(Home.rae).isEmpty, "Rae's account goes on hearing of a household she left")
        #expect(await home.subscriptions(Home.kit) == [shared])
    }
}
