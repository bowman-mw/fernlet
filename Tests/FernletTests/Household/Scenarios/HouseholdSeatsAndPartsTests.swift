import Foundation
import Testing
@testable import FernletHousehold

/// Plan sections 2 and 4 (eight members, three phones each, checked on the host) and section 7, "The
/// per-phone switches".
@Suite struct HouseholdSeatsAndPartsTests {
    // MARK: - Seats

    @Test func aNinthPersonIsRefusedOnTheHost() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        for host in ["a", "d", "h"] {
            await #expect(throws: HouseholdEditError.householdFull) { try await house.join("i", host: host) }
        }
        await house.refresh(eightPhones, rounds: 2)
        #expect(await house.members("a").count == 8)
        // A seat frees when someone leaves, and not before.
        try await house.leave("c")
        await house.refresh(["a", "b", "d", "e", "f", "g", "h"], rounds: 3)
        try await house.join("i", host: "d")
        await house.refresh(["a", "b", "d", "e", "f", "g", "h", "i"], rounds: 3)
        #expect(await house.members("i").count == 8)
        await #expect(throws: HouseholdEditError.householdFull) { try await house.join("j", host: "i") }
    }

    @Test func aFourthPhoneOfOnePersonIsRefusedAndAddingAPhoneUsesNoSeat() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let b = await house.phone("b")
        // The household is full, and b still adds a second and a third phone.
        try await house.join("b2", host: "b", as: b.member)
        try await house.join("b3", host: "b", as: b.member)
        await #expect(throws: HouseholdEditError.tooManyDevices) { try await house.join("b4", host: "b", as: b.member) }
        let everyone = eightPhones + ["b2", "b3"]
        await house.refresh(everyone, rounds: 4)
        await expectSame(house, everyone)
        for label in everyone {
            let view = await house.phone(label).replica.roster.view
            #expect(view.currentMembers.count == 8)
            #expect(view.currentDevices(of: b.member).count == 3)
            #expect(view.currentDevices.count == 10)
        }
        // Every phone that has caught up refuses a fourth too.
        await #expect(throws: HouseholdEditError.tooManyDevices) { try await house.join("b4", host: "b3", as: b.member) }
        // The same phone cannot be added twice.
        let replica = await b.replica
        let at = await house.now
        let b3 = await house.phone("b3")
        await #expect(throws: HouseholdEditError.self) {
            try await b.session.edit { _ = try $0.makeAddRequest(member: replica.me, keys: b3.identity.keys, access: nil, now: at) }
        }
    }

    @Test func twoHostsAddingAtOnceMayMakeNineAndNobodyIsPutOut() async throws {
        // Plan section 4: "Two hosts adding at the same second may make nine; nobody is put out, and
        // no one can be added until it is below eight."
        let seven = ["a", "b", "c", "d", "e", "f", "g"]
        let house = SimHouse()
        try await house.foundHousehold(seven)
        try await house.join("x", host: "a")
        try await house.join("y", host: "g")
        let nine = seven + ["x", "y"]
        await house.refresh(nine, rounds: 4)
        await expectSame(house, nine)
        for label in nine {
            #expect(await house.members(label).count == 9, "\(label): somebody was put out")
            #expect(await house.phone(label).replica.status == .active)
        }
        try await house.put("x", .recipe, .random(), "x's recipe")
        try await house.put("y", .recipe, .random(), "y's recipe")
        await house.refresh(nine, rounds: 3)
        #expect(await house.texts("c", .recipe) == ["x's recipe", "y's recipe"])

        await #expect(throws: HouseholdEditError.householdFull) { try await house.join("z", host: "b") }
        try await house.leave("c")
        let eight = nine.filter { $0 != "c" }
        await house.refresh(eight, rounds: 3)
        #expect(await house.members("a").count == 8)
        await #expect(throws: HouseholdEditError.householdFull) { try await house.join("z", host: "b") }
        try await house.leave("d")
        let left = eight.filter { $0 != "d" }
        await house.refresh(left, rounds: 3)
        try await house.join("z", host: "b")
        await house.refresh(left + ["z"], rounds: 3)
        #expect(await house.members("z").count == 8)
    }

    // MARK: - A part switched off on one phone

    struct PartScene {
        let house: SimHouse
        let h: SimPhone
        let hOld: HouseholdItemID
        let hNew: HouseholdItemID
        let photo: Data
        let photoDigest: Data
        let before: [String: Data]
    }

    /// Eight people. h has a recipe on its shelf, then switches recipes off on its phone; while they
    /// are off, the others add and change recipes (one with a photo) and h writes one too.
    private func houseWhereHSwitchedRecipesOff() async throws -> PartScene {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let h = await house.phone("h")
        let hOld = HouseholdItemID.random()
        let bread = HouseholdItemID.random()
        try await house.put("h", .recipe, hOld, "h's hash, put in before the switch")
        try await house.put("b", .recipe, bread, "b's bread")
        try await house.putJoint("a", .grocery, .random(), "leeks")
        await house.refresh(eightPhones, rounds: 3)
        let before = await house.shown("a")

        try await h.session.edit { $0.setPart(.recipes, on: false) }
        await house.advance(60)
        try await house.put("b", .recipe, bread, "b's bread, changed while h had recipes off")
        let photo = Data((0 ..< 9_000).map { UInt8(truncatingIfNeeded: $0 &* 13) })
        try await house.put("c", .recipe, .random(), "c's curry, with a photo", photo: photo)
        try await house.putJoint("d", .grocery, .random(), "rice")
        let hNew = HouseholdItemID.random()
        try await house.put("h", .recipe, hNew, "h's stew, written while recipes were off")
        await house.refresh(eightPhones, rounds: 3)
        let digest = HouseholdSealer.photoDigest(photo)
        return PartScene(house: house, h: h, hOld: hOld, hNew: hNew, photo: photo, photoDigest: digest, before: before)
    }

    @Test func aPartSwitchedOffIsNotShownTakenKeptOrPublishedThere() async throws {
        let scene = try await houseWhereHSwitchedRecipesOff()
        let house = scene.house
        let h = scene.h
        let others = eightPhones.filter { $0 != "h" }
        let replica = await h.replica
        // Not shown, and not taken: the rows that came while it was off were dropped unstored.
        #expect(replica.visibleRows(of: .recipe).isEmpty)
        #expect(!replica.rows.values.contains { String(decoding: $0.body, as: UTF8.self).contains("while h had recipes off") })
        #expect(!replica.rows.values.contains { String(decoding: $0.body, as: UTF8.self).contains("c's curry") })
        #expect(await h.session.photo(digest: scene.photoDigest) == nil, "a photo of a part that is off was kept")
        // Everything else carries on for h.
        #expect(await house.texts("h", .grocery) == ["leeks", "rice"])
        #expect(replica.status == .active)
        #expect(await house.members("h").count == 8)

        // Not published: what h wrote while it was off stays on the phone.
        let newName = await house.name(.recipe, scene.hNew, by: h.member, asSeenBy: "a")
        #expect(await house.cloud.shelvesHolding(newName).isEmpty)
        // What was already put in stays with the others, and on h's own shelf, untouched.
        let oldName = await house.name(.recipe, scene.hOld, by: h.member, asSeenBy: "a")
        #expect(await house.cloud.record(named: oldName, on: h.member.bytes) != nil, "h took its own recipe off its shelf")
        await expectSame(house, others)
        for label in others {
            #expect(await house.text(label, .recipe, scene.hOld, by: h.member) == "h's hash, put in before the switch",
                    "\(label): a part switched off on h read as a removal")
            #expect(await house.texts(label, .recipe).count == 3)
        }
    }

    @Test func aPhoneWithAPartOffDoesNotKeepRowsOfThatPart() async throws {
        // "A keeper whose part is off is covered by the 14-day rule."
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let h = await house.phone("h")
        let c = await house.phone("c")
        let others = ["a", "b", "d", "e", "f", "g", "h"]
        try await h.session.edit { $0.setPart(.recipes, on: false) }
        // c writes recipes until one would be h's to keep once c is gone.
        var names: [String] = []
        for index in 0 ..< 40 {
            let item = HouseholdItemID.random()
            try await house.put("c", .recipe, item, "c's recipe \(index)")
            names.append(await house.name(.recipe, item, by: c.member, asSeenBy: "a"))
        }
        await house.refresh(eightPhones, rounds: 2)
        try await house.leave("c")
        await house.refresh(others, rounds: 3)
        await house.cloud.deleteShelf(c.member.bytes)
        await house.refresh(others, rounds: 3)
        let a = await house.phone("a").replica
        let forH = names.filter { a.keeper(of: $0) == h.member }
        try #require(!forH.isEmpty, "none of forty rows fell to h: try again")
        for name in forH {
            #expect(await house.cloud.record(named: name, on: h.member.bytes) == nil, "h kept a row of a part it has off")
        }
        // Nothing is lost: the others still show them, and two weeks on somebody else carries them.
        #expect(await house.texts("a", .recipe).count == 40)
        for _ in 0 ..< 15 {
            await house.advance(days: 1)
            await house.refresh(others)
        }
        for name in forH {
            let holders = await house.cloud.shelvesHolding(name)
            #expect(!holders.isEmpty && !holders.contains(h.member.bytes), "a row whose keeper has the part off is on no shelf after 14 days")
        }
    }

    @Test func switchingAPartBackOnReadsEveryShelfFromTheStartAndCatchesUp() async throws {
        let scene = try await houseWhereHSwitchedRecipesOff()
        let house = scene.house
        let h = scene.h
        #expect(await h.replica.needsEverything == false)
        try await h.session.edit { $0.setPart(.recipes, on: true) }
        #expect(await h.replica.needsEverything, "switching a part back on does not ask every shelf for everything")
        await house.refresh(eightPhones, rounds: 4)
        #expect(await h.replica.needsEverything == false)
        await expectSame(house, eightPhones)
        #expect(await house.texts("h", .recipe) == [
            "b's bread, changed while h had recipes off", "c's curry, with a photo",
            "h's hash, put in before the switch", "h's stew, written while recipes were off",
        ])
        // What h wrote while it was off goes up now, and the photo it skipped comes down.
        #expect(await house.text("a", .recipe, scene.hNew, by: h.member) == "h's stew, written while recipes were off")
        #expect(await h.session.photo(digest: scene.photoDigest) == scene.photo)
        // The other parts were never touched by any of it.
        #expect(await house.texts("h", .grocery) == ["leeks", "rice"])
    }

    @Test func aPartOffOnOnePhoneOfAPersonLeavesTheirOtherPhonesRecipesOnTheShelf() async throws {
        // The switch is per phone. b's second phone has recipes off; b's first phone publishes
        // recipes to the shelf they share, and the second phone must leave those records alone.
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let b = await house.phone("b")
        let b2 = try await house.join("b2", host: "b", as: b.member)
        let everyone = eightPhones + ["b2"]
        await house.refresh(everyone, rounds: 3)
        try await b2.session.edit { $0.setPart(.recipes, on: false) }
        let bread = HouseholdItemID.random()
        try await house.put("b", .recipe, bread, "b's bread")
        for _ in 0 ..< 3 {
            await house.advance(60)
            await house.refresh(everyone, rounds: 2)
        }
        let name = await house.name(.recipe, bread, by: b.member, asSeenBy: "a")
        #expect(await house.cloud.record(named: name, on: b.member.bytes) != nil, "the phone with recipes off took the record off the shared shelf")
        #expect(await house.text("a", .recipe, bread, by: b.member) == "b's bread")
        #expect(await house.texts("b2", .recipe).isEmpty)
    }
}
