import Foundation
import Testing
@testable import FernletHousehold

/// What a device says of itself at the end of a catch-up (household step 3b): that it is an iPhone, or nothing, and that only to
/// the device of somebody who is in. A housemate's own `device` row stays refused; this is told by the device itself, and kept
/// by nobody.
@Suite struct HouseholdTodayKindTests {
    /// Me and Sam, each with a desk that may say it is an iPhone.
    private func desks(_ mine: Bool, _ theirs: Bool) async throws -> (room: HouseholdTodayRoom, me: HouseholdTodayDesk, sam: HouseholdTodayDesk) {
        let room = HouseholdTodayRoom(seed: 1)
        try await room.found(["me", "sam"])
        return (room, try await Self.desk(room, "me", mine), try await Self.desk(room, "sam", theirs))
    }

    private static func desk(_ room: HouseholdTodayRoom, _ label: String, _ isPhone: Bool) async throws -> HouseholdTodayDesk {
        HouseholdTodayDesk(board: await room.desk(label).board, session: await room.phone(label).session, store: nil, isPhone: isPhone, mayRun: { true })
    }

    /// The two talk, each message in its turn; `change` may alter a message on its way to the other, or drop it. Answers the last
    /// reply on each side and everything that was sent.
    private func talk(_ room: HouseholdTodayRoom, _ desks: [HouseholdTodayDesk],
                      _ change: (Data) -> Data? = { $0 }) async -> (replies: [HouseholdTodayReply], sent: [Data]) {
        let keys = [await room.key("me"), await room.key("sam")], now = await room.now
        var replies = [await desks[0].begin(with: keys[1], now: now), await desks[1].begin(with: keys[0], now: now)]
        var queues = [replies[1].messages, replies[0].messages], sent = replies.flatMap(\.messages)
        // R2: more than any talk of two small boards takes.
        for turn in 0 ..< 40 {
            let to = turn % 2
            guard !queues[to].isEmpty, let message = change(queues[to].removeFirst()) else { continue }
            let reply = await desks[to].receive(message, from: keys[1 - to], now: now)
            queues[1 - to] += reply.messages
            sent += reply.messages
            if replies[to].ending == nil { replies[to] = reply }
        }
        return (replies, sent)
    }

    @Test func anIPhoneSaysSoAndAnIPadSaysNothing() async throws {
        for (mine, theirs) in [(true, true), (true, false), (false, true), (false, false)] {
            let (room, me, sam) = try await desks(mine, theirs)
            let (replies, sent) = await talk(room, [me, sam])
            #expect(replies.map(\.ending) == [.finished(again: false), .finished(again: false)])
            #expect(replies.map(\.partnerIsPhone) == [theirs, mine])
            #expect(sent.filter { $0.first == 5 }.allSatisfy { $0.count == 2 }, "an iPad's is as long as an iPhone's")
        }
    }

    @Test func withoutTheByteOrWithAnotherNothingIsSaidAndTheCatchUpStands() async throws {
        for (last, isPhone) in [(Data([5]), false), (Data([5, 0]), false), (Data([5, 2]), false), (Data([5, 255, 1]), false), (Data([5, 1, 9, 9, 9]), true)] {
            let (room, me, sam) = try await desks(true, true)
            let replies = await talk(room, [me, sam]) { $0.first == 5 ? last : $0 }.replies
            #expect(replies.map(\.ending) == [.finished(again: false), .finished(again: false)] && replies.map(\.partnerIsPhone) == [isPhone, isPhone], "\(Array(last))")
        }
        let (room, me, sam) = try await desks(true, true)
        let replies = await talk(room, [me, sam]) { $0.first == 5 ? Data([5, 1]) + Data(count: HouseholdTodayBounds.maxDoneBytes) : $0 }.replies
        #expect(replies.map(\.ending) == [.tooMuch, .tooMuch] && !replies.contains(where: \.partnerIsPhone))
    }

    @Test func aDoneReadsBackAndMayGrow() throws {
        for message in [HouseholdTodayMessage.done, .doneBetweenMembers(isPhone: true), .doneBetweenMembers(isPhone: false)] {
            #expect(try HouseholdTodayMessage.decode(message.encoded) == message)
        }
        let longest = Data([5, 1]) + Data(count: HouseholdTodayBounds.maxDoneBytes - 2)
        #expect(try HouseholdTodayMessage.decode(longest) == .doneBetweenMembers(isPhone: true))
        #expect(throws: HouseholdDecodingError.overLimit) { try HouseholdTodayMessage.decode(longest + Data([0])) }
    }

    /// Sam was taken out: he hears that, and not what my device is; nor do I take his word for his.
    @Test func aRosterOnlyTalkSaysNothing() async throws {
        let (room, _, _) = try await desks(true, true)
        try await room.takeOut("sam", by: "me")
        await room.advance(60)
        let me = try await Self.desk(room, "me", true), sam = try await Self.desk(room, "sam", true)
        let (replies, sent) = await talk(room, [me, sam]) { $0.first == 5 ? Data([5, 1]) : $0 }
        #expect(replies.map(\.ending) == [.onlyTheRoster, .onlyTheRoster] && !replies.contains(where: \.partnerIsPhone))
        let last = sent.filter { $0.first == 5 }
        #expect(!last.isEmpty && last.allSatisfy { $0 == Data([5]) })
    }

    @Test func aLineCutBeforeTheEndSaysNothing() async throws {
        let (room, me, sam) = try await desks(true, true)
        let replies = await talk(room, [me, sam]) { $0.first == 5 ? nil : $0 }.replies
        #expect(replies.allSatisfy { $0.ending == nil && !$0.partnerIsPhone })
        let key = await room.key("sam"), now = await room.now
        await me.cut(key)
        #expect(await me.receive(Data([5, 1]), from: key, now: now) == HouseholdTodayReply(), "and a word after the cut is nothing")
    }

    /// Sam goes while the last rows are written down here: my last word no longer says what my device is, and his isn't taken.
    @Test func whoeverWentInTheMiddleIsToldNothing() async throws {
        let (room, _, _) = try await desks(true, true), sam = await room.key("sam"), before = await room.side("me")
        var talk = HouseholdTodayTalk(partner: sam, isPhone: true)
        _ = talk.begin(before)
        for message in [HouseholdTodayMessage.who(version: 1, reader: 1, household: before.replica.household, statements: []), .statements([], more: false),
                        .have(wraps: [], entries: []), .rows(wraps: [], rows: [], place: .last)] { _ = talk.receive(message.encoded, before) }
        var stayed = talk
        #expect(stayed.kept(written: true, side: before) == [.send(Data([5, 1]))])
        try await room.takeOut("sam", by: "me")
        let after = await room.side("me")
        #expect(talk.kept(written: true, side: after) == [.send(Data([5]))])
        #expect(talk.receive(Data([5, 1]), after) == [.end(.finished(again: false))] && !talk.partnerIsPhone)
    }

    /// The word is kept by nobody: no board, block, row, drawer, shelf or log of the core names it.
    @Test func onlyTheTalkAndTheDeskKnowOfIt() async throws {
        let core = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources/FernletHousehold")
        #expect(core.count >= 60)
        let naming = core.filter { $0.value.contains("partnerIsPhone") || $0.value.contains("doneBetweenMembers") }
        #expect(Set(naming.map { URL(fileURLWithPath: $0.key).lastPathComponent }) == ["HouseholdTodayMessage.swift", "HouseholdTodayTalk.swift", "HouseholdTodayDesk.swift"])
        #expect(!naming.values.contains { $0.contains("FernletAuditLog") || $0.contains("print(") })
        let (room, me, sam) = try await desks(true, true), before = await me.board.persisted
        _ = await talk(room, [me, sam])
        #expect(await me.board.persisted == before)
    }
}
