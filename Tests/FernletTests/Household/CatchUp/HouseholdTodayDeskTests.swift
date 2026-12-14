// HouseholdTodayDeskTests.swift
// What drives a catch-up (household step 3a): that a household which was stopped writes nothing and says
// nothing, and what taking a roster in person does besides.

import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdTodayDeskTests {
    /// A phone of a room, with a desk whose gate the test holds.
    private func desk(_ label: String, _ room: HouseholdTodayRoom, _ gate: HouseholdRunGate) async -> (HouseholdTodayDesk, HouseholdTodayMemoryStore) {
        let phone = await room.phone(label)
        let session = HouseholdSession(replica: await phone.session.replica, identity: phone.identity,
                                       transport: HouseholdFakeTransport(cloud: HouseholdFakeCloud(), member: phone.member.bytes, client: label), gate: gate)
        let store = HouseholdTodayMemoryStore()
        let board = HouseholdTodayBoard(household: await session.replica.household, me: phone.member, device: phone.identity.keys.signing)
        return (HouseholdTodayDesk(board: board, session: session, store: store, mayRun: { gate.mayRun }), store)
    }

    /// A decoy or a wipe closes the gate: from then on nothing is answered, changed or written down, also where a
    /// catch-up is under way. After a wipe a block written late would make the store again.
    @Test func aStoppedHouseholdWritesNothingAndSaysNothing() async throws {
        let room = HouseholdTodayRoom(seed: 1)
        try await room.found(["me", "sam"])
        try await room.cook("sam", "stew")
        let now = await room.now
        let gate = HouseholdRunGate()
        let (mine, store) = await desk("me", room, gate)
        let sam = await room.key("sam")
        #expect(await mine.begin(with: sam, now: now) == HouseholdTodayReply(ending: .stopped))
        #expect(try await !mine.put(.dish, item: HouseholdItemID.random(), body: Data(), keepUntil: now + 60, now: now))
        #expect(await !mine.setOn(false))
        #expect(try store.loadToday() == nil)
        gate.open()
        #expect(await mine.begin(with: sam, now: now).messages.count == 1)
        gate.close(because: .wipe)
        let who = await room.desk("sam").begin(with: room.key("me"), now: now).messages
        #expect(await mine.receive(try #require(who.first), from: sam, now: now) == HouseholdTodayReply(ending: .stopped))
        #expect(await mine.receive(try #require(who.first), from: sam, now: now) == HouseholdTodayReply(), "and it is forgotten")
        #expect(await !mine.settle(now: now))
        #expect(try store.loadToday() == nil)
        let report = await HouseholdSession(replica: await room.phone("me").session.replica, identity: await room.phone("me").identity,
                                            transport: HouseholdFakeTransport(cloud: HouseholdFakeCloud(), member: Data(count: 16), client: "x"), gate: gate)
            .takeInPerson([], now: now)
        #expect(!report.ran && !report.isWritten)
    }

    /// The way a radio drives it: on each side one task a connection, which begins and then hands over what comes
    /// in order. Both at once, so neither side knows how far the other is.
    @Test func twoSidesAtWorkAtOnce() async throws {
        for seed in 0 ..< 12 {
            let room = HouseholdTodayRoom(seed: UInt64(seed))
            try await room.found(["me", "sam"])
            for index in 0 ..< 8 { try await room.cook(index % 2 == 0 ? "me" : "sam", "dish", bytes: 90_000) }
            let desks = [await room.desk("me"), await room.desk("sam")]
            let keys = [await room.key("me"), await room.key("sam")]
            let now = await room.now
            let wires = [AsyncStream<Data>.makeStream(), AsyncStream<Data>.makeStream()]
            let endings = await withTaskGroup(of: HouseholdTodayEnding?.self) { group in
                for side in 0 ... 1 {
                    group.addTask {
                        var reply = await desks[side].begin(with: keys[1 - side], now: now)
                        for message in reply.messages { wires[1 - side].continuation.yield(message) }
                        for await message in wires[side].stream {
                            reply = await desks[side].receive(message, from: keys[1 - side], now: now)
                            for message in reply.messages { wires[1 - side].continuation.yield(message) }
                            if reply.ending != nil { break }
                        }
                        return reply.ending
                    }
                }
                return await group.reduce(into: []) { $0.append($1) }
            }
            #expect(endings == [.finished(again: false), .finished(again: false)], "seed \(seed)")
            #expect(await room.items("me").count == 8)
            #expect(await room.items("sam").count == 8)
        }
    }

    /// A message that comes before this side has begun waits for it, and more than a swap holds ends it.
    @Test func whatComesEarlyWaitsAndTooMuchEndsIt() async throws {
        let room = HouseholdTodayRoom(seed: 4)
        try await room.found(["me", "sam"])
        let now = await room.now
        let sam = await room.key("sam")
        let mine = await room.desk("me")
        let who = try #require(await room.desk("sam").begin(with: room.key("me"), now: now).messages.first)
        for _ in 0 ..< 20 {
            async let begun = mine.begin(with: sam, now: now)
            async let answered = mine.receive(who, from: sam, now: now)
            let replies = await [begun, answered]
            #expect(replies.allSatisfy { $0.ending == nil }, "whichever came first")
            await mine.cut(sam)
        }
        _ = await mine.begin(with: sam, now: now)
        #expect(await mine.receive(Data(count: HouseholdTodayBounds.maxQueuedBytes + 1), from: sam, now: now).ending == .tooMuch)
        #expect(await mine.receive(who, from: sam, now: now) == HouseholdTodayReply())
    }

    /// The board is one block: it is written once a swap, not once for each of its parts.
    @Test func theBoardIsWrittenOnceASwap() async throws {
        let room = HouseholdTodayRoom(seed: 5)
        try await room.found(["me", "sam"])
        for _ in 0 ..< 9 { try await room.cook("me", "dish", bytes: 100_000) }
        let before = await room.saves("sam")
        let swap = await room.swap("me", "sam")
        #expect((swap.kinds["me"] ?? []).filter { $0 == 4 }.count > 3 && swap.rowsSent == 9)
        #expect(await room.saves("sam") == before + 1)
    }

    /// Cut between two parts, by a task that was cancelled as a radio's is: what came is written down all the same, and
    /// not where the household was stopped.
    @Test(arguments: [true, false]) func whatCameBeforeACutIsWrittenDown(isOpen: Bool) async throws {
        let room = HouseholdTodayRoom(seed: 6)
        try await room.found(["me", "sam"])
        for _ in 0 ..< 6 { try await room.cook("sam", "stew", bytes: 100_000) }
        let gate = HouseholdRunGate()
        gate.open()
        let (mine, store) = await desk("me", room, gate)
        let his = await room.desk("sam"), keys = [await room.key("me"), await room.key("sam")], now = await room.now
        var toMe = await his.begin(with: keys[0], now: now).messages
        var toHim = await mine.begin(with: keys[1], now: now).messages
        // R2: bounded by the messages of one swap.
        for _ in 0 ..< 40 where await mine.board.count == 0 {
            if !toHim.isEmpty { toMe += await his.receive(toHim.removeFirst(), from: keys[0], now: now).messages }
            if !toMe.isEmpty { toHim += await mine.receive(toMe.removeFirst(), from: keys[1], now: now).messages }
        }
        #expect(await mine.board.count > 0)
        #expect(store.saves == 0)
        if !isOpen { gate.close(because: .wipe) }
        let cut = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await mine.cut(keys[1])
        }
        await cut.value
        // R2: bounded; the write is a task of its own.
        for _ in 0 ..< 200 where store.saves == 0 { try await Task.sleep(for: .milliseconds(1)) }
        #expect(store.saves == (isOpen ? 1 : 0))
    }

    /// A word from an earlier line with the same device, however late, is nothing to the one under way.
    @Test func aLaterLineIsNotDisturbedByAnEarlierOne() async throws {
        let room = HouseholdTodayRoom(seed: 7)
        try await room.found(["me", "sam"])
        let mine = await room.desk("me"), sam = await room.key("sam"), now = await room.now
        let who = try #require(await room.desk("sam").begin(with: room.key("me"), now: now).messages.first)
        #expect(await mine.begin(with: sam, line: 1, now: now).ending == nil)
        #expect(await mine.begin(with: sam, line: 2, now: now).ending == nil)
        #expect(await mine.receive(who, from: sam, line: 1, now: now) == HouseholdTodayReply())
        await mine.cut(sam, line: 1)
        #expect(await mine.receive(who, from: sam, line: 2, now: now).messages.count == 1)
        await mine.cut(sam, line: 2)
        #expect(await mine.receive(who, from: sam, line: 2, now: now) == HouseholdTodayReply())
    }

    @Test func theSwitchIsWrittenDownAndEndsWhatIsUnderWay() async throws {
        let room = HouseholdTodayRoom(seed: 2)
        try await room.found(["me", "sam"])
        let sam = await room.key("sam")
        let now = await room.now
        #expect(await room.desk("me").begin(with: sam, now: now).ending == nil)
        #expect(await room.desk("me").setOn(false))
        #expect(await room.desk("me").receive(Data([5]), from: sam, now: now) == HouseholdTodayReply())
        await room.restart("me")
        #expect(await !room.desk("me").board.isOn)
    }

    /// Hearing in person that somebody was taken out is countersigned at once, as a reading does.
    @Test func aGoingHeardInPersonIsCountersigned() async throws {
        let room = HouseholdTodayRoom(seed: 3)
        try await room.found(["a", "b", "c", "d"])
        try await room.takeOut("d", by: "a")
        let d = await room.phone("d").member
        let b = await room.phone("b")
        let statements = await room.phone("a").session.replica.roster.statements.values.map(\.row.bytes)
        let report = await b.session.takeInPerson(statements, now: room.now)
        #expect(report.ran && report.rosterGrew && report.isWritten)
        let ended = await b.session.replica.roster.view.memberships.first { $0.member == d }
        #expect(ended?.endedBy.contains(b.member) == true)
        let again = await b.session.takeInPerson(statements, now: room.now)
        #expect(!again.rosterGrew, "once")
    }
}
