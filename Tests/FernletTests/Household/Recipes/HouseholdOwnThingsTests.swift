import Foundation
import Testing
@testable import FernletHousehold

/// What step 2d asks of the core about a person's own shared things (plan section 18, "What the core must still
/// do", 2d): a put that keeps the photo, the last live row kept after a removal, and a removal against an edit
/// made on the person's other device without knowing. Rae has a phone and an iPad; Mike lives there too.
@Suite struct HouseholdOwnThingsTests {
    static let all = ["mike", "rae", "pad"]
    static let photo = Data("a picture of pancakes".utf8)

    /// Mike, and Rae with a phone and an iPad, settled.
    static func house() async throws -> SimHouse {
        let house = SimHouse()
        try await house.foundHousehold(["mike", "rae"])
        try await house.join("pad", host: "rae", as: await house.phone("rae").member)
        await house.refresh(all, rounds: 4)
        return house
    }

    private func put(_ house: SimHouse, _ label: String, _ item: HouseholdItemID, _ text: String,
                     photo: HouseholdPhotoEdit) async throws {
        try await house.phone(label).session.put(.recipe, item: item, body: Data(text.utf8), photo: photo,
                                                 now: await house.now(for: label))
    }

    // MARK: - The photo

    @Test func changingTheWordsKeepsThePhotoAndOnlySayingSoTakesItOff() async throws {
        let house = try await Self.house()
        let item = HouseholdItemID.random()
        try await put(house, "rae", item, "pancakes", photo: .set(Self.photo))
        await house.refresh(Self.all, rounds: 2)
        await house.advance(60)
        // The other device changes the words; it never had the photo in hand.
        try await put(house, "pad", item, "pancakes with lemon", photo: .keep)
        await house.refresh(Self.all, rounds: 2)
        let rae = await house.phone("rae").member
        for label in Self.all {
            let replica = await house.phone(label).session.replica
            let row = try #require(replica.visibleRows(of: .recipe).first { $0.row.author == rae })
            #expect(String(decoding: row.row.body, as: UTF8.self) == "pancakes with lemon")
            let digest = try #require(row.row.header.photoDigest)
            #expect(await house.phone(label).session.photo(digest: digest) == Self.photo, "\(label)")
        }
        await house.advance(60)
        try await put(house, "rae", item, "pancakes with lemon", photo: .none)
        await house.refresh(Self.all, rounds: 2)
        #expect(await house.phone("mike").replica.visibleRows(of: .recipe).first?.row.header.photoDigest == nil)
    }

    @Test func aPhotoThatIsTooLargeIsRefusedAndChangesNothing() async throws {
        let house = try await Self.house()
        let item = HouseholdItemID.random()
        try await put(house, "rae", item, "pancakes", photo: .none)
        await #expect(throws: HouseholdEditError.tooLarge) {
            try await put(house, "rae", item, "more", photo: .set(Data(count: HouseholdBounds.maxPhotoBytes + 1)))
        }
        #expect(await house.phone("rae").replica.ownRow(.recipe, item: item).map { String(decoding: $0.body, as: UTF8.self) } == "pancakes")
    }

    // MARK: - The last live row

    @Test func aRemovedRowsLastFormIsKeptOnBothDevicesAndOverARestart() async throws {
        let house = try await Self.house()
        let item = HouseholdItemID.random()
        try await put(house, "rae", item, "pancakes", photo: .set(Self.photo))
        await house.refresh(Self.all, rounds: 2)
        await house.advance(60)
        try await house.remove("rae", .recipe, item)
        await house.refresh(Self.all, rounds: 2)
        for label in ["rae", "pad"] {
            let replica = await house.phone(label).session.replica
            #expect(replica.ownRow(.recipe, item: item)?.header.state == .removed)
            let last = try #require(replica.lastLiveOwnRow(.recipe, item: item), "\(label)")
            #expect(String(decoding: last.body, as: UTF8.self) == "pancakes")
            let restored = try HouseholdReplica(restoring: replica.persistedState)
            #expect(restored.lastLiveOwnRow(.recipe, item: item) == last, "\(label), after a restart")
            #expect(restored.rows.keys.allSatisfy { !$0.hasPrefix(HouseholdReplica.lastLivePrefix) })
        }
        let mikes = await house.phone("mike").session.replica
        #expect(mikes.lastLive.isEmpty, "only one's own")
        // Shared again from the device that did not remove it: the photo is back.
        await house.advance(60)
        try await put(house, "pad", item, "pancakes", photo: .keep)
        await house.refresh(Self.all, rounds: 2)
        let row = try #require(await house.phone("mike").replica.visibleRows(of: .recipe).first)
        #expect(row.row.header.photoDigest == HouseholdSealer.photoDigest(Self.photo))
        #expect(await house.phone("pad").session.replica.lastLiveOwnRow(.recipe, item: item) == nil, "live again")
    }

    @Test func whatIsWrittenDownFollowsTheLastLiveRow() async throws {
        let house = try await Self.house()
        let item = HouseholdItemID.random()
        try await put(house, "rae", item, "pancakes", photo: .none)
        var replica = await house.phone("rae").session.replica
        _ = replica.drainChanges()
        let now = await house.now(for: "rae")
        let identity = await house.phone("rae").identity
        try replica.commit(try await identity.sign(try replica.draftRemoval(.recipe, item: item, now: now)))
        let removed = replica.drainChanges()
        let key = try #require(removed.rows.keys.first { $0.hasPrefix(HouseholdReplica.lastLivePrefix) })
        #expect(removed.rows[key] != .some(nil))
        // A store that could not take it is handed it again.
        replica.markUnsaved(removed)
        #expect(replica.drainChanges().rows[key] == removed.rows[key])
        #expect(replica.drainChanges().rows[key] == nil, "once written, not again")
        try replica.commit(try await identity.sign(try replica.draftAuthored(.recipe, item: item, body: Data("x".utf8), now: now)))
        #expect(replica.drainChanges().rows[key] == .some(nil), "live again: the kept form goes")
    }

    // MARK: - Removing against editing (R04)

    /// Removed on one device and changed on the other, neither knowing: the removal stands everywhere, whichever
    /// is dated later and whichever reaches the shelf first.
    @Test(arguments: [true, false], [true, false])
    func aRemovalStandsAgainstAnEditMadeWithoutKnowing(editIsLater: Bool, editGoesUpFirst: Bool) async throws {
        let house = try await Self.house()
        let item = HouseholdItemID.random()
        try await put(house, "rae", item, "pancakes", photo: .none)
        await house.refresh(Self.all, rounds: 2)
        await house.advance(60)
        if editIsLater {
            try await house.remove("rae", .recipe, item)
            await house.advance(60)
            try await put(house, "pad", item, "pancakes with lemon", photo: .keep)
        } else {
            try await put(house, "pad", item, "pancakes with lemon", photo: .keep)
            await house.advance(60)
            try await house.remove("rae", .recipe, item)
        }
        await house.refresh(editGoesUpFirst ? ["pad", "rae"] : ["rae", "pad"])
        await house.refresh(Self.all, rounds: 3)
        for label in Self.all {
            #expect(await house.texts(label, .recipe).isEmpty, "\(label)")
        }
        #expect(await house.settle(Self.all) != nil, "and it comes to rest")
    }

    @Test func sharingAgainAfterSeeingTheRemovalWins() async throws {
        let house = try await Self.house()
        let item = HouseholdItemID.random()
        try await put(house, "rae", item, "pancakes", photo: .none)
        await house.refresh(Self.all, rounds: 2)
        await house.advance(60)
        try await house.remove("rae", .recipe, item)
        await house.refresh(Self.all, rounds: 2)
        await house.advance(60)
        try await put(house, "pad", item, "pancakes again", photo: .keep)
        await house.refresh(Self.all, rounds: 3)
        for label in Self.all { #expect(await house.texts(label, .recipe) == ["pancakes again"], "\(label)") }
    }

    /// Two edits on two devices are not a removal: the later one still wins.
    @Test func twoEditsStillGoByTheirStamps() async throws {
        let house = try await Self.house()
        let item = HouseholdItemID.random()
        try await put(house, "rae", item, "pancakes", photo: .none)
        await house.refresh(Self.all, rounds: 2)
        await house.advance(60)
        try await put(house, "pad", item, "from the iPad", photo: .keep)
        await house.advance(60)
        try await put(house, "rae", item, "from the phone", photo: .keep)
        await house.refresh(["rae", "pad"], rounds: 2)
        await house.refresh(Self.all, rounds: 2)
        for label in Self.all { #expect(await house.texts(label, .recipe) == ["from the phone"], "\(label)") }
    }
}
