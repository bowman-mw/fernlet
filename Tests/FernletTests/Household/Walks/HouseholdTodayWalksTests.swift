// HouseholdTodayWalksTests.swift
// Walks together (household step 4c), the core: who a walk and a join may go to and come from, what a phone offers to join
// and for how long, and who joined. On 3a's household of signed rows (`HouseholdTodayHouse`) and room of simulated phones
// (`HouseholdTodayRoom`).

import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdTodayWalksTests {
    private static let start = HouseholdTodayHouse.start
    private static let quarter: UInt64 = 15 * 60 * 1000
    private var now: Date { Self.start + 3_600 }

    /// A walk as its walker's device writes it: open, kept until 15 minutes after `at`.
    private func walk(_ house: HouseholdTodayHouse, by device: HouseholdUnitPerson, item: HouseholdItemID, at: Date,
                      value: UInt8 = HouseholdTodayWalk.open, keepUntil: UInt64? = nil) throws -> HouseholdTodayRow {
        let milliseconds = UInt64(at.timeIntervalSince1970 * 1000)
        return try house.row("walk", by: device, item: item, at: at, value: value, passing: .writerOnly, body: HouseholdTodayWalk.body,
                             keepUntil: keepUntil ?? milliseconds + Self.quarter)
    }

    /// That `joiner` joined `owner`'s walk, as the joiner's device writes it.
    private func join(_ house: HouseholdTodayHouse, by joiner: HouseholdUnitPerson, of owner: HouseholdMemberID, item: HouseholdItemID,
                      at: Date, passing: HouseholdTodayPassing = .writerOnly) throws -> HouseholdTodayRow {
        let milliseconds = UInt64(at.timeIntervalSince1970 * 1000)
        return try house.row("walk-join", by: joiner, owner: owner, item: item, at: at, passing: passing, body: HouseholdTodayWalk.body,
                             keepUntil: milliseconds + Self.quarter)
    }

    /// What `board` hands `partner`, and whether it tells it of anything.
    private func given(_ board: HouseholdTodayBoard, to partner: HouseholdUnitPerson, _ house: HouseholdTodayHouse,
                       at: Date) -> (rows: Set<Data>, told: Int) {
        let rows = board.rows(lackedBy: [], partner: partner.device, roster: house.view, byteLimit: .max, now: at).rows
        return (Set(rows.map(\.bytes)), board.list(for: partner.device, roster: house.view, now: at).count)
    }

    // MARK: - Who a walk and a join go to

    /// A walk goes from the walker's phone to a housemate, never to the walker's own iPad, which doesn't take it either.
    @Test func aWalkNeverGoesToNorComesFromTheWalkersOtherDevice() async throws {
        let house = try await HouseholdTodayHouse()
        let at = Self.start + 100
        let mine = try walk(house, by: house.mine, item: HouseholdItemID.random(), at: at)
        var phone = house.board()
        let isPut = phone.put(mine, roster: house.view, now: at)
        #expect(isPut)
        let toIPad = given(phone, to: house.ipad, house, at: at)
        #expect(toIPad.rows.isEmpty && toIPad.told == 0, "not even named to my iPad")
        let toSam = given(phone, to: house.sam, house, at: at)
        #expect(toSam.rows == [mine.bytes] && toSam.told == 1)
        var ipad = house.board(of: house.ipad)
        #expect(ipad.take([mine.bytes], from: house.mine.device, roster: house.view, now: at).taken == 0)
        var sam = house.board(of: house.sam)
        #expect(sam.take([mine.bytes], from: house.mine.device, roster: house.view, now: at).taken == 1)
        #expect(given(sam, to: house.ipad, house, at: at).rows.isEmpty && given(sam, to: house.rae, house, at: at).rows.isEmpty)
        // The walker's iPad's own walk is no more the phone's.
        let theirs = try walk(house, by: house.ipad, item: HouseholdItemID.random(), at: at)
        #expect(phone.take([theirs.bytes], from: house.ipad.device, roster: house.view, now: at).taken == 0)
        #expect(throws: (any Error).self) { try house.row("walk", by: house.sam, item: HouseholdItemID.random(), passing: .anyone) }
    }

    /// A join goes from the joiner's device to the walker's devices, and to nobody else, by nobody else.
    @Test func aJoinGoesFromItsWriterToTheWalkersDevicesOnly() async throws {
        let house = try await HouseholdTodayHouse()
        let at = Self.start + 100
        let joined = try join(house, by: house.sam, of: house.mine.member, item: HouseholdItemID.random(), at: at)
        var sam = house.board(of: house.sam)
        let isPut = sam.put(joined, roster: house.view, now: at)
        #expect(isPut)
        #expect(given(sam, to: house.mine, house, at: at).rows == [joined.bytes])
        #expect(given(sam, to: house.ipad, house, at: at).rows == [joined.bytes])
        let toRae = given(sam, to: house.rae, house, at: at)
        #expect(toRae.rows.isEmpty && toRae.told == 0, "a third person isn't even told of it")
        var rae = house.board(of: house.rae)
        #expect(rae.take([joined.bytes], from: house.sam.device, roster: house.view, now: at).taken == 0)
        var phone = house.board()
        #expect(phone.take([joined.bytes], from: house.sam.device, roster: house.view, now: at).taken == 1)
        #expect(given(phone, to: house.ipad, house, at: at).rows.isEmpty && given(phone, to: house.rae, house, at: at).rows.isEmpty)
        var ipad = house.board(of: house.ipad)
        #expect(ipad.take([joined.bytes], from: house.mine.device, roster: house.view, now: at).taken == 0, "only from its writer")
    }

    /// Nobody joins their own walk, and a join that anybody could pass on is no join.
    @Test func aJoinOfOnesOwnWalkOrPassedByAnyoneIsRefused() async throws {
        let house = try await HouseholdTodayHouse()
        let item = HouseholdItemID.random()
        #expect(throws: (any Error).self) { try join(house, by: house.sam, of: house.sam.member, item: item, at: Self.start) }
        #expect(throws: (any Error).self) { try join(house, by: house.sam, of: house.mine.member, item: item, at: Self.start, passing: .anyone) }
        var board = house.board()
        var refused: HouseholdTodayError?
        do { _ = try board.draftJoin(owner: house.mine.member, item: item, keepUntil: now, now: now) } catch { refused = error }
        #expect(refused == .malformed)
        let draft = try board.draftJoin(owner: house.sam.member, item: item, keepUntil: now + 900, now: now)
        #expect(draft.header.passing == .writerOnly && draft.body == HouseholdTodayWalk.body)
    }

    // MARK: - What a phone offers to join

    /// Open only: over, and any value this build doesn't know, read as over. Never one's own, never by a device that isn't the walker's.
    @Test func onlyAnOpenWalkOfSomebodyElsesIsOffered() async throws {
        let house = try await HouseholdTodayHouse()
        let at = Self.start + 100
        var sam = house.board(of: house.sam)
        let rows = try [HouseholdTodayWalk.open, HouseholdTodayWalk.over, 0, 3].map {
            try walk(house, by: house.mine, item: HouseholdItemID.random(), at: at, value: $0)
        }
        #expect(sam.take(rows.map(\.bytes), from: house.mine.device, roster: house.view, now: at).taken == 4)
        let offers = sam.walksToJoin(roster: house.view, blocked: [], now: at + 60)
        #expect(offers == [HouseholdWalkOffer(owner: house.mine.member, device: house.mine.device, item: rows[0].header.item, started: at)])
        #expect(house.board().walksToJoin(roster: house.view, blocked: [], now: at).isEmpty)
        let own = try walk(house, by: house.sam, item: HouseholdItemID.random(), at: at)
        let isPut = sam.put(own, roster: house.view, now: at)
        #expect(isPut)
        #expect(sam.walksToJoin(roster: house.view, blocked: [], now: at + 60).count == 1, "not Sam's own")
        // The same walk written again as over: gone.
        let closed = try walk(house, by: house.mine, item: rows[0].header.item, at: at + 30, value: HouseholdTodayWalk.over)
        _ = sam.take([closed.bytes], from: house.mine.device, roster: house.view, now: at + 30)
        #expect(sam.walksToJoin(roster: house.view, blocked: [], now: at + 60).isEmpty)
    }

    /// 15 minutes from its start, whatever a changed app says it keeps it for; a join is kept 15 minutes too.
    @Test func aWalkIsOfferedForFifteenMinutes() async throws {
        let house = try await HouseholdTodayHouse()
        let at = Self.start + 100
        let stamp = UInt64(at.timeIntervalSince1970 * 1000)
        let honest = try walk(house, by: house.mine, item: HouseholdItemID.random(), at: at)
        let long = try walk(house, by: house.rae, item: HouseholdItemID.random(), at: at, keepUntil: stamp + 7 * 86_400_000)
        var sam = house.board(of: house.sam)
        _ = sam.take([honest.bytes], from: house.mine.device, roster: house.view, now: at)
        _ = sam.take([long.bytes], from: house.rae.device, roster: house.view, now: at)
        #expect(sam.walksToJoin(roster: house.view, blocked: [], now: at + 14 * 60).count == 2)
        #expect(sam.walksToJoin(roster: house.view, blocked: [], now: at + 15 * 60).isEmpty)
        let joined = try join(house, by: house.sam, of: house.mine.member, item: honest.header.item, at: at)
        var phone = house.board()
        _ = phone.take([joined.bytes], from: house.sam.device, roster: house.view, now: at)
        #expect(phone.joiners(of: honest.header.item, roster: house.view, blocked: [], now: at + 14 * 60) == [house.sam.member])
        #expect(phone.joiners(of: honest.header.item, roster: house.view, blocked: [], now: at + 15 * 60).isEmpty)
    }

    /// Somebody blocked is not offered and doesn't count as joined, whoever blocked whom.
    @Test func blockedPeopleAreNeitherOfferedNorCounted() async throws {
        let house = try await HouseholdTodayHouse()
        let at = Self.start + 100
        let mine = try walk(house, by: house.mine, item: HouseholdItemID.random(), at: at)
        var sam = house.board(of: house.sam)
        _ = sam.take([mine.bytes], from: house.mine.device, roster: house.view, now: at)
        #expect(sam.walksToJoin(roster: house.view, blocked: [house.mine.member], now: at).isEmpty)
        #expect(sam.walksToJoin(roster: house.view, blocked: [house.rae.member], now: at).count == 1)
        var phone = house.board()
        for joiner in [house.sam, house.rae] {
            let joined = try join(house, by: joiner, of: house.mine.member, item: mine.header.item, at: at)
            _ = phone.take([joined.bytes], from: joiner.device, roster: house.view, now: at)
        }
        #expect(phone.joiners(of: mine.header.item, roster: house.view, blocked: [house.sam.member], now: at) == [house.rae.member])
    }

    /// In the order they joined, and seven at most: eight walk together.
    @Test func atMostSevenJoin() async throws {
        var house = try await HouseholdTodayHouse()
        let item = HouseholdItemID.random()
        let people = (0 ..< 8).map { _ in HouseholdUnitPerson() }
        for (index, person) in people.enumerated() {
            house.me.replica.take(handedOver: [try house.letIn(person, by: house.mine, at: Self.start + 10 + Double(index))], now: now)
        }
        var phone = house.board()
        for (index, person) in people.reversed().enumerated() {
            let joined = try join(house, by: person, of: house.mine.member, item: item, at: Self.start + 900 - Double(index))
            #expect(phone.take([joined.bytes], from: person.device, roster: house.view, now: Self.start + 900).taken == 1)
        }
        let joiners = phone.joiners(of: item, roster: house.view, blocked: [], now: Self.start + 960)
        #expect(joiners == people.prefix(7).map(\.member))
        #expect(phone.joiners(of: HouseholdItemID.random(), roster: house.view, blocked: [], now: Self.start + 960).isEmpty)
    }

    // MARK: - On phones in a room

    /// Mike walks; his iPad never hears of it, Sam and Rae join, each once; Rae never hears of Sam's join; Mike ends it and it goes.
    @Test @MainActor func walkingTogetherInARoom() async throws {
        let room = HouseholdTodayRoom(seed: 7)
        try await room.found(["mike", "sam", "rae", "mike/ipad"])
        var desks: [String: HouseholdTodayWalkDesk] = [:]
        for label in ["mike", "sam", "rae", "mike/ipad"] {
            desks[label] = HouseholdTodayWalkDesk(today: await room.desk(label), session: await room.phone(label).session)
        }
        let mike = try #require(desks["mike"]), sam = try #require(desks["sam"]), rae = try #require(desks["rae"])
        let ipad = try #require(desks["mike/ipad"])
        let wrote = WalkWrites()
        mike.onWrote = { wrote.count += 1 }
        let item = HouseholdItemID.random(), began = await room.now
        #expect(await mike.offerWalk(item, startedAt: began, now: began) && wrote.count == 1)
        _ = await room.swap("mike", "mike/ipad")
        #expect(await ipad.walksToJoin(now: began + 60).isEmpty)
        #expect(await room.held("mike/ipad").isEmpty)
        #expect(await mike.walksToJoin(now: began + 60).isEmpty, "not his own")
        _ = await room.swap("mike", "sam")
        let mikeMember = await room.phone("mike").member, mikeKey = await room.key("mike")
        #expect(await sam.walksToJoin(now: began + 60) == [HouseholdWalkOffer(owner: mikeMember, device: mikeKey, item: item, started: began)])
        #expect(await sam.joinWalk(of: mikeMember, item: item, now: began + 60))
        #expect(await sam.joinWalk(of: mikeMember, item: item, now: began + 90))
        #expect(await room.held("sam").count == 2, "the walk and one join")
        _ = await room.swap("sam", "rae")
        #expect(await room.held("rae").isEmpty, "neither the walk nor Sam's join from Sam")
        _ = await room.swap("sam", "mike")
        let samMember = await room.phone("sam").member, raeMember = await room.phone("rae").member
        #expect(await mike.joiners(of: item, now: began + 120) == [samMember])
        _ = await room.swap("mike", "rae")
        #expect(await rae.joinWalk(of: mikeMember, item: item, now: began + 180))
        _ = await room.swap("rae", "mike")
        #expect(await mike.joiners(of: item, now: began + 200) == [samMember, raeMember])
        #expect(await mike.closeWalk(item, now: began + 300) && wrote.count == 2)
        #expect(await !mike.closeWalk(item, now: began + 310), "already over")
        _ = await room.swap("mike", "sam")
        #expect(await sam.walksToJoin(now: began + 320).isEmpty)
        #expect(await !sam.joinWalk(of: mikeMember, item: item, now: began + 320))
        try await room.block("sam", by: "mike")
        #expect(await mike.joiners(of: item, now: began + 330) == [raeMember])
    }
}

/// How often a walk desk said it wrote something.
@MainActor private final class WalkWrites {
    var count = 0
}
