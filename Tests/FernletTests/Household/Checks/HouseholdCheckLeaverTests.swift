// HouseholdCheckLeaverTests.swift
// Items 11 and 13 of the plan's section 17.
//  11. A leaver's back-dated copy of a recipe that one phone had not read changes nothing the
//      household holds.
//  13. A row handed over in person that is stamped more than a day ahead waits for its time.

import CryptoKit
import FernletCrypto
import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdCheckLeaverTests {
    /// What the scenario of item 11 leaves behind: a holds s's recipe "bread", b has never read it,
    /// s is taken out, and s's shelf now shows "poison" under the same name, dated after "bread"
    /// and before the going.
    private struct Planted {
        let house: SimHouse
        let item: HouseholdItemID
        let name: String
        let author: HouseholdMemberID
    }

    /// `keeper` is who every phone picks to keep the recipe once s is out. With `aReadsLast`, a has
    /// not had its last reading of s's shelf when the copy is planted.
    private func plantedCopy(keptBy keeper: String, aReadsLast: Bool = false) async throws -> Planted {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "s"])
        let a = await house.phone("a"), s = await house.phone("s")
        await house.advance(3600)
        let item = await house.item(.recipe, by: s.member, keptBy: await house.phone(keeper).member, asSeenBy: "a")
        try await house.put("s", .recipe, item, "bread")
        await house.refresh(["s", "a"], rounds: 2)                  // a holds it; b is shut
        let wrote = await house.now
        await house.advance(3600)
        try await a.session.takeOut(s.member, now: await house.now)
        if !aReadsLast { await house.refresh(["a"], rounds: 3) }
        #expect(await house.text("a", .recipe, item, by: s.member) == "bread")

        // s, out, with a modified app: rewrites its own recipe, dated between the two.
        let replica = await s.replica
        let header = HouseholdRowHeader(household: replica.household, kind: HouseholdRowKind(.recipe), item: item,
                                        stamp: handStamp(wrote, plus: 60, tieBreak: 7))
        let draft = try HouseholdAuthoredDraft(header: header, author: s.member, device: s.identity.keys.signing,
                                               body: Data("poison".utf8))
        let row = try await s.identity.sign(draft)
        let name = replica.namer.name(for: .authored(row))
        let key = try #require(replica.ring.keys.values.first)
        try await house.plant(row.bytes, named: name, on: s.member, key: key, household: replica.household)
        return Planted(house: house, item: item, name: name, author: s.member)
    }

    /// The people who are in whose shelf shows the planted copy.
    private func shelvesOfPeopleInShowingThePoison(_ planted: Planted) async -> [String] {
        var out: [String] = []
        for label in ["a", "b"] {
            let owner = await planted.house.phone(label).member
            if await HouseholdCheckKit.text(named: planted.name, onShelfOf: owner, reader: label, in: planted.house) == "poison" {
                out.append(label)
            }
        }
        return out
    }

    // MARK: - 11. A leaver's back-dated copy

    @Test(arguments: ["a", "b"])
    func aLeaversBackDatedCopyNeverReplacesTheCopyAPhoneHolds(keptBy keeper: String) async throws {
        let planted = try await plantedCopy(keptBy: keeper)
        let house = planted.house
        // Refresh by refresh: a never shows anything but what it held.
        for label in ["b", "a", "b", "a", "b", "a"] {
            await house.refresh([label])
            #expect(await house.text("a", .recipe, planted.item, by: planted.author) == "bread")
        }
        await house.advance(days: 15)
        await house.refresh(["a", "b"], rounds: 3)
        #expect(await house.text("a", .recipe, planted.item, by: planted.author) == "bread")
    }

    @Test func aLeaversBackDatedCopyReadAtThePhonesOwnLastReadingDoesNotReplaceWhatItHolds() async throws {
        let planted = try await plantedCopy(keptBy: "a", aReadsLast: true)
        let house = planted.house
        await house.refresh(["a"], rounds: 3)                       // a's last reading of s's shelf shows "poison"
        #expect(await house.phone("a").replica.finalRead.contains(planted.author))
        #expect(await house.text("a", .recipe, planted.item, by: planted.author) == "bread")
        await house.refresh(["b", "a"], rounds: 3)
        #expect(await house.text("b", .recipe, planted.item, by: planted.author) == "bread")
        #expect(await shelvesOfPeopleInShowingThePoison(planted).isEmpty)
    }

    /// a keeps the recipe on its own shelf, so the household's copy is there when b first reads.
    @Test func thePhoneThatHadNotReadItTakesTheHouseholdsCopyWhereAShelfShowsOne() async throws {
        let planted = try await plantedCopy(keptBy: "a")
        let house = planted.house
        let a = await house.phone("a")
        #expect(await house.cloud.shelvesHolding(planted.name).contains(a.member.bytes), "a, the keeper, has it on its shelf")
        await house.refresh(["b"])
        #expect(await house.text("b", .recipe, planted.item, by: planted.author) == "bread")
        await house.refresh(["a", "b"], rounds: 3)
        #expect(await house.text("b", .recipe, planted.item, by: planted.author) == "bread")
        #expect(await shelvesOfPeopleInShowingThePoison(planted).isEmpty)
    }

    /// b, who had not read the recipe, is the one every phone picks to keep it; no shelf of someone
    /// who is in shows it when b first reads. b may show the planted copy for a while. It switches
    /// to the household's copy as soon as a shelf of someone who is in shows that name.
    @Test func thePhoneThatTookTheCopySwitchesToTheHouseholdsAsSoonAsAShelfShowsIt() async throws {
        let planted = try await plantedCopy(keptBy: "b")
        let house = planted.house
        let a = await house.phone("a")
        await house.refresh(["b"])
        let first = await house.text("b", .recipe, planted.item, by: planted.author)
        #expect(first == "poison" || first == nil, "b may show the copy it found; it has seen no other")

        // Up to 15 days and a few rounds for a to put the household's copy on its shelf.
        var roundsUntilShown = 0
        for round in 1 ... 6 where !(await house.cloud.shelvesHolding(planted.name)).contains(a.member.bytes) {
            if round == 4 { await house.advance(days: 15) }
            await house.refresh(["a"])
            roundsUntilShown = round
        }
        #expect(await house.cloud.shelvesHolding(planted.name).contains(a.member.bytes), "a shows the household's copy (after \(roundsUntilShown) refreshes)")
        #expect(await HouseholdCheckKit.text(named: planted.name, onShelfOf: a.member, reader: "a", in: house) == "bread")
        await house.refresh(["b"])
        #expect(await house.text("b", .recipe, planted.item, by: planted.author) == "bread", "one reading of that shelf and b has switched")
        await house.refresh(["a", "b"], rounds: 3)
        #expect(await house.text("b", .recipe, planted.item, by: planted.author) == "bread")
        #expect(await house.text("a", .recipe, planted.item, by: planted.author) == "bread")
    }

    // Was open, now fixed: the copy a phone took at a leaver's last reading should never be put on any shelf
    // of someone who is in. What happens: when the phone that took it is the one every phone picks
    // to keep that name, it puts the planted copy on its own shelf at once (`wantedOnOwnShelf` no
    // longer leaves `provisional` names out, HouseholdReplica+Outbox.swift), and it stays there
    // until that phone has read the household's copy from another shelf.
    @Test func theCopyTakenAtALastReadingIsNeverPutOnAShelfOfSomeoneWhoIsIn() async throws {
        let planted = try await plantedCopy(keptBy: "b")
        let house = planted.house
        var seenOn = Set<String>()
        for label in ["b", "b", "a", "b", "a", "b"] {
            await house.refresh([label])
            seenOn.formUnion(await shelvesOfPeopleInShowingThePoison(planted))
        }
        #expect(seenOn.isEmpty)
        // It does not stay: once the household's copy is on a's shelf, b's shelf follows.
        await house.advance(days: 15)
        await house.refresh(["a", "b"], rounds: 4)
        #expect(await shelvesOfPeopleInShowingThePoison(planted).isEmpty)
        #expect(await house.text("b", .recipe, planted.item, by: planted.author) == "bread")
    }

    // MARK: - 13. Handed over in person, stamped more than a day ahead

    @Test func aRowHandedOverMoreThanADayAheadWaitsAndIsAppliedWhenItsTimeComes() async throws {
        let house = SimHouse()
        try await house.found("a")
        await house.refresh(["a"])
        let a = await house.phone("a")
        // a's clock is three days fast from here on. Nothing of this reaches a's shelf.
        await house.setClockOffset("a", seconds: 3 * HouseholdCheckKit.day)
        let first = HouseholdItemID.random(), second = HouseholdItemID.random()
        try await house.put("a", .recipe, first, "bread")

        // The joining hand-over carries the row.
        let d = try await house.join("d", host: "a")
        #expect(await d.replica.roster.view.isCurrent(d.member), "the `added`, stamped as far ahead, is not held")
        #expect(await house.texts("d", .recipe).isEmpty, "the recipe is not applied yet")
        #expect(await d.replica.handedAhead.count == 1, "and not dropped")

        // A later hand-over, through the same door.
        try await house.put("a", .recipe, second, "soup")
        let row = try #require(await a.replica.ownRow(.recipe, item: second))
        let now = await house.now
        let taken = try await d.session.edit { $0.take(handedOver: [row.bytes], now: now) }
        #expect(taken == 0)
        #expect(await d.replica.handedAhead.count == 2)

        // A day on, their stamps are still more than a day ahead.
        await house.advance(days: 1)
        await house.refresh(["d"])
        #expect(await house.texts("d", .recipe).isEmpty)

        // Two days and a bit: within a day of them. The next reading applies both.
        await house.advance(days: 1.1)
        await house.refresh(["d"])
        #expect(await house.texts("d", .recipe) == ["bread", "soup"])
        #expect(await d.replica.handedAhead.isEmpty)
        for item in [first, second] {
            let name = await house.name(.recipe, item, by: a.member, asSeenBy: "a")
            #expect(await house.cloud.shelvesHolding(name).isEmpty, "it came from no shelf: only the hand-over carried it")
        }
    }

    @Test func aRowHandedOverAheadOfItsTimeSurvivesARestart() async throws {
        let house = SimHouse()
        try await house.found("a")
        await house.refresh(["a"])
        await house.setClockOffset("a", seconds: 3 * HouseholdCheckKit.day)
        try await house.put("a", .recipe, .random(), "bread")
        let d = try await house.join("d", host: "a")
        var replica = await d.replica
        var stored = HouseholdPersistedState(meta: Data(), secrets: Data(), rows: [:], holdings: [:])
        HouseholdUnitStore.apply(replica.drainChanges(), to: &stored)
        var restored = try HouseholdReplica(restoring: stored)
        #expect(restored.handedAhead.count == 1)
        #expect(restored.visibleRows(of: .recipe).isEmpty)
        let later = (await house.now).addingTimeInterval(2.5 * HouseholdCheckKit.day)
        let nothing = HouseholdFetchResult(own: HouseholdShelfChanges(member: restored.me.bytes, state: .unreachable), others: [])
        _ = restored.ingest(nothing, now: later)
        #expect(restored.visibleRows(of: .recipe).count == 1)
    }

    @Test func aLinkStatementHandedOverAheadOfItsTimeIsAppliedAtOnce() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        let a = await house.phone("a"), b = await house.phone("b")
        await house.setClockOffset("a", seconds: 3 * HouseholdCheckKit.day)
        try await a.session.announceLink(access: Data("new-way-in".utf8), now: await house.now(for: "a"))
        try await house.handOverNewestLink(from: "a", to: "b")
        // Who is in, and how a shelf is reached, hangs on no stamp: a roster statement is not held.
        #expect(await b.replica.roster.view.access(for: a.member) == Data("new-way-in".utf8))
        #expect(await b.replica.handedAhead.isEmpty)
    }
}
