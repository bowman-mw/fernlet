// HouseholdCloudContainmentTests.swift
// The proof plan section 13 asks of step 2b ("Building before the test"): everything nobody has yet
// proved about iCloud is contained in the carrier. One household's whole life, lived under every setting
// of the fake and all four ways of sharing a shelf, ends the same; and the carrier, whoever runs it, sees
// opaque names and nine sizes.

@testable import CloudKitSync
import FernletDomainModel
@testable import FernletHousehold
import Foundation
import Testing

@Suite struct HouseholdCloudContainmentTests {
    private static let four = ["a", "b", "c", "d"]
    /// The plain text a whole life puts in, for looking through what was stored.
    private static let plainTexts = ["soup by", "stew by", "leeks by", "milk for all", "pie by", "cake by", "The Burrow", "named Rae",
                                     "put in later", "since they came back"]

    // MARK: - One life

    /// A household's whole life: founding, joining, photos, edits that collide, removals, a leaving, a
    /// taking out, a coming back, and somebody new at the end. Ends with a, b, d and e in.
    ///
    /// - Parameter network: A bad network, good only while people are together in person.
    private func live(_ house: CloudHouse, over network: HouseholdBadNetwork? = nil) async throws {
        let more = network == nil ? 0 : 3
        let line = HouseholdItemID.random(), milk = HouseholdItemID.random(), cake = HouseholdItemID.random(), pie = HouseholdItemID.random()
        network?.set(isBad: false)
        try await house.found("a")
        await house.open(["a"])
        for label in ["b", "c", "d"] { try await house.join(label, host: "a") }
        network?.set(isBad: true)
        await house.open(Self.four, rounds: 3 + more)
        for (index, label) in Self.four.enumerated() {
            try await house.put(label, .recipe, .random(), "soup by \(label)", photo: scenarioPhoto(index + 1))
            await house.advance(1)
            try await house.putJoint(label, .grocery, line, "leeks by \(label)")
        }
        try await house.putJoint("a", .householdName, .random(), "The Burrow")
        try await house.put("b", .member, .random(), "named Rae")
        try await house.putJoint("c", .grocery, milk, "milk for all")
        try await house.put("c", .recipe, cake, "cake by c", photo: scenarioPhoto(20))
        try await house.put("d", .recipe, pie, "pie by d")
        await house.open(Self.four, rounds: 2 + more)
        await house.advance(60)
        try await house.removeJoint("b", .grocery, milk)
        try await house.remove("c", .recipe, cake)
        try await house.put("d", .recipe, pie, "pie by d, again", photo: scenarioPhoto(21))
        await house.open(["d", "c", "b", "a"], rounds: 2 + more)
        // d leaves.
        try await house.leave("d")
        await house.open(["d", "a", "b", "c"], rounds: 2 + more)
        await house.advance(days: 1.2)
        await house.open(["d", "a", "b", "c"], rounds: 3 + more)
        // c is taken out while shut.
        let at = await house.phone("a").clock.now
        try await house.phone("a").session.takeOut(await house.phone("c").member, now: at)
        await house.open(["a", "b"], rounds: 2 + more)
        try await house.put("a", .recipe, .random(), "put in later")
        await house.advance(days: 1.2)
        await house.open(["a", "b", "c"], rounds: 3 + more)
        // d comes back, hosted by b, on the same phone; e is new, hosted by d.
        let d = await house.phone("d")
        network?.set(isBad: false)
        try await house.join("d", host: "b", as: d.member, identity: d.identity)
        network?.set(isBad: true)
        await house.open(["d", "a", "b"], rounds: 3 + more)
        network?.set(isBad: false)
        try await house.join("e", host: "d")
        network?.set(isBad: true)
        await house.advance(60)
        try await house.put("d", .recipe, pie, "pie by d, since they came back", photo: scenarioPhoto(22))
        await house.open(["e", "d", "b", "a"], rounds: 3 + more)
        await house.advance(days: 1.2)
        await house.open(["a", "b", "d", "e"], rounds: 3 + more)
    }

    private static let left = ["a", "b", "d", "e"]

    private func expectTheEnd(_ house: CloudHouse, _ note: String = "", sourceLocation: SourceLocation = #_sourceLocation) async {
        let recipes = Self.four.map { "soup by \($0)" } + ["pie by d, since they came back", "put in later"]
        await expectCloudShows(house, Self.left, .recipe, recipes, note, sourceLocation: sourceLocation)
        await expectCloudShows(house, Self.left, .grocery, ["leeks by d"], note, sourceLocation: sourceLocation)
        await expectCloudShows(house, Self.left, .householdName, ["The Burrow"], note, sourceLocation: sourceLocation)
        for label in Self.left {
            let count = await house.members(label).count
            #expect(count == 4, "\(label) counts \(count) people \(note)", sourceLocation: sourceLocation)
        }
        await expectCloudSame(house, Self.left, note, sourceLocation: sourceLocation)
        await expectCloudSettles(house, Self.left, note, sourceLocation: sourceLocation)
    }

    @Test(arguments: HouseholdCloudWays.all, HouseholdCloudTrouble.readable)
    func aWholeLifeEndsTheSame(settings: HouseholdCloudSettings, trouble: HouseholdCloudTrouble) async throws {
        let house = await CloudHouse(settings: settings, icloud: trouble.set)
        try await live(house)
        await expectTheEnd(house, trouble.testDescription)
    }

    /// The same life over a network that fails every ninth request of each device, or loses its answer.
    @Test(arguments: HouseholdCloudWays.all)
    func aWholeLifeOverABadNetworkEndsTheSame(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings) { $0.pageSize = 5 }
        // Every ninth request of each device's fails, or is carried out and its answer lost.
        let network = HouseholdBadNetwork(every: 9)
        for label in Self.four + ["e"] { await network.watch(label, house.cloud) }
        try await live(house, over: network)
        network.set(isBad: false)
        await house.advance(700)
        await house.open(Self.left, rounds: 4)
        await expectTheEnd(house)
    }

    /// Every device restarted from what it wrote down between any two openings.
    @Test(arguments: HouseholdCloudWays.all)
    func aWholeLifeWithEveryProcessEndedAtEveryOpeningEndsTheSame(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings)
        try await live(house)
        for _ in 0 ..< 3 {
            for label in Self.left {
                try await house.restart(label)
                await house.open([label])
            }
        }
        await expectTheEnd(house)
    }

    // MARK: - Finding a person by record id

    /// By record id with the lookup refused, nobody can be let in: nobody reads, nothing is written wrong
    /// and nothing is lost, and it all heals by itself the day the lookup works.
    @Test(arguments: HouseholdCloudWays.byRecordID)
    func withLookupsRefusedNobodyReadsAndNothingIsLostUntilTheyWork(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings) { $0.lookupsAreRefused = true }
        try await house.foundHousehold(["a", "b", "c"])
        for (index, label) in ["a", "b", "c"].enumerated() {
            try await house.put(label, .recipe, .random(), "recipe by \(label)", photo: scenarioPhoto(index))
            try await house.putJoint(label, .grocery, .random(), "line by \(label)")
        }
        for _ in 0 ..< 10 {
            await house.advance(days: 1)
            await house.open(["a", "b", "c"])
        }
        for label in ["a", "b", "c"] {
            // Their own is on their shelf, nothing is gone, nobody was taken for gone, and nothing is asked.
            #expect(await house.status(label) == .active, "\(label)")
            #expect(await house.texts(label, .recipe) == ["recipe by \(label)"], "\(label)")
            // b was there before c, and nobody has told them.
            #expect(await house.members(label).count == (label == "b" ? 2 : 3), "\(label)")
            #expect(await house.phone(label).transport.health.readersNotFound == (label == "b" ? 1 : 2), "\(label)")
            #expect(await house.readers(of: label).isEmpty, "\(label)")
        }
        await house.cloud.set { $0.lookupsAreRefused = false }
        await house.advance(700)
        await house.open(["a", "b", "c"], rounds: 4)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["a", "b", "c"].map { "recipe by \($0)" })
        await expectCloudShows(house, ["a", "b", "c"], .grocery, ["a", "b", "c"].map { "line by \($0)" })
        for label in ["a", "b", "c"] { #expect(await house.phone(label).transport.health.readersNotFound == 0, "\(label)") }
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    /// Who could not be found is still said at the next refresh, a moment later, and not only at the one
    /// that looked.
    @Test func whoCannotBeFoundIsStillSaidAMomentLater() async throws {
        let house = await CloudHouse { $0.lookupsAreRefused = true }
        try await house.foundHousehold(["a", "b"])
        await house.advance(700)
        await house.open(["a"])
        let first = await house.phone("a").transport.health.readersNotFound
        #expect(first == 1)
        await house.advance(30)
        await house.open(["a"])
        let second = await house.phone("a").transport.health.readersNotFound
        #expect(second == 1, "the household page would say everybody is let in")
    }

    /// A home that could read is told one day that nobody can be found: who is on a share stays, and the
    /// newcomer, handed everything in person, waits.
    @Test func lookupsRefusedLaterKeepWhoIsInAndOnlyTheNewcomerWaits() async throws {
        let house = await CloudHouse()
        try await house.foundHousehold(["a", "b"])
        try await house.put("a", .recipe, .random(), "soup by a", photo: scenarioPhoto(1))
        await house.open(["a", "b"], rounds: 2)
        await house.cloud.set { $0.lookupsAreRefused = true }
        try await house.join("c", host: "a")
        try await house.put("b", .recipe, .random(), "stew by b")
        try await house.put("c", .recipe, .random(), "pie by c")
        for _ in 0 ..< 3 {
            await house.advance(700)
            await house.open(["c", "a", "b"], rounds: 2)
        }
        await expectCloudShows(house, ["a", "b"], .recipe, ["soup by a", "stew by b"])
        await expectCloudShows(house, ["c"], .recipe, ["pie by c", "soup by a"])
        #expect(await house.readers(of: "a") == ["_acc-b"])
        for label in ["a", "b", "c"] { #expect(await house.status(label) == .active) }
        await house.cloud.set { $0.lookupsAreRefused = false }
        await house.advance(700)
        await house.open(["a", "b", "c"], rounds: 3)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["pie by c", "soup by a", "stew by b"])
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    @Test(arguments: HouseholdCloudWays.byLink)
    func byLinkAWholeLifeNeedsNoLookup(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings) { $0.lookupsAreRefused = true }
        try await live(house)
        await expectTheEnd(house)
    }

    /// The way in picked by the test changes after households exist: the next build of everybody uses the
    /// other one, over the shelves that are there.
    @Test(arguments: HouseholdShelfShape.allCases)
    func aShelfSharedByRecordIDIsOpenedToTheLinkByALaterBuild(shape: HouseholdShelfShape) async throws {
        let house = await CloudHouse(settings: HouseholdCloudSettings(shape: shape, wayIn: .byRecordID)) { $0.lookupsAreRefused = true }
        try await house.foundHousehold(["a", "b"])
        try await house.put("a", .recipe, .random(), "soup by a")
        try await house.put("b", .recipe, .random(), "stew by b")
        await house.open(["a", "b"], rounds: 2)
        #expect(await house.texts("b", .recipe) == ["stew by b"])
        for label in ["a", "b"] {
            let phone = await house.phone(label)
            let replica = await phone.session.replica
            let database = await house.cloud.database(label, account: phone.account)
            let later = HouseholdCloudTransport(database: database, settings: HouseholdCloudSettings(shape: shape, wayIn: .byLink),
                                                keeper: phone.files, shelfDeleter: phone.keeper, now: { phone.clock.now },
                                                accountTag: { nil }, mayContinue: { true })
            await later.arrange(replica.transportPlan(now: phone.clock.now))
            #expect(await house.cloud.share(of: await phone.shelf())?.isOpen == true, "\(label)")
        }
        // The links are the ones everybody holds already.
        await house.advance(700)
        for label in ["a", "b"] {
            let phone = await house.phone(label)
            let plan = await phone.session.replica.transportPlan(now: phone.clock.now)
            let read = await phone.transport.fetch(plan)
            #expect(read.others.first?.state == .readable, "\(label)")
        }
    }

    // MARK: - The whole-zone risk

    /// A zone shared whole goes when a second person comes in. Nobody who reads loses anything, the owner
    /// is asked, and Share again answers it each time; in the root-record shape it does not happen.
    @Test(arguments: HouseholdCloudWays.all, [HouseholdCloudLoss.missing, .deleted, .shareEnded])
    func aZoneThatVanishesWhenASecondPersonComesInIsAnsweredByShareAgain(settings: HouseholdCloudSettings,
                                                                        loss: HouseholdCloudLoss) async throws {
        let house = await CloudHouse(settings: settings) {
            $0.zoneVanishesOnSecondAccept = true
            $0.vanishedZoneLoss = loss
        }
        try await house.found("a")
        await house.open(["a"])
        try await house.put("a", .recipe, .random(), "soup by a", photo: scenarioPhoto(1))
        try await house.join("b", host: "a")
        try await house.put("b", .recipe, .random(), "stew by b", photo: scenarioPhoto(2))
        await house.open(["a", "b"], rounds: 2)
        await expectCloudShows(house, ["a", "b"], .recipe, ["soup by a", "stew by b"])
        try await house.join("c", host: "b")
        try await house.put("c", .recipe, .random(), "pie by c", photo: scenarioPhoto(3))
        await house.open(["c", "a", "b"], rounds: 3)
        let labels = ["a", "b", "c"]
        if settings.shape == .rootRecord {
            for label in labels { #expect(await house.status(label) == .active, "\(label)") }
            await expectCloudShows(house, labels, .recipe, ["pie by c", "soup by a", "stew by b"])
            await expectCloudSame(house, labels)
            await expectCloudSettles(house, labels)
            return
        }
        // Whoever was read by one and then by the other has lost their zone, and is asked.
        let asked = await withLabels(labels) { await house.status($0) == .ownShelfGone }
        #expect(!asked.isEmpty)
        for label in labels {
            #expect(await house.status(label).isIn, "\(label)")
            // What was once read stays.
            #expect(Set(await house.texts(label, .recipe)).isSuperset(of: label == "c" ? ["pie by c"] : ["soup by a", "stew by b"]), "\(label)")
        }
        // Share again, with the bug mended: everything of everybody's goes up and arrives.
        await house.cloud.set { $0.zoneVanishesOnSecondAccept = false }
        for label in asked {
            try await house.shareAgain(label)
            await house.open([label], rounds: 2)
            for other in labels where other != label { try await house.handOverRoster(from: label, to: other) }
        }
        await house.advance(700)
        await house.open(labels, rounds: 5)
        await expectCloudShows(house, labels, .recipe, ["pie by c", "soup by a", "stew by b"])
        await expectCloudSame(house, labels)
        await expectCloudSettles(house, labels)
    }

    private func withLabels(_ labels: [String], _ passes: (String) async -> Bool) async -> [String] {
        var out: [String] = []
        for label in labels where await passes(label) { out.append(label) }
        return out
    }

    // MARK: - No room

    /// A family member who is not the organiser is told "full" at making the share though there is room:
    /// theirs waits and nothing is wrong with the rest, and once it can be shared the way in goes in person.
    @Test(arguments: HouseholdCloudWays.all)
    func noRoomForTheShareAloneMakesOnlyThatPersonsThingsWait(settings: HouseholdCloudSettings) async throws {
        let house = try await houseWithNoRoomToShare(settings)
        await expectCloudShows(house, ["c"], .recipe, ["pie by c", "soup by a"])
        await expectCloudShows(house, ["a", "b"], .recipe, ["soup by a"])
        for label in ["a", "b", "c"] { #expect(await house.status(label) == .active, "\(label)") }
        // Room, or a fixed family: it is shared, and the way in goes in person.
        await house.cloud.setCannotMakeShares("_acc-c", false)
        await house.advance(700)
        await house.open(["c"], rounds: 2)
        try await house.handOverRoster(from: "c", to: "a")
        await house.open(["a", "b", "c"], rounds: 3)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["pie by c", "soup by a"])
        #expect(await house.phone("c").transport.health.waiting == nil)
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    /// Two people, and a third whose share cannot be made for want of room.
    private func houseWithNoRoomToShare(_ settings: HouseholdCloudSettings) async throws -> CloudHouse {
        let house = await CloudHouse(settings: settings)
        try await house.foundHousehold(["a", "b"])
        try await house.put("a", .recipe, .random(), "soup by a", photo: scenarioPhoto(1))
        await house.open(["a", "b"], rounds: 2)
        await house.cloud.addAccount("_acc-c")
        await house.cloud.setCannotMakeShares("_acc-c", true)
        try await house.join("c", host: "a")
        try await house.put("c", .recipe, .random(), "pie by c", photo: scenarioPhoto(2))
        await house.open(["c", "a", "b"], rounds: 3)
        return house
    }

    /// It is said to be the share that has no room, and not that their iCloud is full, which it is not.
    @Test(arguments: HouseholdCloudWays.all)
    func wantOfRoomForTheShareIsNotSaidToBeAFullICloud(settings: HouseholdCloudSettings) async throws {
        let house = try await houseWithNoRoomToShare(settings)
        let waiting = await house.phone("c").transport.health.waiting
        #expect(waiting == .noRoomToShare)
    }

    /// Plan section 4: a way in made later travels as a `link` statement, and "until then that person reads
    /// the others". So the others have to know whose account to let in before there is a link.
    @Test(arguments: HouseholdCloudWays.all)
    func somebodyWhoseShareCannotBeMadeYetReadsTheOthers(settings: HouseholdCloudSettings) async throws {
        let house = try await houseWithNoRoomToShare(settings)
        #expect(await house.missingPhotos("c").isEmpty)
        try await house.put("b", .recipe, .random(), "stew by b")
        await house.open(["b", "a", "c"], rounds: 2)
        #expect(await house.texts("c", .recipe).contains("stew by b"))
    }

    /// The same for somebody whose phone had no network for a moment in the hangout.
    @Test(arguments: HouseholdCloudWays.all)
    func somebodyWhoHadNoNetworkInTheHangoutReadsTheOthersAfterwards(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings)
        try await house.foundHousehold(["a", "b"])
        await house.cloud.answer(.unreachable, next: 1, to: .makeOwnZone, from: "c")
        try await house.join("c", host: "a")
        await house.open(["a", "c"], rounds: 3)
        try await house.put("b", .recipe, .random(), "stew by b")
        await house.open(["b", "a", "c"], rounds: 3)
        #expect(await house.texts("c", .recipe) == ["stew by b"])
        // And once anyone meets them, they are read too.
        try await house.put("c", .recipe, .random(), "pie by c")
        await house.open(["c"])
        try await house.meet("c", "a")
        await house.advance(700)
        await house.open(["a", "c", "b"], rounds: 3)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["pie by c", "stew by b"])
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    /// Full through the whole of somebody's leaving and another's coming: the sealed things wait, and the
    /// shelf of a full owner can still be read.
    @Test(arguments: HouseholdCloudWays.all)
    func aFullOwnerThroughAGoingAndAComing(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings)
        try await house.foundHousehold(["a", "b", "c"])
        for label in ["a", "b", "c"] { try await house.put(label, .recipe, .random(), "soup by \(label)") }
        await house.open(["a", "b", "c"], rounds: 2)
        await house.cloud.setFull("_acc-b", true)
        try await house.leave("c")
        await house.open(["c", "a", "b"], rounds: 2)
        try await house.put("b", .recipe, .random(), "stew by b")
        await house.advance(days: 1.2)
        await house.open(["a", "b"], rounds: 3)
        try await house.join("d", host: "a")
        await house.open(["d", "a", "b"], rounds: 3)
        #expect(await house.phone("b").transport.health.waiting == .storageFull)
        await expectCloudShows(house, ["a", "d"], .recipe, ["soup by a", "soup by b", "soup by c"])
        await house.cloud.setFull("_acc-b", false)
        await house.advance(700)
        await house.open(["b", "a", "d"], rounds: 4)
        await house.advance(days: 1.2)
        await house.open(["b", "a", "d"], rounds: 4)
        await expectCloudShows(house, ["a", "b", "d"], .recipe, ["soup by a", "soup by b", "soup by c", "stew by b"])
        await expectCloudSame(house, ["a", "b", "d"])
        await expectCloudSettles(house, ["a", "b", "d"])
    }

    @Test func anAccountThatMayNotUseICloudHereIsACaseOfNoICloud() async throws {
        let house = await CloudHouse()
        try await house.foundHousehold(["a", "b"])
        try await house.put("a", .recipe, .random(), "soup by a")
        await house.cloud.addAccount("_acc-c")
        await house.cloud.setRestricted("_acc-c", true)
        await house.open(["a"])
        try await house.join("c", host: "a")
        try await house.put("c", .recipe, .random(), "pie by c")
        await house.open(["c", "a", "b"], rounds: 2)
        #expect(await house.phone("c").transport.health.waiting == .restricted)
        #expect(await house.status("c") == .active)
        #expect(await house.members("b").count == 3)
        await expectCloudShows(house, ["c"], .recipe, ["pie by c", "soup by a"])
        #expect(await house.cloud.zones(of: "_acc-c").isEmpty)
        await house.cloud.setRestricted("_acc-c", false)
        await house.open(["c"], rounds: 2)
        try await house.handOverRoster(from: "c", to: "b")
        await house.open(["b", "a", "c"], rounds: 3)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["pie by c", "soup by a"])
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    // MARK: - Positions and news

    /// Positions, one's own and those of what is shared, become too old at every turn.
    @Test(arguments: HouseholdCloudWays.all, [false, true])
    func positionsThatAreAlwaysTooOldCostReadingAgainAndNothingElse(settings: HouseholdCloudSettings, tellsOldLosses: Bool) async throws {
        let house = await CloudHouse(settings: settings) {
            $0.firstChangesTellOldLosses = tellsOldLosses
            $0.pageSize = 4
        }
        try await house.foundHousehold(["a", "b", "c"])
        for round in 0 ..< 3 {
            for label in ["a", "b", "c"] { try await house.put(label, .recipe, .random(), "\(round) by \(label)", photo: scenarioPhoto(round)) }
            try await house.putJoint("a", .grocery, .random(), "line \(round)")
            for label in ["a", "b", "c"] {
                await house.cloud.expirePositions(of: await house.phone(label).shelf())
                await house.cloud.expireSharedPositions(of: "_acc-\(label)")
                await house.refresh([label])
            }
        }
        await house.open(["a", "b", "c"], rounds: 2)
        for label in ["a", "b", "c"] { #expect(await house.status(label) == .active, "\(label)") }
        #expect(await house.texts("a", .recipe).count == 9)
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    /// A shelf that cannot be reached for seventy days, by one or by all, holds nobody up.
    @Test(arguments: HouseholdCloudWays.all)
    func aShelfThatCannotBeReachedForSeventyDaysHoldsNobodyUp(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings)
        try await house.foundHousehold(["a", "b", "c"])
        let shelf = await house.phone("c").shelf()
        try await house.put("c", .recipe, .random(), "soup by c")
        await house.open(["a", "b", "c"], rounds: 2)
        await house.cloud.setUnreachable(shelf, true)
        for week in 0 ..< 10 {
            try await house.put("a", .recipe, .random(), "week \(week) by a")
            await house.advance(days: 7)
            await house.open(["a", "b", "c"], rounds: 2)
        }
        #expect(await house.texts("b", .recipe).count == 11)
        for label in ["a", "b", "c"] { #expect(await house.status(label) == .active, "\(label)") }
        try await house.put("c", .recipe, .random(), "unsent by c")
        await house.cloud.setUnreachable(shelf, false)
        await house.open(["c", "a", "b"], rounds: 3)
        #expect(await house.texts("b", .recipe).count == 12)
        await expectCloudSame(house, ["a", "b", "c"])
        await expectCloudSettles(house, ["a", "b", "c"])
    }

    // MARK: - What the carrier sees

    @Test(arguments: HouseholdCloudWays.all)
    func overAWholeLifeTheCarrierHoldsOnlyOpaqueNamesAndNineSizes(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings)
        try await live(house)
        // A body of the largest kind, a second device, and a Delete Everything's throwaway record as well.
        let large = scenarioPhoto(200, bytes: 190 * 1024)
        try await house.put("a", .recipe, .random(), String(repeating: "a very long step. ", count: 3_000), photo: large)
        try await house.join("b2", host: "b", as: await house.phone("b").member, account: "_acc-b")
        await house.open(["b2"] + Self.left, rounds: 3)
        await house.deleteEverything("e")
        await house.open(["a", "b", "b2", "d"], rounds: 2)

        var needles = (Self.plainTexts + ["a very long step."]).map { Data($0.utf8) }
        // Kind tokens, the long ones: a short one turns up in any megabyte of noise.
        needles += HouseholdKnownKind.allCases.map(\.rawValue).filter { $0.utf8.count >= 6 }.map { Data($0.utf8) }
        for label in ["a", "b", "b2", "d", "e"] {
            let phone = await house.phone(label)
            let replica = await phone.session.replica
            needles += [phone.member.bytes, phone.identity.keys.signing, phone.identity.keys.agreement, replica.household.bytes,
                        replica.namer.nameKey, Data(HouseholdHex.string(phone.member.bytes).utf8)]
            // The keys themselves, in pieces: a secret of 32 bytes holds one whole piece of these.
            let ring = replica.ring.encoded()
            let ids = Set(replica.ring.keys.keys.map(\.bytes))
            let pieces = stride(from: 0, to: ring.count - 16, by: 16).map { Data(ring[(ring.startIndex + $0) ..< (ring.startIndex + $0 + 16)]) }
            needles += pieces.filter { piece in !ids.contains(piece) && Set(piece).count > 8 }
        }
        needles += [large.prefix(64), scenarioPhoto(1).prefix(64), scenarioPhoto(22).prefix(64)].map { Data($0) }
        await HouseholdCloudAudit.expectNothingShows(house, needles: needles, minimum: 80)
        // Both ends of the nine sizes were in use.
        let sizes = Set(await house.cloud.everythingEverStored().map(\.record.payload.count))
        #expect(sizes.contains(1024) && sizes.contains { $0 >= 64 * 1024 })
        // A row sealed again keeps its name.
        let stored = await house.cloud.everythingEverStored().filter {
            HouseholdCloudTransport.isRecordName($0.record.name) && !HouseholdCloudLimits.isCarriersOwn($0.record.name)
        }
        #expect(Set(stored.map(\.record.name)).count < stored.count)
        // Nothing is stored twice as the same bytes: sealing the same row again never repeats.
        let payloads = stored.map(\.record.payload)
        let copies = Dictionary(grouping: payloads, by: { $0 }).values.filter { $0.count > 1 }.count
        #expect(settings.wayIn == .byLink || copies == 0, "\(copies) payloads were stored more than once")
    }

    /// Two people's rows with one item id, two households on one account, a person's three zones: no name
    /// tells any of them to belong together.
    @Test func namesNeverRepeatAcrossPeopleHouseholdsOrZones() async throws {
        let house = await CloudHouse()
        try await house.foundHousehold(["a", "b"])
        let item = HouseholdItemID.random(), line = HouseholdItemID.random()
        for kind in [HouseholdKnownKind.recipe, .product, .food, .member] {
            for label in ["a", "b"] { try await house.put(label, kind, item, "same item") }
        }
        try await house.putJoint("a", .grocery, line, "line")
        await house.open(["a", "b"], rounds: 2)
        var names: Set<String> = []
        for label in ["a", "b"] {
            let phone = await house.phone(label)
            let replica = await phone.session.replica
            for kind in HouseholdKnownKind.allCases where kind.rowClass == .authored {
                let name = replica.namer.name(kind: HouseholdRowKind(kind), author: phone.member, item: item)
                #expect(names.insert(name).inserted, "\(label) \(kind)")
            }
            let zones = replica.ownZoneNames
            for zone in [zones.shelf, zones.drawer, zones.blocks] { #expect(names.insert(String(zone.dropFirst(3))).inserted) }
        }
        // Another household with the same two accounts and the same items: nothing of either is in the other.
        let other = await CloudHouse()
        try await other.foundHousehold(["a", "b"])
        for label in ["a", "b"] { try await other.put(label, .recipe, item, "same item") }
        try await other.putJoint("a", .grocery, line, "line")
        await other.open(["a", "b"], rounds: 2)
        // The carrier's own records have fixed names, and hold nothing.
        let mine = Set(await house.cloud.everythingEverStored().map(\.record.name).filter { !HouseholdCloudLimits.isCarriersOwn($0) })
        let theirs = Set(await other.cloud.everythingEverStored().map(\.record.name).filter { !HouseholdCloudLimits.isCarriersOwn($0) })
        #expect(!mine.isEmpty && !theirs.isEmpty && mine.isDisjoint(with: theirs))
        let myZones = Set(await house.cloud.everythingEverStored().map(\.zone.name))
        #expect(myZones.isDisjoint(with: await other.cloud.everythingEverStored().map(\.zone.name)))
    }

    /// Somebody who may only read and tries to write is refused; let in to write by some mistake, what they
    /// plant shows nowhere, and they are set back to reading.
    @Test(arguments: HouseholdCloudWays.byRecordID)
    func aReaderWhoWritesChangesNothing(settings: HouseholdCloudSettings) async throws {
        let house = await CloudHouse(settings: settings)
        try await house.foundHousehold(["a", "b", "c"])
        let pie = HouseholdItemID.random()
        try await house.put("a", .recipe, pie, "pie by a")
        await house.open(["a", "b", "c"], rounds: 2)
        let shelf = await house.phone("a").shelf()
        let replica = await house.phone("a").session.replica
        let name = replica.namer.name(kind: HouseholdRowKind(.recipe), author: replica.me, item: pie)
        let current = try #require(await house.cloud.record(name, in: shelf))
        let junk = HouseholdCloudSave(name: name, payload: Data(repeating: 9, count: 1024), expectedTag: current.changeTag)
        await #expect(throws: HouseholdCloudError.refused(code: 10)) { try await house.cloud.tryToWrite(junk, to: shelf, from: "b") }
        // A record of b's own shelf, moved to a's under its name, opens as nothing.
        await house.cloud.setMayWrite("_acc-b", true, in: shelf)
        let parent = settings.shape == .rootRecord ? HouseholdCloudLimits.birthName : nil
        try await house.cloud.tryToWrite(junk, parent: parent, to: shelf, from: "b")
        await house.open(["c"])
        await expectCloudShows(house, ["c"], .recipe, ["pie by a"])
        await house.advance(700)
        await house.open(["a", "b", "c"], rounds: 3)
        await expectCloudShows(house, ["a", "b", "c"], .recipe, ["pie by a"])
        #expect(await house.status("a") == .active)
        await expectCloudSame(house, ["a", "b", "c"])
    }
}
