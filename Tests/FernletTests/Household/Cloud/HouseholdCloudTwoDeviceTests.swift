// HouseholdCloudTwoDeviceTests.swift
// One person on a phone and an iPad, over the real carrier, keeper and core (plan section 18): one shelf
// for both, saves that collide, one device shut for weeks, one device out while its person stays, and
// Delete Everything on one while the other is in.

@testable import CloudKitSync
import FernletDomainModel
@testable import FernletHousehold
import Foundation
import Testing

@Suite struct HouseholdCloudTwoDeviceTests {
    /// Everyone's devices: the person with two is `p` (a phone) and `t` (an iPad).
    private static let all = ["a", "c", "p", "t"]
    private static let others = ["a", "c"]

    /// Three people, one of them on two devices, everything settled, each with a recipe and a photo.
    private func makeHouse(_ settings: HouseholdCloudSettings = HouseholdCloudSettings(),
                           _ icloud: @escaping @Sendable (inout HouseholdFakeSettings) -> Void = { _ in }) async throws -> CloudHouse {
        let house = await CloudHouse(settings: settings, icloud: icloud)
        try await house.foundHousehold(["a", "c", "p"])
        try await house.join("t", host: "p", as: await house.phone("p").member, account: "_acc-p")
        for (index, label) in Self.all.enumerated() {
            try await house.put(label, .recipe, .random(), "recipe by \(label)", photo: scenarioPhoto(index + 1))
        }
        try await house.putJoint("p", .grocery, .random(), "milk")
        await house.open(Self.all, rounds: 4)
        return house
    }

    private static let recipes = all.map { "recipe by \($0)" }

    private func shelf(_ house: CloudHouse) async -> HouseholdCloudZone { await house.phone("p").shelf() }

    // MARK: - One shelf

    @Test(arguments: HouseholdCloudWays.all)
    func theSecondDeviceAdoptsTheShelfAndEverythingOnIt(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings) { $0.pageSize = 4 }
        try await house.foundHousehold(["a", "c", "p"])
        for number in 0 ..< 6 { try await house.put("p", .recipe, .random(), "recipe \(number)", photo: scenarioPhoto(number)) }
        await house.open(["a", "c", "p"], rounds: 2)
        let shelf = await shelf(house)
        let link = await house.cloud.share(of: shelf)?.link
        try await house.join("t", host: "p", as: await house.phone("p").member, account: "_acc-p")
        // Its own photos come from its own shelf: nobody else's device need be opened.
        await house.open(["p", "t"], rounds: 2)
        #expect(await house.texts("t", .recipe).count == 6)
        #expect(await house.missingPhotos("t").isEmpty)
        #expect(await house.cloud.zones(of: "_acc-p") == [shelf.name])
        #expect(await house.cloud.share(of: shelf)?.link == link)
        #expect(await house.readers(of: "p") == ["_acc-a", "_acc-c"])
        await house.open(Self.all, rounds: 3)
        #expect(await house.members("a").count == 3)
        await expectCloudSame(house, Self.all)
        await expectCloudSettles(house, Self.all)
        for label in Self.all { #expect(await house.phone(label).session.replica.roster.view.currentDevices.count == 4, "\(label)") }
    }

    /// Both save the same names, the second after the first's save and before it has read it.
    @Test(arguments: HouseholdCloudWays.all, [true, false])
    func bothDevicesWritingTheSameRowsAtOnceMerge(settings: HouseholdCloudSettings, theLateSaverIsNewer: Bool) async throws {
        let house = try await makeHouse(settings) { $0.conflictsLackPhotos = theLateSaverIsNewer }
        let recipe = HouseholdItemID.random(), line = HouseholdItemID.random()
        for label in theLateSaverIsNewer ? ["p", "t"] : ["t", "p"] {
            await house.advance(60)
            try await house.put(label, .recipe, recipe, "bread by \(label)", photo: scenarioPhoto(label == "p" ? 41 : 42))
            try await house.putJoint(label, .grocery, line, "yeast by \(label)")
        }
        try await house.put("t", .recipe, .random(), "only t")
        // p saves between t's reading and t's save.
        await house.cloud.before(.save, on: "t") { await house.refresh(["p"]) }
        await house.refresh(["t"])
        await house.open(Self.all, rounds: 3)
        let winner = theLateSaverIsNewer ? "t" : "p"
        await expectCloudShows(house, Self.all, .recipe, Self.recipes + ["bread by \(winner)", "only t"])
        await expectCloudShows(house, Self.all, .grocery, ["milk", "yeast by \(winner)"])
        await expectCloudSame(house, Self.all)
        await expectCloudSettles(house, Self.all)
    }

    /// The refresh that arranges readers on one device meets the other doing the same.
    @Test func bothDevicesLettingSomebodyInAtOnceLetThemInOnce() async throws {
        let house = try await makeHouse()
        try await house.join("d", host: "a")
        await house.open(["a", "d"], rounds: 2)
        await house.cloud.before(.changeShare, on: "t") { await house.refresh(["p"]) }
        await house.refresh(["t"])
        #expect(await house.readers(of: "p") == ["_acc-a", "_acc-c", "_acc-d"])
        await house.open(Self.all + ["d"], rounds: 3)
        await expectCloudSame(house, Self.all + ["d"])
        await expectCloudSettles(house, Self.all + ["d"])
    }

    @Test func aTickOnOneDeviceIsHeardOnTheOtherAndOnNobodyWhoIsOut() async throws {
        let house = try await makeHouse()
        for label in Self.all { _ = await house.cloud.takePushes(for: label) }
        let own = HouseholdPush.ownSubscriptionID(forShelf: await shelf(house).name)
        #expect(await house.cloud.subscriptions(of: "_acc-p").map(\.id).contains(own))
        #expect(await house.cloud.subscriptions(of: "_acc-a").map(\.id) == [HouseholdCloudLimits.sharedSubscription])
        try await house.putJoint("p", .grocery, .random(), "eggs")
        await house.refresh(["p"])
        #expect(await house.cloud.takePushes(for: "t").map(\.subscription) == [own])
        #expect(await house.cloud.takePushes(for: "p").isEmpty)
        #expect(await house.cloud.takePushes(for: "a").map(\.subscription) == [HouseholdCloudLimits.sharedSubscription])
        await house.refresh(["t"])
        #expect(await house.texts("t", .grocery) == ["eggs", "milk"])
    }

    // MARK: - Shut for weeks

    @Test(arguments: HouseholdCloudWays.all, [10.0, 40.0, 75.0])
    func aDeviceShutForWeeksChangesNobodyWhoReadsAndRevivesNothing(settings: HouseholdCloudSettings, days: Double) async throws {
        let house = try await makeHouse(settings)
        let old = HouseholdItemID.random()
        try await house.putJoint("t", .grocery, old, "old line")
        await house.open(Self.all, rounds: 2)
        // Written on t and never sent.
        await house.cloud.setOffline("t", true)
        try await house.put("t", .recipe, .random(), "written before the drawer")
        await house.open(["t"])
        // Meanwhile a line is removed, c goes and d comes.
        try await house.removeJoint("a", .grocery, old)
        try await house.leave("c")
        await house.open(["a", "p", "c"], rounds: 2)
        try await house.join("d", host: "a")
        for _ in 0 ..< Int(days / 5) {
            await house.advance(days: 5)
            await house.open(["a", "p", "d"], rounds: 2)
        }
        let readers = await house.readers(of: "p")
        await house.cloud.setOffline("t", false)
        await house.open(["t"])
        if settings.wayIn == .byRecordID { #expect(await house.readers(of: "p") == readers) }
        let left = ["a", "p", "t", "d"]
        await house.open(left, rounds: 3)
        if settings.wayIn == .byLink {
            // Everybody's shelf moved. After sixty days the zones that showed the way are gone, and somebody
            // has to hand the new ones over in person.
            if days > 60 { try await house.meet("a", "t") }
            await house.advance(days: 1.2)
            await house.open(left, rounds: 4)
        }
        let shelfOfP = await house.currentShelf("p")
        #expect(await house.currentShelf("t") == shelfOfP)
        await expectCloudShows(house, left, .grocery, ["milk"])
        await expectCloudShows(house, left, .recipe, Self.recipes + ["written before the drawer"])
        #expect(await house.members("t").count == 3)
        await expectCloudSame(house, left)
        await expectCloudSettles(house, left)
    }

    /// By link, p moved the shelf while t was shut. t reads in the zone that was left where the shelf is
    /// now, and from then on never says otherwise: a `link` it signed back to the old zone would be the
    /// newest there is, and everybody would read a shelf nobody writes to.
    @Test(arguments: HouseholdCloudWays.byLink)
    func byLinkADeviceThatWasShutNeverPointsTheOthersBackToTheZoneThatWasLeft(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        try await house.leave("c")
        await house.open(["a", "p", "c"], rounds: 2)
        await house.advance(days: 2)
        await house.open(["a", "p"], rounds: 4)
        let moved = try #require(await house.currentShelf("p"))
        #expect(moved.name != (await house.phone("p").shelf().name))
        let person = await house.phone("p").member
        for round in 0 ..< 4 {
            await house.open(["t"])
            let said = HouseholdCloudWayIn(await house.phone("t").session.replica.roster.view.access(for: person))
            #expect(round == 0 || said?.zone == moved.name, "round \(round): t believes another zone")
            let signer = await house.phone("t").identity.keys.signing
            let links = await house.phone("t").session.replica.roster.statements.values
                .filter { $0.signer == signer }
                .compactMap { statement -> String? in
                    guard case .link(let access) = statement.content else { return nil }
                    return HouseholdCloudWayIn(access)?.zone
                }
            #expect(!links.contains { $0 != moved.name }, "round \(round): t signed a way to the zone that was left")
        }
        // What t writes is where the others read.
        try await house.put("t", .recipe, .random(), "since, by t")
        await house.open(["t", "a"], rounds: 2)
        #expect(await house.texts("a", .recipe).contains("since, by t"))
    }

    /// By link: the iPad takes the lost phone out, and the shelf moves with that. The new phone is the next
    /// to open: it finds the moved shelf, and the zone that was left has to say where it went.
    @Test(arguments: HouseholdCloudWays.byLink)
    func byLinkANewPhoneThatOpensFirstAfterAMoveLeavesTheOthersAWay(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        let p = await house.phone("p")
        let at = await house.phone("t").clock.now
        try await house.phone("t").session.takeOut(phone: p.identity.keys.signing, now: at)
        await house.open(["t"])
        try await house.join("q", host: "t", as: p.member, account: "_acc-p")
        try await house.put("q", .recipe, .random(), "by the new phone")
        for _ in 0 ..< 3 {
            await house.open(["q", "t", "a", "c"], rounds: 2)
            await house.advance(days: 1.2)
        }
        await expectCloudShows(house, ["a", "c", "t", "q"], .recipe, Self.recipes + ["by the new phone"])
        await expectCloudSame(house, ["a", "c", "t", "q"])
    }

    // MARK: - One device out, the person in

    @Test(arguments: HouseholdCloudWays.all)
    func removingOneDeviceDoesNothingForTheAccount(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        let shelf = await shelf(house)
        let readers = await house.readers(of: "p")
        try await house.phone("t").session.removeThisDevice(now: await house.phone("t").clock.now)
        // The whole of what is done for an account, over forty days of openings on the device that is out.
        for _ in 0 ..< 10 {
            await house.open(["t", "p", "a", "c"])
            await house.advance(days: 4)
        }
        await house.open(["t", "p", "a", "c"], rounds: 3)
        let t = await house.phone("t")
        #expect(await t.session.replica.status.isIn == false)
        #expect(await t.session.replica.ring.keys.isEmpty)
        #expect(await t.session.replica.personIsOut == false)
        #expect(t.files.loadGoing() == nil)
        #expect(await house.cloud.count(.leave, from: "t") == 0)
        #expect(await house.cloud.count(.deleteOwnZone, from: "t") == 0)
        #expect(await house.cloud.subscriptions(of: "_acc-p").map(\.id).contains(HouseholdCloudLimits.sharedSubscription))
        #expect(await house.cloud.sharedZones(of: "_acc-p").count == (settings.wayIn == .byLink ? 4 : 2))
        if settings.wayIn == .byRecordID {
            #expect(await house.cloud.zones(of: "_acc-p") == [shelf.name])
            #expect(await house.readers(of: "p") == readers)
        }
        let left = ["a", "c", "p"]
        #expect(await house.members("a").count == 3)
        // The phone goes on, with what the iPad put in.
        try await house.put("p", .recipe, .random(), "since")
        await house.open(left, rounds: 2)
        await expectCloudShows(house, left, .recipe, Self.recipes + ["since"])
        await expectCloudSame(house, left)
        await expectCloudSettles(house, left)
    }

    /// Removed here, and later the person leaves on the other device: only then the account's things go,
    /// and the shelf goes with the device that was last in.
    @Test(arguments: HouseholdCloudWays.byRecordID)
    func removedHereAndThenThePersonLeavesOnTheOther(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        let shelf = await shelf(house)
        try await house.phone("t").session.removeThisDevice(now: await house.phone("t").clock.now)
        await house.open(["t", "p", "a", "c"], rounds: 2)
        await house.advance(days: 3)
        await house.open(["t", "p", "a", "c"], rounds: 2)
        try await house.leave("p")
        for _ in 0 ..< 4 {
            await house.open(["p", "t", "a", "c"])
            await house.advance(days: 1)
        }
        #expect(await house.cloud.sharedZones(of: "_acc-p").isEmpty)
        #expect(await house.cloud.subscriptions(of: "_acc-p").isEmpty)
        #expect(await house.cloud.zones(of: "_acc-p") == [shelf.name])
        for _ in 0 ..< 3 {
            await house.advance(days: 16)
            await house.open(["p", "t", "a", "c"])
        }
        #expect(await house.cloud.zones(of: "_acc-p").isEmpty)
        await house.open(Self.others, rounds: 2)
        await expectCloudShows(house, Self.others, .recipe, Self.recipes)
        await expectCloudSame(house, Self.others)
        await expectCloudSettles(house, Self.others)
    }

    @Test(arguments: HouseholdCloudWays.all)
    func leavingOnOneDeviceIsThePersonsAndTheOtherLearnsIt(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        try await house.leave("p")
        for _ in 0 ..< 3 {
            await house.open(["p", "t", "a", "c"])
            await house.advance(days: 1)
        }
        for label in ["p", "t"] {
            #expect(await house.phone(label).session.replica.personIsOut, "\(label)")
            #expect(await house.phone(label).session.replica.ring.keys.isEmpty, "\(label)")
        }
        #expect(await house.cloud.sharedZones(of: "_acc-p").isEmpty)
        #expect(await house.cloud.subscriptions(of: "_acc-p").isEmpty)
        #expect(await house.members("a").count == 2)
        for _ in 0 ..< 4 {
            await house.advance(days: 12)
            await house.open(["p", "t", "a", "c"])
        }
        #expect(await house.cloud.zones(of: "_acc-p").isEmpty)
        await house.open(Self.others, rounds: 2)
        await expectCloudShows(house, Self.others, .recipe, Self.recipes)
        await expectCloudSame(house, Self.others)
        await expectCloudSettles(house, Self.others)
    }

    /// Left on the phone while the iPad was shut, and back on the phone before the iPad is opened: nothing
    /// the iPad does weeks later is for a person who is out.
    @Test(arguments: HouseholdCloudWays.all)
    func backBeforeTheOtherDeviceLearnedOfTheLeaving(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        let p = await house.phone("p")
        // The leaving's account work never gets through.
        try await house.leave("p")
        await house.refresh(["a", "c"], rounds: 2)
        await house.advance(days: 2)
        await house.open(Self.others, rounds: 2)
        try await house.join("p", host: "a", as: p.member, identity: p.identity)
        await house.open(["p", "a", "c"], rounds: 3)
        await house.advance(days: 35)
        await house.open(["p", "a", "c"], rounds: 2)
        for _ in 0 ..< 3 {
            await house.open(["t", "p", "a", "c"])
            await house.advance(days: 16)
        }
        #expect(await house.cloud.count(.deleteOwnZone, from: "t") == 0)
        #expect(await house.cloud.count(.leave, from: "t") == 0)
        #expect(await house.cloud.subscriptions(of: "_acc-p").map(\.id).contains(HouseholdCloudLimits.sharedSubscription))
        let left = ["a", "c", "p"]
        await house.open(left, rounds: 2)
        await expectCloudShows(house, left, .recipe, Self.recipes)
        await expectCloudSame(house, left)
        await expectCloudSettles(house, left)
    }

    /// A device that went long ago, with a deletion due, opened after its person came back and went on.
    @Test(arguments: HouseholdCloudWays.byRecordID)
    func aLeavingsDeletionNeverTakesAShelfThatIsInUseAgain(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        let p = await house.phone("p")
        try await house.leave("p")
        await house.open(["t", "p", "a", "c"], rounds: 2)
        await house.advance(days: 2)
        await house.open(["t", "p", "a", "c"], rounds: 2)
        // Both devices know they are out. The person comes back on a new phone, under the same account.
        try await house.join("q", host: "a", as: p.member, account: "_acc-p")
        await house.open(["q", "a", "c"], rounds: 3)
        try await house.put("q", .recipe, .random(), "back again", photo: scenarioPhoto(60))
        await house.open(["q", "a", "c"], rounds: 2)
        for _ in 0 ..< 4 {
            await house.advance(days: 12)
            await house.open(["t", "p", "q", "a", "c"])
        }
        #expect(await house.cloud.zones(of: "_acc-p").count == 1)
        #expect(await house.cloud.count(.deleteOwnZone, from: "t") == 0)
        #expect(await house.cloud.count(.deleteOwnZone, from: "p") == 0)
        #expect(await house.cloud.subscriptions(of: "_acc-p").map(\.id).contains(HouseholdCloudLimits.sharedSubscription))
        let left = ["a", "c", "q"]
        await house.open(left, rounds: 2)
        await expectCloudShows(house, left, .recipe, Self.recipes + ["back again"])
        await expectCloudSame(house, left)
        await expectCloudSettles(house, left)
    }

    /// The phone is lost; the iPad takes it out and adds a new one.
    @Test(arguments: HouseholdCloudWays.all)
    func aLostPhoneReplacedFromTheIPad(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        let p = await house.phone("p")
        let pie = HouseholdItemID.random()
        try await house.put("p", .recipe, pie, "pie")
        await house.open(Self.all, rounds: 2)
        await house.advance(60)
        // Its last edit reached its own shelf and nobody has read it.
        try await house.put("p", .recipe, pie, "pie, last edit", photo: scenarioPhoto(70))
        await house.refresh(["p"])
        let at = await house.phone("t").clock.now
        try await house.phone("t").session.takeOut(phone: p.identity.keys.signing, now: at)
        await house.open(["t"])
        try await house.join("q", host: "t", as: p.member, account: "_acc-p")
        let left = ["a", "c", "t", "q"]
        await house.open(["q", "t", "a", "c"], rounds: 4)
        await expectCloudShows(house, left, .recipe, Self.recipes + ["pie, last edit"])
        #expect(await house.members("a").count == 3)
        await expectCloudSame(house, left)
        await expectCloudSettles(house, left)
        // Somebody finds the phone and opens it: it learns that it is out, and changes nothing.
        await house.advance(days: 2)
        await house.open(["p"] + left, rounds: 2)
        #expect(await house.phone("p").session.replica.status.isIn == false)
        #expect(await house.cloud.count(.leave, from: "p") == 0)
        await house.open(left, rounds: 2)
        await expectCloudShows(house, left, .recipe, Self.recipes + ["pie, last edit"])
        await expectCloudSettles(house, left)
    }

    // MARK: - Delete Everything on one

    /// What the household must be like once the person has shared again from the phone and everyone has met.
    private func expectWholeAgain(_ house: CloudHouse, _ more: [String] = [], _ note: String = "",
                                  sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let left = ["a", "c", "p"]
        await house.open(["p"], rounds: 2)
        // The new way in goes in person, to whoever they next meet.
        try await house.handOverRoster(from: "p", to: "a")
        await house.advance(700)
        await house.open(["a", "c", "p"], rounds: 4)
        await house.advance(700)
        await house.open(["a", "c", "p"], rounds: 2)
        #expect(await house.status("p") == .active, sourceLocation: sourceLocation)
        await expectCloudShows(house, left, .recipe, Self.recipes + more, note, sourceLocation: sourceLocation)
        await expectCloudShows(house, left, .grocery, ["milk"], note, sourceLocation: sourceLocation)
        await expectCloudSame(house, left, note, sourceLocation: sourceLocation)
        await expectCloudSettles(house, left, note, sourceLocation: sourceLocation)
        #expect(await house.cloud.zones(of: "_acc-p").count == 1, sourceLocation: sourceLocation)
        #expect(await house.cloud.sharedZones(of: "_acc-p").count >= 2, sourceLocation: sourceLocation)
        // Everything of theirs, the iPad's too, is on the new shelf.
        let onShelf = await house.cloud.records(in: await house.currentShelf("p") ?? HouseholdCloudZone(name: "none")).count
        #expect(onShelf > 4, sourceLocation: sourceLocation)
    }

    @Test(arguments: HouseholdCloudWays.all, HouseholdFakeRemadeNews.allCases)
    func deleteEverythingOnTheIPadAndShareAgainOnThePhone(settings: HouseholdCloudSettings, news: HouseholdFakeRemadeNews) async throws {
        let house = try await makeHouse(settings) { $0.remadeZoneNews = news }
        try await house.put("p", .recipe, .random(), "not sent yet")
        #expect(await house.deleteEverything("t") == .done)
        #expect(await house.cloud.zones(of: "_acc-p").isEmpty)
        #expect(await house.cloud.sharedZones(of: "_acc-p").isEmpty)
        #expect(await house.cloud.subscriptions(of: "_acc-p").isEmpty)
        await house.open(["p"])
        #expect(await house.status("p") == .ownShelfGone)
        // Nothing is made again by itself, and the others keep what they had.
        await house.advance(days: 3)
        await house.open(["p", "a", "c"], rounds: 2)
        #expect(await house.cloud.zones(of: "_acc-p").isEmpty)
        await expectCloudShows(house, Self.others, .recipe, Self.recipes)
        try await house.shareAgain("p")
        try await expectWholeAgain(house, ["not sent yet"], "news \(news)")
    }

    /// The two orders: the person shares again before anyone else has noticed, or after everyone has.
    @Test(arguments: HouseholdCloudWays.all, [true, false])
    func shareAgainBeforeOrAfterTheOthersNoticedAndAfterARestartMidWay(settings: HouseholdCloudSettings,
                                                                     othersNoticedFirst: Bool) async throws {
        let house = try await makeHouse(settings)
        await house.deleteEverything("t")
        if othersNoticedFirst { await house.open(Self.others, rounds: 2) }
        await house.open(["p"])
        try await house.shareAgain("p")
        try await house.restart("p")
        await house.open(["p"])
        #expect(await house.cloud.zones(of: "_acc-p").count == 1)
        // The others' shelves are unreachable and not gone, over a day and a restart: nothing is asked.
        await house.advance(days: 2)
        await house.open(["p"])
        try await house.restart("p")
        await house.open(["p"])
        #expect(await house.status("p") == .active)
        try await house.put("p", .recipe, .random(), "since")
        await house.open(["p"])
        try await expectWholeAgain(house, ["since"])
    }

    /// One try stops after the shelf was deleted, with the answer lost; the person shares again on the
    /// phone; the retry arrives weeks later. The shelf made since is spared, and what it listens to too.
    @Test(arguments: HouseholdCloudWays.all, [0.0, 20.0])
    func aWipesRetryArrivingAfterSharingAgainSparesTheNewShelf(settings: HouseholdCloudSettings, days: Double) async throws {
        let house = try await makeHouse(settings)
        await house.cloud.loseAnswers(next: 1, to: .deleteOwnZone, from: "t")
        #expect(await house.deleteEverything("t") == .waiting)
        #expect(await house.cloud.zones(of: "_acc-p").isEmpty)
        await house.advance(120)
        await house.open(["p"])
        #expect(await house.status("p") == .ownShelfGone)
        try await house.shareAgain("p")
        await house.open(["p"], rounds: 2)
        try await house.handOverRoster(from: "p", to: "a")
        await house.advance(days: days)
        await house.advance(700)
        await house.open(["a", "c", "p"], rounds: 3)
        let t = await house.phone("t")
        #expect(await t.keeper.runWipe(now: t.clock.now) == .done)
        #expect(await t.keeper.runWipe(now: t.clock.now) == .nothingPending)
        #expect(await house.cloud.zones(of: "_acc-p").count == 1)
        #expect(await house.cloud.sharedZones(of: "_acc-p").count >= 2)
        #expect(await house.cloud.subscriptions(of: "_acc-p").map(\.id).contains(HouseholdCloudLimits.sharedSubscription))
        try await expectWholeAgain(house)
    }

    /// The tap was offline, with a clock days wrong, and the person went on using the household on the
    /// phone until the retry: everything goes, as it was asked, and the phone is asked again.
    @Test(arguments: [-3.0, 0.0, 3.0])
    func aWipeTappedOfflineWithAWrongClockStillDeletesWhatWasThere(days: Double) async throws {
        let house = try await makeHouse()
        await house.setClockOffset("t", seconds: days * 86_400)
        await house.cloud.setOffline("t", true)
        #expect(await house.deleteEverything("t") == .waiting)
        await house.advance(days: 5)
        await house.open(["p", "a", "c"], rounds: 2)
        #expect(await house.status("p") == .active)
        await house.cloud.setOffline("t", false)
        let t = await house.phone("t")
        #expect(await t.keeper.runWipe(now: t.clock.now) == .done)
        #expect(await house.cloud.zones(of: "_acc-p").isEmpty)
        await house.open(["p"])
        #expect(await house.status("p") == .ownShelfGone)
        try await house.shareAgain("p")
        try await expectWholeAgain(house, "days \(days)")
    }

    private func expectWholeAgain(_ house: CloudHouse, _ note: String) async throws {
        try await expectWholeAgain(house, [], note)
    }

    /// Both devices deleted everything, one of them while offline. A housemate adds the person again on a
    /// new phone; the late retry, in either order, spares what is in use.
    @Test(arguments: HouseholdCloudWays.byRecordID, [true, false])
    func bothDevicesDeletedEverythingAndThePersonIsAddedAgain(settings: HouseholdCloudSettings, thePhoneWasFirst: Bool) async throws {
        let house = try await makeHouse(settings)
        let (first, late) = thePhoneWasFirst ? ("p", "t") : ("t", "p")
        await house.cloud.setOffline(late, true)
        #expect(await house.deleteEverything(late) == .waiting)
        #expect(await house.deleteEverything(first) == .done)
        await house.advance(days: 2)
        await house.open(Self.others, rounds: 2)
        let person = await house.phone("p").member
        let at = await house.phone("a").clock.now
        try await house.phone("a").session.takeOut(person, now: at)
        await house.open(Self.others, rounds: 2)
        try await house.join("q", host: "a", as: person, account: "_acc-p")
        await house.open(["q", "a", "c"], rounds: 3)
        try await house.put("q", .recipe, .random(), "by q")
        await house.open(["q", "a", "c"], rounds: 2)
        await house.cloud.setOffline(late, false)
        let phone = await house.phone(late)
        #expect(await phone.keeper.runWipe(now: phone.clock.now) == .done)
        #expect(await house.cloud.zones(of: "_acc-p").count == 1)
        #expect(await house.cloud.sharedZones(of: "_acc-p").count == 2)
        let left = ["a", "c", "q"]
        await house.open(left, rounds: 2)
        await expectCloudShows(house, left, .recipe, Self.recipes + ["by q"])
        await expectCloudShows(house, left, .grocery, ["milk"])
        await expectCloudSame(house, left)
        await expectCloudSettles(house, left)
    }

    /// Somebody who really is gone while the grace runs is told as gone when it is over, and their things
    /// stay.
    @Test func aShelfThatNeverComesBackIsGoneOnceTheGraceIsOver() async throws {
        let house = try await makeHouse()
        await house.deleteEverything("t")
        await house.open(["p"])
        // c's phone is lost for good, with the share; a's comes back.
        await house.cloud.forceDeleteZone(await house.phone("c").shelf(), reason: .deleted)
        try await house.shareAgain("p")
        await house.open(["p"], rounds: 2)
        try await house.handOverRoster(from: "p", to: "a")
        await house.advance(700)
        await house.open(["a", "p"], rounds: 3)
        #expect(await house.status("p") == .active)
        let c = await house.phone("c").member
        let standing = await house.phone("p").session.replica.shelves[c]
        #expect(standing == nil, "\(String(describing: standing))")
        await house.advance(days: 31)
        await house.open(["p", "a"], rounds: 2)
        let later = await house.phone("p").session.replica.shelves[c]
        if case .gone = later {} else { Issue.record("after the grace: \(String(describing: later))") }
        await expectCloudShows(house, ["a", "p"], .recipe, Self.recipes)
        await expectCloudSame(house, ["a", "p"])
        await expectCloudSettles(house, ["a", "p"])
    }

    /// The subscriptions, whether or not iCloud ends those on a zone with the zone: none is left after a
    /// Delete Everything, and all three are there again once the person has shared again and both devices
    /// of theirs have been opened.
    @Test(arguments: [true, false])
    func theSubscriptionsGoWithAWipeAndComeBackWithSharingAgain(endWithTheirZone: Bool) async throws {
        let house = try await makeHouse { $0.subscriptionsEndWithTheirZone = endWithTheirZone }
        let expected = await house.cloud.subscriptions(of: "_acc-p").map(\.id)
        #expect(expected.contains(HouseholdCloudLimits.sharedSubscription) && expected.count >= 2)
        // Removed by another device's Delete Everything.
        await house.deleteEverything("t")
        #expect(await house.cloud.subscriptions(of: "_acc-p").isEmpty)
        await house.open(["p"])
        #expect(await house.status("p") == .ownShelfGone)
        try await house.shareAgain("p")
        await house.open(["p"], rounds: 2)
        #expect(await house.cloud.subscriptions(of: "_acc-p").map(\.id) == expected)
    }

    /// By link, a going moves the shelf, and both devices set about it at once.
    @Test(arguments: HouseholdCloudWays.byLink, [HouseholdFakeCall.makeOwnZone, .save, .page, .makeShare])
    func byLinkBothDevicesMovingTheShelfAtOnceMakeOne(settings: HouseholdCloudSettings, call: HouseholdFakeCall) async throws {
        let house = try await makeHouse(settings)
        try await house.leave("c")
        await house.open(["p", "t", "a", "c"], rounds: 3)
        await house.advance(days: 1.2)
        await house.cloud.before(call, on: "t") { await house.refresh(["p"]) }
        await house.refresh(["t"])
        await house.open(["t", "p", "a"], rounds: 4)
        let shelfOfP = await house.currentShelf("p")
        #expect(await house.currentShelf("t") == shelfOfP)
        #expect(await house.cloud.zones(of: "_acc-p").count == 2)
        try await house.put("t", .recipe, .random(), "by t, since", photo: scenarioPhoto(81))
        try await house.put("p", .recipe, .random(), "by p, since", photo: scenarioPhoto(82))
        let left = ["a", "p", "t"]
        await house.open(["t", "p", "a"], rounds: 3)
        await expectCloudShows(house, left, .recipe, Self.recipes + ["by p, since", "by t, since"])
        await expectCloudSame(house, left)
        await expectCloudSettles(house, left)
    }

    // MARK: - Delete Data, with two devices

    /// Delete Data takes the zone under both devices. One shares again; the other is told that the old
    /// shelf is gone, reads the new one whole, and puts up what is its own.
    @Test(arguments: HouseholdCloudWays.all, [true, false])
    func deleteDataUnderBothDevicesAndSharedAgainOnOne(settings: HouseholdCloudSettings, expires: Bool) async throws {
        let house = try await makeHouse(settings) { $0.remadeZoneExpiresPositions = expires }
        try await house.put("t", .recipe, .random(), "unsent on t")
        await house.cloud.purge("_acc-p")
        await house.open(["p"])
        #expect(await house.status("p") == .ownShelfGone)
        try await house.shareAgain("p")
        await house.open(["p"], rounds: 2)
        // t never learned that there was a time without a shelf.
        await house.open(["t"], rounds: 3)
        #expect(await house.status("t") == .active)
        #expect(await house.cloud.zones(of: "_acc-p").count == 1)
        try await house.handOverRoster(from: "p", to: "c")
        await house.advance(700)
        await house.open(Self.all, rounds: 4)
        await house.advance(700)
        await house.open(Self.all, rounds: 2)
        await expectCloudShows(house, Self.all, .recipe, Self.recipes + ["unsent on t"])
        await expectCloudShows(house, Self.all, .grocery, ["milk"])
        await expectCloudSame(house, Self.all)
        await expectCloudSettles(house, Self.all)
    }

    /// Both devices find the shelf gone, and both share again before either sees the other's.
    @Test(arguments: HouseholdCloudWays.all)
    func bothDevicesShareAgainAtOnceAndMakeOneShelf(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        await house.cloud.purge("_acc-p")
        await house.open(["p", "t"])
        try await house.shareAgain("p")
        try await house.shareAgain("t")
        await house.cloud.before(.makeOwnZone, on: "t") { await house.refresh(["p"]) }
        await house.open(["t", "p"], rounds: 3)
        #expect(await house.cloud.zones(of: "_acc-p").count == 1)
        let links = await Set([house.phone("p").files.load()?.ownLink, house.phone("t").files.load()?.ownLink])
        #expect(links.count == 1)
        try await house.handOverRoster(from: "t", to: "a")
        await house.advance(700)
        await house.open(Self.all, rounds: 4)
        await house.advance(700)
        await house.open(Self.all, rounds: 2)
        await expectCloudShows(house, Self.all, .recipe, Self.recipes)
        await expectCloudShows(house, Self.all, .grocery, ["milk"])
        await expectCloudSame(house, Self.all)
        await expectCloudSettles(house, Self.all)
    }
}
