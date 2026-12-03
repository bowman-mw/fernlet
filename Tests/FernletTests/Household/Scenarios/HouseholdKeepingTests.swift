import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Plan section 5, "Keeping": once a member is out or their shelf is gone, each of their rows gets
/// one keeper every phone agrees on, who carries it unchanged; a row on no shelf for 14 days is kept
/// by anyone; a later joiner gets a leaver's recipes; anyone may remove a departed member's row.
@Suite struct HouseholdKeepingTests {
    static let others = ["a", "b", "d", "e", "f", "g", "h"]

    struct Scene {
        let house: SimHouse
        let c: SimPhone
        /// c's recipes by record name, as c wrote them.
        let recipes: [String: HouseholdLastingRow]
        let photoName: String
        let photo: Data
    }

    /// Eight people; c has put in recipes, one with a photo, and has left; everyone has read that.
    private func houseWhereCHasLeft(deletingShelf: Bool = true) async throws -> Scene {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let c = await house.phone("c")
        for index in 0 ..< 8 {
            try await house.put("c", .recipe, .random(), "c's recipe \(index)")
        }
        let withPhoto = HouseholdItemID.random()
        let photo = Data((0 ..< 30_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        try await house.put("c", .recipe, withPhoto, "c's recipe with a photo", photo: photo)
        try await house.put("b", .recipe, .random(), "b's bread")
        try await house.putJoint("c", .grocery, .random(), "lentils")
        await house.refresh(eightPhones, rounds: 3)
        var recipes: [String: HouseholdLastingRow] = [:]
        for visible in await house.phone("a").replica.visibleRows(of: .recipe) where visible.row.author == c.member {
            recipes[visible.name] = visible.row
        }
        try await house.leave("c")
        await house.refresh(Self.others, rounds: 3)
        if deletingShelf {
            await house.cloud.deleteShelf(c.member.bytes)
            await house.refresh(Self.others, rounds: 3)
        }
        let photoName = await house.name(.recipe, withPhoto, by: c.member, asSeenBy: "a")
        return Scene(house: house, c: c, recipes: recipes, photoName: photoName, photo: photo)
    }

    @Test func exactlyTheKeeperEveryPhonePicksHoldsEachOfALeaversRows() async throws {
        let scene = try await houseWhereCHasLeft()
        let house = scene.house
        #expect(scene.recipes.count == 9)
        await expectSame(house, Self.others)
        var keepers = Set<HouseholdMemberID>()
        for (name, row) in scene.recipes {
            // Every phone picks the same keeper, and it is someone still in.
            var picks = Set<HouseholdMemberID>()
            for label in Self.others {
                let replica = await house.phone(label).replica
                if let pick = replica.keeper(of: name) { picks.insert(pick) }
                #expect(replica.visibleRows(of: .recipe).contains { $0.name == name && $0.authorHasLeft }, "\(label) lost a leaver's recipe")
            }
            #expect(picks.count == 1)
            let keeper = try #require(picks.first)
            #expect(keeper != scene.c.member)
            keepers.insert(keeper)
            // Exactly that member's shelf holds it, unchanged and still signed by its author.
            #expect(await house.cloud.shelvesHolding(name) == [keeper.bytes], "not exactly the keeper holds the row")
            let kept = try #require(await house.openRecord(named: name, on: keeper, reader: "a"))
            #expect(kept == row.bytes)
            let decoded = try HouseholdLastingRow.decode(kept)
            #expect(decoded.author == scene.c.member)
        }
        #expect(keepers.count > 1, "one member keeps everything: the pick is not spread")

        // The photo travels with its row.
        let keeper = try #require(await house.phone("a").replica.keeper(of: scene.photoName))
        let record = try #require(await house.cloud.record(named: scene.photoName, on: keeper.bytes))
        let sealedPhoto = try #require(record.photo, "the keeper's copy has no photo")
        let reader = await house.phone("a").replica
        let keyID = try #require(HouseholdSealer.keyID(ofPayload: sealedPhoto))
        let key = try #require(reader.ring.keys[keyID])
        #expect(SimSeal.openPhoto(sealedPhoto, name: scene.photoName, shelf: keeper, household: reader.household, key: key) == scene.photo)
    }

    @Test func whileTheLeaversShelfIsStillThereTheKeeperAlreadyHoldsACopy() async throws {
        // "As soon as a member has left": keeping does not wait for the shelf to go.
        let scene = try await houseWhereCHasLeft(deletingShelf: false)
        let house = scene.house
        #expect(await house.cloud.shelfExists(scene.c.member.bytes))
        for name in scene.recipes.keys {
            let keeper = try #require(await house.phone("a").replica.keeper(of: name))
            #expect(await house.cloud.shelvesHolding(name) == [keeper.bytes, scene.c.member.bytes])
        }
    }

    @Test func aRowOnNoShelfForFourteenDaysIsKeptByAnyPhoneHoldingIt() async throws {
        let scene = try await houseWhereCHasLeft()
        let house = scene.house
        let (name, row) = try #require(scene.recipes.first)
        let keeper = try #require(await house.phone("a").replica.keeper(of: name))
        var keeperLabel = ""
        for label in Self.others {
            if await house.phone(label).member == keeper { keeperLabel = label }
        }
        #expect(!keeperLabel.isEmpty)
        // The keeper's copy goes (as if it had never been written) and the keeper's phone is never
        // opened again. Its shelf is still there, so it stays the keeper every phone picks.
        _ = await house.cloud.save([], removing: [name], member: keeper.bytes, client: "test")
        let rest = Self.others.filter { $0 != keeperLabel }
        await house.refresh(rest, rounds: 2)
        #expect(await house.cloud.shelvesHolding(name).isEmpty)
        for _ in 0 ..< 13 {
            await house.advance(days: 1)
            await house.refresh(rest)
        }
        #expect(await house.cloud.shelvesHolding(name).isEmpty, "kept by someone who is not the keeper before 14 days were up")
        for label in rest {
            #expect(await house.phone(label).replica.rows[name]?.bytes == row.bytes, "\(label) dropped a row that is on no shelf")
        }
        await house.advance(days: 1.5)
        await house.refresh(rest, rounds: 3)
        let holders = await house.cloud.shelvesHolding(name)
        #expect(!holders.isEmpty, "a row on no shelf for 14 days is still on none")
        for holder in holders {
            let owner = try #require(HouseholdMemberID(holder))
            #expect(await house.openRecord(named: name, on: owner, reader: "a") == row.bytes)
        }
        // It settles: more refreshes do not make every phone pile on, and none takes its copy off
        // to leave the row on no shelf again.
        for _ in 0 ..< 3 {
            await house.advance(days: 1)
            await house.refresh(rest, rounds: 2)
            #expect(!(await house.cloud.shelvesHolding(name).isEmpty))
        }
    }

    @Test func aPhoneAddedLaterGetsTheLeaversRecipesFromTheKeepers() async throws {
        let scene = try await houseWhereCHasLeft()
        let house = scene.house
        // The newcomer is handed the roster and the keys only, so every recipe has to come off a shelf.
        // (Not a newcomer who becomes the keeper of one of them: see the test below.)
        let identity = await house.newcomerIdentity(asSeenBy: "a", notKeeping: Array(scene.recipes.keys))
        try await house.join("n", host: "a", handingOver: .rosterOnly, identity: identity)
        #expect(await house.texts("n", .recipe).isEmpty)
        let everyone = Self.others + ["n"]
        await house.refresh(everyone, rounds: 4)
        await expectSame(house, everyone)
        let newcomer = await house.phone("n").replica
        for (name, row) in scene.recipes {
            #expect(newcomer.rows[name]?.bytes == row.bytes, "the newcomer is missing one of the leaver's recipes")
        }
        let theirs = newcomer.visibleRows(of: .recipe).filter { $0.row.author == scene.c.member }
        #expect(theirs.count == 9)
        #expect(theirs.allSatisfy { $0.authorHasLeft })
        // And its photo.
        let digest = try #require(scene.recipes[scene.photoName]?.header.photoDigest)
        #expect(await house.phone("n").session.photo(digest: digest) == scene.photo)
    }

    @Test func aRowWhoseKeeperBecomesTheNewcomerStillReachesThem() async throws {
        let scene = try await houseWhereCHasLeft()
        let house = scene.house
        let (name, row) = try #require(scene.recipes.first { $0.key != scene.photoName })
        let identity = await house.newcomerIdentity(asSeenBy: "a", keeping: name)
        let n = try await house.join("n", host: "a", handingOver: .rosterOnly, identity: identity)
        let everyone = Self.others + ["n"]
        await house.refresh(everyone, rounds: 4)
        #expect(await house.phone("a").replica.keeper(of: name) == n.member)
        let held = await n.replica.rows[name]?.bytes
        let onShelves = await house.cloud.shelvesHolding(name)
        do {
            #expect(held == row.bytes, "the newcomer never got the row it is now the keeper of")
            #expect(!onShelves.isEmpty, "the row is on no shelf")
        }
        // Nobody who had it lost it, and the 14-day rule brings it back for the newcomer.
        #expect(await house.phone("b").replica.rows[name]?.bytes == row.bytes)
        await house.advance(days: 15)
        await house.refresh(everyone, rounds: 3)
        #expect(await n.replica.rows[name]?.bytes == row.bytes)
    }

    @Test func aNewcomerHandedEverythingStillGetsThePhotos() async throws {
        let scene = try await houseWhereCHasLeft()
        let house = scene.house
        let identity = await house.newcomerIdentity(asSeenBy: "a", notKeeping: Array(scene.recipes.keys))
        try await house.join("n", host: "a", identity: identity)
        let everyone = Self.others + ["n"]
        await house.refresh(everyone, rounds: 4)
        let digest = try #require(scene.recipes[scene.photoName]?.header.photoDigest)
        let photo = await house.phone("n").session.photo(digest: digest)
        #expect(await house.phone("n").replica.rows[scene.photoName] != nil)
        do {
            #expect(photo == scene.photo, "a newcomer who was handed the row never gets its photo from the shelf")
        }
    }

    @Test func anyoneCanRemoveADepartedMembersRowForEveryoneAndNobodyCanChangeIt() async throws {
        let scene = try await houseWhereCHasLeft()
        let house = scene.house
        let (name, row) = try #require(scene.recipes.first { $0.key != scene.photoName })
        let at = await house.now
        // Not while its author is in: b's bread is b's.
        let breadName = try #require(await house.phone("d").replica.visibleRows(of: .recipe).first { !$0.authorHasLeft }?.name)
        await #expect(throws: HouseholdEditError.notAllowed) {
            try await house.phone("d").session.edit { try $0.removeDeparted(rowNamed: breadName, now: at) }
        }
        // Nobody can change it: the only rows a phone can write for an item are its own person's.
        let d = await house.phone("d")
        await #expect(throws: HouseholdEditError.notFound) { try await house.remove("d", .recipe, row.header.item) }
        try await house.put("d", .recipe, row.header.item, "d's own recipe under the same id")
        await house.refresh(Self.others, rounds: 2)
        #expect(await house.phone("g").replica.rows[name]?.bytes == row.bytes)
        #expect(await house.text("g", .recipe, row.header.item, by: d.member) == "d's own recipe under the same id")

        // d removes the leaver's recipe, for everyone.
        await house.advance(60)
        let later = await house.now
        try await d.session.edit { try $0.removeDeparted(rowNamed: name, now: later) }
        await house.refresh(Self.others, rounds: 4)
        await expectSame(house, Self.others)
        for label in Self.others {
            let replica = await house.phone(label).replica
            #expect(!replica.visibleRows(of: .recipe).contains { $0.name == name }, "\(label) still shows a removed recipe")
            #expect(replica.visibleRows(of: .recipe).filter { $0.row.author == scene.c.member }.count == 8)
        }
        // The keeper takes its copy off: nobody new will be handed it.
        #expect(await house.cloud.shelvesHolding(name).isEmpty)
        let identity = await house.newcomerIdentity(asSeenBy: "f", notKeeping: Array(scene.recipes.keys))
        try await house.join("n", host: "f", handingOver: .rosterOnly, identity: identity)
        await house.refresh(Self.others + ["n"], rounds: 4)
        #expect(!(await house.phone("n").replica.visibleRows(of: .recipe).contains { $0.name == name }))
        let shownToNewcomer = await house.phone("n").replica.visibleRows(of: .recipe).filter { $0.row.author == scene.c.member }.count
        #expect(shownToNewcomer == 8, "the newcomer shows \(shownToNewcomer) of the leaver's eight remaining recipes")
    }

    @Test func keptCopiesComeOffWhenTheShelfComesBack() async throws {
        // Plan: "If the shelf comes back (a keychain reset, a pause), its rows simply match."
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let b = await house.phone("b")
        let item = await house.item(.recipe, by: b.member, notKeptBy: b.member, asSeenBy: "a")
        try await house.put("b", .recipe, item, "b's bread")
        await house.refresh(eightPhones, rounds: 3)
        let name = await house.name(.recipe, item, by: b.member, asSeenBy: "a")
        await house.cloud.deleteShelf(b.member.bytes)
        let others = eightPhones.filter { $0 != "b" }
        await house.refresh(others, rounds: 3)
        let keeper = try #require(await house.phone("a").replica.keeper(of: name))
        #expect(await house.cloud.shelvesHolding(name) == [keeper.bytes])
        // b opens Fernlet, is asked, and shares again.
        await house.refresh(["b"])
        #expect(await b.replica.status == .ownShelfGone)
        try await b.session.edit { $0.shareAgain() }
        await house.refresh(["b"], rounds: 2)
        try await house.handOverNewestLink(from: "b", to: "a")
        await house.refresh(eightPhones, rounds: 4)
        #expect(await b.replica.status == .active)
        await expectSame(house, eightPhones)
        #expect(await house.cloud.shelvesHolding(name) == [b.member.bytes], "the kept copy stayed after the shelf came back")
    }
}
