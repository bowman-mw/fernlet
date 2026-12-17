// HouseholdOwnBlocksInPersonTests.swift
// Who is blocked, between two devices of the same person that meet (spec section 20): the drawer hands over and takes
// only its own blocks, by its own rule (the newest stamp wins, an unblock too); the talk sends them only to one's own
// other device, just before `have`, and ends a talk with anybody else who sends them; the desk passes them through.

import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// A blocks zone that hands over what it is given and notes what it is handed.
actor HouseholdOwnBlocksFake: HouseholdOwnBlocksKeeping {
    private let rows: [Data]
    private(set) var taken: [[Data]] = []

    init(_ rows: [Data]) { self.rows = rows }

    func inPersonBlockRows(now: Date) -> [Data] { rows }

    func takeInPerson(_ rows: [Data], now: Date) -> Bool {
        taken.append(rows)
        return true
    }
}

@Suite struct HouseholdOwnBlocksInPersonTests {
    private typealias Fixed = HouseholdDrawerFixed

    private var sam: HouseholdItemID { HouseholdItemID(unchecked: Fixed.otherMember.bytes) }

    /// A block's row as another device of the same person would hand it over.
    private func blockRow(at date: Date, state: HouseholdRowState = .live, member: HouseholdMemberID = Fixed.member,
                          household: HouseholdID = Fixed.household, body: Data = Data()) throws -> Data {
        let stamp = HouseholdStamp(milliseconds: UInt64(date.timeIntervalSince1970 * 1000), counter: 0, tieBreak: 1)
        return try HouseholdDrawerRow(household: household, member: member, zone: .blocks, kind: HouseholdDrawerKind(.block),
                                      item: sam, stamp: stamp, state: state, body: body).bytes
    }

    // MARK: - The drawer

    @Test func aBlockAndItsUnblockPassBetweenOwnDevicesWithNoICloudBetweenThem() async throws {
        let phone = try HouseholdDrawerDevice(HouseholdDrawerFakeCloud(), zone: .blocks)
        let ipad = try HouseholdDrawerDevice(HouseholdDrawerFakeCloud(), zone: .blocks)
        try await phone.session.put(.block, item: sam, body: Data(), now: Fixed.day(1))
        let blocked = await phone.session.inPersonBlockRows(now: Fixed.day(1, 60))
        #expect(blocked.count == 1)
        #expect(await ipad.session.takeInPerson(blocked, now: Fixed.day(1, 60)))
        #expect(await ipad.session.visible(.block).map(\.item) == [sam])
        #expect(await !ipad.session.takeInPerson(blocked, now: Fixed.day(1, 90)), "the same row twice is nothing new")

        try await phone.session.remove(.block, item: sam, now: Fixed.day(2))
        #expect(await ipad.session.takeInPerson(await phone.session.inPersonBlockRows(now: Fixed.day(2, 60)), now: Fixed.day(2, 60)))
        #expect(await ipad.session.visible(.block).isEmpty)
        #expect(await ipad.session.removed(.block).map(\.item) == [sam], "the unblock is a row, newer than the block")

        // Written down, and its own write comes after what it took.
        try ipad.restart()
        #expect(await ipad.session.removed(.block).map(\.item) == [sam])
        try await ipad.session.put(.block, item: sam, body: Data(), now: Fixed.day(2, 30))
        #expect(await ipad.session.visible(.block).map(\.item) == [sam], "a later edit beats a row taken in person")
    }

    /// An unblock is kept past its 60 days in the blocks zone, so another of the person's devices, not met since and
    /// with no iCloud between them, cannot hand the older block back (review 2026-12-17).
    @Test func anUnblockOutlastsSixtyDaysSoAnOldBlockStaysUndone() throws {
        var phone = HouseholdDrawer(sealer: Fixed.sealer(.blocks), isOn: true)
        _ = phone.ingest(HouseholdDrawerChanges(state: .readable, isComplete: true), now: Fixed.day(0))
        try phone.put(.block, item: sam, body: Data(), now: Fixed.day(1))
        let oldBlock = phone.inPersonBlockRows(now: Fixed.day(1, 60))
        try phone.remove(.block, item: sam, now: Fixed.day(2))
        #expect(phone.takeInPerson(oldBlock, now: Fixed.day(102)) == 0, "the old block is older than the unblock held")
        #expect(phone.visible(.block).isEmpty)
        #expect(phone.removed(.block).map(\.item) == [sam])
        #expect(phone.inPersonBlockRows(now: Fixed.day(102)).count == 1, "and the unblock still passes on")
    }

    @Test func theNewerRowWinsWhicheverWayItCame() async throws {
        let ipad = try HouseholdDrawerDevice(HouseholdDrawerFakeCloud(), zone: .blocks)
        try await ipad.session.put(.block, item: sam, body: Data(), now: Fixed.day(3))
        #expect(await !ipad.session.takeInPerson([try blockRow(at: Fixed.day(2), state: .removed)], now: Fixed.day(3, 60)))
        #expect(await ipad.session.visible(.block).map(\.item) == [sam], "an older unblock does not undo a newer block")
    }

    @Test func onlyThisPersonsOwnBlocksPass() async throws {
        let ipad = try HouseholdDrawerDevice(HouseholdDrawerFakeCloud(), zone: .blocks)
        let now = Fixed.day(1)
        let foreign = [
            Fixed.row(.justYou, at: now, body: "milk").bytes,
            try blockRow(at: now, member: Fixed.otherMember),
            try blockRow(at: now, household: HouseholdID(unchecked: HouseholdUnitBytes.run(0x30, 16))),
            try blockRow(at: now, body: Data("x".utf8)),
            try blockRow(at: Fixed.day(3)),
            Data([1, 2, 3]),
        ]
        #expect(await !ipad.session.takeInPerson(foreign, now: now))
        #expect(await ipad.session.visible(.block).isEmpty)
        #expect(await ipad.session.removed(.block).isEmpty)

        let drawer = try HouseholdDrawerDevice(HouseholdDrawerFakeCloud(), zone: .drawer)
        try await drawer.put(Fixed.item, "milk", now: now)
        #expect(await drawer.session.inPersonBlockRows(now: now).isEmpty, "nothing of the drawer passes in person")
        #expect(await !drawer.session.takeInPerson([try blockRow(at: now)], now: now))
    }

    @Test func nothingPassesWhileTheHouseholdIsStopped() async throws {
        let phone = try HouseholdDrawerDevice(HouseholdDrawerFakeCloud(), zone: .blocks)
        try await phone.session.put(.block, item: sam, body: Data(), now: Fixed.day(1))
        phone.gate.close()
        #expect(await phone.session.inPersonBlockRows(now: Fixed.day(1)).isEmpty)
        #expect(await !phone.session.takeInPerson([try blockRow(at: Fixed.day(1, 10), state: .removed)], now: Fixed.day(1, 10)))
    }

    @Test func aRowTakenInPersonGoesUpToTheTakersZone() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let ipad = try HouseholdDrawerDevice(cloud, zone: .blocks)
        #expect(await ipad.session.takeInPerson([try blockRow(at: Fixed.day(1))], now: Fixed.day(1, 10)))
        _ = await ipad.session.refresh(now: Fixed.day(1, 20))
        let third = try HouseholdDrawerDevice(cloud, zone: .blocks)
        _ = await third.session.refresh(now: Fixed.day(1, 30))
        #expect(await third.session.visible(.block).map(\.item) == [sam])
    }

    // MARK: - The talk

    /// `me`'s talk with `partner`, brought to where it waits for the partner's `have`.
    private func atHave(_ room: HouseholdTodayRoom, with partner: String,
                        ownBlocks: [Data]) async -> (talk: HouseholdTodayTalk, side: HouseholdTodaySide, sent: [Data]) {
        let plain = await room.side("me")
        let side = HouseholdTodaySide(replica: plain.replica, board: plain.board, now: plain.now, ownBlocks: ownBlocks)
        var talk = HouseholdTodayTalk(partner: await room.key(partner))
        _ = talk.begin(side)
        let who = HouseholdTodayMessage.who(version: 1, reader: 1, household: side.replica.household,
                                            statements: Array(side.replica.roster.statements.keys))
        _ = talk.receive(who.encoded, side)
        let steps = talk.receive(HouseholdTodayMessage.statements([], more: false).encoded, side)
        let sent = steps.compactMap { if case .send(let data) = $0 { data } else { nil } }
        return (talk, side, sent)
    }

    @Test func blocksGoToOnesOwnOtherDeviceOnlyJustBeforeHave() async throws {
        let room = HouseholdTodayRoom(seed: 31)
        try await room.found(["me", "me/ipad", "sam"])
        let row = Data(repeating: 7, count: 90)
        let tooLarge = Data(repeating: 8, count: HouseholdTodayBounds.maxOwnBlockRowBytes + 1)
        let own = await atHave(room, with: "me/ipad", ownBlocks: [row, tooLarge])
        #expect(own.sent.map(\.first) == [6, 3])
        #expect(try HouseholdTodayMessage.decode(own.sent[0]) == .blocks([row]), "a row a `blocks` may not hold is left out")
        let other = await atHave(room, with: "sam", ownBlocks: [row])
        #expect(other.sent.map(\.first) == [3], "never to anybody else's device")
    }

    @Test func blocksAreTakenOnceFromOnesOwnDeviceAndFromNobodyElse() async throws {
        let room = HouseholdTodayRoom(seed: 32)
        try await room.found(["me", "me/ipad", "sam"])
        let rows = [Data(repeating: 7, count: 90)]
        var own = await atHave(room, with: "me/ipad", ownBlocks: [])
        #expect(own.talk.receive(HouseholdTodayMessage.blocks(rows).encoded, own.side) == [.keepBlocks(rows)])
        #expect(own.talk.receive(HouseholdTodayMessage.blocks(rows).encoded, own.side) == [.end(.outOfTurn)], "once")
        own = await atHave(room, with: "me/ipad", ownBlocks: [])
        #expect(own.talk.receive(HouseholdTodayMessage.blocks([]).encoded, own.side).isEmpty, "none is nothing to keep")
        #expect(!own.talk.isOver)
        var other = await atHave(room, with: "sam", ownBlocks: [])
        #expect(other.talk.receive(HouseholdTodayMessage.blocks(rows).encoded, other.side) == [.end(.outOfTurn)])
    }

    @Test func aBlocksMessageIsBounded() throws {
        let rows = [Data(repeating: 1, count: 90)]
        #expect(try HouseholdTodayMessage.decode(HouseholdTodayMessage.blocks(rows).encoded) == .blocks(rows))
        let many = Array(repeating: Data([1]), count: HouseholdTodayBounds.maxOwnBlocks + 1)
        #expect(throws: HouseholdDecodingError.overLimit) { try HouseholdTodayMessage.decode(HouseholdTodayMessage.blocks(many).encoded) }
        let large = [Data(repeating: 1, count: HouseholdTodayBounds.maxOwnBlockRowBytes + 1)]
        #expect(throws: HouseholdDecodingError.self) { try HouseholdTodayMessage.decode(HouseholdTodayMessage.blocks(large).encoded) }
        #expect(throws: HouseholdDecodingError.self) { try HouseholdTodayMessage.decode(HouseholdTodayMessage.blocks(rows).encoded + Data([0])) }
    }

    // MARK: - The desk

    @Test func twoOfOnesOwnDevicesHandEachOtherTheirBlocksAndNobodyElseIsHandedAny() async throws {
        let room = HouseholdTodayRoom(seed: 33)
        try await room.found(["me", "me/ipad", "sam"])
        let mine = HouseholdOwnBlocksFake([Data("phone".utf8)])
        let ipads = HouseholdOwnBlocksFake([Data("ipad".utf8)])
        let sams = HouseholdOwnBlocksFake([Data("sam".utf8)])
        await room.giveBlocks(mine, to: "me")
        await room.giveBlocks(ipads, to: "me/ipad")
        await room.giveBlocks(sams, to: "sam")

        let swap = await room.swap("me", "me/ipad")
        #expect(swap.kinds["me"] == [1, 2, 6, 3, 4, 5] && swap.kinds["me/ipad"] == [1, 2, 6, 3, 4, 5])
        #expect(swap.endings.allSatisfy { $0 == .finished(again: false) })
        #expect(await ipads.taken == [[Data("phone".utf8)]])
        #expect(await mine.taken == [[Data("ipad".utf8)]])
        #expect(await room.desk("me/ipad").takeBlocksArrived())
        #expect(await !room.desk("me/ipad").takeBlocksArrived(), "said once")

        let other = await room.swap("me", "sam")
        #expect(other.kinds["me"] == [1, 2, 3, 4, 5] && other.kinds["sam"] == [1, 2, 3, 4, 5])
        #expect(await sams.taken.isEmpty)
        #expect(await mine.taken.count == 1)
        #expect(await !room.desk("sam").takeBlocksArrived())
    }
}
