// HouseholdCloudGoingScenarioTests.swift
// Goings over the real carrier, keeper and core: leaving, being taken out, coming back, two who take each
// other out, a lost phone, Delete Everything, Delete Data, sharing stopped in iOS Settings, and a shelf
// left by somebody who may read it no more (plan sections 2, 3, 4, 5 and 18).

@testable import CloudKitSync
import FernletDomainModel
@testable import FernletHousehold
import Foundation
import Testing

@Suite struct HouseholdCloudGoingScenarioTests {
    private static let four = ["a", "b", "c", "d"]

    /// Four people, each with a recipe and a photo, and one line for groceries.
    private func makeHouse(_ settings: HouseholdCloudSettings = HouseholdCloudSettings(),
                           _ icloud: @escaping @Sendable (inout HouseholdFakeSettings) -> Void = { _ in }) async throws -> CloudHouse {
        let house = await CloudHouse(settings: settings, icloud: icloud)
        try await house.foundHousehold(Self.four)
        for (index, label) in Self.four.enumerated() {
            try await house.put(label, .recipe, .random(), "recipe by \(label)", photo: scenarioPhoto(index + 1))
        }
        try await house.putJoint("d", .grocery, .random(), "milk")
        await house.open(Self.four, rounds: 3)
        return house
    }

    private static let recipes = four.map { "recipe by \($0)" }

    private func takeOut(_ house: CloudHouse, _ label: String, by other: String) async throws {
        let at = await house.phone(other).clock.now
        try await house.phone(other).session.takeOut(await house.phone(label).member, now: at)
    }

    /// Lets days pass with everybody opening Fernlet each day.
    private func days(_ count: Int, _ house: CloudHouse, _ labels: [String]) async {
        for _ in 0 ..< count {
            await house.advance(days: 1)
            await house.open(labels)
        }
    }

    // MARK: - Leaving

    @Test(arguments: HouseholdCloudWays.all)
    func aLeaverGoesAndTheOthersKeepTheirThingsAfterTheShelfIsGone(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        let left = ["a", "b", "c"]
        let d = await house.phone("d")
        let keys = await house.phone("a").session.replica.ring.keys.count
        // Written and left in one breath (a leaving refreshes before it signs): nobody has read it.
        try await house.put("d", .recipe, .random(), "last recipe by d", photo: scenarioPhoto(90))
        await house.refresh(["d"])
        try await house.phone("d").session.leave(now: d.clock.now)
        await house.open(["d"])
        await house.open(left, rounds: 3)
        #expect(await house.members("a").count == 3)
        // One new key for everybody, and countersigned by two others.
        for label in left {
            let replica = await house.phone(label).session.replica
            #expect(replica.ring.keys.count == keys + 1, "\(label) holds \(replica.ring.keys.count)")
            let gone = replica.roster.view.memberships.filter { $0.member == d.member && $0.endedAt != nil }
            let countersigners = gone.first.map { Set($0.endedBy) } ?? []
            #expect(gone.count == 1 && countersigners.subtracting([d.member]).count >= 2, "\(label)")
        }
        // The leaver's phone has left every share, listens to nothing and still holds its shelf.
        await house.open(["d"])
        #expect(await house.cloud.sharedZones(of: "_acc-d").isEmpty)
        #expect(await house.cloud.subscriptions(of: "_acc-d").isEmpty)
        #expect(await house.cloud.zones(of: "_acc-d").count == 1)
        #expect(await d.session.replica.ring.keys.isEmpty)
        // A day on they are on nobody's list; nobody's share carries them.
        await house.advance(days: 1)
        await house.open(left, rounds: 2)
        await house.advance(700)
        await house.open(left, rounds: 2)
        for label in left {
            let shelf = try #require(await house.currentShelf(label))
            let on = await house.cloud.participants(of: shelf) ?? [:]
            #expect(on["_acc-d"] == nil, "\(label) still lists the leaver")
        }
        // Thirty days on the shelf goes, at the second opening after them.
        for _ in 0 ..< 4 {
            await house.advance(days: 11)
            await house.open(["d"] + left)
        }
        #expect(await house.cloud.zones(of: "_acc-d").isEmpty)
        await house.open(left, rounds: 3)
        await expectCloudShows(house, left, .recipe, Self.recipes + ["last recipe by d"])
        await expectCloudShows(house, left, .grocery, ["milk"])
        await expectCloudSame(house, left)
        await expectCloudSettles(house, left)
        // Somebody who joins afterwards gets the leaver's things, photos too, from whoever keeps them.
        try await house.join("e", host: "b")
        await house.open(["e"] + left, rounds: 3)
        await expectCloudShows(house, ["e"], .recipe, Self.recipes + ["last recipe by d"])
        await expectCloudSame(house, left + ["e"])
        await expectCloudSettles(house, left + ["e"])
    }

    /// Offline when they left: the statement, the leaving of the shares and the subscription all wait, also
    /// over a restart, and then happen once.
    @Test func aLeavingOfflineHappensWhenTheNetworkIsBackAndOnce() async throws {
        let house = try await makeHouse()
        let left = ["a", "b", "c"]
        await house.cloud.setOffline("d", true)
        try await house.phone("d").session.leave(now: await house.phone("d").clock.now)
        await house.open(["d"])
        await house.advance(3600)
        await house.open(["d"] + left)
        #expect(await house.members("a").count == 4)
        try await house.restart("d")
        await house.cloud.setOffline("d", false)
        await house.open(["d"])
        try await house.restart("d")
        await house.open(["d"])
        await house.open(left, rounds: 3)
        #expect(await house.members("a").count == 3)
        #expect(await house.cloud.sharedZones(of: "_acc-d").isEmpty)
        #expect(await house.cloud.subscriptions(of: "_acc-d").isEmpty)
        await house.cloud.clearLog()
        await house.open(["d"], rounds: 3)
        #expect(await house.cloud.count(.leave, from: "d") == 0)
        #expect(await house.cloud.count(.removeSubscriptions, from: "d") == 0)
        await days(2, house, left)
        await expectCloudShows(house, left, .recipe, Self.recipes)
        await expectCloudSame(house, left)
        await expectCloudSettles(house, left)
    }

    /// Left with the shelf unreachable for good: nothing of it is lost, and a wipe afterwards removes it.
    @Test func aLeaverWhoDeletesEverythingTheSameDayTakesNothingFromTheOthers() async throws {
        let house = try await makeHouse()
        let left = ["a", "b", "c"]
        try await house.leave("d")
        await house.open(["d", "a"], rounds: 2)
        await house.deleteEverything("d")
        #expect(await house.cloud.zones(of: "_acc-d").isEmpty)
        await days(20, house, left)
        await expectCloudShows(house, left, .recipe, Self.recipes)
        #expect(await house.members("c").count == 3)
        await expectCloudSame(house, left)
        await expectCloudSettles(house, left)
    }

    @Test(arguments: HouseholdCloudWays.all)
    func ofTwoPeopleOneLeavesAndTheOtherCarriesOn(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings)
        try await house.foundHousehold(["a", "b"])
        try await house.put("a", .recipe, .random(), "by a", photo: scenarioPhoto(1))
        try await house.put("b", .recipe, .random(), "by b", photo: scenarioPhoto(2))
        await house.open(["a", "b"], rounds: 2)
        try await house.leave("b")
        await house.open(["b", "a"], rounds: 2)
        for _ in 0 ..< 5 {
            await house.advance(days: 10)
            await house.open(["b", "a"])
        }
        #expect(await house.cloud.zones(of: "_acc-b").isEmpty)
        #expect(await house.status("a") == .active)
        try await house.put("a", .recipe, .random(), "since")
        await house.open(["a"])
        await expectCloudShows(house, ["a"], .recipe, ["by a", "by b", "since"])
        #expect(await house.missingPhotos("a").isEmpty)
        await expectCloudSettles(house, ["a"])
        // And somebody may join them.
        try await house.join("c", host: "a")
        await house.open(["c", "a"], rounds: 3)
        await expectCloudShows(house, ["a", "c"], .recipe, ["by a", "by b", "since"])
        await expectCloudSame(house, ["a", "c"])
        await expectCloudSettles(house, ["a", "c"])
    }

    // MARK: - Being taken out

    /// Taken out while their phone was shut, and opened within the day, or weeks later when every share is
    /// closed to them.
    @Test(arguments: HouseholdCloudWays.all, [0.5, 20.0])
    func aPersonTakenOutWhileShutWritesNothingMore(settings: HouseholdCloudSettings, daysShut: Double) async throws {
        let house = try await makeHouse(settings)
        let left = ["a", "b", "c"]
        try await house.put("d", .recipe, .random(), "unsent by d")
        try await takeOut(house, "d", by: "a")
        await house.open(left, rounds: 3)
        await house.advance(days: daysShut)
        await house.open(left, rounds: 2)
        await house.advance(700)
        await house.open(left, rounds: 2)
        let kept = await house.cloud.records(in: await house.phone("d").shelf()).count
        await house.open(["d"])
        // By record id and weeks late, d cannot read why: every share is gone, and that is only asked about
        // a day later. Otherwise d reads it, and reads on for a day.
        await house.advance(days: 1.1)
        await house.open(["d"])
        await house.advance(days: 1.1)
        await house.open(["d"] + left, rounds: 2)
        let status = await house.status("d")
        let isBlind = settings.wayIn == .byRecordID && daysShut > 1
        #expect(status.isIn == isBlind, "\(status)")
        if isBlind {
            guard case .askingToLeave = status else {
                Issue.record("shut out of every share, and not asking: \(status)")
                return
            }
            // Somebody they meet hands them the statement; then they know.
            try await house.handOverRoster(from: "a", to: "d")
            await house.open(["d"])
            #expect(await house.status("d").isIn == false)
        }
        // Whatever they did meanwhile, nothing anybody put in since was readable, and nothing of theirs is lost.
        #expect(await house.cloud.records(in: await house.phone("d").shelf()).count <= kept + 2)
        await house.open(left, rounds: 2)
        #expect(await house.members("a").count == 3)
        for label in left {
            let texts = await house.texts(label, .recipe)
            #expect(Set(Self.recipes).isSubset(of: texts), "\(label)")
        }
        await expectCloudSame(house, left)
        await expectCloudSettles(house, left)
    }

    /// By link: somebody taken out still holds the old link and their keys. What is put in afterwards goes
    /// to a shelf they have no link to, nothing in the zone they can still open tells them the new one, and
    /// nothing in it that was put in since opens with the keys they hold.
    @Test(arguments: HouseholdCloudWays.byLink)
    func byLinkTheOldLinkLeadsToNothingPutInAfterwards(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        let left = ["a", "b", "c"]
        let d = await house.phone("d")
        let former = await house.phone("a").shelf()
        let ringOfD = await d.session.replica.ring
        let household = await d.session.replica.household
        try await takeOut(house, "d", by: "a")
        await house.open(left, rounds: 2)
        try await house.put("a", .recipe, .random(), "put in after d went", photo: scenarioPhoto(50))
        try await house.putJoint("b", .grocery, .random(), "eggs after d went")
        await house.open(left, rounds: 2)
        // A day on, the day of reading on is over: each shelf moves.
        await house.advance(days: 1.1)
        await house.open(left, rounds: 4)
        let moved = try #require(await house.currentShelf("a"))
        #expect(moved != former, "the shelf did not move")
        try await house.put("a", .recipe, .random(), "put in after the move")
        await house.open(left, rounds: 3)
        await expectCloudShows(house, left, .recipe, Self.recipes + ["put in after d went", "put in after the move"])
        await expectCloudShows(house, left, .grocery, ["eggs after d went", "milk"])
        // d's account, with the link it was given: it may still open the zone that was left.
        let newLink = try #require(await house.cloud.share(of: moved)?.link)
        for zone in [former] + [await house.phone("b").shelf(), await house.phone("c").shelf()] {
            for record in await house.cloud.records(in: zone) where !record.payload.isEmpty {
                guard let keyID = HouseholdSealer.keyID(ofPayload: record.payload), let key = ringOfD.keys[keyID] else { continue }
                let owner = try #require([await house.phone("a"), await house.phone("b"), await house.phone("c")].first { $0.account == zone.owner })
                let bytes = try HouseholdSealer.open(record.payload, name: record.name, shelf: owner.member, household: household, key: key)
                for text in ["after d went", "after the move", newLink, moved.name] {
                    #expect(bytes.range(of: Data(text.utf8)) == nil, "d can read \(text) in \(zone.name)")
                }
            }
        }
        // And the new shelf cannot be joined with the old link.
        let database = await house.cloud.database("d-modified", account: "_acc-d")
        let oldLink = try #require(await house.cloud.share(of: former)?.link)
        await #expect(throws: HouseholdCloudError.self) { try await database.join(link: oldLink, expecting: moved) }
        #expect(await house.cloud.sharedZones(of: "_acc-d").contains(moved) == false)
        await expectCloudSame(house, left)
        await expectCloudSettles(house, left)
        // Sixty days later the zones that were left are deleted.
        for _ in 0 ..< 7 {
            await house.advance(days: 10)
            await house.open(left)
        }
        for label in left { #expect(await house.cloud.zones(of: "_acc-\(label)").count == 1, "\(label)") }
        await house.open(left, rounds: 2)
        await expectCloudSame(house, left)
        await expectCloudSettles(house, left)
    }

    /// By link, a device that was shut while everybody's shelf moved finds its way through the zones that
    /// were left, also when two people went one after the other.
    @Test(arguments: HouseholdCloudWays.byLink, [1, 2])
    func byLinkADeviceThatWasShutFindsTheMovedShelves(settings: HouseholdCloudSettings, goings: Int) async throws {
        let five = Self.four + ["e"]
        let house = await CloudHouse(settings: settings)
        try await house.foundHousehold(five)
        for label in five { try await house.put(label, .recipe, .random(), "recipe by \(label)") }
        await house.open(five, rounds: 2)
        // c is shut from here on.
        var left = ["a", "b", "d", "e"]
        for (who, by) in [("e", "a"), ("d", "b")].prefix(goings) {
            try await takeOut(house, who, by: by)
            left.removeAll { $0 == who }
            await house.open(left, rounds: 3)
            await house.advance(days: 1.5)
            await house.open(left, rounds: 4)
        }
        try await house.put("a", .recipe, .random(), "since")
        await house.open(left, rounds: 2)
        await house.advance(days: 10)
        await house.open(["c"] + left, rounds: 4)
        await house.advance(days: 1.1)
        await house.open(["c"] + left, rounds: 4)
        let remaining = ["c"] + left
        await expectCloudShows(house, remaining, .recipe, five.map { "recipe by \($0)" } + ["since"])
        await expectCloudSame(house, remaining)
        await expectCloudSettles(house, remaining)
    }

    // MARK: - Coming back

    @Test(arguments: HouseholdCloudWays.all, [3.0, 45.0])
    func aPersonWhoLeftComesBackUnderTheirOwnIDAndChangesTheirOwnThings(settings: HouseholdCloudSettings, after: Double) async throws {
        let house = try await makeHouse(settings)
        let left = ["a", "b", "c"]
        let d = await house.phone("d")
        let pie = HouseholdItemID.random()
        try await house.put("d", .recipe, pie, "pie by d")
        await house.open(Self.four, rounds: 2)
        try await house.leave("d")
        await house.open(["d"] + left, rounds: 2)
        for _ in 0 ..< 3 {
            await house.advance(days: after / 3)
            await house.open(["d"] + left)
        }
        try await house.join("d", host: "b", as: d.member, identity: d.identity)
        await house.open(["d"] + left, rounds: 4)
        #expect(await house.members("a").count == 4)
        #expect(await house.status("d") == .active)
        try await house.put("d", .recipe, pie, "pie by d, changed since")
        await house.open(["d"] + left, rounds: 3)
        await expectCloudShows(house, Self.four, .recipe, Self.recipes + ["pie by d, changed since"])
        await house.advance(days: 35)
        await house.open(Self.four, rounds: 3)
        #expect(await house.cloud.zones(of: "_acc-d").count >= 1)
        #expect(await house.cloud.subscriptions(of: "_acc-d").map(\.id).contains(HouseholdCloudLimits.sharedSubscription))
        await expectCloudShows(house, Self.four, .recipe, Self.recipes + ["pie by d, changed since"])
        await expectCloudSame(house, Self.four)
        await expectCloudSettles(house, Self.four)
    }

    /// Back on the phone they left on: its carrier still remembers how far it had read everybody, and the
    /// household it is handed begins with no photo. Everything is there again all the same.
    @Test(arguments: HouseholdCloudWays.all)
    func comingBackOnThePhoneThatRemembersHowFarItHadReadGetsEverythingAgain(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        let left = ["a", "b", "c"]
        try await house.leave("d")
        await house.open(["d"] + left, rounds: 2)
        await days(3, house, ["d"] + left)
        try await house.comeBack("d", host: "a")
        await house.open(["d"] + left, rounds: 4)
        #expect(await house.members("a").count == 4)
        #expect(await house.status("d") == .active)
        await expectCloudShows(house, Self.four, .recipe, Self.recipes)
        #expect(await house.missingPhotos("d").count == 0, "photos are missing on the phone that came back")
        await expectCloudSettles(house, Self.four)
    }

    /// Back before the leaving's account work got through, on the same device: the late retry does not
    /// leave the shares of a household the person is in.
    @Test func backBeforeTheLeavingsOwnWorkWasDone() async throws {
        let house = try await makeHouse()
        let left = ["a", "b", "c"]
        let d = await house.phone("d")
        try await house.leave("d")
        // The statement went up. Leaving the shares and the subscription did not.
        await house.cloud.answer(.unreachable, next: 2, to: .ownZoneNames, from: "d")
        await house.cloud.answer(.unreachable, next: 2, to: .sharedZones, from: "d")
        await house.account("d")
        let going = try #require(d.files.loadGoing())
        #expect(!going.sharesDone && !going.subscriptionsDone)
        await house.open(left, rounds: 2)
        try await house.comeBack("d", host: "a")
        await house.open(["d"] + left, rounds: 4)
        #expect(await house.cloud.count(.leave, from: "d") == 0)
        #expect(await house.phone("d").files.loadGoing() == nil)
        #expect(await house.cloud.subscriptions(of: "_acc-d").map(\.id).contains(HouseholdCloudLimits.sharedSubscription))
        await expectCloudShows(house, Self.four, .recipe, Self.recipes)
        await expectCloudSame(house, Self.four)
        await expectCloudSettles(house, Self.four)
    }

    // MARK: - Two who take each other out

    @Test(arguments: HouseholdCloudWays.all)
    func twoWhoTakeEachOtherOutAreBothOutAndCanBothComeBack(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        let c = await house.phone("c"), d = await house.phone("d")
        try await takeOut(house, "d", by: "c")
        try await takeOut(house, "c", by: "d")
        // Each writes its statement before it has read the other's.
        await house.cloud.before(.save, on: "c") { await house.refresh(["d"]) }
        await house.refresh(["c"])
        await house.open(["a", "b", "c", "d"], rounds: 3)
        for label in ["a", "b"] { #expect(await house.members(label) == (await house.members("a"))) }
        #expect(await house.members("a").count == 2)
        for label in ["c", "d"] { #expect(await house.status(label).isIn == false, "\(label)") }
        await expectCloudShows(house, ["a", "b"], .recipe, Self.recipes)
        await days(3, house, ["a", "b", "c", "d"])
        try await house.join("c", host: "a", as: c.member, identity: c.identity)
        try await house.join("d", host: "b", as: d.member, identity: d.identity)
        await house.open(["c", "d", "a", "b"], rounds: 4)
        await house.advance(700)
        await house.open(Self.four, rounds: 3)
        #expect(await house.members("a").count == 4)
        await expectCloudShows(house, Self.four, .recipe, Self.recipes)
        await expectCloudShows(house, Self.four, .grocery, ["milk"])
        await expectCloudSame(house, Self.four)
        await expectCloudSettles(house, Self.four)
    }

    // MARK: - A lost phone

    @Test(arguments: HouseholdCloudWays.all)
    func aLostPhoneReplacedByAHousemateKeepsItsLastEditsAndItsShelf(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        let d = await house.phone("d")
        let pie = HouseholdItemID.random(), cake = HouseholdItemID.random()
        try await house.put("d", .recipe, pie, "pie by d")
        try await house.put("d", .recipe, cake, "cake by d")
        await house.open(Self.four, rounds: 2)
        await house.advance(60)
        // The last edit and the last removal reached its shelf and nobody read them.
        try await house.put("d", .recipe, pie, "pie by d, last edit", photo: scenarioPhoto(71))
        try await house.remove("d", .recipe, cake)
        await house.refresh(["d"])
        await house.advance(days: 4)
        let at = await house.phone("a").clock.now
        try await house.phone("a").session.takeOut(phone: d.identity.keys.signing, now: at)
        try await house.join("n", host: "a", as: d.member, account: "_acc-d")
        let left = ["a", "b", "c", "n"]
        await house.open(["n", "a", "b", "c"], rounds: 4)
        #expect(await house.members("a").count == 4)
        await expectCloudShows(house, left, .recipe, Self.recipes + ["pie by d, last edit"])
        await expectCloudShows(house, left, .grocery, ["milk"])
        await house.advance(days: 1.5)
        await house.open(left, rounds: 4)
        #expect(await house.cloud.zones(of: "_acc-d").count >= 1)
        await expectCloudShows(house, left, .recipe, Self.recipes + ["pie by d, last edit"])
        await expectCloudSame(house, left)
        await expectCloudSettles(house, left)
    }

    // MARK: - Delete Everything, Delete Data, a reset

    /// One person with one device deletes everything. No statement says so; they stay listed, their things
    /// stay with everybody, and a newcomer gets them, photos too.
    @Test(arguments: HouseholdCloudWays.all)
    func deleteEverythingByOnePersonRemovesNothingFromTheOthers(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings) { $0.leavingIsUnseen = true }
        let left = ["a", "b", "c"]
        #expect(await house.deleteEverything("d") == .done)
        #expect(await house.cloud.zones(of: "_acc-d").isEmpty)
        #expect(await house.cloud.sharedZones(of: "_acc-d").isEmpty)
        #expect(await house.cloud.subscriptions(of: "_acc-d").isEmpty)
        await house.open(left, rounds: 2)
        await days(20, house, left)
        #expect(await house.members("a").count == 4)
        for label in left { #expect(await house.status(label) == .active, "\(label)") }
        await expectCloudShows(house, left, .recipe, Self.recipes)
        await expectCloudShows(house, left, .grocery, ["milk"])
        try await house.join("e", host: "c")
        await house.open(["e"] + left, rounds: 3)
        await expectCloudShows(house, ["e"], .recipe, Self.recipes)
        #expect(await house.missingPhotos("e").isEmpty)
        await expectCloudSame(house, left + ["e"])
        await expectCloudSettles(house, left + ["e"])
    }

    /// Delete Data in Settings, or an encrypted-data reset: the person is asked, nothing is sent again by
    /// itself, and Share again puts everything of theirs up under a new link, handed over in person.
    @Test(arguments: HouseholdCloudWays.all, [HouseholdCloudLoss.purged, .encryptedReset])
    func aPurgeOrAResetIsAnsweredByShareAgain(settings: HouseholdCloudSettings, reason: HouseholdCloudLoss) async throws {
        for news in HouseholdFakeRemadeNews.allCases {
            let house = try await makeHouse(settings) {
                $0.remadeZoneNews = news
                $0.remadeZoneExpiresPositions = news == .nothing
                $0.readingSaysOnlyMissing = news == .lostOnly
            }
            let oldLink = try #require(await house.cloud.share(of: await house.phone("d").shelf())?.link)
            if reason == .purged { await house.cloud.purge("_acc-d") } else { await house.cloud.resetEncryptedData(of: "_acc-d") }
            try await house.put("d", .recipe, .random(), "unsent by d")
            for _ in 0 ..< 3 {
                await house.open(["d", "a", "b", "c"])
                await house.advance(days: 1)
            }
            #expect(await house.status("d") == .ownShelfGone, "\(news)")
            #expect(await house.cloud.zones(of: "_acc-d").isEmpty)
            await expectCloudShows(house, ["a", "b", "c"], .recipe, Self.recipes, "\(news)")
            // d still reads the others.
            try await house.put("a", .recipe, .random(), "meanwhile")
            await house.open(["a", "d"])
            #expect(await house.texts("d", .recipe).contains("meanwhile"))
            try await house.shareAgain("d")
            await house.open(["d"], rounds: 2)
            let link = try #require(await house.cloud.share(of: await house.phone("d").shelf())?.link)
            #expect(link != oldLink)
            try await house.handOverRoster(from: "d", to: "b")
            await house.advance(700)
            await house.open(["b", "a", "c", "d"], rounds: 4)
            await expectCloudShows(house, Self.four, .recipe, Self.recipes + ["meanwhile", "unsent by d"], "\(news)")
            await expectCloudShows(house, Self.four, .grocery, ["milk"], "\(news)")
            await expectCloudSame(house, Self.four, "\(news)")
            await expectCloudSettles(house, Self.four, "\(news)")
            // On the shelf itself, and not only kept by others.
            let onShelf = await house.cloud.records(in: await house.phone("d").shelf())
            #expect(onShelf.count >= 5, "\(news): \(onShelf.count) records on the remade shelf")
        }
    }

    /// The shelf goes again after Share again, and is shared again: nothing depends on it being the first
    /// time. And a save, rather than a reading, finds it gone.
    @Test func aShelfLostTwiceAndFoundGoneByASave() async throws {
        let house = try await makeHouse()
        for round in 0 ..< 2 {
            try await house.put("d", .recipe, .random(), "unsent \(round)")
            let cloud = house.cloud
            await cloud.before(.save, on: "d") { await cloud.purge("_acc-d") }
            await house.refresh(["d"])
            #expect(await house.status("d") == .ownShelfGone, "round \(round)")
            await house.advance(days: 2)
            await house.open(Self.four)
            #expect(await house.cloud.zones(of: "_acc-d").isEmpty)
            try await house.shareAgain("d")
            try await house.restart("d")
            await house.open(["d"], rounds: 2)
            try await house.handOverRoster(from: "d", to: "a")
            await house.advance(700)
            await house.open(Self.four, rounds: 4)
        }
        await expectCloudShows(house, Self.four, .recipe, Self.recipes + ["unsent 0", "unsent 1"])
        await expectCloudSame(house, Self.four)
        await expectCloudSettles(house, Self.four)
    }

    // MARK: - Sharing stopped in iOS Settings

    /// The zone stays and its share goes. It is shared again by itself, with a new link; until somebody
    /// meets the owner the others keep what they had.
    @Test(arguments: HouseholdCloudWays.all)
    func sharingStoppedInSettingsHealsWithTheNewLinkHandedOver(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        let shelf = await house.phone("d").shelf()
        await house.cloud.forceDeleteShare(of: shelf)
        try await house.put("d", .recipe, .random(), "since")
        await house.open(Self.four, rounds: 2)
        await house.advance(700)
        await house.open(Self.four, rounds: 3)
        #expect(await house.cloud.share(of: shelf) != nil, "not shared again")
        #expect(await house.status("d") == .active)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, Self.recipes)
        try await house.handOverRoster(from: "d", to: "c")
        await house.open(["c", "a", "b", "d"], rounds: 3)
        await expectCloudShows(house, Self.four, .recipe, Self.recipes + ["since"])
        await expectCloudSame(house, Self.four)
        await expectCloudSettles(house, Self.four)
    }

    /// The same for every person at once, as if iOS had stopped all sharing: everybody is asked nothing for
    /// a day, nobody leaves by itself, and one meeting each heals it.
    @Test func everySharesEndAtOnceIsOnlyAFaultAndHeals() async throws {
        let house = try await makeHouse()
        for label in Self.four { await house.cloud.forceDeleteShare(of: await house.phone(label).shelf()) }
        await house.open(Self.four)
        for label in Self.four { #expect(await house.status(label).isIn, "\(label)") }
        await house.advance(700)
        await house.open(Self.four, rounds: 2)
        await house.advance(days: 1.2)
        await house.open(Self.four, rounds: 2)
        for label in Self.four { #expect(await house.status(label).isIn, "\(label)") }
        for label in ["b", "c", "d"] { try await house.meet("a", label) }
        for label in ["b", "c", "d"] { try await house.meet("a", label) }
        await house.open(Self.four, rounds: 4)
        for label in Self.four { #expect(await house.status(label) == .active, "\(label)") }
        try await house.put("c", .recipe, .random(), "after it all")
        await house.open(Self.four, rounds: 3)
        await expectCloudShows(house, Self.four, .recipe, Self.recipes + ["after it all"])
        await expectCloudSame(house, Self.four)
        await expectCloudSettles(house, Self.four)
    }

    // MARK: - Stopped at any request

    /// What to do with a device that was stopped in the middle of something.
    private func goOn(_ house: CloudHouse, _ label: String, restarts: Bool) async throws {
        await house.phone(label).gate.set(true)
        if restarts { try await house.restart(label) }
    }

    /// Closes the gate just before request `number` of what `work` has a device do. Returns whether there
    /// was such a request, and expects none after it.
    private func stop(_ house: CloudHouse, _ label: String, at number: Int, _ work: () async -> Void) async -> Bool {
        let gate = await house.phone(label).gate
        let counter = HouseholdRequestCounter(at: number) { gate.set(false) }
        await counter.watch(label, house.cloud)
        await work()
        return counter.finish() >= number
    }

    /// By link, the moving of a shelf is stopped at each of its requests in turn. It goes on from there,
    /// nothing is missing on the new shelf, and nobody loses the way.
    @Test(arguments: HouseholdCloudWays.byLink, [false, true])
    func byLinkAMoveStoppedAtAnyRequestGoesOnAndLosesNothing(settings: HouseholdCloudSettings, restarts: Bool) async throws {
        var reached = 0
        for number in 1 ... 60 {
            let house = await CloudHouse(settings: settings) { $0.pageSize = 4 }
            try await house.foundHousehold(["a", "b", "c"])
            for count in 0 ..< 6 { try await house.put("a", .recipe, .random(), "recipe \(count)", photo: scenarioPhoto(count)) }
            await house.open(["a", "b", "c"], rounds: 2)
            try await house.leave("c")
            await house.open(["a", "b", "c"], rounds: 2)
            await house.advance(days: 1.2)
            let wasReached = await stop(house, "a", at: number) { await house.refresh(["a"]) }
            try await goOn(house, "a", restarts: restarts)
            await house.open(["a", "b"], rounds: 4)
            let moved = try #require(await house.currentShelf("a"))
            #expect(moved.name != (await house.phone("a").shelf().name), "stopped at \(number): not moved")
            let onShelf = await house.cloud.records(in: moved)
            #expect(onShelf.filter { $0.photo != nil }.count == 6, "stopped at \(number): photos on the moved shelf")
            await expectCloudShows(house, ["a", "b"], .recipe, (0 ..< 6).map { "recipe \($0)" }, "stopped at \(number)")
            try await house.put("a", .recipe, .random(), "since")
            await house.open(["a", "b"], rounds: 2)
            #expect(await house.texts("b", .recipe).contains("since"), "stopped at \(number): b lost the way")
            await expectCloudSame(house, ["a", "b"], "stopped at \(number)")
            await expectCloudSettles(house, ["a", "b"], "stopped at \(number)")
            guard wasReached else {
                reached = number
                break
            }
        }
        #expect(reached > 12, "the move made fewer requests than expected, or more than 60: \(reached)")
    }

    /// Share again is stopped at each of its requests in turn, and the process ends there.
    @Test(arguments: HouseholdCloudWays.all)
    func shareAgainStoppedAtAnyRequestStillPutsEverythingUp(settings: HouseholdCloudSettings) async throws {
        var reached = 0
        for number in 1 ... 60 {
            let house = await CloudHouse(settings: settings)
            try await house.foundHousehold(["a", "b", "c"])
            for count in 0 ..< 3 { try await house.put("a", .recipe, .random(), "recipe \(count)", photo: scenarioPhoto(count)) }
            try await house.putJoint("a", .grocery, .random(), "milk")
            await house.open(["a", "b", "c"], rounds: 2)
            await house.cloud.purge("_acc-a")
            await house.open(["a"])
            try await house.shareAgain("a")
            let wasReached = await stop(house, "a", at: number) { await house.refresh(["a"]) }
            try await goOn(house, "a", restarts: true)
            await house.open(["a"], rounds: 3)
            #expect(await house.cloud.zones(of: "_acc-a").count == 1, "stopped at \(number)")
            #expect(await house.status("a") == .active, "stopped at \(number)")
            let photos = await house.cloud.records(in: await house.phone("a").shelf()).filter { $0.photo != nil }.count
            #expect(photos == 3, "stopped at \(number): \(photos) photos on the remade shelf")
            try await house.handOverRoster(from: "a", to: "b")
            await house.advance(700)
            await house.open(["b", "c", "a"], rounds: 3)
            await expectCloudShows(house, ["a", "b", "c"], .recipe, (0 ..< 3).map { "recipe \($0)" }, "stopped at \(number)")
            await expectCloudShows(house, ["a", "b", "c"], .grocery, ["milk"], "stopped at \(number)")
            await expectCloudSame(house, ["a", "b", "c"], "stopped at \(number)")
            await expectCloudSettles(house, ["a", "b", "c"], "stopped at \(number)")
            guard wasReached else {
                reached = number
                break
            }
        }
        #expect(reached > 8, "fewer requests than expected, or more than 60: \(reached)")
    }

    /// Leaving, with what it does for the account, is stopped at each request in turn.
    @Test(arguments: HouseholdCloudWays.byRecordID, [false, true])
    func aLeavingStoppedAtAnyRequestIsFinishedLater(settings: HouseholdCloudSettings, restarts: Bool) async throws {
        var reached = 0
        for number in 1 ... 60 {
            let house = await CloudHouse(settings: settings)
            try await house.foundHousehold(["a", "b", "c"])
            for label in ["a", "b", "c"] { try await house.put(label, .recipe, .random(), "recipe by \(label)", photo: scenarioPhoto(number)) }
            await house.open(["a", "b", "c"], rounds: 2)
            try await house.phone("c").session.leave(now: await house.phone("c").clock.now)
            let gate = await house.phone("c").gate
            let counter = HouseholdRequestCounter(at: number) { gate.set(false) }
            await counter.watch("c", house.cloud)
            await house.open(["c"], rounds: 2)
            let made = counter.finish()
            #expect(made <= number, "request \(made) after the gate closed at \(number)")
            let wasReached = made >= number
            try await goOn(house, "c", restarts: restarts)
            await house.advance(600)
            await house.open(["c"], rounds: 3)
            await house.open(["a", "b"], rounds: 3)
            #expect(await house.cloud.sharedZones(of: "_acc-c").isEmpty, "stopped at \(number)")
            #expect(await house.cloud.subscriptions(of: "_acc-c").isEmpty, "stopped at \(number)")
            #expect(await house.members("a").count == 2, "stopped at \(number)")
            for _ in 0 ..< 4 {
                await house.advance(days: 11)
                await house.open(["c", "a", "b"])
            }
            #expect(await house.cloud.zones(of: "_acc-c").isEmpty, "stopped at \(number): the shelf is still there")
            await house.open(["a", "b"], rounds: 2)
            await expectCloudShows(house, ["a", "b"], .recipe, ["a", "b", "c"].map { "recipe by \($0)" }, "stopped at \(number)")
            await expectCloudSame(house, ["a", "b"], "stopped at \(number)")
            guard wasReached else {
                reached = number
                break
            }
        }
        #expect(reached > 8, "fewer requests than expected, or more than 60: \(reached)")
    }

    /// Delete Everything fails at each of its requests in turn, or is carried out there with the answer
    /// lost, and is tried again days later: nothing of the account's is left, and the others lose nothing.
    @Test(arguments: HouseholdCloudWays.byRecordID, [false, true])
    func aDeleteEverythingThatFailsAtAnyRequestIsFinishedLater(settings: HouseholdCloudSettings, answerIsLost: Bool) async throws {
        var reached = 0
        for number in 1 ... 60 {
            let house = await CloudHouse(settings: settings)
            try await house.foundHousehold(["a", "b", "c"])
            for label in ["a", "b", "c"] { try await house.put(label, .recipe, .random(), "recipe by \(label)", photo: scenarioPhoto(number)) }
            await house.open(["a", "b", "c"], rounds: 2)
            let cloud = house.cloud
            let counter = HouseholdRequestCounter(at: number) {
                for call in HouseholdFakeCall.allCases where call != .account {
                    if answerIsLost { await cloud.loseAnswers(next: 1, to: call, from: "c") } else { await cloud.answer(.unreachable, next: 1, to: call, from: "c") }
                }
            }
            await counter.watch("c", cloud)
            _ = await house.deleteEverything("c")
            let wasReached = counter.finish() >= number
            let c = await house.phone("c")
            for _ in 0 ..< 20 where c.keeper.wipeIsPending {
                await house.advance(days: 1)
                _ = await c.keeper.runWipe(now: c.clock.now)
            }
            #expect(!c.keeper.wipeIsPending, "failed at \(number)")
            #expect(await cloud.zones(of: "_acc-c").isEmpty, "failed at \(number)")
            #expect(await cloud.sharedZones(of: "_acc-c").isEmpty, "failed at \(number)")
            #expect(await cloud.subscriptions(of: "_acc-c").isEmpty, "failed at \(number)")
            await house.open(["a", "b"], rounds: 2)
            await expectCloudShows(house, ["a", "b"], .recipe, ["a", "b", "c"].map { "recipe by \($0)" }, "failed at \(number)")
            await expectCloudSame(house, ["a", "b"], "failed at \(number)")
            guard wasReached else {
                reached = number
                break
            }
        }
        #expect(reached > 8, "fewer requests than expected, or more than 60: \(reached)")
    }

    // MARK: - Blocked

    /// By record id, somebody blocked is taken off this person's share alone, reads everyone else's, and is
    /// let in again when the block is lifted.
    @Test(arguments: HouseholdCloudWays.byRecordID)
    func somebodyBlockedReadsNothingMoreOfThatPersonsUntilUnblocked(settings: HouseholdCloudSettings) async throws {
        let house = try await makeHouse(settings)
        let d = await house.phone("d").member
        try await house.phone("a").session.edit { $0.setBlocked(d, true) }
        await house.open(["a"])
        #expect(await house.readers(of: "a") == ["_acc-b", "_acc-c"])
        try await house.put("a", .recipe, .random(), "after the block")
        try await house.put("b", .recipe, .random(), "by b, since")
        await house.open(["a", "b", "d", "c"], rounds: 2)
        #expect(await house.texts("d", .recipe) == (Self.recipes + ["by b, since"]).sorted())
        #expect(await house.status("d") == .active)
        #expect(await house.members("d").count == 4)
        try await house.phone("a").session.edit { $0.setBlocked(d, false) }
        await house.open(["a", "d"], rounds: 2)
        await expectCloudShows(house, Self.four, .recipe, Self.recipes + ["after the block", "by b, since"])
        await expectCloudSame(house, Self.four)
        await expectCloudSettles(house, Self.four)
    }
}
