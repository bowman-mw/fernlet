// HouseholdCheckLostPhoneTests.swift
// A phone that is out changes nothing the others hold. Three things follow from that rule and are
// pinned here:
//  18. A lost phone's last edit or removal, which only the person's own shelf holds, is not undone by
//      the phone that replaces it. The new phone takes it from the shelf, never writes an older copy
//      over it, and signs it again so the others take it too.
//  19. An old row of a person's present phone, shown again by another member, does not undo a newer
//      row that a former phone of theirs signed.
//  20. A row signed by a phone that is out, handed over in person and dated ahead, replaces nothing
//      when its time comes.

import CryptoKit
import FernletCrypto
import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdCheckLostPhoneTests {
    // MARK: - Helpers

    /// The row a shelf holds under a name, opened with a reader's keys.
    private func row(named name: String, onShelfOf owner: HouseholdMemberID, reader label: String,
                     in house: SimHouse) async -> HouseholdAuthoredRow? {
        guard let bytes = await house.openRecord(named: name, on: owner, reader: label),
              case .authored(let row)? = try? HouseholdLastingRow.decode(bytes) else { return nil }
        return row
    }

    /// The row a phone holds under a name.
    private func held(_ name: String, on label: String, in house: SimHouse) async -> HouseholdAuthoredRow? {
        guard case .authored(let row)? = await house.phone(label).replica.rows[name] else { return nil }
        return row
    }

    /// A recipe signed by a phone outside its session, as a modified app would.
    private func handRecipe(by phone: SimPhone, item: HouseholdItemID, text: String,
                            stamp: HouseholdStamp) async throws -> HouseholdAuthoredRow {
        let replica = await phone.replica
        let header = HouseholdRowHeader(household: replica.household, kind: HouseholdRowKind(.recipe), item: item, stamp: stamp)
        let draft = try HouseholdAuthoredDraft(header: header, author: phone.member, device: phone.identity.keys.signing,
                                               body: Data(text.utf8))
        return try await phone.identity.sign(draft)
    }

    /// What a phone would sign again if it refreshed now.
    private func resigns(_ label: String, in house: SimHouse) async -> [HouseholdAuthoredDraft] {
        var replica = await house.phone(label).replica
        return replica.draftResigns(now: await house.now(for: label))
    }

    // MARK: - 18. A lost phone's last word

    /// What the lost phone wrote last, on its own shelf, with nobody having read it.
    enum LastWord: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case edit, removal
        var testDescription: String { rawValue }
        /// What every phone should show for the recipe in the end.
        var shown: String? { self == .edit ? "bread v2" : nil }
        var state: HouseholdRowState { self == .edit ? .live : .removed }
    }

    @Test(arguments: LastWord.allCases)
    func aLostPhonesLastWordSurvivesItsReplacement(_ last: LastWord) async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b")
        let item = HouseholdItemID.random()
        try await house.put("b", .recipe, item, "bread v1")
        await house.refresh(["a", "b", "c"], rounds: 3)
        let name = await house.name(.recipe, item, by: b.member, asSeenBy: "a")
        await house.advance(3600)
        switch last {
        case .edit: try await house.put("b", .recipe, item, "bread v2")
        case .removal: try await house.remove("b", .recipe, item)
        }
        await house.refresh(["b"])                                  // on b's own shelf; nobody else reads it
        await house.advance(3600)                                   // b's phone is lost
        try await a.session.takeOut(phone: b.identity.keys.signing, now: await house.now)
        await house.advance(60)
        let b2 = try await house.join("b2", host: "a", as: b.member)
        #expect(await house.text("b2", .recipe, item, by: b.member) == "bread v1", "a handed over its older copy")

        // The new phone's first refresh does not get to read its own shelf. It holds only the older
        // copy, and must not put that on the shelf. Nor do a and c, who read the shelf, take a row
        // signed by a phone that is out.
        await house.cloud.setStaleOwnReads("b2", true)
        await house.refresh(["b2", "a", "c"])
        await house.cloud.setStaleOwnReads("b2", false)
        var onShelf = try #require(await row(named: name, onShelfOf: b.member, reader: "b2", in: house))
        #expect(onShelf.device == b.identity.keys.signing, "the shelf still holds what the lost phone wrote")
        #expect(onShelf.header.state == last.state)
        #expect(last == .removal || String(decoding: onShelf.body, as: UTF8.self) == "bread v2")
        for label in ["a", "c"] {
            #expect(await house.text(label, .recipe, item, by: b.member) == "bread v1", "\(label) keeps what it held for now")
        }

        // It reads its own shelf: the last word is taken, and signed again by the new phone.
        await house.refresh(["b2"])
        #expect(await house.text("b2", .recipe, item, by: b.member) == last.shown)
        #expect(await held(name, on: "b2", in: house)?.header.state == last.state)
        onShelf = try #require(await row(named: name, onShelfOf: b.member, reader: "b2", in: house))
        #expect(onShelf.device == b2.identity.keys.signing, "signed again by the phone that is in")
        #expect(onShelf.header.state == last.state)
        #expect(last == .removal || String(decoding: onShelf.body, as: UTF8.self) == "bread v2")
        #expect(await resigns("b2", in: house).isEmpty, "once is enough")

        for label in ["a", "c"] {
            await house.refresh([label])
            #expect(await house.text(label, .recipe, item, by: b.member) == last.shown, "\(label) at its next reading")
        }
        await house.refresh(["b2", "a", "c"], rounds: 3)
        await house.advance(days: 15)
        await house.refresh(["b2", "a", "c"], rounds: 3)
        for label in ["a", "b2", "c"] {
            #expect(await house.text(label, .recipe, item, by: b.member) == last.shown, "\(label)")
            let row = await held(name, on: label, in: house)
            #expect(row?.device == b2.identity.keys.signing, "\(label) holds the row the new phone signed")
            #expect(row?.header.state == last.state)
        }
        await expectSame(house, ["a", "b2", "c"])
        onShelf = try #require(await row(named: name, onShelfOf: b.member, reader: "b2", in: house))
        #expect(onShelf.header.state == last.state)
    }

    /// A person with two phones, of which the second is lost after an edit it made. Whether or not
    /// the first phone had read the edit before taking the second out, it ends up everywhere.
    @Test(arguments: [false, true])
    func theLastEditOfALostSecondPhoneSurvives(theFirstPhoneHadReadIt: Bool) async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let b = await house.phone("b")
        let item = HouseholdItemID.random()
        try await house.put("b", .recipe, item, "v1")
        await house.refresh(["a", "b", "c"], rounds: 3)
        let name = await house.name(.recipe, item, by: b.member, asSeenBy: "a")
        let second = try await house.join("b2", host: "b", as: b.member)
        await house.refresh(["a", "b", "c", "b2"], rounds: 3)
        await house.advance(3600)
        try await house.put("b2", .recipe, item, "v2 on the second phone")
        await house.refresh(["b2"])
        if theFirstPhoneHadReadIt { await house.refresh(["b", "a", "c"]) }
        await house.advance(60)
        try await b.session.takeOut(phone: second.identity.keys.signing, now: await house.now)

        await house.refresh(["b"])
        #expect(await house.text("b", .recipe, item, by: b.member) == "v2 on the second phone", "the person's own phone")
        let onShelf = try #require(await row(named: name, onShelfOf: b.member, reader: "b", in: house))
        #expect(onShelf.device == b.identity.keys.signing, "signed again by the phone that is in")
        #expect(String(decoding: onShelf.body, as: UTF8.self) == "v2 on the second phone")
        await house.refresh(["b", "a", "c"], rounds: 4)
        for label in ["a", "b", "c"] {
            #expect(await house.text(label, .recipe, item, by: b.member) == "v2 on the second phone", "\(label)")
            #expect(await held(name, on: label, in: house)?.device == b.identity.keys.signing)
        }
        await expectSame(house, ["a", "b", "c"])
    }

    // MARK: - 18, guard rails

    /// How a row under the person's name, signed by their former phone, reaches their new phone
    /// without being on their own shelf.
    enum Arrival: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case fromSomeoneElsesShelf, byHandOver
        var testDescription: String { rawValue }
    }

    @Test(arguments: Arrival.allCases)
    func aFormerPhonesRowThatIsNotOnThePersonsOwnShelfIsNeverSignedAgainNorPutThere(_ arrival: Arrival) async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b"), c = await house.phone("c")
        let key = try #require(await a.replica.writeKey)
        let item = HouseholdItemID.random()
        try await house.put("b", .recipe, item, "bread")
        await house.refresh(["a", "b", "c"], rounds: 3)
        await house.advance(3600)
        try await a.session.takeOut(phone: b.identity.keys.signing, now: await house.now)
        await house.advance(60)
        let b2 = try await house.join("b2", host: "a", as: b.member)
        await house.refresh(["b2", "a", "c"], rounds: 3)
        let name = await house.name(.recipe, item, by: b.member, asSeenBy: "a")
        #expect(await held(name, on: "b2", in: house)?.device == b2.identity.keys.signing, "what the shelf held was signed again")

        // The lost phone, in somebody's hands, signs a recipe under b's name. It never gets onto
        // b's shelf (only b's account writes that), but it reaches b's new phone another way.
        let ghostItem = HouseholdItemID.random()
        let ghost = try await handRecipe(by: b, item: ghostItem, text: "ghost", stamp: handStamp(await house.now, plus: -1))
        let ghostName = await house.name(.recipe, ghostItem, by: b.member, asSeenBy: "a")
        switch arrival {
        case .fromSomeoneElsesShelf:
            let household = await c.replica.household
            try await house.plant(ghost.bytes, named: ghostName, on: c.member, key: key, household: household)
        case .byHandOver:
            let now = await house.now
            _ = try await b2.session.edit { $0.take(handedOver: [ghost.bytes], now: now) }
        }

        for step in 0 ..< 6 {
            if step == 3 { await house.advance(days: 30) }
            await house.refresh(["b2"])
            #expect(!(await house.cloud.shelvesHolding(ghostName)).contains(b.member.bytes), "never on b's shelf (refresh \(step))")
            #expect(!(await resigns("b2", in: house)).contains { $0.header.item == ghostItem }, "never signed again (refresh \(step))")
        }
        let row = try #require(await held(ghostName, on: "b2", in: house), "the new phone does hold it, like any row under a new name")
        #expect(row.device == b.identity.keys.signing, "as the former phone signed it")
        #expect(await held(name, on: "b2", in: house)?.device == b2.identity.keys.signing)
    }

    @Test func nothingIsSignedAgainWhileThePersonHasNoFormerPhone() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let b = await house.phone("b")
        try await house.join("b2", host: "b", as: b.member)
        let everyone = ["a", "b", "c", "b2"]
        for label in everyone {
            try await house.put(label, .recipe, .random(), "recipe by \(label)")
        }
        await house.refresh(everyone, rounds: 3)
        for label in everyone {
            #expect(await resigns(label, in: house).isEmpty, "\(label), with every phone in")
        }
        // Somebody else's former phone is no reason either.
        try await house.leave("c")
        await house.refresh(["a", "b", "b2"], rounds: 3)
        for label in ["a", "b", "b2"] {
            #expect(await resigns(label, in: house).isEmpty, "\(label), after c left")
        }
        let writes = await house.totalWrites()
        await house.refresh(["a", "b", "b2"], rounds: 2)
        #expect(await house.totalWrites() == writes, "and nothing more is written")
    }

    @Test func atMostSixtyFourRowsAreSignedAgainInOneRefresh() async throws {
        #expect(HouseholdReplica.resignBatch == 64)
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        let a = await house.phone("a"), b = await house.phone("b")
        let count = HouseholdReplica.resignBatch + 6
        for index in 0 ..< count {
            try await house.put("b", .recipe, .random(), "recipe \(index)")
        }
        await house.refresh(["b"])
        await house.advance(3600)
        try await a.session.takeOut(phone: b.identity.keys.signing, now: await house.now)
        let b2 = try await house.join("b2", host: "a", as: b.member)

        func recipesOnTheShelf(signedBy phone: SimPhone) async -> Int {
            await house.rows(onShelfOf: b.member, reader: "b2").values.filter { row in
                guard case .authored(let authored) = row, row.header.kind.known == .recipe else { return false }
                return authored.device == phone.identity.keys.signing
            }.count
        }
        #expect(await recipesOnTheShelf(signedBy: b) == count)

        await house.refresh(["b2"])
        #expect(await house.texts("b2", .recipe).count == count, "the new phone has them all")
        #expect(await recipesOnTheShelf(signedBy: b2) == HouseholdReplica.resignBatch)
        #expect(await recipesOnTheShelf(signedBy: b) == 6)
        #expect(await resigns("b2", in: house).count == 6, "the rest wait for the next refresh")

        await house.refresh(["b2"])
        #expect(await recipesOnTheShelf(signedBy: b2) == count)
        #expect(await recipesOnTheShelf(signedBy: b) == 0)
        #expect(await resigns("b2", in: house).isEmpty)
        await house.refresh(["a", "b2"], rounds: 2)
        #expect(await house.texts("a", .recipe).count == count)
        await expectSame(house, ["a", "b2"])
    }

    // MARK: - 19. An old row of the present phone, shown again

    @Test func anOldRowOfThePresentPhoneShownAgainDoesNotUndoAFormerPhonesNewerRow() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b")
        let key = try #require(await a.replica.writeKey)
        let household = await a.replica.household
        let item = HouseholdItemID.random()
        try await house.put("b", .recipe, item, "v1")
        await house.refresh(["a", "b", "c"], rounds: 3)
        let name = await house.name(.recipe, item, by: b.member, asSeenBy: "a")
        let old = try #require(await a.replica.rows[name])          // signed by b's first phone, which stays in
        let second = try await house.join("b2", host: "b", as: b.member)
        await house.refresh(["a", "b", "c", "b2"], rounds: 3)
        await house.advance(3600)
        try await house.put("b2", .recipe, item, "v2 on the second phone")
        await house.refresh(["b2", "a", "b", "c"], rounds: 3)
        for label in ["a", "b", "c"] {
            #expect(await house.text(label, .recipe, item, by: b.member) == "v2 on the second phone")
        }
        await house.advance(60)
        try await b.session.takeOut(phone: second.identity.keys.signing, now: await house.now)

        // Before b's phone has refreshed, and so before it has signed anything again, a (with a
        // modified app) shows the old row on its own shelf.
        try await house.plant(old.bytes, named: name, on: a.member, key: key, household: household)
        for label in ["c", "b", "a", "c", "b", "a"] {
            await house.refresh([label])
            #expect(await house.text("b", .recipe, item, by: b.member) == "v2 on the second phone",
                    "the person's own phone, after \(label) refreshed")
        }
        #expect(await held(name, on: "b", in: house)?.device == b.identity.keys.signing, "b's phone has signed the newer row again")
        for label in ["a", "b", "c"] {
            #expect(await house.text(label, .recipe, item, by: b.member) == "v2 on the second phone", "\(label)")
        }

        // Shown again now that the present phone has signed the newer row: nobody shows the old one
        // at any moment.
        for round in 0 ..< 2 {
            try await house.plant(old.bytes, named: name, on: a.member, key: key, household: household)
            for label in ["c", "b", "a", "c", "b", "a"] {
                await house.refresh([label])
                for reader in ["a", "b", "c"] {
                    #expect(await house.text(reader, .recipe, item, by: b.member) == "v2 on the second phone",
                            "\(reader), after \(label) refreshed (round \(round))")
                }
            }
        }
        await expectSame(house, ["a", "b", "c"])
    }

    // MARK: - 20. Handed over by a phone that is out, dated ahead

    @Test func aRowByAPhoneThatIsOutHandedOverAndDatedAheadReplacesNothingWhenItsTimeComes() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b"), c = await house.phone("c")
        let item = HouseholdItemID.random()
        try await house.put("b", .recipe, item, "bread")
        await house.refresh(["a", "b", "c"], rounds: 3)
        let name = await house.name(.recipe, item, by: b.member, asSeenBy: "a")
        try await a.session.takeOut(b.member, now: await house.now)
        await house.refresh(["a", "c"], rounds: 3)
        #expect(!(await c.replica.roster.view.isCurrent(b.member)))

        let now = await house.now
        let plain = try await handRecipe(by: b, item: item, text: "poison", stamp: handStamp(now, plus: 0.1 * HouseholdCheckKit.day))
        let ahead = try await handRecipe(by: b, item: item, text: "poison, later", stamp: handStamp(now, plus: 2 * HouseholdCheckKit.day))
        // Dated within a day: turned away at once.
        var taken = try await c.session.edit { $0.take(handedOver: [plain.bytes], now: now) }
        #expect(taken == 0)
        #expect(await house.text("c", .recipe, item, by: b.member) == "bread")
        // Dated two days ahead: it waits for its time.
        taken = try await c.session.edit { $0.take(handedOver: [ahead.bytes], now: now) }
        #expect(taken == 0)
        #expect(await c.replica.handedAhead[name] != nil, "it waits")
        #expect(await house.text("c", .recipe, item, by: b.member) == "bread")

        await house.advance(days: 0.5)
        await house.refresh(["c"])
        #expect(await c.replica.handedAhead[name] != nil, "half a day on, it is still more than a day ahead")
        await house.advance(days: 2.5)
        await house.refresh(["c"])
        #expect(await c.replica.handedAhead.isEmpty, "its time came")
        #expect(await house.text("c", .recipe, item, by: b.member) == "bread", "and it replaced nothing")
        #expect(await held(name, on: "c", in: house)?.header.stamp != ahead.header.stamp)
        await house.refresh(["c", "a", "c", "a"])
        for label in ["a", "c"] {
            #expect(await house.text(label, .recipe, item, by: b.member) == "bread", "\(label)")
        }
        await expectSame(house, ["a", "c"])
        let household = await a.replica.household
        for label in ["a", "c"] {
            let owner = await house.phone(label).member
            let shown = await house.rows(onShelfOf: owner, reader: label)[name]
            #expect(shown == nil || shown?.header.household == household && shown?.body == Data("bread".utf8), "\(label)'s shelf")
        }
    }
}

/// A former phone is settled even when its shelf holds something that never opens.
@Suite struct HouseholdCheckLostPhoneSettlingTests {
    @Test(arguments: [false, true])
    func aRecordNoKeyOpensDoesNotKeepThePhoneAskingForEverything(planted: Bool) async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b")
        try await house.put("b", .recipe, .random(), "bread")
        await house.refresh(["a", "b", "c"], rounds: 3)
        if planted {
            // On b's shelf, sealed under a key the lost phone made and never handed on.
            let replica = await b.replica
            let now = await house.now
            let draft = HouseholdKeyDraft(number: 9, household: replica.household, makerMember: b.member,
                                          maker: b.identity.keys.signing, madeAt: handStamp(now, plus: 0),
                                          ended: replica.roster.view.endedDigest)
            let signature = try await b.identity.sign(draft.transcript, purpose: FernletCryptoPurpose.Signature.householdKeyCertificateV1)
            let key = try draft.signed(with: signature)
            let name = replica.namer.name(kind: HouseholdRowKind(.recipe), author: b.member, item: .random())
            try await house.plant(Data("x".utf8), named: name, on: b.member, key: key, household: replica.household)
        }
        try await a.session.takeOut(phone: b.identity.keys.signing, now: await house.now)
        await house.advance(60)
        try await house.join("b2", host: "a", as: b.member)
        await house.refresh(["b2", "a", "c"], rounds: 2)
        var replica = await house.phone("b2").replica
        // With nothing unopened it is settled at once; with a record that never opens, not yet.
        #expect(replica.settledFormerPhones.contains(b.identity.keys.signing) == !planted)
        // A whole reading was had: nothing more is asked for meanwhile.
        #expect(!replica.transportPlan(now: await house.now).needsEverything)
        await house.advance(days: 15)
        await house.refresh(["b2", "a", "c"], rounds: 2)
        replica = await house.phone("b2").replica
        #expect(replica.settledFormerPhones.contains(b.identity.keys.signing), "14 days on it is settled all the same")
        #expect(!replica.transportPlan(now: await house.now).needsEverything)
    }
}
