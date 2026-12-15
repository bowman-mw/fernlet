// HouseholdTodayTalkTests.swift
// One catch-up between two devices, by hand (household step 3a): the roster first and nothing else to or
// from anybody who is not in, and every wrong, repeated, huge or early message.

import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdTodayTalkTests {
    /// Two phones that met, with nothing between them but their messages.
    private struct Pair {
        let room: HouseholdTodayRoom
        let one: Data
        let other: Data
    }

    private func pair(_ labels: [String] = ["me", "sam"]) async throws -> Pair {
        let room = HouseholdTodayRoom(seed: 1)
        try await room.found(labels)
        return Pair(room: room, one: await room.key(labels[0]), other: await room.key(labels[1]))
    }

    private func sent(_ steps: [HouseholdTodayStep]) -> [Data] {
        steps.compactMap { if case .send(let data) = $0 { data } else { nil } }
    }

    private func ending(_ steps: [HouseholdTodayStep]) -> HouseholdTodayEnding? {
        steps.compactMap { if case .end(let ending) = $0 { ending } else { nil } }.last
    }

    private func decoded(_ data: Data) -> HouseholdTodayMessage? { try? HouseholdTodayMessage.decode(data) }

    // MARK: - Two sides

    @Test func twoPhonesSwapInFiveSteps() async throws {
        let pair = try await pair()
        let mine = try await pair.room.cook("me", "soup")
        let his = try await pair.room.cook("sam", "stew")
        let swap = await pair.room.swap("me", "sam")
        #expect(swap.endings == [.finished(again: false), .finished(again: false)])
        for label in ["me", "sam"] { #expect(await pair.room.items(label) == [mine, his]) }
        #expect(swap.kinds["me"] == [1, 2, 3, 4, 5] && swap.kinds["sam"] == [1, 2, 3, 4, 5], "each step once, in order")
        let again = await pair.room.swap("sam", "me")
        #expect(again.endings == [.finished(again: false), .finished(again: false)] && again.rowsSent == 0 && !again.learned)
    }

    /// What one phone says is written down before the other hears `done`.
    @Test func doneIsSentOnlyOnceItIsWrittenDown() async throws {
        let pair = try await pair()
        _ = try await pair.room.cook("me", "soup")
        await pair.room.breakStore("sam", true)
        let swap = await pair.room.swap("me", "sam")
        #expect(swap.endings[1] == .notWritten && !(swap.kinds["sam"] ?? []).contains(5))
        await pair.room.breakStore("sam", false)
        let again = await pair.room.swap("me", "sam")
        #expect(again.endings == [.finished(again: false), .finished(again: false)])
        await pair.room.restart("sam")
        #expect(await pair.room.items("sam").count == 1)
    }

    // MARK: - The roster first

    /// Sam was taken out and has not heard. He learns it, and nothing else goes either way: not that Eve came since, with
    /// her keys and the way in to her shelf, nor the new way in to mine.
    @Test func somebodyWhoIsOutIsToldTheRosterAndNothingElse() async throws {
        let pair = try await pair(["me", "sam", "rae"])
        _ = try await pair.room.cook("me", "soup")
        _ = try await pair.room.cook("sam", "stew")
        try await pair.room.takeOut("sam", by: "me")
        await pair.room.advance(60)
        try await pair.room.add("eve", host: "me")
        _ = await pair.room.swap("me", "rae")
        let me = await pair.room.phone("me"), at = await pair.room.now
        let link = try await me.identity.sign(try await me.session.edit { try $0.draftLink(access: Data("moved".utf8), now: at) })
        try await me.session.edit { try $0.commit(link) }
        let his = await pair.room.phone("sam"), knew = Set(await his.session.replica.roster.statements.keys)
        let swap = await pair.room.swap("me", "sam")
        #expect(swap.endings == [.onlyTheRoster, .onlyTheRoster])
        let roster = await his.session.replica.roster
        let news = roster.statements.filter { !knew.contains($0.key) }.values
        let hisTimes = Set(roster.view.memberships.filter { $0.member == his.member }.map(\.addID))
        #expect(!news.isEmpty && news.allSatisfy { $0.ending.map { hisTimes.contains($0.target) } ?? false }, "only that he is out")
        #expect(swap.kinds["me"] == [1, 2, 5] && swap.kinds["sam"] == [1, 2, 5] && swap.rowsSent == 0)
        #expect(await pair.room.items("me").count == 1)
        #expect(await pair.room.items("sam").count == 1)
        #expect(await pair.room.phone("sam").session.replica.status.isTakenOut)
        #expect(await pair.room.swap("sam", "me").endings.contains(.notAllowed), "and from then on he asks nobody")
    }

    /// The same the other way round: he is out, and the phone he meets has not heard it yet. A third told him.
    @Test func whoeverKnowsFirstTellsTheOther() async throws {
        let pair = try await pair(["me", "sam", "rae"])
        _ = try await pair.room.cook("rae", "pie")
        try await pair.room.takeOut("sam", by: "me")
        _ = await pair.room.swap("me", "rae")
        let swap = await pair.room.swap("rae", "sam")
        #expect(swap.endings == [.onlyTheRoster, .onlyTheRoster] && swap.rowsSent == 0)
        #expect(await pair.room.items("sam").isEmpty)
    }

    /// What somebody who is out is named and handed, statement by statement: the count of what happened since is nobody's
    /// business of theirs either, and where they never heard of whoever took them out, that person's `added` comes too.
    @Test func somebodyWhoIsOutGetsWhatProvesItAndNoMore() async throws {
        var house = try await HouseholdTodayHouse()
        let knew = house.me.replica.roster.statements.keys.sorted()
        let late = HouseholdUnitPerson(), later = HouseholdUnitPerson()
        try house.add(late, at: HouseholdTodayHouse.start + 60)
        let rae = try #require(house.view.memberships.first { $0.member == house.rae.member })
        let stamp = HouseholdStamp(milliseconds: 1_800_000_100_000, counter: 0, tieBreak: 1)
        let out = try late.sign(try HouseholdStatement.draft(body: HouseholdStatementBody.ending(takenOut: true, target: rae.addID, honored: []),
                                                             household: house.household, author: late.member, device: late.device, stamp: stamp))
        house.me.replica.take(handedOver: [out.bytes], now: HouseholdTodayHouse.start + 200)
        try house.add(later, at: HouseholdTodayHouse.start + 300)
        #expect(!house.view.isCurrent(device: house.rae.device))
        let hers = house.me.replica.statementsLacked(by: knew, partner: house.rae.device)
        var roster = HouseholdRoster(household: house.household)
        for bytes in house.statements + [] where knew.contains(where: { id in house.me.replica.roster.statements[id]?.row.bytes == bytes }) {
            guard case .authored(let row) = try HouseholdLastingRow.decode(bytes), let statement = HouseholdStatement(row: row) else { continue }
            roster.insert([statement])
        }
        #expect(roster.view.isCurrent(device: house.rae.device))
        #expect(hers.rows.count == 2 && !hers.more, "that she is out, and who the one that says so is")
        for bytes in hers.rows {
            guard case .authored(let row) = try HouseholdLastingRow.decode(bytes), let statement = HouseholdStatement(row: row) else { continue }
            roster.insert([statement])
        }
        #expect(!roster.view.isCurrent(device: house.rae.device), "and it is enough for her phone to see it")
        #expect(!roster.view.everMembers.contains(later.member))
        #expect(house.me.replica.statementsToName(to: house.rae.device).count == knew.count + 2)
        #expect(house.me.replica.statementsToName(to: house.sam.device).count == knew.count + 3)
        #expect(house.me.replica.statementsLacked(by: knew, partner: house.sam.device).rows.count == 3, "somebody who is in hears all")
    }

    /// Where only the roster is said each waits for the other's last word, so nobody hangs up on statements still under way.
    @Test func nobodyHangsUpBeforeTheOthersLastWord() async throws {
        let pair = try await pair(["me", "sam", "rae"])
        try await pair.room.takeOut("sam", by: "me")
        let side = await pair.room.side("me")
        for last in [HouseholdTodayMessage.done, .have(wraps: [], entries: [])] {
            var talk = waiting(for: 2, side, pair.other)
            let steps = talk.receive(HouseholdTodayMessage.statements([], more: false).encoded, side)
            #expect(steps == [.send(HouseholdTodayMessage.done.encoded)] && !talk.isOver)
            #expect(talk.receive(last.encoded, side) == [.end(.onlyTheRoster)])
        }
        var talk = waiting(for: 2, await pair.room.side("rae"), pair.other)
        let cut = talk.receive(HouseholdTodayMessage.statements([], more: true).encoded, await pair.room.side("rae"))
        #expect(cut == [.send(HouseholdTodayMessage.done.encoded)])
        #expect(talk.receive(HouseholdTodayMessage.done.encoded, side) == [.end(.moreRoster)])
    }

    @Test func aWeekAfterSomebodyWentThereIsNothingToSay() async throws {
        let pair = try await pair()
        try await pair.room.takeOut("sam", by: "me")
        #expect(await pair.room.side("me").partners.count == 1)
        await pair.room.advance(8 * 86_400)
        let steps = await begin("me", with: "sam", pair.room).steps
        #expect(ending(steps) == .notAllowed && sent(steps).isEmpty)
        #expect(await pair.room.side("me").partners.isEmpty)
    }

    /// Taken out between the list and the rows: what the list named is not sent, and what comes is not taken.
    @Test func somebodyTakenOutInTheMiddleGetsNothingMore() async throws {
        for after in 4 ... 6 {
            let pair = try await pair(["me", "sam", "rae"])
            _ = try await pair.room.cook("me", "soup")
            _ = try await pair.room.cook("sam", "stew")
            let swap = await pair.room.swap("me", "sam", inTheMiddle: after) { room in
                do { try await room.takeOut("sam", by: "me") } catch { Issue.record(error) }
            }
            #expect(swap.endings[0] == .onlyTheRoster, "after \(after) messages")
            #expect(await pair.room.items("me").count == 1, "nothing of his is taken")
        }
    }

    @Test func somebodyBlockedIsNotSpokenTo() async throws {
        let pair = try await pair()
        try await pair.room.block("sam", by: "me")
        let steps = await begin("me", with: "sam", pair.room).steps
        #expect(ending(steps) == .notAllowed && sent(steps).isEmpty)
        #expect(await pair.room.side("me").partners.isEmpty)
    }

    @Test func aSwitchThatIsOffAStrangerAndOneselfAreNothing() async throws {
        let pair = try await pair()
        let me = await pair.room.side("me")
        for key in [HouseholdUnitPerson().device, pair.one] {
            var talk = HouseholdTodayTalk(partner: key)
            #expect(talk.begin(me) == [.end(.notAllowed)] && talk.isOver)
        }
        _ = await pair.room.desk("me").setOn(false)
        #expect(ending(await begin("me", with: "sam", pair.room).steps) == .notAllowed)
        #expect(await pair.room.side("me").partners.isEmpty)
    }

    @Test func aPhoneOfAnotherHouseholdOrANewerFernletEndsIt() async throws {
        let pair = try await pair()
        var (talk, _) = await begin("me", with: "sam", pair.room)
        let side = await pair.room.side("me")
        let elsewhere = HouseholdTodayMessage.who(version: 1, reader: 1, household: HouseholdID.random(), statements: [])
        #expect(talk.receive(elsewhere.encoded, side) == [.end(.otherHousehold)])
        (talk, _) = await begin("me", with: "sam", pair.room)
        #expect(talk.receive(HouseholdTodayMessage.who(version: 9, reader: 2, household: side.replica.household, statements: []).encoded, side)
            == [.end(.newerFernlet)])
        (talk, _) = await begin("me", with: "sam", pair.room)
        let newer = talk.receive(HouseholdTodayMessage.who(version: 9, reader: 1, household: side.replica.household, statements: []).encoded, side)
        #expect(ending(newer) == nil && !sent(newer).isEmpty, "one that still speaks this version is answered")
    }

    // MARK: - Wrong, repeated, huge and early messages

    private func begin(_ label: String, with partner: String, _ room: HouseholdTodayRoom) async -> (talk: HouseholdTodayTalk, steps: [HouseholdTodayStep]) {
        var talk = HouseholdTodayTalk(partner: await room.key(partner))
        let steps = talk.begin(await room.side(label))
        return (talk, steps)
    }

    /// My talk brought to where it waits for the partner's message number `step`, by answers with nothing in them.
    private func waiting(for step: Int, _ side: HouseholdTodaySide, _ partner: Data) -> HouseholdTodayTalk {
        var talk = HouseholdTodayTalk(partner: partner)
        _ = talk.begin(side)
        let answers: [HouseholdTodayMessage] = [
            .who(version: 1, reader: 1, household: side.replica.household, statements: Array(side.replica.roster.statements.keys)),
            .statements([], more: false), .have(wraps: [], entries: []), .rows(wraps: [], rows: [], place: .last),
        ]
        for answer in answers.prefix(step - 1) {
            for next in talk.receive(answer.encoded, side) {
                if case .keepRows = next { _ = talk.kept(written: true, side: side) }
            }
        }
        return talk
    }

    @Test func everyMessageOutOfItsTurnEndsIt() async throws {
        let pair = try await pair()
        let side = await pair.room.side("me")
        let messages: [HouseholdTodayMessage] = [
            .who(version: 1, reader: 1, household: side.replica.household, statements: []), .statements([], more: false),
            .have(wraps: [], entries: []), .rows(wraps: [], rows: [], place: .last), .done,
        ]
        for step in 1 ... 5 {
            for (index, message) in messages.enumerated() {
                var talk = waiting(for: step, side, pair.other)
                #expect(!talk.isOver)
                let result = ending(talk.receive(message.encoded, side))
                if index + 1 == step {
                    #expect(result == (step == 5 ? .finished(again: false) : nil), "step \(step)")
                } else {
                    // `done` in place of the list: the other side knows that one of us is not in.
                    let want: HouseholdTodayEnding = step == 3 && index == 4 ? .onlyTheRoster : .outOfTurn
                    #expect(result == want && talk.isOver, "message \(index + 1) at step \(step)")
                    #expect(talk.receive(message.encoded, side).isEmpty, "and nothing more is said")
                }
            }
        }
        var early = HouseholdTodayTalk(partner: pair.other)
        #expect(early.receive(messages[0].encoded, side) == [.end(.outOfTurn)])
        var twice = waiting(for: 2, side, pair.other)
        #expect(twice.begin(side) == [.end(.outOfTurn)])
        var kept = waiting(for: 2, side, pair.other)
        #expect(kept.kept(written: true, side: side) == [.end(.outOfTurn)])
    }

    @Test func aMessageThatIsNoneEndsIt() async throws {
        let pair = try await pair()
        let side = await pair.room.side("me")
        for step in 1 ... 5 {
            var talk = waiting(for: step, side, pair.other)
            #expect(talk.receive(Data([0xff, 1, 2]), side) == [.end(.malformed)])
            talk = waiting(for: step, side, pair.other)
            #expect(talk.receive(Data([4]) + Data(count: HouseholdTodayBounds.maxPartBytes + 9), side) == [.end(.tooMuch)])
        }
    }

    /// While this phone writes down what came, the partner may be a step ahead: its next messages wait.
    @Test func whatComesWhileWritingDownWaitsItsTurn() async throws {
        let pair = try await pair()
        let side = await pair.room.side("me")
        var talk = waiting(for: 2, side, pair.other)
        let statement = try #require(side.replica.roster.statements.values.first).row.bytes
        #expect(talk.receive(HouseholdTodayMessage.statements([statement], more: false).encoded, side) == [.keepStatements([statement])])
        #expect(talk.receive(HouseholdTodayMessage.have(wraps: [], entries: []).encoded, side).isEmpty)
        #expect(talk.receive(HouseholdTodayMessage.rows(wraps: [], rows: [], place: .moreParts).encoded, side).isEmpty)
        #expect(talk.receive(HouseholdTodayMessage.rows(wraps: [], rows: [], place: .last).encoded, side).isEmpty)
        let steps = talk.kept(written: true, side: side)
        #expect(sent(steps).compactMap(decoded).map(\.encoded.first) == [3, 4] && steps.last == .keepRows(wraps: [], rows: [], isLast: false))
        #expect(talk.kept(written: true, side: side) == [.keepRows(wraps: [], rows: [], isLast: true)])
        #expect(talk.kept(written: true, side: side) == [.send(HouseholdTodayMessage.doneBetweenMembers(isPhone: false).encoded)])
        #expect(talk.receive(HouseholdTodayMessage.done.encoded, side) == [.end(.finished(again: false))])
    }

    @Test func whatWaitsIsBounded() async throws {
        let pair = try await pair()
        let side = await pair.room.side("me")
        let statement = try #require(side.replica.roster.statements.values.first).row.bytes
        var talk = waiting(for: 2, side, pair.other)
        _ = talk.receive(HouseholdTodayMessage.statements([statement], more: false).encoded, side)
        for _ in 0 ..< HouseholdTodayBounds.maxQueuedMessages { #expect(talk.receive(Data([5]), side).isEmpty) }
        #expect(talk.receive(Data([5]), side) == [.end(.tooMuch)])
        talk = waiting(for: 2, side, pair.other)
        _ = talk.receive(HouseholdTodayMessage.statements([statement], more: false).encoded, side)
        let big = Data(count: 1024 * 1024)
        for _ in 0 ..< 4 { #expect(talk.receive(big, side).isEmpty) }
        #expect(talk.receive(big, side) == [.end(.tooMuch)])
    }

    /// A partner that never stops sending rows is stopped at each of the bounds.
    @Test func aSwapTakesNoMoreThanItsBounds() async throws {
        let pair = try await pair()
        let side = await pair.room.side("me")
        func feed(_ message: HouseholdTodayMessage, times: Int) -> (taken: Int, ending: HouseholdTodayEnding?) {
            var talk = waiting(for: 4, side, pair.other)
            for round in 0 ..< times {
                if let ending = ending(talk.receive(message.encoded, side)) { return (round, ending) }
                _ = talk.kept(written: true, side: side)
            }
            return (times, nil)
        }
        let empty = feed(.rows(wraps: [], rows: [], place: .moreParts), times: 100)
        #expect(empty.taken == HouseholdTodayBounds.maxParts && empty.ending == .tooMuch)
        let large = feed(.rows(wraps: [], rows: [Data(count: 100_000), Data(count: 100_000)], place: .moreParts), times: 100)
        #expect(large.taken == HouseholdTodayBounds.maxSwapBytes / 200_000 && large.ending == .tooMuch)
        let many = feed(.rows(wraps: [], rows: Array(repeating: Data(count: 10), count: 400), place: .moreParts), times: 100)
        #expect(many.taken == HouseholdTodayBounds.maxEntries / 400 && many.ending == .tooMuch)
        let wraps = feed(.rows(wraps: Array(repeating: Data(count: 10), count: 30), rows: [], place: .moreParts), times: 100)
        #expect(wraps.taken == 1 && wraps.ending == .tooMuch)
    }

    // MARK: - What a phone puts in place of what it should

    /// A shelf's row among the statements, or a statement among the wraps, is not taken: what is not a roster
    /// statement never comes in by the first step, which also a device that is out may take.
    @Test func onlyStatementsComeWithTheStatements() async throws {
        let room = try await pair().room
        let sam = await room.phone("sam")
        let item = HouseholdItemID.random()
        try await sam.session.put(.recipe, item: item, body: Data("soup".utf8), now: room.now)
        let recipe = try #require(await sam.session.replica.ownRow(.recipe, item: item)).bytes
        let me = await room.phone("me").session
        let report = await me.takeInPerson([recipe, Data([1, 2, 3])], only: [.roster], now: room.now)
        #expect(report.ran && report.rowsTaken == 0 && report.isWritten && !report.rosterGrew)
        #expect(await me.replica.visibleRows(of: .recipe).isEmpty)
        #expect(await me.takeInPerson([recipe], now: room.now).rowsTaken == 0, "nor by default")
    }

    /// The rows of a swap are told apart by the list: what is there is not sent, and what is older is.
    @Test func onlyWhatIsLackedOrOlderIsSent() async throws {
        let pair = try await pair()
        let soup = try await pair.room.cook("me", "soup")
        _ = await pair.room.swap("me", "sam")
        #expect(try await pair.room.say("sam", .gone, "me", soup))
        let swap = await pair.room.swap("me", "sam")
        #expect(swap.rowsSent == 1)
        #expect(await pair.room.state("me", "me", soup) == .gone)
    }

    // MARK: - Cut anywhere

    /// A connection that breaks after any message: nobody is left with half of anything, and the next meeting
    /// brings the rest.
    @Test func aSwapCutAtEveryStepLosesNothing() async throws {
        for cut in 0 ... 10 {
            let pair = try await pair(["me", "sam", "rae"])
            let mine = try await pair.room.cook("me", "soup")
            let his = try await pair.room.cook("sam", "stew")
            let swap = await pair.room.swap("me", "sam", cutAfter: cut)
            for label in ["me", "sam"] {
                let items = await pair.room.items(label)
                #expect(items.isSubset(of: [mine, his]) && items.contains(label == "me" ? mine : his), "cut at \(cut)")
                await pair.room.restart(label)
                #expect(await pair.room.items(label) == items, "what was taken is written down")
            }
            #expect(swap.messages <= 10)
            #expect(await pair.room.swap("sam", "me").endings == [.finished(again: false), .finished(again: false)])
            for label in ["me", "sam"] { #expect(await pair.room.items(label) == [mine, his]) }
        }
    }
}
