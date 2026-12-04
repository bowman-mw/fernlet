// HouseholdCloudScenarioTests.swift
// Whole households over the real core session, the real carrier and keeper, and one fake iCloud: a day's
// ordinary life, clocks and absences, and processes that end at the worst moment. Every scenario ends the
// same way (plan section 18): everyone who can read agrees, nothing anybody put in is lost, nothing
// removed comes back, and a round changes nothing.

@testable import CloudKitSync
import FernletDomainModel
@testable import FernletHousehold
import Foundation
import Testing

@Suite struct HouseholdCloudScenarioTests {
    private static let eight = ["a", "b", "c", "d", "e", "f", "g", "h"]

    // MARK: - Founding and joining

    @Test(arguments: HouseholdCloudWays.all)
    func eightPeopleJoiningInMixedOrderByMixedHostsAllReadEachOther(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings)
        try await house.found("a")
        await house.open(["a"])
        // Two join before anybody has read anybody, the second hosted by the first.
        try await house.join("b", host: "a")
        try await house.join("c", host: "b")
        await house.open(["c", "a"])
        try await house.join("d", host: "a")
        await house.open(["d"])
        // e is hosted by somebody who has only just come in; f by somebody who has not heard of d or e.
        try await house.join("e", host: "d")
        try await house.join("f", host: "c")
        await house.open(["b", "f"])
        try await house.join("g", host: "f")
        try await house.join("h", host: "e")
        for (index, label) in Self.eight.enumerated() {
            try await house.put(label, .recipe, .random(), "recipe by \(label)", photo: scenarioPhoto(index))
            try await house.putJoint(label, .grocery, .random(), "line by \(label)")
        }
        await house.open(["h", "g", "f", "e", "d", "c", "b", "a"], rounds: 3)
        #expect(await house.members("a").count == 8)
        await expectCloudShows(house, Self.eight, .recipe, Self.eight.map { "recipe by \($0)" })
        await expectCloudShows(house, Self.eight, .grocery, Self.eight.map { "line by \($0)" })
        await expectCloudSame(house, Self.eight)
        await expectCloudSettles(house, Self.eight)
        // Exactly the other seven are on every share, to read and nothing more.
        for label in Self.eight {
            let on = await house.cloud.participants(of: await house.phone(label).shelf()) ?? [:]
            #expect(Set(on.keys) == Set(Self.eight.filter { $0 != label }.map { "_acc-\($0)" }), "\(label)")
            #expect(on.values.allSatisfy { !$0.mayWrite })
        }
    }

    /// The founder has no shelf when the others join: their own can be read at once, and the founder's
    /// once its way in has been handed to one of them in person.
    @Test(arguments: HouseholdCloudWays.all)
    func aFounderWhoseShelfCameLaterIsReadOnceAnyoneMeetsThem(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings)
        try await house.found("a")
        try await house.join("b", host: "a")
        try await house.join("c", host: "b")
        for label in ["a", "b", "c"] { try await house.put(label, .recipe, .random(), "recipe by \(label)", photo: scenarioPhoto(Int(label.utf8.first ?? 0))) }
        await house.open(["a", "b", "c"], rounds: 3)
        await expectCloudShows(house, ["b", "c"], .recipe, ["recipe by b", "recipe by c"])
        for label in ["a", "b", "c"] { #expect(await house.status(label) == .active, "\(label)") }
        try await house.handOverRoster(from: "a", to: "c")
        await house.open(["c", "b", "a"], rounds: 3)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["recipe by a", "recipe by b", "recipe by c"])
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    @Test(arguments: HouseholdCloudWays.all)
    func aNewcomerReadsSevenShelvesWithEveryPhoto(settings: HouseholdCloudSettings) async throws {
        let seven = Array(Self.eight.dropLast())
        let house = await CloudHouse(settings: settings) { $0.pageSize = 4 }
        try await house.foundHousehold(seven)
        for (index, label) in seven.enumerated() {
            for number in 0 ..< 3 {
                try await house.put(label, .recipe, .random(), "recipe \(number) by \(label)", photo: scenarioPhoto(index * 10 + number))
            }
        }
        await house.open(seven, rounds: 2)
        try await house.join("h", host: "d")
        // Handed over in person: the text of every row, and no photo.
        #expect(await house.texts("h", .recipe).count == 21)
        #expect(await house.missingPhotos("h").count == 21)
        await house.open(seven + ["h"], rounds: 2)
        #expect(await house.missingPhotos("h").isEmpty)
        await expectCloudSame(house, Self.eight)
        await expectCloudSettles(house, Self.eight)
    }

    @Test func aMemberWithNoICloudReadsNothingAndIsReadByNobodyUntilTheySignIn() async throws {
        let house = await CloudHouse()
        try await house.foundHousehold(["a", "b"])
        try await house.put("a", .recipe, .random(), "soup by a")
        await house.open(["a", "b"], rounds: 2)
        try await house.join("c", host: "a", withoutShelf: true)
        await house.cloud.signIn("c", as: nil)
        // What was handed over in person is there, and edits wait on the phone.
        try await house.put("c", .recipe, .random(), "stew by c")
        try await house.putJoint("c", .grocery, .random(), "salt by c")
        await house.open(["a", "b", "c"], rounds: 3)
        #expect(await house.texts("c", .recipe) == ["soup by a", "stew by c"])
        #expect(await house.status("c") == .active)
        await expectCloudShows(house, ["a", "b"], .recipe, ["soup by a"])
        #expect(await house.members("b").count == 3)
        #expect(await house.phone("c").transport.health.waiting == .noAccount)
        // Forty days on they sign in. Their way in is nobody's yet: it goes in person.
        await house.advance(days: 40)
        await house.open(["a", "b", "c"])
        await house.cloud.signIn("c", as: "_acc-c")
        await house.open(["c"], rounds: 2)
        try await house.handOverRoster(from: "c", to: "b")
        await house.open(["b", "a", "c", "b", "a", "c"], rounds: 2)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["soup by a", "stew by c"])
        await expectCloudShows(house, ["a", "b", "c"], .grocery, ["salt by c"])
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    // MARK: - A day's life

    @Test(arguments: HouseholdCloudWays.all)
    func editsThatCollideEndTheSameEverywhere(settings: HouseholdCloudSettings) async throws {
        let four = ["a", "b", "c", "d"]
        let house = await CloudHouse(settings: settings)
        try await house.foundHousehold(four)
        let line = HouseholdItemID.random(), gone = HouseholdItemID.random(), pie = HouseholdItemID.random(), cake = HouseholdItemID.random()
        try await house.putJoint("a", .grocery, line, "leeks")
        try await house.putJoint("a", .grocery, gone, "milk")
        try await house.put("d", .recipe, pie, "pie")
        try await house.put("c", .recipe, cake, "cake", photo: scenarioPhoto(1))
        await house.open(four, rounds: 2)
        // Everyone writes the same line without having seen the others'; one of them removes another.
        for label in four {
            await house.advance(1)
            try await house.putJoint(label, .grocery, line, "leeks by \(label)")
        }
        try await house.removeJoint("b", .grocery, gone)
        try await house.put("d", .recipe, pie, "pie, second go")
        try await house.remove("c", .recipe, cake)
        await house.open(["b", "d", "c", "a"], rounds: 2)
        await expectCloudShows(house, four, .grocery, ["leeks by d"])
        await expectCloudShows(house, four, .recipe, ["pie, second go"])
        // What was removed may be put in again, and then it is there.
        await house.advance(60)
        try await house.put("c", .recipe, cake, "cake again", photo: scenarioPhoto(2))
        try await house.putJoint("a", .grocery, gone, "milk again")
        await house.open(four, rounds: 2)
        await expectCloudShows(house, four, .recipe, ["cake again", "pie, second go"])
        await expectCloudShows(house, four, .grocery, ["leeks by d", "milk again"])
        await expectCloudSame(house, four)
        await expectCloudSettles(house, four)
    }

    /// Pushes are hints: refreshing only who heard one is enough when they come, and opening is enough
    /// when none does.
    @Test(arguments: HouseholdFakePushDelivery.allCases)
    func whoeverHearsAPushCatchesUpAndOpeningCatchesUpTheRest(delivery: HouseholdFakePushDelivery) async throws {
        let four = ["a", "b", "c", "d"]
        let house = await CloudHouse { $0.pushes = delivery }
        try await house.foundHousehold(four)
        await house.open(four, rounds: 2)
        for label in four { _ = await house.cloud.takePushes(for: label) }
        try await house.put("a", .recipe, .random(), "soup")
        try await house.putJoint("b", .grocery, .random(), "milk")
        await house.refresh(["a", "b"])
        if delivery == .late { await house.cloud.releasePushes(reversed: true) }
        for label in four {
            let heard = await house.cloud.takePushes(for: label)
            #expect(heard.allSatisfy { $0.subscription == HouseholdCloudLimits.sharedSubscription }, "\(label)")
            // Nobody hears their own change; with pushes, everybody else does.
            if delivery == .never { #expect(heard.isEmpty) } else if label == "c" || label == "d" { #expect(heard.count >= 2) }
            if !heard.isEmpty { await house.refresh([label]) }
        }
        if delivery != .never {
            await expectCloudShows(house, ["c", "d"], .recipe, ["soup"])
            await expectCloudShows(house, ["c", "d"], .grocery, ["milk"])
        }
        await house.open(four)
        await expectCloudShows(house, four, .recipe, ["soup"])
        await expectCloudShows(house, four, .grocery, ["milk"])
        await expectCloudSame(house, four)
        await expectCloudSettles(house, four)
    }

    @Test func aRecipeOfTheLargestBodyAndPhotoArrivesWholeWithManyOthers() async throws {
        let house = await CloudHouse { $0.byteLimit = 400_000 }
        try await house.foundHousehold(["a", "b"])
        let long = String(repeating: "stir. ", count: 10_000)
        try await house.put("a", .recipe, .random(), long, photo: scenarioPhoto(9, bytes: 200 * 1024))
        for number in 0 ..< 260 { try await house.put("a", .recipe, .random(), "recipe \(number)") }
        await house.open(["a", "b"], rounds: 3)
        #expect(await house.texts("b", .recipe).count == 261)
        #expect(await house.texts("b", .recipe).contains(long))
        await expectCloudSame(house, ["a", "b"])
        await expectCloudSettles(house, ["a", "b"])
    }

    // MARK: - Clocks and absences

    @Test(arguments: [-3.0, -0.4, 0.4, 3.0], HouseholdCloudWays.byRecordID)
    func aClockDaysWrongLosesNothingAndWinsNothingForGood(days: Double, settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings)
        try await house.foundHousehold(["a", "b", "c"])
        await house.setClockOffset("b", seconds: days * 86_400)
        let line = HouseholdItemID.random()
        try await house.put("b", .recipe, .random(), "stew by b", photo: scenarioPhoto(4))
        try await house.putJoint("b", .grocery, line, "milk by b")
        await house.open(["b", "a", "c"], rounds: 3)
        try await house.put("a", .recipe, .random(), "soup by a")
        await house.open(["a", "b", "c"], rounds: 2)
        // The phone's clock is set right. A week on everything is everywhere.
        await house.setClockOffset("b", seconds: -days * 86_400)
        await house.advance(days: 7)
        await house.open(["a", "b", "c"], rounds: 3)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["soup by a", "stew by b"])
        await expectCloudShows(house, ["a", "b", "c"], .grocery, ["milk by b"])
        // And an edit made now is the one that stands.
        try await house.putJoint("c", .grocery, line, "oat milk by c")
        await house.open(["c", "a", "b"], rounds: 2)
        await expectCloudShows(house, ["a", "b", "c"], .grocery, ["oat milk by c"])
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    @Test(arguments: HouseholdCloudWays.all)
    func seventyDaysAwayRevivesNothingAndLosesNothing(settings: HouseholdCloudSettings) async throws {
        let four = ["a", "b", "c", "d"]
        let house = await CloudHouse(settings: settings)
        try await house.foundHousehold(four)
        let old = HouseholdItemID.random(), kept = HouseholdItemID.random(), pie = HouseholdItemID.random()
        try await house.putJoint("d", .grocery, old, "old line")
        try await house.putJoint("a", .grocery, kept, "kept line")
        try await house.put("a", .recipe, pie, "pie")
        await house.open(four, rounds: 2)
        // d goes offline with edits unsent. The others remove the line, and drop the removal in time.
        await house.cloud.setOffline("d", true)
        try await house.put("d", .recipe, .random(), "written away")
        await house.open(["d"])
        try await house.removeJoint("b", .grocery, old)
        try await house.remove("a", .recipe, pie)
        for _ in 0 ..< 10 {
            await house.advance(days: 7)
            await house.open(["a", "b", "c"])
        }
        await expectCloudShows(house, ["a", "b", "c"], .grocery, ["kept line"])
        await house.cloud.setOffline("d", false)
        await house.open(["d", "a", "b", "c", "d"], rounds: 3)
        await expectCloudShows(house, four, .grocery, ["kept line"])
        await expectCloudShows(house, four, .recipe, ["written away"])
        await expectCloudSame(house, four)
        await expectCloudSettles(house, four)
    }

    /// The same with the phone restarted on return, and its reading positions too old by then.
    @Test func seventyDaysAwayARestartAndEveryPositionTooOld() async throws {
        let house = await CloudHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let old = HouseholdItemID.random()
        try await house.putJoint("c", .grocery, old, "old line")
        try await house.put("b", .recipe, .random(), "stew", photo: scenarioPhoto(6))
        await house.open(["a", "b", "c"], rounds: 2)
        try await house.putJoint("c", .grocery, old, "old line, changed by c")
        // Removed a minute later: the removal is the newer row, whatever order anyone learns them in.
        await house.advance(60)
        try await house.removeJoint("a", .grocery, old)
        await house.open(["a", "b"], rounds: 2)
        try await house.put("a", .recipe, .random(), "soup")
        await house.advance(days: 70)
        await house.open(["a", "b"], rounds: 2)
        for label in ["a", "b", "c"] {
            await house.cloud.expirePositions(of: await house.phone(label).shelf())
            await house.cloud.expireSharedPositions(of: "_acc-\(label)")
        }
        try await house.restart("c")
        await house.open(["c", "a", "b"], rounds: 3)
        await expectCloudShows(house, ["a", "b", "c"], .grocery, [])
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["soup", "stew"])
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    @Test(arguments: [HouseholdCloudSettings(), HouseholdCloudSettings(shape: .rootRecord, wayIn: .byLink)])
    func anotherAccountSignedInForAWeekWritesNothingThereAndEverythingComesBack(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings)
        try await house.foundHousehold(["a", "b", "c"])
        try await house.put("c", .recipe, .random(), "before")
        await house.open(["a", "b", "c"], rounds: 2)
        await house.cloud.signIn("c", as: "_acc-other")
        try await house.put("c", .recipe, .random(), "written under another account")
        try await house.putJoint("c", .grocery, .random(), "line under another account")
        for _ in 0 ..< 7 {
            await house.advance(days: 1)
            await house.open(["c", "a", "b"])
        }
        #expect(await house.cloud.zones(of: "_acc-other").isEmpty)
        #expect(await house.cloud.sharedZones(of: "_acc-other").isEmpty)
        #expect(await house.cloud.subscriptions(of: "_acc-other").isEmpty)
        #expect(await house.phone("c").transport.health.waiting == .anotherAccount)
        #expect(await house.status("c") == .active)
        // A restart there changes nothing about it.
        try await house.restart("c")
        await house.open(["c"])
        #expect(await house.cloud.zones(of: "_acc-other").isEmpty)
        try await house.put("a", .recipe, .random(), "meanwhile")
        await house.open(["a", "b"])
        await house.cloud.signIn("c", as: "_acc-c")
        await house.open(["c", "a", "b"], rounds: 2)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["before", "meanwhile", "written under another account"])
        await expectCloudShows(house, ["a", "b", "c"], .grocery, ["line under another account"])
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    // MARK: - A process that ends

    /// Read, and ended before it was written down: the carrier hands it over again.
    @Test(arguments: HouseholdCloudWays.all)
    func aProcessEndedBetweenReadingAndWritingDownIsHandedItAllAgain(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings) { $0.pageSize = 3 }
        try await house.foundHousehold(["a", "b", "c"])
        for number in 0 ..< 8 { try await house.put("a", .recipe, .random(), "recipe \(number)", photo: scenarioPhoto(number)) }
        try await house.put("c", .recipe, .random(), "mine")
        await house.refresh(["a"])
        let c = await house.phone("c")
        // The store refuses from the moment the reading is in, and the process ends.
        await house.cloud.before(.page, on: "c") { c.store.setRefusesToSave(true) }
        await house.refresh(["c"])
        c.store.setRefusesToSave(false)
        try await house.restart("c")
        await house.open(["c", "a", "b"], rounds: 2)
        #expect(await house.texts("c", .recipe).count == 9)
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    /// Saved, and ended before the new version marks were written down.
    @Test(arguments: HouseholdCloudWays.all, [false, true])
    func aProcessEndedBetweenASaveAndWritingItDownWritesNothingTwice(settings: HouseholdCloudSettings, editedSince: Bool) async throws {
        let house = await CloudHouse(settings: settings)
        try await house.foundHousehold(["a", "b", "c"])
        let pie = HouseholdItemID.random(), line = HouseholdItemID.random(), cake = HouseholdItemID.random()
        try await house.put("c", .recipe, pie, "pie")
        try await house.putJoint("c", .grocery, line, "milk")
        await house.open(["c", "a", "b"], rounds: 2)
        await house.advance(60)
        try await house.put("c", .recipe, pie, "pie, second go", photo: scenarioPhoto(2))
        try await house.putJoint("c", .grocery, line, "oat milk")
        try await house.put("c", .recipe, cake, "cake")
        let c = await house.phone("c")
        await house.cloud.before(.save, on: "c") { c.store.setRefusesToSave(true) }
        await house.refresh(["c"])
        c.store.setRefusesToSave(false)
        try await house.restart("c")
        if editedSince {
            await house.advance(60)
            try await house.put("c", .recipe, pie, "pie, third go", photo: scenarioPhoto(3))
        }
        await house.open(["c", "a", "b"], rounds: 2)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["cake", editedSince ? "pie, third go" : "pie, second go"])
        await expectCloudShows(house, ["a", "b", "c"], .grocery, ["oat milk"])
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    /// The carrier's file is lost and the store is there: everything is read again, nothing is made anew.
    @Test(arguments: HouseholdCloudWays.all)
    func theCarriersFileLostWhileTheStoreIsThereReadsEverythingAgain(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings)
        try await house.foundHousehold(["a", "b", "c"])
        try await house.put("a", .recipe, .random(), "soup", photo: scenarioPhoto(1))
        try await house.put("c", .recipe, .random(), "stew", photo: scenarioPhoto(2))
        await house.open(["a", "b", "c"], rounds: 2)
        let links = await house.cloud.share(of: await house.phone("c").shelf())?.link
        #expect(links != nil)
        _ = await house.phone("c").files.wipe()
        try await house.restart("c")
        try await house.put("c", .recipe, .random(), "since")
        try await house.put("b", .recipe, .random(), "from b")
        // Not knowing whether its shelf was made again meanwhile, it says once that it is gone, and
        // everything of its own goes up again at the next opening.
        await house.open(["b", "c", "a"], rounds: 3)
        #expect(await house.cloud.zones(of: "_acc-c").count == 1)
        #expect(await house.cloud.share(of: await house.phone("c").shelf())?.link == links)
        #expect(await house.status("c") == .active)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["from b", "since", "soup", "stew"])
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    /// The store is lost, the keys with it, and the carrier's file is there. The keys are not
    /// recoverable: a housemate takes the phone out and hands the household over again. Then every row
    /// and photo is there again, though the carrier believes it has read it all.
    @Test(arguments: HouseholdCloudWays.byRecordID)
    func theStoreLostWhileTheCarriersFileIsThereGetsEverythingBackThroughAHousemate(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings)
        try await house.foundHousehold(["a", "b", "c"])
        for label in ["a", "b", "c"] { try await house.put(label, .recipe, .random(), "recipe by \(label)", photo: scenarioPhoto(Int(label.utf8.first ?? 0))) }
        await house.open(["a", "b", "c"], rounds: 2)
        let lost = await house.phone("c")
        let file = try #require(lost.files.load())
        let key = lost.identity.keys.signing
        let at = await house.phone("a").clock.now
        try await house.phone("a").session.takeOut(phone: key, now: at)
        await house.open(["a", "b"], rounds: 2)
        let again = try await house.join("c", host: "a", as: lost.member, identity: lost.identity)
        // What the lost store left behind: the carrier's own file, as it was.
        #expect(again.files.save(file))
        _ = try await again.session.edit { $0.status }
        try await house.restart("c")
        await house.open(["c", "a", "b"], rounds: 3)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["recipe by a", "recipe by b", "recipe by c"])
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    /// The gate closes just before every request of a refresh in turn (a decoy, an age pause), the
    /// process ends there or goes on later: nothing more is asked, and nothing is lost either way.
    @Test(arguments: HouseholdCloudWays.all, [false, true])
    func theGateClosingAtAnyRequestOfARefreshStopsItThereAndLosesNothing(settings: HouseholdCloudSettings, restarts: Bool) async throws {
        var reached = 0
        for number in 1 ... 60 {
            let house = await CloudHouse(settings: settings) { $0.pageSize = 3 }
            try await house.foundHousehold(["a", "b"])
            for count in 0 ..< 4 { try await house.put("a", .recipe, .random(), "recipe \(count)", photo: scenarioPhoto(count)) }
            try await house.put("b", .recipe, .random(), "mine", photo: scenarioPhoto(77))
            try await house.putJoint("b", .grocery, .random(), "milk")
            await house.refresh(["a"])
            // Something of everything waits for b: a reading, somebody new on the share, rows to save.
            try await house.join("c", host: "a")
            await house.refresh(["c", "a"])
            let gate = await house.phone("b").gate
            let counter = HouseholdRequestCounter(at: number) { gate.set(false) }
            await counter.watch("b", house.cloud)
            await house.refresh(["b"])
            let made = counter.finish()
            // The one that was on its way may be answered; nothing follows it.
            #expect(made <= number, "request \(made) was made after the gate closed at \(number)")
            gate.set(true)
            if restarts { try await house.restart("b") }
            await house.open(["b", "c", "a"], rounds: 3)
            await expectCloudShows(house, ["a", "b", "c"], .recipe, ["mine", "recipe 0", "recipe 1", "recipe 2", "recipe 3"], "gate at \(number)")
            await expectCloudShows(house, ["a", "b", "c"], .grocery, ["milk"], "gate at \(number)")
            await expectCloudSame(house, ["a", "b", "c"], "gate at \(number)")
            await expectCloudSettles(house, ["a", "b", "c"], "gate at \(number)")
            guard made >= number else {
                reached = number
                break
            }
        }
        #expect(reached > 6, "the refresh made fewer requests than the loop expects, or more than 60: \(reached)")
    }

    // MARK: - What goes wrong for a while

    /// A save whose answer is lost: the records are there, the phone does not know, and nothing doubles.
    @Test(arguments: HouseholdCloudWays.all, [1, 2, 3])
    func lostAnswersToSavesAreFoundOutAndDoubleNothing(settings: HouseholdCloudSettings, count: Int) async throws {
        let house = await CloudHouse(settings: settings) { $0.conflictsLackPhotos = count == 2 }
        try await house.foundHousehold(["a", "b", "c"])
        await house.cloud.loseAnswers(next: count, to: .save, from: "a")
        let pie = HouseholdItemID.random()
        try await house.put("a", .recipe, pie, "pie", photo: scenarioPhoto(5))
        try await house.putJoint("a", .grocery, .random(), "milk")
        await house.open(["a", "b", "c"], rounds: 4)
        await house.advance(60)
        try await house.put("a", .recipe, pie, "pie, second go", photo: scenarioPhoto(6))
        await house.open(["a", "b", "c"], rounds: 2)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["pie, second go"])
        await expectCloudShows(house, ["a", "b", "c"], .grocery, ["milk"])
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    /// The answer to anything at all may be lost, at any request of a refresh that makes a shelf, shares
    /// it, lets people in and writes.
    @Test(arguments: HouseholdCloudWays.all, HouseholdFakeCall.allCases)
    func theAnswerToAnyCallLostOnceIsFoundOut(settings: HouseholdCloudSettings, call: HouseholdFakeCall) async throws {
        let house = await CloudHouse(settings: settings)
        try await house.found("a")
        await house.cloud.loseAnswers(next: 1, to: call, from: "a")
        await house.refresh(["a"], rounds: 2)
        await house.cloud.loseAnswers(next: 1, to: call, from: "b")
        try await house.join("b", host: "a")
        await house.cloud.loseAnswers(next: 1, to: call, from: "a")
        try await house.put("a", .recipe, .random(), "soup", photo: scenarioPhoto(1))
        try await house.put("b", .recipe, .random(), "stew", photo: scenarioPhoto(2))
        await house.refresh(["a", "b"], rounds: 3)
        try await house.meet("a", "b")
        await house.refresh(["a", "b"], rounds: 3)
        #expect(await house.cloud.zones(of: "_acc-a").count == 1)
        #expect(await house.cloud.zones(of: "_acc-b").count == 1)
        await expectCloudShows(house, ["a", "b"], .recipe, ["soup", "stew"])
        await expectCloudSame(house, ["a", "b"])
        await expectCloudSettles(house, ["a", "b"])
    }

    @Test(arguments: [HouseholdCloudError.unreachable, .pause(seconds: 30), .tooLarge, .changedOnServer, .refused(code: 6), .storageFull])
    func anErrorForAWhileStopsOnlyThatWhile(error: HouseholdCloudError) async throws {
        let house = await CloudHouse()
        try await house.foundHousehold(["a", "b", "c"])
        try await house.put("a", .recipe, .random(), "soup", photo: scenarioPhoto(1))
        try await house.putJoint("b", .grocery, .random(), "milk")
        await house.cloud.answer(error, next: 25)
        await house.open(["a", "b", "c"], rounds: 2)
        for label in ["a", "b", "c"] { #expect(await house.status(label) == .active, "\(label)") }
        // Every scripted answer is used up, or its time is over.
        for _ in 0 ..< 12 {
            await house.advance(120)
            await house.open(["a", "b", "c"])
        }
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["soup"])
        await expectCloudShows(house, ["a", "b", "c"], .grocery, ["milk"])
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    /// The person's iCloud fills up: others' things still arrive, theirs wait, and go up when there is room.
    @Test(arguments: HouseholdCloudWays.all)
    func aFullICloudHoldsBackOnlyItsOwnersThings(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings)
        try await house.foundHousehold(["a", "b", "c"])
        await house.cloud.setFull("_acc-b", true)
        try await house.put("b", .recipe, .random(), "stew by b", photo: scenarioPhoto(2))
        try await house.put("a", .recipe, .random(), "soup by a")
        await house.open(["a", "b", "c"], rounds: 2)
        await expectCloudShows(house, ["a", "c"], .recipe, ["soup by a"])
        await expectCloudShows(house, ["b"], .recipe, ["soup by a", "stew by b"])
        #expect(await house.phone("b").transport.health.waiting == .storageFull)
        #expect(await house.phone("b").session.replica.storageIsFull)
        // A part of a save went up before it filled.
        await house.cloud.setFull("_acc-b", false)
        try await house.putJoint("b", .grocery, .random(), "milk")
        try await house.putJoint("b", .grocery, .random(), "eggs")
        await house.cloud.stopNextSave(after: 1, with: .storageFull, from: "b")
        await house.open(["b", "a", "c"])
        await house.open(["b", "a", "c"], rounds: 2)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["soup by a", "stew by b"])
        await expectCloudShows(house, ["a", "b", "c"], .grocery, ["eggs", "milk"])
        #expect(await house.phone("b").session.replica.storageIsFull == false)
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    // MARK: - Eight open phones

    /// Lets `seconds` seconds pass with the named phones open, as their refreshers would have it: a phone
    /// refreshes in the second it hears a push, and when something it held back is due. Returns which
    /// devices wrote in which second.
    private func run(_ house: CloudHouse, _ labels: [String], seconds: Int) async -> [Set<String>] {
        var writers: [Set<String>] = []
        for _ in 0 ..< seconds {
            let made = await house.changesMade {
                for label in labels {
                    let phone = await house.phone(label)
                    let heard = await !house.cloud.takePushes(for: label).isEmpty
                    let due = await phone.session.replica.nextEchoDue.map { $0 <= phone.clock.now } ?? false
                    if heard || due { await house.refresh([label], sending: .dueEchoes) }
                }
            }
            writers.append(Set(made.filter { $0.call == .save && !($0.names.isEmpty && $0.removed.isEmpty) }.map(\.device)))
            await house.advance(1)
        }
        return writers
    }

    /// Eight open phones that have settled, with nothing left in anybody's pushes.
    private func eightOpenPhones(_ labels: [String]) async throws -> CloudHouse {
        let house = await CloudHouse()
        try await house.foundHousehold(labels)
        for label in labels { try await house.put(label, .recipe, .random(), "recipe by \(label)") }
        await house.open(labels, rounds: 3)
        for label in labels { _ = await house.cloud.takePushes(for: label) }
        return house
    }

    /// A recipe is answered by nobody. A line, which names nobody, is answered by one phone: the one
    /// everybody picks to keep it.
    @Test(arguments: [true, false]) func anEditIsOneSaveAndAtMostOnePhoneAnswersIt(isJoint: Bool) async throws {
        let house = try await eightOpenPhones(Self.eight)
        if isJoint {
            try await house.putJoint("a", .grocery, .random(), "milk")
        } else {
            try await house.put("a", .recipe, .random(), "by a, since", photo: scenarioPhoto(3))
        }
        let saved = await house.refresh(["a"], sending: .dueEchoes)["a"]?.recordsSaved
        #expect(saved == 1)
        let writers = await run(house, Self.eight, seconds: 100)
        let answers = writers.reduce(0) { $0 + $1.count }
        #expect(answers <= (isJoint ? 1 : 0), "\(answers) answers")
        #expect(Set(writers.prefix(20)) == [[]], "answered within 20 seconds")
        await expectCloudShows(house, Self.eight, isJoint ? .grocery : .recipe,
                               isJoint ? ["milk"] : Self.eight.map { "recipe by \($0)" } + ["by a, since"])
        await expectCloudSame(house, Self.eight)
    }

    @Test func aJoinIsRepeatedByEveryoneOverAMinuteAndNotAtOnce() async throws {
        let seven = Array(Self.eight.dropLast())
        let house = try await eightOpenPhones(seven)
        try await house.join("h", host: "a")
        await house.refresh(["a", "h"], sending: .dueEchoes)
        for label in Self.eight { await house.account(label) }
        let writers = await run(house, Self.eight, seconds: 120)
        // Within 20 seconds one phone seals the key to the newcomer. The others repeat the statement on
        // their own shelves, each 20 to 90 seconds after it noticed.
        #expect(writers[0 ..< 20].reduce(into: Set()) { $0.formUnion($1) }.count <= 2, "\(writers[0 ..< 20])")
        #expect(Set(seven.dropFirst()).isSubset(of: writers.reduce(into: []) { $0.formUnion($1) }))
        #expect((writers.map(\.count).max() ?? 0) < 6, "a crowd")
        #expect(Set(writers.suffix(5)) == [[]], "still writing")
        await expectCloudSame(house, Self.eight)
        await expectCloudSettles(house, Self.eight)
    }

    @Test func aLeaveAndItsKeyChangeSettleWithNoCrowd() async throws {
        let house = try await eightOpenPhones(Self.eight)
        try await house.phone("h").session.leave(now: await house.phone("h").clock.now)
        await house.refresh(["h"])
        let rest = Array(Self.eight.dropLast())
        let writers = await run(house, rest, seconds: 300)
        // Countersigns go at once, and only as many as are needed; then a key and its wraps within a
        // minute; then repeats and kept rows over the next minutes, never everybody at once.
        #expect((writers.first?.count ?? 0) <= 3, "\(writers.first ?? [])")
        #expect((writers.map(\.count).max() ?? 0) < 6, "a crowd")
        #expect(Set(writers.suffix(30)) == [[]], "still writing")
        for label in rest {
            let replica = await house.phone(label).session.replica
            // One phone made one key, and nobody else a second.
            #expect(replica.ring.keys.count == 2, "\(label) holds \(replica.ring.keys.count) keys")
            #expect(replica.writeKey != nil, "\(label)")
            #expect(replica.waitingCount == 0, "\(label)")
        }
        await expectCloudShows(house, rest, .recipe, Self.eight.map { "recipe by \($0)" })
        await expectCloudSame(house, rest)
        await expectCloudSettles(house, rest)
    }

    /// One copy of a key and its wraps is enough, and the wait is there so that one phone does it (plan
    /// section 2, "Echoes"): so the phone that makes the key puts its wraps up in the same refresh. Held
    /// back a second time, every other phone whose own wait is over meanwhile makes a key as well.
    @Test func thePhoneThatMakesAKeyPutsItsWrapsUpWithIt() async throws {
        let house = await CloudHouse()
        try await house.foundHousehold(["a", "b", "c"])
        await house.open(["a", "b", "c"], rounds: 2)
        try await house.phone("c").session.leave(now: await house.phone("c").clock.now)
        await house.refresh(["c"])
        await house.refresh(["a"], sending: .dueEchoes)
        let before = await house.phone("a").session.replica.ring.keys.count
        for _ in 0 ..< 30 {
            await house.advance(1)
            await house.refresh(["a"], sending: .dueEchoes)
            guard await house.phone("a").session.replica.ring.keys.count == before else { break }
        }
        let replica = await house.phone("a").session.replica
        #expect(replica.ring.keys.count == before + 1, "no key was made within 30 seconds")
        // b can read it at once.
        await house.refresh(["b"], sending: .dueEchoes)
        let heldByB = await house.phone("b").session.replica.ring.keys
        #expect(Set(heldByB.keys) == Set(replica.ring.keys.keys), "the key is not on the shelf yet")
    }

    /// Two people edit while the key is being changed: their edits do not wait for the echoes, and what
    /// they write can be read by everyone as soon as it is there.
    @Test func editsMadeDuringAKeyChangeGoUpAtOnceAndCanBeRead() async throws {
        let house = try await eightOpenPhones(Self.eight)
        try await house.phone("h").session.leave(now: await house.phone("h").clock.now)
        await house.refresh(["h"])
        let rest = Array(Self.eight.dropLast())
        await house.refresh(["a", "b"], sending: .dueEchoes)
        try await house.put("a", .recipe, .random(), "recipe by a, since")
        try await house.put("b", .recipe, .random(), "recipe by b, since")
        await house.refresh(["a", "b"], sending: .dueEchoes)
        await house.refresh(rest, sending: .dueEchoes)
        let recipes = Self.eight.map { "recipe by \($0)" } + ["recipe by a, since", "recipe by b, since"]
        await expectCloudShows(house, rest, .recipe, recipes)
        let writers = await run(house, rest, seconds: 300)
        #expect((writers.map(\.count).max() ?? 0) < 6, "a crowd")
        #expect(Set(writers.suffix(30)) == [[]], "still writing")
        await expectCloudSame(house, rest)
        await expectCloudSettles(house, rest)
    }
}
