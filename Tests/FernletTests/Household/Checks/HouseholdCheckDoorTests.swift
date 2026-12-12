// HouseholdCheckDoorTests.swift
// The doors added with the fixes for the plan's section 17, and the slow clock's documented limit:
//   - `setBlocked(_:_:)` takes a member out of the plan's readers and nothing else;
//   - `HouseholdSession.send(now:sending:)` writes without reading;
//   - `HouseholdRefreshReport.rowsHeld` and `.recordsWaiting`;
//   - a phone whose clock is three days slow still learns who went and stops sealing under their
//     key; other people's ordinary rows wait until its clock is right.

import CryptoKit
import FernletCrypto
import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdCheckDoorTests {
    // MARK: - A blocked reader

    @Test func blockingTakesAMemberOutOfTheReadersAndNothingElse() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b"), c = await house.phone("c")
        let item = HouseholdItemID.random()
        try await house.put("c", .recipe, item, "bread")
        await house.refresh(["a", "b", "c"], rounds: 2)
        let before = await HouseholdCheckKit.plan("a", in: house)
        let shownBefore = await house.shown("a")
        #expect(HouseholdCheckKit.names(before.readers, c.member))

        try await a.session.edit { $0.setBlocked(c.member, true) }
        var expected = before
        expected.barred = expected.readers.filter { $0.member == c.member.bytes }
        expected.readers.removeAll { $0.member == c.member.bytes }
        #expect(await HouseholdCheckKit.plan("a", in: house) == expected, "only the readers changed, and c is barred")
        #expect(HouseholdCheckKit.names(expected.shelves, c.member), "a still reads c's shelf")
        #expect(await a.replica.roster.view.isCurrent(c.member), "c is still in")
        #expect(await house.shown("a") == shownBefore, "what c put in stays")
        #expect(await a.replica.blocked == [c.member])

        // The carrier is told at the next reading; c's own things still arrive.
        try await house.put("c", .recipe, .random(), "soup")
        await house.refresh(["c", "a"])
        #expect(await house.cloud.readers(of: a.member.bytes) == [b.member.bytes])
        #expect(await house.texts("a", .recipe) == ["bread", "soup"])
        #expect(await house.phone("c").replica.status == .active, "one share gone means nothing to c")

        // It is written down with the rest.
        var replica = await a.replica
        var stored = HouseholdPersistedState(meta: Data(), secrets: Data(), rows: [:], holdings: [:])
        HouseholdUnitStore.apply(replica.drainChanges(), to: &stored)
        #expect(try HouseholdReplica(restoring: stored).blocked == [c.member])

        // And undone the same way.
        try await a.session.edit { $0.setBlocked(c.member, false) }
        #expect(await HouseholdCheckKit.plan("a", in: house).readers == before.readers)
        await house.refresh(["a"])
        #expect(await house.cloud.readers(of: a.member.bytes) == [b.member.bytes, c.member.bytes])
    }

    // MARK: - A send without a read

    @Test func sendWritesThePersonsEditsWithoutReading() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        let a = await house.phone("a"), b = await house.phone("b")
        let theirs = HouseholdItemID.random(), mine = HouseholdItemID.random()
        try await house.put("a", .recipe, theirs, "soup")
        await house.refresh(["a"])
        try await house.put("b", .recipe, mine, "bread")

        let report = await b.session.send(now: await house.now)
        #expect(report.ran)
        #expect(report.recordsSaved == 1)
        #expect(report.rowsTaken == 0)
        #expect(report.saveFailure == nil)
        #expect(report.status == .active)
        let name = await house.name(.recipe, mine, by: b.member, asSeenBy: "b")
        #expect(await house.cloud.shelvesHolding(name) == [b.member.bytes], "the edit is on b's shelf")
        #expect(await house.text("b", .recipe, theirs, by: a.member) == nil, "and b read nothing")
        await house.refresh(["b"])
        #expect(await house.text("b", .recipe, theirs, by: a.member) == "soup")
    }

    @Test func sendDoesNotRunWhenTheSessionMayNot() async throws {
        let founder = try await HouseholdUnitFounder()
        let cloud = HouseholdFakeCloud()
        let transport = HouseholdFakeTransport(cloud: cloud, member: founder.person.member.bytes, client: "a")
        let session = HouseholdSession(replica: founder.replica, identity: founder.person.identity,
                                       transport: transport, mayRun: { false })
        let report = await session.send(now: HouseholdUnitFounder.start)
        #expect(!report.ran)
        #expect(report.recordsSaved == 0)
        #expect(await cloud.writeCount(founder.person.member.bytes) == 0)
    }

    // MARK: - What a refresh reports

    @Test func aRefreshReportsRowsHeldForTheirTimeAndRecordsWaiting() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        await house.setClockOffset("b", seconds: -3 * HouseholdCheckKit.day)
        await house.advance(days: 10)
        for text in ["one", "two", "three"] {
            try await house.put("a", .recipe, .random(), text)
        }
        await house.refresh(["a"])
        var report = await HouseholdCheckKit.refresh("b", in: house)
        #expect(report.rowsHeld == 3)
        #expect(report.recordsWaiting == 3)
        #expect(report.rowsTaken == 0)
        #expect(await house.phone("b").replica.waitingCount == 3)

        await house.setClockOffset("b", seconds: 0)
        report = await HouseholdCheckKit.refresh("b", in: house)
        #expect(report.rowsHeld == 0)
        #expect(report.recordsWaiting == 0)
        #expect(report.rowsTaken == 3)
        #expect(await house.texts("b", .recipe) == ["one", "three", "two"])
    }

    // MARK: - A slow clock

    @Test func aPhoneThreeDaysSlowStillLearnsWhoWentAndSealsNothingNewUnderTheirKey() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b"), c = await house.phone("c")
        await house.setClockOffset("b", seconds: -3 * HouseholdCheckKit.day)
        await house.advance(days: 10)
        let leaversRing = await c.replica.ring
        let oldKey = try #require(await b.replica.writeKey).certificate.id
        #expect(leaversRing.keys[oldKey] != nil)

        try await house.leave("c")
        await house.refresh(["a"], rounds: 2)                    // a, clock right, makes the new key and wraps it
        let othersKey = try #require(await a.replica.writeKey).certificate.id
        #expect(othersKey != oldKey)

        // b's next refresh: every statement and wrap involved is stamped three days ahead of its clock.
        let savedBefore = await house.cloud.everythingEverSavedByShelf().count
        let recipe = HouseholdItemID.random(), line = HouseholdItemID.random()
        try await house.put("b", .recipe, recipe, "secret soup")
        try await house.putJoint("b", .grocery, line, "milk")
        await house.refresh(["b"])
        let replica = await b.replica
        #expect(!replica.roster.view.isCurrent(c.member), "b learned that c left")
        #expect(replica.ring.keys[othersKey] != nil, "b received the wrap of the others' new key")
        let writeKey = try #require(replica.writeKey).certificate.id
        #expect(writeKey != oldKey)
        #expect(leaversRing.keys[writeKey] == nil)

        // What b saved after learning: nothing of its own is under a key the leaver holds. (A
        // roster statement and a wrap are sealed under an older key on purpose, so that someone
        // going can read that they went.)
        let savedSince = await house.cloud.everythingEverSavedByShelf().dropFirst(savedBefore)
            .filter { $0.shelf == b.member.bytes }
        var ordinaryRows = 0
        for entry in savedSince {
            let keyID = try #require(HouseholdSealer.keyID(ofPayload: entry.record.payload))
            let key = try #require(replica.ring.keys[keyID])
            let bytes = try HouseholdSealer.open(entry.record.payload, name: entry.record.name, shelf: b.member,
                                                 household: replica.household, key: key)
            let kind = try HouseholdLastingRow.decode(bytes).header.kind.known
            if kind == .roster || kind == .keyWrap { continue }
            ordinaryRows += 1
            #expect(leaversRing.keys[keyID] == nil, "sealed under a key c does not hold")
        }
        #expect(ordinaryRows == 2, "the recipe and the grocery line went up")

        // c may still read b's shelf for a day from b's own learning, and then no more.
        #expect(HouseholdCheckKit.names(await HouseholdCheckKit.plan("b", in: house).readers, c.member))
        await house.advance(23 * 3600)
        #expect(HouseholdCheckKit.names(await HouseholdCheckKit.plan("b", in: house).readers, c.member))
        await house.advance(2 * 3600)
        #expect(!HouseholdCheckKit.names(await HouseholdCheckKit.plan("b", in: house).readers, c.member))
        await house.refresh(["b"])
        #expect(!(await house.cloud.readers(of: b.member.bytes)).contains(c.member.bytes))
        // The others read what b wrote.
        await house.refresh(["a"])
        #expect(await house.text("a", .recipe, recipe, by: b.member) == "secret soup")
        #expect(await house.text("a", .grocery, line) == "milk")
    }

    @Test func aPhoneThreeDaysSlowStillLearnsThatSomeoneWasTakenOut() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b"), c = await house.phone("c")
        await house.setClockOffset("b", seconds: -3 * HouseholdCheckKit.day)
        await house.advance(days: 10)
        let goneRing = await c.replica.ring
        try await a.session.takeOut(c.member, now: await house.now)
        await house.refresh(["a"], rounds: 2)
        await house.refresh(["b"])
        let replica = await b.replica
        #expect(!replica.roster.view.isCurrent(c.member))
        let writeKey = try #require(replica.writeKey).certificate.id
        #expect(goneRing.keys[writeKey] == nil)
        #expect(replica.learnedGone[c.member] == (await house.now(for: "b")), "noted on b's own clock")
    }

    /// The documented limit: other people's ordinary rows, stamped by right clocks, wait on the slow
    /// phone until its clock is right. Then everything catches up, both ways.
    @Test func otherPeoplesRowsWaitOnASlowPhoneUntilItsClockIsRightAndThenAllCatchUp() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a")
        await house.setClockOffset("b", seconds: -3 * HouseholdCheckKit.day)
        await house.advance(days: 10)
        try await house.leave("c")
        let item = HouseholdItemID.random(), line = HouseholdItemID.random()
        try await house.put("a", .recipe, item, "soup")
        try await house.putJoint("a", .grocery, line, "leeks")
        await house.refresh(["a", "b"], rounds: 3)
        #expect(await house.text("b", .recipe, item, by: a.member) == nil, "held: stamped three days ahead of b's clock")
        #expect(await house.text("b", .grocery, line) == nil)
        #expect(await house.phone("b").replica.waitingCount == 2)
        // What b writes meanwhile reaches a: it is stamped in a's past.
        try await house.putJoint("b", .grocery, .random(), "milk")
        await house.refresh(["b", "a"], rounds: 2)
        #expect(await house.texts("a", .grocery) == ["leeks", "milk"])

        await house.setClockOffset("b", seconds: 0)
        await house.refresh(["a", "b"], rounds: 3)
        #expect(await house.text("b", .recipe, item, by: a.member) == "soup")
        #expect(await house.texts("b", .grocery) == ["leeks", "milk"])
        #expect(await house.phone("b").replica.waitingCount == 0)
        await expectSame(house, ["a", "b"])
    }
}
