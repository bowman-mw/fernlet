// HouseholdAccountWipeTests.swift
// Delete Everything's part in iCloud: written down, tried until it is done, all of the account's and nobody
// else's, and what was made since the tap spared by iCloud's own dates (plan sections 2, 5 and 18).

@testable import CloudKitSync
import FernletDomainModel
@testable import FernletHousehold
import Foundation
import Testing

private typealias Home = HouseholdAccountHome

/// Rae's account in full: two households, others' shelves, and everything heard of.
private struct WipeHome {
    static let sams = Home.zones("1").shelf, kits = Home.zones("3").shelf

    let home: HouseholdAccountHome

    init(settings: HouseholdCloudSettings = HouseholdCloudSettings()) async throws {
        home = await HouseholdAccountHome(settings: settings)
        try await home.live(Home.home)
        try await home.live(Home.cabin)
        try await home.letIn(to: Self.sams, of: Home.sam)
        try await home.letIn(to: Self.kits, of: Home.kit)
        await home.pad.listen(home.listening(another: true))
        await home.pad.listen(home.listening(Home.cabin, joining: "cabin", another: true))
        await home.advance(Home.hour)
    }

    /// Only Rae's home, for the tests of what is spared.
    static func one(settings: HouseholdCloudSettings = HouseholdCloudSettings()) async throws -> HouseholdAccountHome {
        let home = await HouseholdAccountHome(settings: settings)
        try await home.live(Home.home)
        try await home.letIn(to: sams, of: Home.sam)
        await home.pad.listen(home.listening(another: true))
        await home.advance(Home.hour)
        return home
    }

    func isEmpty() async -> Bool {
        let end = await home.end()
        return end.records.isEmpty && end.subscriptions.isEmpty && end.shared.isEmpty
    }
}

/// What iCloud's clock is asked, and how.
private func clockRecords(of home: HouseholdAccountHome) async -> [String] {
    await home.end().records.values.flatMap { $0 }.filter { $0.hasPrefix("clock-") }
}

@Suite struct HouseholdAccountWipeTests {

    // MARK: - Written down

    @Test func withATagItIsWrittenDownOfflineAndNothingIsAsked() async throws {
        let home = await Home()
        home.phone.tag.set("0f0f")
        await home.cloud.setOffline("rae-phone", true)
        #expect(await home.phone.tapDeleteEverything())
        #expect(home.phone.wipes.load() == [HouseholdWipeRecord(tappedAt: Home.start, account: "0f0f")])
        #expect(Set(home.phone.tap.calls).isSubset(of: [.account]))
        #expect(home.phone.keeper.wipeIsPending)
    }

    @Test func withNoTagItIsWrittenDownUnderAMarkOfTheAccount() async throws {
        let home = await Home()
        #expect(await home.phone.tapDeleteEverything(knownAccount: Home.rae))
        #expect(home.phone.wipes.load().map(\.account) == [HouseholdAccountMark.mark(ofAccount: Home.rae)])
        #expect(home.phone.tap.calls == [.account])
    }

    @Test func signedOutOrOfflineItGoesUnderTheAccountTheCarrierLastWorkedUnder() async throws {
        for isSignedOut in [true, false] {
            let home = await Home()
            if isSignedOut { await home.cloud.signIn("rae-phone", as: nil) } else { await home.cloud.setOffline("rae-phone", true) }
            #expect(await home.phone.tapDeleteEverything(knownAccount: Home.rae))
            #expect(home.phone.wipes.load().map(\.account) == [HouseholdAccountMark.mark(ofAccount: Home.rae)])
        }
    }

    @Test func withNoAccountThatCanBeToldThereIsNoneToDeleteFromAndItSaysSo() async throws {
        let home = await Home()
        await home.cloud.signIn("rae-phone", as: nil)
        #expect(await !home.phone.tapDeleteEverything())
        #expect(home.phone.wipes.load().isEmpty)
        #expect(!home.phone.keeper.wipeIsPending)
    }

    @Test func whenItCannotBeKeptTheCallerIsTold() async throws {
        let home = await Home()
        let keeper = HouseholdCloudAccountKeeper(database: HouseholdFakeDatabase(cloud: home.cloud, device: "rae-phone"), settings: home.settings,
                                                 goings: home.phone.files, wipes: HouseholdRefusingWipes(), now: { Home.start },
                                                 accountTag: { nil }, mayContinue: { true })
        #expect(await !keeper.noteWipe(now: Home.start, knownAccount: Home.rae))
    }

    @Test func whenAndWhoseIsAllThatIsWrittenDown() async throws {
        let it = try await WipeHome()
        await it.home.phone.tapDeleteEverything()
        let record = try #require(it.home.phone.wipes.load().first)
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])
        #expect(Set(json.keys) == ["tappedAt", "isByCloudClock", "account", "recordMark", "keepsListening"])
        #expect((json["account"] as? String)?.contains("rae") == false)
        #expect((json["recordMark"] as? String)?.contains("rae") == false)
    }

    @Test func aGoingIsPartOfItAndIsForgotten() async throws {
        let it = try await WipeHome()
        it.home.phone.tap.refuse(.leave)
        await it.home.phone.wentOut(it.home.going(access: it.home.access()))
        #expect(it.home.phone.files.loadGoing() != nil)
        await it.home.phone.tapDeleteEverything()
        #expect(it.home.phone.files.loadGoing() == nil)
    }

    @Test func withNothingTappedNothingIsAsked() async throws {
        let it = try await WipeHome()
        #expect(await it.home.phone.runWipe() == .nothingPending)
        #expect(it.home.phone.tap.calls.isEmpty)
    }

    // MARK: - What it deletes

    @Test func everythingOfEveryHouseholdGoesInOrderSubscriptionsSharesZones() async throws {
        for shape in HouseholdShelfShape.allCases {
            let it = try await WipeHome(settings: HouseholdCloudSettings(shape: shape))
            await it.home.phone.tapDeleteEverything()
            #expect(await it.home.phone.runWipe() == .done)
            #expect(await it.isEmpty())
            let changes = await it.home.changes(by: "rae-phone").filter { $0.call != .save }
            #expect(changes.map(\.call) == [.removeSubscriptions] + Array(repeating: .leave, count: 2) + Array(repeating: .deleteOwnZone, count: 6))
            #expect(it.home.phone.wipes.load().isEmpty)
            #expect(!it.home.phone.keeper.wipeIsPending)
        }
    }

    @Test func noOtherZoneOfTheAccountsIsTouchedHoweverItIsNamed() async throws {
        let it = try await WipeHome()
        for name in Home.strangers {
            await it.home.cloud.plantZone(it.home.server(name))
            await it.home.cloud.plant("kept", payload: Data([1]), in: it.home.server(name))
        }
        await it.home.phone.tapDeleteEverything()
        await it.home.phone.runWipe()
        #expect(await it.home.cloud.zones(of: Home.rae) == Set(Home.strangers))
        for name in Home.strangers { #expect(await it.home.cloud.records(in: it.home.server(name)).map(\.name) == ["kept"]) }
        let touched = await it.home.cloud.log(of: "rae-phone").compactMap(\.zone?.name)
        #expect(Set(touched).isDisjoint(with: Home.strangers))
    }

    @Test func whatOthersShareThatIsNoShelfIsNotLeft() async throws {
        let it = try await WipeHome()
        for name in ["photos", "hh-" + String(repeating: "F", count: 32)] {
            await it.home.cloud.plantZone(it.home.server(name, of: Home.sam))
            let share = try await it.home.maker(Home.sam).makeShare(on: name, shape: .wholeZone, openToLink: true)
            try await it.home.maker(Home.rae).join(link: share.link, expecting: it.home.server(name, of: Home.sam))
        }
        await it.home.phone.tapDeleteEverything()
        #expect(await it.home.phone.runWipe() == .done)
        #expect(Set(await it.home.cloud.sharedZones(of: Home.rae).map(\.name)) == ["photos", "hh-" + String(repeating: "F", count: 32)])
    }

    @Test func anAccountWithNothingOfAHouseholdsIsDoneAtOnce() async throws {
        let home = await Home()
        await home.phone.tapDeleteEverything()
        #expect(await home.phone.runWipe() == .done)
        #expect(await !home.changes(by: "rae-phone").contains { $0.call == .save })
    }

    @Test func aPhoneOutsideAnyHouseholdLeavesSharesAndRemovesTheSubscriptionToo() async throws {
        let home = await Home()
        try await home.letIn(to: WipeHome.sams, of: Home.sam)
        await home.pad.listen(home.listening())
        await home.phone.tapDeleteEverything()
        #expect(await home.phone.runWipe() == .done)
        #expect(await home.cloud.sharedZones(of: Home.rae).isEmpty)
        #expect(await home.subscriptions().isEmpty)
    }

    @Test func bothDevicesWipingAtOnceEndWithNothingAndNothingOwed() async throws {
        let it = try await WipeHome()
        await it.home.phone.tapDeleteEverythingAndCountAnew()
        await it.home.pad.tapDeleteEverything()
        let pad = it.home.pad
        it.home.phone.tap.at(9) { await pad.runWipe() }
        #expect(await it.home.phone.runWipe() == .done)
        #expect(await it.isEmpty())
        #expect(it.home.pad.wipes.load().isEmpty)
    }

    // MARK: - Until it is done

    @Test func itSurvivesRestartsAndIsDoneByAnOpeningsFirstAct() async throws {
        let it = try await WipeHome()
        await it.home.phone.tapDeleteEverything()
        await it.home.cloud.setOffline("rae-phone", true)
        for _ in 0 ..< 3 { #expect(await it.home.phone.restarted().runWipe() == .waiting) }
        await it.home.advance(40 * Home.day)
        await it.home.cloud.setOffline("rae-phone", false)
        await it.home.phone.restarted().finish()
        #expect(await it.isEmpty())
        #expect(it.home.phone.wipes.load().isEmpty)
    }

    @Test func itRunsInsideADecoy() async throws {
        let it = try await WipeHome()
        it.home.phone.gate.set(false)
        await it.home.phone.tapDeleteEverything()
        #expect(await it.home.phone.runWipe() == .done)
        #expect(await it.isEmpty())
    }

    @Test func insideADecoyAnOpeningFinishesTheWipeAndNothingElseOfTheAccounts() async throws {
        let it = try await WipeHome()
        await it.home.phone.tapDeleteEverything()
        it.home.phone.gate.set(false)
        await it.home.phone.restarted().finish()
        #expect(await it.isEmpty())
        it.home.phone.tap.reset()
        await it.home.phone.restarted().finish()
        #expect(it.home.phone.tap.calls.isEmpty)
    }

    @Test func restrictedOrUnknownAccountsMakeItWait() async throws {
        let it = try await WipeHome()
        await it.home.phone.tapDeleteEverything()
        await it.home.cloud.setRestricted(Home.rae, true)
        #expect(await it.home.phone.runWipe() == .waiting)
        await it.home.cloud.setRestricted(Home.rae, false)
        await it.home.cloud.setAccountUnknown("rae-phone", true)
        #expect(await it.home.phone.runWipe() == .waiting)
        #expect(await it.home.changes(by: "rae-phone").isEmpty)
        await it.home.cloud.setAccountUnknown("rae-phone", false)
        #expect(await it.home.phone.runWipe() == .done)
    }

    @Test func failingAtAnySingleRequestAndTriedAgainItEndsAsIfNothingHadFailed() async throws {
        for isLost in [false, true] {
            for number in 1 ... 60 {
                let it = try await WipeHome()
                await it.home.phone.tapDeleteEverythingAndCountAnew()
                if isLost { it.home.phone.tap.lose(number) } else { it.home.phone.tap.fail(number) }
                await it.home.phone.runWipe()
                it.home.phone.tap.reset()
                await it.home.phone.restarted().runWipe()
                #expect(await it.isEmpty(), "request \(number), lost: \(isLost)")
                #expect(it.home.phone.wipes.load().isEmpty)
                #expect(await it.home.cloud.zones(of: Home.sam).count == 1)
            }
        }
    }

    @Test func aPauseICloudAsksForMakesItWaitAndAsksNothingMore() async throws {
        let it = try await WipeHome()
        await it.home.phone.tapDeleteEverythingAndCountAnew()
        it.home.phone.tap.fail(2, with: .pause(seconds: 300))
        #expect(await it.home.phone.runWipe() == .waiting)
        #expect(it.home.phone.tap.calls == [.account, .ownZoneNames])
        it.home.phone.tap.reset()
        #expect(await it.home.phone.runWipe() == .done)
    }

    /// Somebody else's share that iCloud will not let go of is no reason to keep the person's own things.
    @Test func aShareThatCanNeverBeLeftDoesNotKeepTheirOwnShelfInICloud() async throws {
        let it = try await WipeHome()
        await it.home.phone.tapDeleteEverything()
        await it.home.cloud.setUnreachable(it.home.server(WipeHome.kits, of: Home.kit), true)
        for _ in 0 ..< 3 { await it.home.phone.restarted().runWipe() }
        #expect(await it.home.cloud.zones(of: Home.rae).isEmpty, "the person's own things stay in iCloud for good")
        #expect(await it.home.cloud.sharedZones(of: Home.rae) == [it.home.server(WipeHome.kits, of: Home.kit)], "one share kept the others")
        #expect(!it.home.phone.wipes.load().isEmpty)
    }

    @Test func aSubscriptionICloudWillNotRemoveKeepsNeitherTheSharesNorTheZones() async throws {
        let it = try await WipeHome()
        await it.home.phone.tapDeleteEverything()
        it.home.phone.tap.refuse(.removeSubscriptions)
        for _ in 0 ..< 2 { #expect(await it.home.phone.restarted().runWipe() == .waiting) }
        #expect(await it.home.cloud.zones(of: Home.rae).isEmpty)
        #expect(await it.home.cloud.sharedZones(of: Home.rae).isEmpty)
        #expect(it.home.phone.keeper.wipeIsPending)
        it.home.phone.tap.reset()
        #expect(await it.home.phone.restarted().runWipe() == .done)
        #expect(await it.isEmpty())
    }

    @Test func aZoneWhoseDeleteFailsKeepsNoOtherFromGoingInTheSameTry() async throws {
        let it = try await WipeHome()
        await it.home.phone.tapDeleteEverythingAndCountAnew()
        it.home.phone.tap.fail(.deleteOwnZone, occurrence: 1)
        #expect(await it.home.phone.runWipe() == .waiting)
        #expect(await it.home.cloud.zones(of: Home.rae).count == 1)
        #expect(await it.home.phone.runWipe() == .done)
        #expect(await it.isEmpty())
    }

    @Test func aClockRecordThatCouldNotBeTakenAwayKeepsNothingElseFromBeingDone() async throws {
        let it = try await WipeHome()
        await it.home.phone.tapDeleteEverythingAndCountAnew()
        it.home.phone.tap.fail(.save, occurrence: 2)
        #expect(await it.home.phone.runWipe() == .done)
        #expect(await it.isEmpty())
    }

    // MARK: - Accounts

    @Test func underAnotherAccountItWaitsAndTouchesNothingAndRunsWhenTheFirstIsBack() async throws {
        for tag in [String?.none, "0f0f"] {
            let it = try await WipeHome()
            try await it.home.live(Home.home, of: Home.kit)
            let kits = await it.home.end(Home.kit)
            it.home.phone.tag.set(tag)
            await it.home.phone.tapDeleteEverything()
            it.home.phone.tag.set(tag.map { _ in "0e0e" })
            await it.home.cloud.signIn("rae-phone", as: Home.kit)
            for _ in 0 ..< 2 { #expect(await it.home.phone.restarted().runWipe() == .waiting) }
            #expect(await it.home.end(Home.kit) == kits)
            #expect(await it.home.changes(by: "rae-phone", under: Home.kit).isEmpty)
            it.home.phone.tag.set(tag)
            await it.home.cloud.signIn("rae-phone", as: Home.rae)
            #expect(await it.home.phone.restarted().runWipe() == .done)
            #expect(await it.isEmpty())
            #expect(await it.home.end(Home.kit) == kits)
        }
    }

    /// The household is bound to its account, not to whichever is signed in as the button is tapped (section 9),
    /// and the files that know which it was go with the wipe.
    @Test func tappedWhileAnotherAccountIsSignedInItIsStillOwedToTheOneTheHouseholdIsOn() async throws {
        for tag in [String?.none, "0f0f"] {
            let it = try await WipeHome()
            it.home.phone.tag.set(tag.map { _ in "0e0e" })
            await it.home.cloud.signIn("rae-phone", as: Home.kit)
            await it.home.phone.tapDeleteEverything(knownAccount: Home.rae)
            await it.home.phone.runWipe()
            #expect(await it.home.cloud.zones(of: Home.rae).count == 6)
            it.home.phone.tag.set(tag)
            await it.home.cloud.signIn("rae-phone", as: Home.rae)
            await it.home.phone.restarted().runWipe()
            #expect(await it.isEmpty(), "everything of the household's stays in its account for good")
        }
    }

    @Test func twoAccountsAreEachWipedUnderTheirOwn() async throws {
        let it = try await WipeHome()
        try await it.home.live(Home.home, of: Home.zoe)
        await it.home.phone.tapDeleteEverything()
        await it.home.cloud.signIn("rae-phone", as: Home.zoe)
        await it.home.phone.tapDeleteEverything()
        #expect(it.home.phone.wipes.load().count == 2)
        #expect(await it.home.phone.runWipe() == .waiting)
        #expect(await it.home.cloud.zones(of: Home.zoe).isEmpty)
        #expect(await it.home.cloud.zones(of: Home.rae).count == 6)
        await it.home.cloud.signIn("rae-phone", as: Home.rae)
        #expect(await it.home.phone.runWipe() == .done)
        #expect(await it.isEmpty())
    }

    @Test func oneAccountWrittenDownInBothWaysIsOneRecordAndIsDone() async throws {
        let it = try await WipeHome()
        await it.home.phone.tapDeleteEverything()
        it.home.phone.tag.set("0f0f")
        await it.home.phone.tapDeleteEverything()
        #expect(it.home.phone.wipes.load().map(\.account) == ["0f0f"])
        #expect(it.home.phone.wipes.load().first?.recordMark == HouseholdAccountMark.mark(ofAccount: Home.rae))
        #expect(await it.home.phone.runWipe() == .done)
        #expect(await it.isEmpty())
    }

    /// Delete Everything writes down at once, asking nothing, where the tag or the carrier's account tells
    /// whose it is; the first try then adds the record id's mark and makes one record of one account.
    @Test func writtenDownAtOnceWithoutAskingThenMarkedAndMergedAtTheFirstTry() async throws {
        let it = try await WipeHome()
        it.home.phone.tag.set("0f0f")
        #expect(it.home.phone.keeper.noteWipeAtOnce(now: Home.start, knownAccount: Home.rae))
        #expect(it.home.phone.tap.calls.isEmpty)
        #expect(it.home.phone.wipes.load().count == 2)
        it.home.phone.tag.set(nil)
        it.home.phone.tag.set("0f0f")
        #expect(await it.home.phone.runWipe() == .done)
        #expect(await it.isEmpty())
        #expect(it.home.phone.wipes.load().isEmpty)
        // With nothing to tell whose account it is, nothing is written down at once.
        it.home.phone.tag.set(nil)
        #expect(!it.home.phone.keeper.noteWipeAtOnce(now: Home.start, knownAccount: nil))
    }

    /// A household joined after a tap keeps its subscription and the shares it reads; the zones made before
    /// the tap still go.
    @Test func aHouseholdJoinedAfterTheTapKeepsListening() async throws {
        let it = try await WipeHome()
        it.home.phone.tag.set("0f0f")
        #expect(it.home.phone.keeper.noteWipeAtOnce(now: Home.start, knownAccount: nil))
        await it.home.phone.keeper.joiningSupersedesWipes(account: Home.rae)
        let all = it.home.phone.wipes.load()
        #expect(!all.isEmpty && all.allSatisfy(\.keepsListening))
    }

    /// The tag of an account can be unreadable for a while: the record was also written under its record id.
    @Test func aTagThatCannotBeReadLaterDoesNotKeepItWaiting() async throws {
        let it = try await WipeHome()
        it.home.phone.tag.set("0f0f")
        await it.home.phone.tapDeleteEverything()
        it.home.phone.tag.set(nil)
        #expect(await it.home.phone.runWipe() == .done)
        #expect(await it.isEmpty())
    }

    /// Told under a tag alone, offline, it is not taken for anybody's while that tag cannot be read.
    @Test func writtenDownUnderATagAloneItWaitsWhileTheTagCannotBeRead() async throws {
        let it = try await WipeHome()
        it.home.phone.tag.set("0f0f")
        await it.home.cloud.setOffline("rae-phone", true)
        await it.home.phone.tapDeleteEverything()
        await it.home.cloud.setOffline("rae-phone", false)
        it.home.phone.tag.set(nil)
        #expect(await it.home.phone.runWipe() == .waiting)
        #expect(await it.home.changes(by: "rae-phone").isEmpty)
        it.home.phone.tag.set("0f0f")
        #expect(await it.home.phone.runWipe() == .done)
    }

    /// The app was asleep between two requests and another account is signed in when it wakes.
    @Test func anotherAccountSignedInBetweenAnyTwoRequestsIsNotTouched() async throws {
        for number in 1 ... 60 {
            let it = try await WipeHome()
            try await it.home.live(Home.home, of: Home.kit)
            try await it.home.letIn(Home.kit, to: WipeHome.sams, of: Home.sam)
            await it.home.phone.tapDeleteEverythingAndCountAnew()
            let cloud = it.home.cloud
            it.home.phone.tap.at(number) { await cloud.signIn("rae-phone", as: Home.kit) }
            await it.home.phone.runWipe()
            let calls = it.home.phone.tap.calls
            let changing: Set<HouseholdFakeCall> = [.save, .deleteOwnZone, .leave, .removeSubscriptions]
            // What is under way as it changes cannot be called back. Nothing after it may go out.
            let later = calls.dropFirst(number).filter(changing.contains)
            #expect(later.isEmpty, "\(later) went out under another account that came at \(number), a \(calls.count >= number ? "\(calls[number - 1])" : "none")")
        }
    }

    /// The same, and the other account holds nothing of the kind: what "is not there" there is still here.
    @Test func whatWasAskedOfAnotherAccountByMistakeIsStillOwedToTheFirst() async throws {
        for number in 1 ... 60 {
            let it = try await WipeHome()
            await it.home.phone.tapDeleteEverythingAndCountAnew()
            let cloud = it.home.cloud
            it.home.phone.tap.at(number) { await cloud.signIn("rae-phone", as: Home.zoe) }
            await it.home.phone.runWipe()
            it.home.phone.tap.reset()
            await cloud.signIn("rae-phone", as: Home.rae)
            await it.home.phone.restarted().runWipe()
            #expect(await it.isEmpty(), "another account came at \(number)")
        }
    }

    // MARK: - Two taps

    @Test func ofTwoTapsTheLaterCounts() async throws {
        let home = try await WipeHome.one()
        await home.cloud.setOffline("rae-phone", true)
        await home.phone.tapDeleteEverything(knownAccount: Home.rae)
        await home.advance(Home.hour)
        try await home.shareAgain(Home.home)
        await home.advance(Home.hour)
        await home.phone.tapDeleteEverything(knownAccount: Home.rae)
        #expect(home.phone.wipes.load().count == 1)
        await home.cloud.setOffline("rae-phone", false)
        #expect(await home.phone.runWipe() == .done)
        #expect(await home.cloud.zones(of: Home.rae).isEmpty)
    }

    /// The app makes a keeper for each Delete Everything and one for each opening's retry, so a second tap can
    /// be written down by another keeper while the first is being carried out.
    @Test func aTapMadeWhileAnEarlierOneIsBeingCarriedOutIsNotForgotten() async throws {
        let home = try await WipeHome.one()
        await home.phone.tapDeleteEverythingAndCountAnew()
        await home.advance(Home.hour)
        try await home.shareAgain(Home.home)
        await home.advance(Home.hour)
        let second = home.phone.restarted()
        home.phone.tap.at(5) { await second.tapDeleteEverything() }
        await home.phone.runWipe()
        home.phone.tap.reset()
        for _ in 0 ..< 2 { await home.phone.restarted().runWipe() }
        #expect(await home.cloud.zones(of: Home.rae).isEmpty, "the second tap deleted nothing and is owed no more")
    }

    // MARK: - What was made since

    /// The iPad shares again after the tap. Whatever this phone's clock says, iCloud's dates tell.
    @Test func whatTheOtherDeviceMadeSinceIsSparedAndSoAreTheSubscriptionAndTheShares() async throws {
        for offset in [0, 3, -3, 400, -400] {
            let home = try await WipeHome.one()
            home.phone.clock.advance(Double(offset) * Home.day)
            await home.cloud.setOffline("rae-phone", true)
            await home.phone.tapDeleteEverything(knownAccount: Home.rae)
            await home.advance(Home.hour)
            try await home.shareAgain(Home.home)
            await home.pad.listen(home.listening(joining: "again", another: true))
            let before = await home.end()
            await home.advance(Home.hour)
            await home.cloud.setOffline("rae-phone", false)
            #expect(await home.phone.restarted().runWipe() == .done)
            #expect(await home.end() == before, "clock \(offset) days off")
            #expect(before.subscriptions.count == 3 && before.shared.count == 1 && before.records.count == 3)
            #expect(home.phone.wipes.load().isEmpty)
        }
    }

    @Test func whatWasThereAtTheTapGoesHoweverWrongTheClock() async throws {
        for offset in [0, 3, -3, 400, -400] {
            let it = try await WipeHome()
            it.home.phone.clock.advance(Double(offset) * Home.day)
            await it.home.phone.tapDeleteEverything()
            await it.home.advance(2 * Home.hour)
            #expect(await it.home.phone.restarted().runWipe() == .done)
            #expect(await it.isEmpty(), "clock \(offset) days off")
        }
    }

    /// A try may wait a long time between reading the clock of this device and iCloud's answer.
    @Test func aSlowAnswerDoesNotMoveTheTapLater() async throws {
        let home = try await WipeHome.one()
        await home.phone.tapDeleteEverything()
        await home.advance(Home.hour)
        try await home.shareAgain(Home.home)
        await home.advance(Home.hour)
        await home.cloud.before(.save, on: "rae-phone") { await home.advance(6 * Home.hour) }
        #expect(await home.phone.runWipe() == .done)
        #expect(await home.cloud.zones(of: Home.rae).count == 3, "the shelf shared again an hour after the tap was deleted")
    }

    @Test func aClockSetRightBetweenTwoTriesDoesNotMoveTheTap() async throws {
        for offset in [3.0, -3.0] {
            let home = try await WipeHome.one()
            home.phone.clock.advance(offset * Home.day)
            await home.phone.tapDeleteEverything()
            await home.advance(60)
            // The first try reads iCloud's clock and deletes nothing.
            home.phone.tap.refuse(.deleteOwnZone, with: .unreachable)
            #expect(await home.phone.runWipe() == .waiting)
            #expect(home.phone.wipes.load().first?.isByCloudClock == true)
            home.phone.tap.reset()
            home.phone.clock.advance(-offset * Home.day)
            await home.advance(Home.hour)
            try await home.shareAgain(Home.home)
            await home.advance(Home.hour)
            let tapped = try #require(home.phone.wipes.load().first?.tappedAt)
            #expect(abs(tapped.timeIntervalSince(Home.start + Home.hour)) < 1)
            #expect(await home.phone.restarted().runWipe() == .done)
            #expect(await home.cloud.zones(of: Home.rae).count == 3)
        }
    }

    @Test func aDrawerMadeSinceIsSparedWhileAnOlderShelfGoesWithTheSharesAndTheSubscription() async throws {
        let home = try await WipeHome.one()
        await home.phone.tapDeleteEverything()
        await home.advance(Home.hour)
        try await home.maker(Home.rae).deleteOwnZone(Home.home.drawer)
        try await home.make([Home.home.drawer])
        #expect(await home.phone.runWipe() == .done)
        #expect(await home.cloud.zones(of: Home.rae) == [Home.home.drawer])
        #expect(await home.subscriptions().isEmpty)
        #expect(await home.cloud.sharedZones(of: Home.rae).isEmpty)
    }

    @Test func aShelfMadeSinceIsSparedWhileTheOlderHouseholdBesideItGoes() async throws {
        let home = try await WipeHome.one()
        await home.phone.tapDeleteEverything()
        await home.advance(Home.hour)
        try await home.live(Home.cabin)
        #expect(await home.phone.runWipe() == .done)
        #expect(await home.cloud.zones(of: Home.rae) == Set(Home.all(Home.cabin)))
        #expect(await home.subscriptions().contains(HouseholdCloudLimits.sharedSubscription))
    }

    @Test func aZoneWithNoBirthRecordIsInDoubtAndGoes() async throws {
        let home = try await WipeHome.one()
        await home.phone.tapDeleteEverything()
        await home.advance(Home.hour)
        for name in Home.all(Home.home) { try await home.maker(Home.rae).deleteOwnZone(name) }
        try await home.make(Home.all(Home.home), born: false)
        #expect(await home.phone.runWipe() == .done)
        #expect(await home.cloud.zones(of: Home.rae).isEmpty)
    }

    @Test func aBirthRecordWrittenLateOnAnOlderShareDoesNotSpareTheShelf() async throws {
        let home = await Home()
        try await home.make([Home.home.shelf], born: false)
        await home.advance(Home.hour)
        await home.phone.tapDeleteEverything()
        await home.advance(Home.hour)
        try await home.make([Home.home.shelf])
        #expect(await home.phone.runWipe() == .done)
        #expect(await home.cloud.zones(of: Home.rae).isEmpty)
    }

    @Test func aShareMadeAnewOnAnOldShelfDoesNotSpareIt() async throws {
        let home = try await WipeHome.one()
        await home.phone.tapDeleteEverything()
        await home.advance(Home.hour)
        await home.cloud.forceDeleteShare(of: home.server(Home.home.shelf))
        try await home.make([Home.home.shelf])
        await home.put(9, in: Home.home.shelf)
        #expect(await home.phone.runWipe() == .done)
        #expect(await home.cloud.zones(of: Home.rae).isEmpty)
    }

    @Test func equalDatesDelete() async throws {
        let home = await Home()
        await home.phone.tapDeleteEverything()
        try await home.live(Home.home)
        #expect(await home.phone.runWipe() == .done)
        #expect(await home.cloud.zones(of: Home.rae).isEmpty)
    }

    /// The iPad can share again at any moment. Only between the last look at the shelf and its delete can
    /// nothing be known of it.
    @Test func whatTheOtherDeviceMakesWhileTheWipeIsUnderWayIsSparedUpToTheLastLook() async throws {
        for number in 1 ... 40 {
            let home = try await WipeHome.one()
            await home.phone.tapDeleteEverythingAndCountAnew()
            await home.cloud.clearLog()
            await home.advance(Home.hour)
            home.phone.tap.at(number) { do { try await home.shareAgain(Home.home) } catch { Issue.record("\(error)") } }
            await home.phone.runWipe()
            let log = await home.cloud.log(of: "rae-phone")
            guard number <= log.count else { break }
            let deletion = log.firstIndex { $0.call == .deleteOwnZone && $0.zone?.name == Home.home.shelf }
            if let deletion, deletion >= number - 1 {
                let looksAgain = log[(number - 1) ..< deletion].contains { $0.call == .marks && $0.zone?.name == Home.home.shelf }
                #expect(!looksAgain, "shared again at \(number), looked at again, and deleted")
                let justBefore = log[max(0, deletion - 4) ..< deletion]
                #expect(justBefore.contains { $0.call == .marks && $0.zone?.name == Home.home.shelf }, "deleted on an old look")
            } else {
                #expect(await home.cloud.zones(of: Home.rae).contains(Home.home.shelf), "shared again at \(number)")
            }
        }
    }

    // MARK: - iCloud's clock

    @Test func theClockIsReadOnceByOneRecordThatIsTakenAwayAgain() async throws {
        let home = try await WipeHome.one()
        await home.phone.tapDeleteEverything()
        home.phone.tap.refuse(.deleteOwnZone, with: .unreachable)
        for _ in 0 ..< 3 { #expect(await home.phone.restarted().runWipe() == .waiting) }
        let saves = await home.cloud.log(of: "rae-phone").filter { $0.call == .save }
        #expect(saves.count == 2)
        #expect(saves.first?.names.count == 1 && saves.first?.names.allSatisfy { $0.hasPrefix("clock-") } == true)
        #expect(saves.last?.removed == saves.first?.names)
        #expect(await clockRecords(of: home).isEmpty)
        let stored = await home.cloud.everythingEverStored().filter { $0.record.name.hasPrefix("clock-") }
        #expect(stored.count == 1 && stored.allSatisfy { $0.record.payload.isEmpty && $0.record.photo == nil })
    }

    @Test func aFullICloudTakesNoClockRecordAndEverythingIsDeletedAllTheSame() async throws {
        let it = try await WipeHome()
        await it.home.cloud.setFull(Home.rae, true)
        await it.home.phone.tapDeleteEverything()
        await it.home.advance(Home.hour)
        #expect(await it.home.phone.runWipe() == .done)
        #expect(await it.isEmpty())
    }

    /// In doubt it deletes (section 18). A tap that cannot be corrected is a doubt, and a clock that is three
    /// days slow puts it before everything made in the last three days.
    @Test func aFullICloudAndASlowClockDeleteWhatWasThereAtTheTap() async throws {
        let home = try await WipeHome.one()
        await home.cloud.setFull(Home.rae, true)
        home.phone.clock.advance(-3 * Home.day)
        await home.phone.tapDeleteEverything()
        let outcome = await home.phone.runWipe()
        #expect(await home.cloud.zones(of: Home.rae).isEmpty, "\(outcome): nothing was deleted and nothing is owed")
    }

    @Test func aClockThatCouldNotBeReadOnceIsReadLaterAndNothingIsDoneByASlowOne() async throws {
        let home = try await WipeHome.one()
        home.phone.clock.advance(-3 * Home.day)
        await home.phone.tapDeleteEverythingAndCountAnew()
        // The clock's record is saved by the first save of a try.
        home.phone.tap.fail(.save, occurrence: 1)
        await home.phone.runWipe()
        home.phone.tap.reset()
        await home.phone.restarted().runWipe()
        #expect(await home.cloud.zones(of: Home.rae).isEmpty, "a moment without network, and nothing was deleted for good")
    }

    @Test func aClockRecordThatCouldNotBeTakenAwayDoesNotUndoTheCorrection() async throws {
        let home = try await WipeHome.one()
        home.phone.clock.advance(3 * Home.day)
        await home.phone.tapDeleteEverythingAndCountAnew()
        await home.advance(Home.hour)
        try await home.shareAgain(Home.home)
        await home.advance(Home.hour)
        // The clock's record is taken away by the second save of a try.
        home.phone.tap.fail(.save, occurrence: 2)
        await home.phone.runWipe()
        #expect(await home.cloud.zones(of: Home.rae).count == 3, "judged by the uncorrected tap of a fast clock")
    }

    @Test func noClockRecordIsLeftInASparedZoneWhicheverRequestFails() async throws {
        for isLost in [false, true] {
            for number in 1 ... 12 {
                let home = try await WipeHome.one()
                await home.phone.tapDeleteEverythingAndCountAnew()
                await home.advance(Home.hour)
                try await home.shareAgain(Home.home)
                await home.advance(Home.hour)
                if isLost { home.phone.tap.lose(number) } else { home.phone.tap.fail(number) }
                await home.phone.runWipe()
                home.phone.tap.reset()
                for _ in 0 ..< 2 { await home.phone.restarted().runWipe() }
                #expect(await home.cloud.zones(of: Home.rae).count == 3)
                #expect(await clockRecords(of: home).isEmpty, "request \(number), lost: \(isLost)")
            }
        }
    }

    @Test func theClockOfOneDevicesWipeIsNoSignOfLifeToTheOthersGoing() async throws {
        let home = try await WipeHome.one()
        await home.pad.wentOut(home.going(access: home.access()))
        await home.advance(2 * Home.day)
        await home.phone.tapDeleteEverything()
        home.phone.tap.refuse(.deleteOwnZone, with: .unreachable)
        await home.phone.runWipe()
        await home.advance(30 * Home.day)
        for _ in 0 ..< 2 { _ = await home.pad.restarted().fetchAndDelete(Home.home, access: home.access()) }
        #expect(await home.cloud.zones(of: Home.rae).isEmpty)
    }

    // MARK: - A household again on this device

    @Test func aHouseholdFoundedWhileAWipeIsStillOwedKeepsItsShelfAndItsSubscription() async throws {
        let home = try await WipeHome.one()
        await home.cloud.setOffline("rae-phone", true)
        await home.phone.tapDeleteEverything(knownAccount: Home.rae)
        await home.advance(Home.hour)
        await home.cloud.setOffline("rae-phone", false)
        // The founding asks for its shelf before the opening's first act has tried the wipe.
        #expect(await home.phone.transport.prepareShelf(Home.cabin) != nil)
        await home.phone.listen(home.listening(Home.cabin, joining: "cabin", access: home.access(Home.cabin.shelf)))
        #expect(await home.phone.restarted().runWipe() == .done)
        #expect(await home.cloud.zones(of: Home.rae) == [Home.cabin.shelf])
        #expect(await home.cloud.share(of: home.server(Home.cabin.shelf)) != nil)
        #expect(await home.subscriptions().contains(HouseholdCloudLimits.sharedSubscription))
        #expect(home.phone.wipes.load().isEmpty)
    }

    @Test func aListeningAfterAWipeIsNotTakenBackByLaterOpenings() async throws {
        let home = try await WipeHome.one()
        await home.phone.tapDeleteEverything()
        await home.phone.runWipe()
        await home.advance(Home.hour)
        _ = await home.phone.transport.prepareShelf(Home.cabin)
        await home.phone.listen(home.listening(Home.cabin, joining: "cabin"))
        for _ in 0 ..< 3 { await home.phone.restarted().finish() }
        #expect(await home.subscriptions() == [HouseholdCloudLimits.sharedSubscription])
        #expect(await home.cloud.zones(of: Home.rae) == [Home.cabin.shelf])
    }

    /// Delete Data in Settings took the shelf, the person shared again on the iPad, and the phone comes back
    /// with a Delete Everything from before.
    @Test func withTheCoreAShelfSharedAgainOnTheIPadOutlivesThePhonesOldWipe() async throws {
        let house = await CloudHouse()
        try await house.foundHousehold(["a", "b"])
        try await house.put("b", .recipe, .random(), "soup")
        let rae = await house.phone("b")
        try await house.join("pad", host: "b", as: rae.member, account: rae.account)
        await house.refresh(["b", "pad", "a"], rounds: 3)
        await house.cloud.setOffline("b", true)
        #expect(await rae.keeper.noteWipe(now: rae.clock.now, knownAccount: rae.account))
        await house.advance(3_600)
        await house.cloud.purge(rae.account)
        await house.refresh(["pad"])
        #expect(await house.status("pad") == .ownShelfGone)
        try await house.phone("pad").session.edit { $0.shareAgain() }
        await house.refresh(["pad"], rounds: 2)
        #expect(await house.cloud.zones(of: rae.account).count == 1)
        await house.advance(3_600)
        await house.cloud.setOffline("b", false)
        #expect(await rae.keeper.runWipe(now: rae.clock.now) == .done)
        #expect(await house.cloud.zones(of: rae.account).count == 1)
        await house.refresh(["pad"])
        #expect(await house.status("pad") == .active)
        #expect(await house.texts("pad", .recipe) == ["soup"])
    }

    // MARK: - Where it is kept

    /// A suite of its own, removed afterwards.
    private func withDefaults(_ body: (HouseholdWipeDefaults, UserDefaults) throws -> Void) throws {
        let name = "fernlet.tests.household-wipe." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(HouseholdWipeDefaults(suiteName: name), defaults)
    }

    private let key = "fernlet.household.pendingAccountWipe"

    @Test func whatIsWrittenDownIsReadBackByAnyOtherAndForgottenWhenDone() throws {
        try withDefaults { kept, defaults in
            #expect(kept.load().isEmpty)
            var record = HouseholdWipeRecord(tappedAt: Home.start, account: "0f")
            record.isByCloudClock = true
            #expect(kept.save([record]))
            #expect(HouseholdWipeDefaults(suiteName: kept.suiteName).load() == [record])
            #expect(kept.save([]))
            #expect(kept.load().isEmpty)
            #expect(defaults.object(forKey: key) == nil)
        }
    }

    @Test func noMoreThanAFewAreKeptAndTheNewestOfThem() throws {
        try withDefaults { kept, defaults in
            let many = (0 ..< 20).map { HouseholdWipeRecord(tappedAt: Home.start + Double($0), account: "\($0)") }
            #expect(kept.save(many.shuffled()))
            #expect(Set(kept.load().map(\.account)) == ["19", "18", "17", "16"])
            let stored = try #require(defaults.data(forKey: key))
            #expect(try JSONDecoder().decode([HouseholdWipeRecord].self, from: stored).count == HouseholdWipeDefaults.maxRecords)
        }
    }

    @Test func anythingElseThatIsThereIsNoRecordAndCanBeWrittenOver() throws {
        try withDefaults { kept, defaults in
            for junk in [Data("x".utf8), Data("{}".utf8), Data("[1]".utf8), Data("[{\"account\":\"a\"}]".utf8), Data()] {
                defaults.set(junk, forKey: key)
                #expect(kept.load().isEmpty)
            }
            defaults.set("text", forKey: key)
            #expect(kept.load().isEmpty)
            let record = HouseholdWipeRecord(tappedAt: Home.start, account: "0f")
            #expect(kept.save([record]))
            #expect(kept.load() == [record])
        }
    }

    @Test func aLongListFromElsewhereIsReadOnlyAsFarAsTheBound() throws {
        try withDefaults { kept, defaults in
            let many = (0 ..< 50).map { HouseholdWipeRecord(tappedAt: Home.start, account: "\($0)") }
            defaults.set(try JSONEncoder().encode(many), forKey: key)
            #expect(kept.load().count == HouseholdWipeDefaults.maxRecords)
        }
    }

    @Test func overTheDefaultsTooItOutlivesTheKeeperThatWroteItDown() async throws {
        let name = "fernlet.tests.household-wipe." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let it = try await WipeHome()
        let files = it.home.phone.files
        func keeper() -> HouseholdCloudAccountKeeper {
            HouseholdCloudAccountKeeper(database: HouseholdFakeDatabase(cloud: it.home.cloud, device: "rae-phone"), settings: it.home.settings,
                                        goings: files, wipes: HouseholdWipeDefaults(suiteName: name), now: { Home.start },
                                        accountTag: { nil }, mayContinue: { true })
        }
        #expect(await keeper().noteWipe(now: Home.start + Home.hour))
        _ = files.wipe()
        #expect(keeper().wipeIsPending)
        #expect(await keeper().runWipe(now: Home.start + Home.hour) == .done)
        #expect(await it.isEmpty())
        #expect(!keeper().wipeIsPending)
    }
}
