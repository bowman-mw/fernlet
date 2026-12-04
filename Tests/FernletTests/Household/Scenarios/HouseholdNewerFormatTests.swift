import Foundation
import Testing
@testable import FernletHousehold

/// Plan section 7, "Older builds and formats": a household build that meets a newer row keeps and
/// passes on the bytes, shows "Update Fernlet to see this" when `minReader` is above it, and ignores
/// kinds it does not know. A row whose layout it does not know is no row at all.
@Suite struct HouseholdNewerFormatTests {
    /// A recipe by b that only a newer Fernlet may show, signed by b's phone and taken in by it as if
    /// b's phone ran the newer build.
    private func writeNewerRecipe(_ house: SimHouse, item: HouseholdItemID, text: String) async throws -> HouseholdAuthoredRow {
        let b = await house.phone("b")
        let at = await house.now(for: "b")
        let stamp = try await b.session.edit { $0.clock.tick(now: at) }
        let household = await b.replica.household
        let header = HouseholdRowHeader(format: HouseholdFormat.body + 1, minReader: HouseholdFormat.reader + 1,
                                        household: household, kind: HouseholdRowKind(.recipe), item: item, stamp: stamp)
        let row = try await b.identity.sign(HouseholdAuthoredDraft(header: header, author: b.member,
                                                                   device: b.identity.keys.signing, body: Data(text.utf8)))
        try await b.session.edit { try $0.commit(row) }
        return row
    }

    @Test func aRowThatNeedsANewerReaderIsKeptMergedCountedAndNotShownAsReadable() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let b = await house.phone("b")
        let old = HouseholdItemID.random()
        let new = HouseholdItemID.random()
        try await house.put("b", .recipe, old, "a recipe this build can read")
        await house.refresh(eightPhones, rounds: 2)
        await house.advance(60)

        // One row replaces a readable recipe with a newer format; one is new altogether.
        let replaced = try await writeNewerRecipe(house, item: old, text: "the same recipe in a format from next year")
        let added = try await writeNewerRecipe(house, item: new, text: "a recipe in a format from next year")
        await house.refresh(eightPhones, rounds: 3)
        await expectSame(house, eightPhones)
        let namer = await house.phone("a").replica.namer
        for label in eightPhones {
            let replica = await house.phone(label).replica
            // Kept, exactly; the newer stamp won over the readable row.
            #expect(replica.rows[namer.name(for: .authored(replaced))]?.bytes == replaced.bytes, "\(label)")
            #expect(replica.rows[namer.name(for: .authored(added))]?.bytes == added.bytes, "\(label)")
            // Counted, and never offered as something this build can read.
            #expect(replica.unreadableRowCount == 2, "\(label) counts \(replica.unreadableRowCount)")
            let recipes = replica.visibleRows(of: .recipe)
            #expect(recipes.filter { $0.isReadable }.isEmpty, "\(label) offers a newer row's body as readable")
            #expect(recipes.count == 2 && recipes.allSatisfy { $0.row.author == b.member })
        }

        // An older, readable edit that arrives late does not push the newer row out.
        let household = await b.replica.household
        let key = try #require(await house.phone("a").replica.writeKey)
        let staleHeader = HouseholdRowHeader(household: household, kind: HouseholdRowKind(.recipe), item: old,
                                             stamp: handStamp(await house.now, plus: -30))
        let stale = try await b.identity.sign(HouseholdAuthoredDraft(header: staleHeader, author: b.member,
                                                                     device: b.identity.keys.signing, body: Data("late and older".utf8)))
        let h = await house.phone("h")
        try await house.plant(stale.bytes, named: namer.name(for: .authored(stale)), on: h.member, key: key, household: household)
        await house.refresh(eightPhones, rounds: 2)
        for label in eightPhones {
            #expect(await house.phone(label).replica.rows[namer.name(for: .authored(replaced))]?.bytes == replaced.bytes, "\(label)")
        }

        // This build may not write its own older form over it, not even its author's phone: that
        // would drop whatever the newer Fernlet added. Removing one's own item is still allowed.
        await house.advance(60)
        await #expect(throws: HouseholdEditError.newerFormat) {
            try await house.put("b", .recipe, old, "written over by an older build")
        }
        #expect(!(await b.replica.mayChange(rowNamed: namer.name(for: .authored(replaced)))))
        try await house.remove("b", .recipe, old)
        await house.refresh(eightPhones, rounds: 3)
        for label in eightPhones {
            let replica = await house.phone(label).replica
            #expect(replica.unreadableRowCount == 1)
            #expect(await house.text(label, .recipe, old, by: b.member) == nil)
        }
    }

    @Test func aRowOfAnUnknownKindIsKeptMergedAndNeverShown() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        try await house.put("b", .recipe, .random(), "something to show")
        await house.refresh(eightPhones, rounds: 2)
        let before = await HouseSnapshot(house, eightPhones)
        let a = await house.phone("a").replica
        let key = try #require(a.writeKey)
        let b = await house.phone("b")
        let c = await house.phone("c")
        let d = await house.phone("d")

        // A joint row of a kind from a later step, as b's newer second phone would write it.
        let tubKind = try #require(HouseholdRowKind(token: "fridge-tub"))
        let tub = HouseholdItemID.random()
        let tubName = a.namer.name(kind: tubKind, author: nil, item: tub)
        func tubRow(_ text: String, plus seconds: Double) async throws -> HouseholdJointRow {
            try HouseholdJointRow(header: HouseholdRowHeader(household: a.household, kind: tubKind, item: tub,
                                                             stamp: handStamp(await house.now, plus: seconds)),
                                  body: Data(text.utf8))
        }
        let first = try await tubRow("tub, first", plus: 10)
        try await house.plant(first.bytes, named: tubName, on: b.member, key: key, household: a.household)
        // An authored row of an unknown kind, signed by b.
        let dishKind = try #require(HouseholdRowKind(token: "table-dish-2"))
        let dishHeader = HouseholdRowHeader(household: a.household, kind: dishKind, item: .random(), stamp: handStamp(await house.now, plus: 11))
        let dish = try await b.identity.sign(HouseholdAuthoredDraft(header: dishHeader, author: b.member,
                                                                    device: b.identity.keys.signing, body: Data("dish".utf8)))
        let dishName = a.namer.name(for: .authored(dish))
        try await house.plant(dish.bytes, named: dishName, on: b.member, key: key, household: a.household)
        await house.advance(60)
        await house.refresh(eightPhones, rounds: 3)

        for label in eightPhones {
            let replica = await house.phone(label).replica
            #expect(replica.rows[tubName]?.bytes == first.bytes, "\(label) did not keep the unknown joint row")
            #expect(replica.rows[dishName]?.bytes == dish.bytes, "\(label) did not keep the unknown authored row")
            #expect(replica.unreadableRowCount == 0)
        }
        // Nothing any screen asks for has changed.
        let after = await HouseSnapshot(house, eightPhones)
        #expect(after.differences(from: before).isEmpty)

        // Merged by stamp: a newer copy on another shelf wins everywhere, an older one changes nothing.
        let newer = try await tubRow("tub, newer", plus: 20)
        let older = try await tubRow("tub, older", plus: -20)
        try await house.plant(newer.bytes, named: tubName, on: c.member, key: key, household: a.household)
        try await house.plant(older.bytes, named: tubName, on: d.member, key: key, household: a.household)
        await house.advance(60)
        await house.refresh(eightPhones, rounds: 3)
        for label in eightPhones {
            #expect(await house.phone(label).replica.rows[tubName]?.bytes == newer.bytes, "\(label) did not merge by stamp")
        }
        // And the phones whose shelves carry it leave those records in place: an older build does not
        // tidy away what it cannot read.
        #expect(await house.cloud.record(named: dishName, on: b.member.bytes) != nil)
        #expect(await house.cloud.record(named: tubName, on: c.member.bytes) != nil)
    }

    @Test func aKeeperPassesOnNewerRowsExactly() async throws {
        // Seven people, so there is a seat for the newcomer at the end.
        let seven = ["a", "b", "c", "d", "e", "f", "g"]
        let house = SimHouse()
        try await house.foundHousehold(seven)
        let b = await house.phone("b")
        let a = await house.phone("a").replica
        let others = seven.filter { $0 != "b" }
        // Rows whose keeper is not b itself: b's shelf is about to go.
        let newerItem = await house.item(.recipe, by: b.member, notKeptBy: b.member, asSeenBy: "a")
        let newer = try await writeNewerRecipe(house, item: newerItem, text: "a recipe in a format from next year")
        let dishKind = try #require(HouseholdRowKind(token: "table-dish-2"))
        var dishItem = HouseholdItemID.random()
        for _ in 0 ..< 256 where a.keeper(of: a.namer.name(kind: dishKind, author: b.member, item: dishItem)) == b.member {
            dishItem = .random()
        }
        let at = await house.now
        let stamp = try await b.session.edit { $0.clock.tick(now: at) }
        let dish = try await b.identity.sign(HouseholdAuthoredDraft(
            header: HouseholdRowHeader(household: a.household, kind: dishKind, item: dishItem, stamp: stamp),
            author: b.member, device: b.identity.keys.signing, body: Data("dish".utf8)))
        try await b.session.edit { try $0.commit(dish) }
        await house.refresh(seven, rounds: 3)

        // b's shelf is deleted and b's phone is never opened again.
        await house.cloud.deleteShelf(b.member.bytes)
        await house.refresh(others, rounds: 4)
        for row in [newer, dish] {
            let name = a.namer.name(for: .authored(row))
            let keeper = try #require(a.keeper(of: name))
            let kept = await house.openRecord(named: name, on: keeper, reader: "a")
            #expect(kept == row.bytes, "the keeper's copy of a row it cannot read is not the author's bytes")
            if let kept { #expect((try? HouseholdLastingRow.decode(kept)) != nil, "the kept copy no longer verifies") }
        }
        // A phone that joins later and reads only shelves gets both, still exact.
        let identity = await house.newcomerIdentity(asSeenBy: "a", notKeeping: [a.namer.name(for: .authored(newer)),
                                                                                  a.namer.name(for: .authored(dish))])
        try await house.join("n", host: "a", handingOver: .rosterOnly, identity: identity)
        await house.refresh(others + ["n"], rounds: 4)
        let newcomer = await house.phone("n").replica
        #expect(newcomer.rows[a.namer.name(for: .authored(newer))]?.bytes == newer.bytes)
        #expect(newcomer.rows[a.namer.name(for: .authored(dish))]?.bytes == dish.bytes)
        #expect(newcomer.unreadableRowCount == 1)
    }

    @Test func aRowWhoseLayoutIsUnknownIsRefused() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let line = HouseholdItemID.random()
        try await house.putJoint("a", .grocery, line, "leeks")
        await house.refresh(eightPhones, rounds: 2)
        let before = await HouseSnapshot(house, eightPhones)
        let a = await house.phone("a").replica
        let key = try #require(a.writeKey)
        let h = await house.phone("h")

        // The same line, later, with layout byte 2; and a line nobody has, the same way.
        let fresh = HouseholdItemID.random()
        for item in [line, fresh] {
            let header = HouseholdRowHeader(household: a.household, kind: HouseholdRowKind(.grocery), item: item,
                                            stamp: handStamp(await house.now, plus: 30))
            var bytes = try HouseholdJointRow(header: header, body: Data("from a layout this build does not know".utf8)).bytes
            #expect(bytes[0] == HouseholdFormat.layout)
            bytes[0] = HouseholdFormat.layout + 1
            #expect(throws: HouseholdDecodingError.unknownLayout) { try HouseholdLastingRow.decode(bytes) }
            try await house.plant(bytes, named: a.namer.name(kind: HouseholdRowKind(.grocery), author: nil, item: item),
                                  on: h.member, key: key, household: a.household)
        }
        await house.advance(60)
        await house.refresh(eightPhones, rounds: 3)
        let after = await HouseSnapshot(house, eightPhones)
        #expect(after.differences(from: before).isEmpty)
        let freshName = a.namer.name(kind: HouseholdRowKind(.grocery), author: nil, item: fresh)
        for label in eightPhones {
            let replica = await house.phone(label).replica
            #expect(replica.rows[freshName] == nil, "\(label) stored a row of an unknown layout")
            #expect(replica.unreadableRowCount == 0)
        }
        #expect(await house.texts("h", .grocery) == ["leeks"])
    }
}
