// HouseholdCheckKeyTests.swift
// Items 5, 8 and 9 of the plan's section 17: keys that arrive late.
//   5. Edits sent alone take their new key's wraps with them.
//   8. The last reading of a departed shelf does not lose rows under a key opened a moment later.
//   9. More than 256 records of one shelf waiting: none is lost for good.

import CryptoKit
import FernletCrypto
import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdCheckKeyTests {
    // MARK: - 5. Edits up, wraps with them

    @Test func withEditsOnlyTheNewKeysWrapsGoUpWithTheEdits() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c", "d"])
        let a = await house.phone("a"), b = await house.phone("b"), d = await house.phone("d")
        let oldKey = try #require(await b.replica.writeKey).certificate.id
        try await house.leave("c")
        let item = HouseholdItemID.random()
        try await house.put("b", .recipe, item, "bread")

        // b opens for a few seconds: it reads that c left, so its edit waits for a new key. Its
        // storage is full for the moment, so what it would write can be looked at.
        await house.cloud.setFullStorage(b.member.bytes, true)
        var report = await HouseholdCheckKit.refresh("b", in: house, sending: .editsOnly)
        #expect(report.saveFailure == .storageFull)
        let newKey = try #require(await b.replica.writeKey).certificate.id
        #expect(newKey != oldKey, "b made a key for its waiting edit")

        let outbox = await house.outbox("b", sending: .editsOnly)
        #expect(!outbox.needsKey)
        let name = await house.name(.recipe, item, by: b.member, asSeenBy: "b")
        #expect(outbox.items.contains { $0.name == name && $0.reason == .edit })
        var wrappedFor = Set<Data>()
        for entry in outbox.items where entry.row.header.kind.known == .keyWrap {
            let wrap = try HouseholdKeyWrap.decode(entry.row.body)
            #expect(wrap.certificate.id == newKey)
            #expect(entry.reason == .edit, "the wrap goes up as part of the edit")
            wrappedFor.insert(wrap.recipient)
        }
        #expect(wrappedFor == [a.identity.keys.signing, d.identity.keys.signing], "one wrap for each other phone that is in")

        // Sent without another reading, then b shuts for good.
        await house.cloud.setFullStorage(b.member.bytes, false)
        report = await b.session.send(now: await house.now, sending: .editsOnly)
        #expect(report.saveFailure == nil)
        #expect(report.recordsSaved >= 3)
        let saved = try #require(await house.cloud.record(named: name, on: b.member.bytes))
        #expect(HouseholdSealer.keyID(ofPayload: saved.payload) == newKey)

        // One refresh of its own is enough for anyone else.
        await house.advance(60)
        for label in ["a", "d"] {
            let read = await HouseholdCheckKit.refresh(label, in: house)
            #expect(await house.text(label, .recipe, item, by: b.member) == "bread", "\(label) opens b's edit")
            #expect(read.recordsWaiting == 0)
        }
    }

    @Test func oneEditsOnlyRefreshIsEnoughForTheOthersToReadTheEdit() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c", "d"])
        let b = await house.phone("b")
        try await house.leave("c")
        let item = HouseholdItemID.random()
        try await house.put("b", .recipe, item, "bread")
        await house.refresh(["b"], sending: .editsOnly)      // b opens for ten seconds, then shuts
        await house.advance(60)
        await house.refresh(["a"])
        #expect(await house.text("a", .recipe, item, by: b.member) == "bread")
        #expect(await house.phone("a").replica.waitingCount == 0)
    }

    // MARK: - 8. The last reading and a key opened a moment later

    /// d has gone, so a new key is due. b, who is in, makes it and wraps it; s seals a recipe under
    /// it; a, shut all the while, takes s out and then reads everything at once: the recipe on s's
    /// shelf at that shelf's last reading, and b's wrap of the key in the same reading.
    @Test func aRecipeUnderANewKeyIsKeptWhenItsWrapComesWithTheLastReading() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "d", "s"])
        let a = await house.phone("a"), s = await house.phone("s")
        try await house.leave("d")
        await house.advance(3600)
        await house.refresh(["b", "s", "b", "s"])            // b makes the key; s receives it
        let key = try #require(await house.phone("b").replica.writeKey).certificate.id
        #expect(await s.replica.writeKey?.certificate.id == key)
        // a is the one every phone picks to keep it, so b's shelf carries no copy of the recipe.
        let item = await house.item(.recipe, by: s.member, keptBy: a.member, asSeenBy: "s")
        try await house.put("s", .recipe, item, "bread")
        await house.refresh(["s"], rounds: 2)
        let name = await house.name(.recipe, item, by: s.member, asSeenBy: "s")
        let record = try #require(await house.cloud.record(named: name, on: s.member.bytes))
        #expect(HouseholdSealer.keyID(ofPayload: record.payload) == key)
        #expect(await a.replica.ring.keys[key] == nil, "a has not got the key yet")

        await house.advance(3600)
        try await a.session.takeOut(s.member, now: await house.now)
        await house.refresh(["a"])
        #expect(await a.replica.finalRead.contains(s.member), "that was the last reading of s's shelf")
        #expect(await a.replica.ring.keys[key] != nil)
        #expect(await house.text("a", .recipe, item, by: s.member) == "bread")
        await house.refresh(["a", "b"], rounds: 3)
        #expect(await house.text("a", .recipe, item, by: s.member) == "bread")
        #expect(await house.text("b", .recipe, item, by: s.member) == "bread")
    }

    // Was open, now fixed: the same, with the recipe read at the shelf's last reading and the wrap one reading
    // later ("just before"): once the phone holds the key the recipe should be shown. What happens:
    // at that next reading the record that waited from the departed shelf is dropped before the
    // reading's wraps are opened (HouseholdReplica+Ingest.swift `settleStanding`, the `alreadyFinal`
    // loop, which runs inside `ingest`, before HouseholdSession.swift `refresh` calls `openWraps`),
    // and the shelf is never read again. Here b holds the recipe too, so it reaches a 14 days later,
    // when b starts keeping it; had b not read it either, nobody who is in would ever show it.
    @Test func aRecipeUnderANewKeyIsKeptWhenItsWrapComesOneReadingAfterTheLast() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "d", "s"])
        let a = await house.phone("a"), b = await house.phone("b"), s = await house.phone("s")
        try await house.leave("d")
        await house.advance(3600)
        await house.refresh(["b", "s", "b", "s"])
        let key = try #require(await b.replica.writeKey).certificate.id
        // a is the one every phone picks to keep it, so b's shelf carries no copy of the recipe.
        let item = await house.item(.recipe, by: s.member, keptBy: a.member, asSeenBy: "s")
        try await house.put("s", .recipe, item, "bread")
        await house.refresh(["s"], rounds: 2)
        await house.advance(3600)
        try await a.session.takeOut(s.member, now: await house.now)

        // b's shelf does not answer a this once: the recipe arrives, the wrap does not.
        await house.cloud.setBlocked("a", from: [b.member.bytes])
        let first = await HouseholdCheckKit.refresh("a", in: house)
        #expect(await a.replica.finalRead.contains(s.member))
        #expect(await a.replica.ring.keys[key] == nil)
        #expect(first.recordsWaiting >= 1, "the recipe waits for its key")

        await house.cloud.setBlocked("a", from: [])
        await house.refresh(["a", "b"], rounds: 4)
        #expect(await a.replica.ring.keys[key] != nil, "a holds the key now")
        let shown = await house.text("a", .recipe, item, by: s.member)
        #expect(shown == "bread")
        #expect(await house.text("b", .recipe, item, by: s.member) == "bread", "b read it with the key in hand")
        await house.advance(days: 15)
        await house.refresh(["b", "a"], rounds: 2)
        #expect(await house.text("a", .recipe, item, by: s.member) == "bread", "b keeps it after 14 days on no shelf, and a reads b's copy")
    }

    /// The reader's own shape. s, about to be taken out, is the one who made the new key and
    /// wrapped it; the recipe and those wraps are read together at the last reading of s's shelf.
    @Test func aRecipeUnderAKeyTheDepartedPersonMadeThemselvesIsNotLost() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "d", "s"])
        let s = await house.phone("s")
        try await house.leave("d")
        // s opens: learns of d's leaving, makes a key, shares a recipe. a and b are shut.
        await house.advance(3600)
        await house.refresh(["s"])
        let item = HouseholdItemID.random()
        try await house.put("s", .recipe, item, "bread")
        await house.refresh(["s"], rounds: 2)
        await house.advance(3600)
        // a, not having read since, takes s out honestly.
        try await house.phone("a").session.takeOut(s.member, now: await house.now)
        await house.refresh(["a", "b"], rounds: 6)
        #expect(await house.text("a", .recipe, item, by: s.member) == "bread")
        #expect(await house.text("b", .recipe, item, by: s.member) == "bread")
        // The key s made opens what s sealed, and seals nothing new: it is not the key a or b write with.
        let sealedUnder = try #require(await house.cloud.record(named: await house.name(.recipe, item, by: s.member, asSeenBy: "s"),
                                                                on: s.member.bytes)).payload
        let madeByS = try #require(HouseholdSealer.keyID(ofPayload: sealedUnder))
        for label in ["a", "b"] {
            let replica = await house.phone(label).replica
            #expect(replica.ring.keys[madeByS] != nil, "\(label) holds the key s made")
            #expect(replica.writeKey != nil)
            #expect(replica.writeKey?.certificate.id != madeByS, "\(label) does not write under it")
        }
    }

    /// The control: with no key change in between, the last reading takes the recipe.
    @Test func withNoKeyChangeTheLastReadingTakesTheRecipe() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "s"])
        let s = await house.phone("s")
        await house.advance(3600)
        let item = HouseholdItemID.random()
        try await house.put("s", .recipe, item, "bread")
        await house.refresh(["s"], rounds: 2)
        await house.advance(3600)
        try await house.phone("a").session.takeOut(s.member, now: await house.now)
        await house.refresh(["a", "b"], rounds: 6)
        #expect(await house.text("a", .recipe, item, by: s.member) == "bread")
        #expect(await house.text("b", .recipe, item, by: s.member) == "bread")
    }

    // MARK: - 9. More than 256 waiting

    @Test func threeHundredRecordsWaitingForAKeyAreAllShownOnceItArrives() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a")
        let wrapsBefore = await HouseholdCheckKit.wrapNames(onShelfOf: "b", in: house)
        try await house.leave("c")
        for index in 0 ..< 300 {
            try await house.put("b", .recipe, .random(), "r\(index)")
        }
        await house.refresh(["b"], rounds: 2)
        #expect(await house.texts("b", .recipe).count == 300)
        // The wrap of b's new key is late: a reads 300 recipes it has no key for.
        let newWraps = await HouseholdCheckKit.wrapNames(onShelfOf: "b", in: house).subtracting(wrapsBefore)
        #expect(!newWraps.isEmpty)
        await house.cloud.setDelayed(newWraps)

        var report = await HouseholdCheckKit.refresh("a", in: house, sending: .editsOnly)
        #expect(report.recordsWaiting == HouseholdReplica.maxWaitingPerShelf, "256 wait; the rest are turned away")
        #expect(report.rowsHeld == 0)
        #expect(await house.texts("a", .recipe).isEmpty)

        // The key arrives. That refresh opens what waited; a later one asks for everything.
        await house.cloud.setDelayed([])
        report = await HouseholdCheckKit.refresh("a", in: house, sending: .editsOnly)
        #expect(await HouseholdCheckKit.plan("a", in: house).needsEverything, "the records turned away are asked for again")
        report = await HouseholdCheckKit.refresh("a", in: house, sending: .editsOnly)
        #expect(await house.texts("a", .recipe).count == 300)
        #expect(report.recordsWaiting == 0)
        #expect(!(await HouseholdCheckKit.plan("a", in: house).needsEverything), "and then nothing more")

        // It stays settled.
        await house.refresh(["a", "b"], rounds: 3)
        #expect(!(await a.replica.needsEverything))
        #expect(await house.texts("a", .recipe).count == 300)
    }

    @Test func threeHundredRowsHeldBySlowClockAreAllShownOnceTheClockIsRight() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        await house.setClockOffset("b", seconds: -3 * HouseholdCheckKit.day)
        await house.advance(days: 10)
        for index in 0 ..< 300 {
            try await house.put("a", .recipe, .random(), "r\(index)")
        }
        await house.refresh(["a"], rounds: 2)
        let report = await HouseholdCheckKit.refresh("b", in: house)
        #expect(report.rowsHeld == HouseholdReplica.maxWaitingPerShelf)
        #expect(report.recordsWaiting == HouseholdReplica.maxWaitingPerShelf)
        #expect(await house.texts("b", .recipe).isEmpty, "while its clock is three days slow b shows none")

        await house.setClockOffset("b", seconds: 0)
        await house.refresh(["a", "b"], rounds: 3)
        #expect(await house.texts("b", .recipe).count == 300)
        #expect(await house.phone("b").replica.waitingCount == 0)
    }

    // Was open, now fixed: once the rows a slow clock turned away have all arrived, the phone should
    // go back to asking only for what is new. What happens: `turnedAwayWaiting` is cleared only when
    // a key arrives or the roster grows, never when the waiting rows were held for their time, so
    // from then on every reading that is not whole sets `needsEverything` again: every second
    // reading asks every shelf for everything, for good
    // (HouseholdReplica+Ingest.swift `noteCaughtUp`, the `else if turnedAwayWaiting` branch).
    @Test func afterASlowClockIsRightAgainThePhoneStopsAskingForEverything() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        await house.setClockOffset("b", seconds: -3 * HouseholdCheckKit.day)
        await house.advance(days: 10)
        for index in 0 ..< 300 {
            try await house.put("a", .recipe, .random(), "r\(index)")
        }
        await house.refresh(["a", "b"], rounds: 2)
        await house.setClockOffset("b", seconds: 0)
        await house.refresh(["a", "b"], rounds: 4)
        #expect(await house.texts("b", .recipe).count == 300)
        var askedForEverything = 0
        for _ in 0 ..< 6 {
            await house.advance(days: 1)
            if await HouseholdCheckKit.plan("b", in: house).needsEverything { askedForEverything += 1 }
            await house.refresh(["b"])
        }
        #expect(askedForEverything == 0)
    }
}
