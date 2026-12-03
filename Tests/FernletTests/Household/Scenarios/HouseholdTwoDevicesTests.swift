import Foundation
import Testing
@testable import FernletHousehold

/// Plan section 4, "Who signs" and "The key": a member has devices, a second phone uses no seat and
/// writes to the same shelf, two phones that collide on a save merge, and taking one phone out
/// leaves the person in.
@Suite struct HouseholdTwoDevicesTests {
    static let nine = eightPhones + ["b2"]

    /// A household of eight where b has a second phone, hosted by b's first, all settled.
    private func houseWhereBHasTwoPhones() async throws -> SimHouse {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let b = await house.phone("b")
        try await house.join("b2", host: "b", as: b.member)
        await house.refresh(Self.nine, rounds: 4)
        return house
    }

    @Test func aSecondPhoneWritesToTheSameShelfAndUsesNoSeat() async throws {
        let house = try await houseWhereBHasTwoPhones()
        let b = await house.phone("b")
        let b2 = await house.phone("b2")
        #expect(b2.member == b.member)
        #expect(b2.identity.keys.signing != b.identity.keys.signing)
        for label in Self.nine {
            let view = await house.phone(label).replica.roster.view
            #expect(view.currentMembers.count == 8, "\(label) counts \(view.currentMembers.count) people")
            #expect(view.currentDevices(of: b.member).count == 2)
        }
        #expect(await b2.replica.status == .active)

        let bread = HouseholdItemID.random()
        let buns = HouseholdItemID.random()
        let line = HouseholdItemID.random()
        try await house.put("b", .recipe, bread, "bread, from the first phone")
        try await house.put("b2", .recipe, buns, "buns, from the second phone")
        try await house.putJoint("b2", .grocery, line, "yeast")
        await house.refresh(Self.nine, rounds: 3)
        await expectSame(house, Self.nine)
        let onShelf = await house.cloud.recordNames(on: b.member.bytes)
        #expect(onShelf.contains(await house.name(.recipe, bread, by: b.member, asSeenBy: "a")))
        #expect(onShelf.contains(await house.name(.recipe, buns, by: b.member, asSeenBy: "a")))
        #expect(onShelf.contains(await house.name(.grocery, line, asSeenBy: "a")))
        for label in Self.nine {
            let rows = await house.phone(label).replica.visibleRows(of: .recipe)
            #expect(rows.count == 2)
            #expect(rows.allSatisfy { $0.row.author == b.member })
        }

        // Either phone may change what the other wrote: it is one person's recipe.
        await house.advance(60)
        try await house.put("b2", .recipe, bread, "bread, changed on the second phone")
        await house.advance(60)
        try await house.put("b", .recipe, buns, "buns, changed on the first phone")
        await house.refresh(Self.nine, rounds: 3)
        await expectSame(house, Self.nine)
        for label in ["a", "b", "b2", "h"] {
            #expect(await house.text(label, .recipe, bread, by: b.member) == "bread, changed on the second phone")
            #expect(await house.text(label, .recipe, buns, by: b.member) == "buns, changed on the first phone")
        }
    }

    /// The person's two phones save the same record without having seen each other's copy.
    @Test(arguments: [true, false])
    func aCollisionBetweenAPersonsTwoPhonesIsMergedNotLost(theLateSaverIsNewer: Bool) async throws {
        let house = try await houseWhereBHasTwoPhones()
        let b = await house.phone("b")
        let line = HouseholdItemID.random()
        let recipe = HouseholdItemID.random()
        let other = HouseholdItemID.random()
        if theLateSaverIsNewer {
            try await house.putJoint("b", .grocery, line, "from the first phone")
            try await house.put("b", .recipe, recipe, "recipe from the first phone")
            await house.advance(60)
            try await house.putJoint("b2", .grocery, line, "from the second phone")
            try await house.put("b2", .recipe, recipe, "recipe from the second phone")
        } else {
            try await house.putJoint("b2", .grocery, line, "from the second phone")
            try await house.put("b2", .recipe, recipe, "recipe from the second phone")
            await house.advance(60)
            try await house.putJoint("b", .grocery, line, "from the first phone")
            try await house.put("b", .recipe, recipe, "recipe from the first phone")
        }
        try await house.put("b2", .recipe, other, "something only the second phone wrote")
        // The first phone saves. The second reads the shelf as it was before that, then saves.
        await house.refresh(["b"])
        await house.cloud.setStaleOwnReads("b2", true)
        await house.refresh(["b2"])
        await house.cloud.setStaleOwnReads("b2", false)

        // Whatever the second phone did, the first phone's copy was not silently overwritten.
        let lineName = await house.name(.grocery, line, asSeenBy: "a")
        let onShelf = await house.openRecord(named: lineName, on: b.member, reader: "a")
        let rowOnShelf = try HouseholdLastingRow.decode(try #require(onShelf))
        #expect(String(decoding: rowOnShelf.body, as: UTF8.self) == "from the first phone")

        await house.refresh(Self.nine, rounds: 4)
        await expectSame(house, Self.nine)
        let winner = theLateSaverIsNewer ? "second" : "first"
        for label in Self.nine {
            #expect(await house.text(label, .grocery, line) == "from the \(winner) phone", "\(label)")
            #expect(await house.text(label, .recipe, recipe, by: b.member) == "recipe from the \(winner) phone", "\(label)")
            #expect(await house.text(label, .recipe, other, by: b.member) == "something only the second phone wrote", "\(label)")
        }
    }

    @Test func takingOnePhoneOutLeavesThePersonIn() async throws {
        let house = try await houseWhereBHasTwoPhones()
        let b = await house.phone("b")
        let b2 = await house.phone("b2")
        let buns = HouseholdItemID.random()
        try await house.put("b2", .recipe, buns, "buns, from the second phone")
        await house.refresh(Self.nine, rounds: 2)
        let secondPhonesKeys = await b2.replica.ring.keys

        try await house.takeOutDevice("b2", signedBy: "b")
        await house.refresh(Self.nine, rounds: 4)
        for label in eightPhones {
            let view = await house.phone(label).replica.roster.view
            #expect(view.currentMembers.count == 8, "\(label) counts \(view.currentMembers.count) people")
            #expect(view.isCurrent(b.member), "\(label) has the person out")
            #expect(view.currentDevices(of: b.member).map(\.signing) == [b.identity.keys.signing])
            #expect(!view.isCurrent(device: b2.identity.keys.signing))
            // What the phone wrote while it was in stays.
            #expect(await house.text(label, .recipe, buns, by: b.member) == "buns, from the second phone")
        }
        #expect(await b2.replica.status.isTakenOut)
        #expect(await b.replica.status == .active)
        await #expect(throws: HouseholdEditError.notIn) { try await house.put("b2", .recipe, buns, "after") }

        // Removing a device changes the key, and the person's other phone carries on.
        var writing = Set<HouseholdKeyID>()
        for label in eightPhones {
            if let key = await house.phone(label).replica.writeKey { writing.insert(key.certificate.id) }
        }
        #expect(writing.count == 1)
        #expect(writing.allSatisfy { secondPhonesKeys[$0] == nil }, "the phone that was taken out holds the write key")
        await house.advance(60)
        try await house.put("b", .recipe, buns, "buns, changed after the other phone went")
        await house.refresh(eightPhones, rounds: 3)
        await expectSame(house, eightPhones)
        #expect(await house.text("g", .recipe, buns, by: b.member) == "buns, changed after the other phone went")
    }

    @Test func aSecondPhoneCountsOnlyWhenThePersonsOwnPhoneHostsIt() async throws {
        // Plan section 4: a person's second device is "added in person by any of that person's
        // devices". Another member cannot give somebody a second phone.
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let b = await house.phone("b")
        let c = await house.phone("c")
        await #expect(throws: HouseholdEditError.notAllowed) { try await house.join("x", host: "c", as: b.member) }

        // A modified app on c's phone signs the statement anyway, with the intruding phone's consent.
        let intruder = TestHouseholdIdentity()
        let replica = await c.replica
        let at = await house.now
        let stamp = try await c.session.edit { $0.clock.tick(now: at) }
        let request = HouseholdAddRequest(household: replica.household, host: c.identity.keys.signing, member: b.member,
                                          keys: intruder.keys, access: nil, stamp: stamp, after: [])
        let consent = try await intruder.consent(to: request)
        let draft = try HouseholdStatement.draft(body: HouseholdStatementBody.added(request, consent: consent),
                                                 household: replica.household, author: c.member,
                                                 device: c.identity.keys.signing, stamp: stamp)
        let statement = try await c.identity.sign(draft)
        try await c.session.edit { try $0.commit(statement) }
        await house.refresh(eightPhones, rounds: 3)
        for label in eightPhones {
            let view = await house.phone(label).replica.roster.view
            #expect(view.currentDevices(of: b.member).map(\.signing) == [b.identity.keys.signing], "\(label) counts a phone b never added")
            #expect(!view.isCurrent(device: intruder.keys.signing))
            #expect(view.currentMembers.count == 8)
        }
        await expectSame(house, eightPhones)
        // And a row that phone signs as b is nobody's.
        let key = try #require(replica.writeKey)
        let header = HouseholdRowHeader(household: replica.household, kind: HouseholdRowKind(.recipe), item: .random(),
                                        stamp: handStamp(await house.now, plus: 5))
        let forged = try await intruder.sign(HouseholdAuthoredDraft(header: header, author: b.member, device: intruder.keys.signing,
                                                                    body: Data("not b's recipe".utf8)))
        try await house.plant(forged.bytes, named: replica.namer.name(for: .authored(forged)), on: c.member, key: key,
                              household: replica.household)
        await house.advance(60)
        await house.refresh(eightPhones, rounds: 2)
        for label in eightPhones {
            #expect(await house.texts(label, .recipe).isEmpty, "\(label) shows a recipe signed by a phone b never added")
        }
    }

    @Test func aLostPhoneIsReplacedByTakingItOutAndAddingTheNewOneFromAnyHost() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let b = await house.phone("b")
        let bread = HouseholdItemID.random()
        try await house.put("b", .recipe, bread, "bread")
        await house.refresh(eightPhones, rounds: 2)
        // b's phone is lost. Someone takes it out; then anyone adds b's new phone, same member id.
        let others = eightPhones.filter { $0 != "b" }
        try await house.phone("f").session.takeOut(b.member, now: await house.now)
        await house.refresh(others, rounds: 3)
        #expect(await house.members("a").count == 7)
        await house.advance(days: 2)
        let new = try await house.join("b-new", host: "g", as: b.member)
        let everyone = others + ["b-new"]
        await house.refresh(everyone, rounds: 4)
        await expectSame(house, everyone)
        for label in everyone {
            let view = await house.phone(label).replica.roster.view
            #expect(view.currentMembers.count == 8)
            #expect(view.currentDevices(of: b.member).map(\.signing) == [new.identity.keys.signing])
        }
        // Same member, same tag: the old recipe is theirs to change.
        await house.advance(60)
        try await house.put("b-new", .recipe, bread, "bread, from the new phone")
        await house.refresh(everyone, rounds: 3)
        #expect(await house.text("a", .recipe, bread, by: b.member) == "bread, from the new phone")
        #expect(await house.phone("a").replica.visibleRows(of: .recipe).allSatisfy { !$0.authorHasLeft })
    }
}
