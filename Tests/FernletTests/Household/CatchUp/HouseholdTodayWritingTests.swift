// HouseholdTodayWritingTests.swift
// What this device writes on the board itself (household step 3a): stamps, how long a row is kept, and who
// may pass it on, above all once this person has blocked somebody.

import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdTodayWritingTests {
    private static let start = HouseholdTodayHouse.start
    private static let day = HouseholdTodayHouse.day
    private var now: Date { Self.start + 3_600 }

    private func sign(_ draft: HouseholdTodayDraft, _ person: HouseholdUnitPerson) throws -> HouseholdTodayRow {
        try draft.signed(with: try person.signature(over: draft.transcript))
    }

    @Test func aDishOfMineGoesOnTheBoardAndOutwins() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let item = HouseholdItemID.random()
        let first = try sign(try board.draft(.dish, item: item, body: Data("one".utf8), rank: 1, keepUntil: now + 4 * Self.day,
                                             hasBlockedSomeone: false, now: now), house.mine)
        let isOn = board.put(first, roster: house.view, now: now)
        #expect(isOn)
        #expect(first.header.passing == .anyone && first.header.owner == house.mine.member)
        // The same second, and a wall clock that went back: still newer.
        let second = try sign(try board.draft(.dish, item: item, body: Data("two".utf8), rank: 1, keepUntil: now + 4 * Self.day,
                                              hasBlockedSomeone: false, now: now - 900), house.mine)
        #expect(board.put(second, roster: house.view, now: now) && board.heldBytes == [second.bytes])
        // Only what this device signed, in this household, while it is in.
        let his = try house.row(by: house.sam, item: item)
        let tookHis = board.put(his, roster: house.view, now: now)
        #expect(!tookHis)
        var elsewhere = house.board(of: house.stranger)
        #expect(!elsewhere.put(try house.row(by: house.stranger, item: item), roster: house.view, now: now))
    }

    @Test func aWalkGoesOnlyFromThisDevice() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let walk = try board.draft(.walk, item: HouseholdItemID.random(), body: Data(), keepUntil: now + Self.day, hasBlockedSomeone: false, now: now)
        #expect(walk.header.passing == .writerOnly)
    }

    @Test func aStateIsKeptADayLongerThanItsDishAndGoesNoFurther() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let open = try house.row(by: house.rae, item: HouseholdItemID.random(), keepDays: 4)
        let own = try house.row(by: house.rae, item: HouseholdItemID.random(), keepDays: 7, passing: .ownersDevices)
        _ = board.take([open.bytes, own.bytes], from: house.rae.device, roster: house.view, now: now)
        let one = try board.draftState(.gone, owner: house.rae.member, item: open.header.item, hasBlockedSomeone: false, now: now)
        #expect(one.header.keepUntil == open.header.keepUntil + 86_400_000 && one.header.passing == .anyone)
        #expect(one.header.dishState == .gone && one.author == house.mine.member)
        let two = try board.draftState(.fridge, owner: house.rae.member, item: own.header.item, hasBlockedSomeone: false, now: now)
        #expect(two.header.passing == .ownersDevices, "as far as the dish itself")
        #expect(two.header.keepUntil <= two.header.stamp.milliseconds + HouseholdTodayBounds.maxKeepMilliseconds)
        #expect(throws: HouseholdTodayError.noSuchDish) {
            try board.draftState(.gone, owner: house.rae.member, item: HouseholdItemID.random(), hasBlockedSomeone: false, now: now)
        }
    }

    /// While I have somebody blocked only my own devices hand out what I write. What I say of Rae's dish would
    /// go on through her phone, so it goes from this device alone.
    @Test func whileSomebodyIsBlockedOnlyMyDevicesHandOutWhatIWrite() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let hers = try house.row(by: house.rae, item: HouseholdItemID.random())
        _ = board.take([hers.bytes], from: house.rae.device, roster: house.view, now: now)
        let dish = try sign(try board.draft(.dish, item: HouseholdItemID.random(), body: Data(), keepUntil: now + Self.day,
                                            hasBlockedSomeone: true, now: now), house.mine)
        let gone = try sign(try board.draftState(.gone, owner: house.rae.member, item: hers.header.item, hasBlockedSomeone: true, now: now), house.mine)
        #expect(dish.header.passing == .ownersDevices && gone.header.passing == .writerOnly)
        var raes = house.board(of: house.rae)
        _ = raes.take([hers, dish, gone].map(\.bytes), from: house.mine.device, roster: house.view, now: now)
        #expect(raes.heldBytes == [hers.bytes, dish.bytes, gone.bytes], "Rae has it all from me")
        let onward = raes.rows(lackedBy: [], partner: house.sam.device, roster: house.view, byteLimit: .max, now: now).rows
        #expect(onward == [hers], "and Sam gets nothing of mine from her")
    }

    @Test func blockingWritesMyLiveRowsAgain() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let dish = try house.row(by: house.mine, item: HouseholdItemID.random(), counter: 3, rank: 2, body: Data("soup".utf8))
        let ipads = try house.row(by: house.ipad, owner: house.mine.member, item: HouseholdItemID.random())
        let over = try house.row(by: house.mine, item: HouseholdItemID.random(), keepDays: 0.01)
        let hers = try house.row(by: house.rae, item: HouseholdItemID.random())
        let mineOfHers = try house.state(.off, of: hers, by: house.mine, at: Self.start + 300)
        let hersOfMine = try house.state(.fridge, of: dish, by: house.rae, at: Self.start + 300)
        let walk = try house.row("walk", by: house.mine, item: HouseholdItemID.random(), passing: .writerOnly)
        let rows = [dish, ipads, over, hers, mineOfHers, hersOfMine, walk]
        for row in rows { board.held[HouseholdTodayName(row)] = HouseholdTodayBoard.Held(row) }
        let drafts = board.draftsAfterBlocking(now: now)
        #expect(Set(drafts.map(\.header.item)) == [dish.header.item, ipads.header.item, hers.header.item])
        #expect(drafts.allSatisfy { $0.author == house.mine.member && $0.device == house.mine.device })
        for draft in drafts { #expect(board.put(try sign(draft, house.mine), roster: house.view, now: now)) }
        let again = try #require(board.held[HouseholdTodayName(dish)]?.row)
        #expect(again.header.passing == .ownersDevices && again.header.rank == 2 && again.body == dish.body)
        #expect(again.header.stamp.milliseconds == dish.header.stamp.milliseconds && again.header.stamp.counter == 4)
        #expect(again.header.keepUntil == dish.header.keepUntil)
        #expect(board.held[HouseholdTodayName(mineOfHers)]?.row.header.passing == .writerOnly)
        #expect(board.holds(hers) && board.holds(hersOfMine) && board.holds(walk), "nobody else's row, and nothing stricter already")
        #expect(board.draftsAfterBlocking(now: now).isEmpty, "once is enough")
    }

    /// I block somebody after Rae said, where I could not hear it, that the dish is gone: it stays gone.
    @Test func writingAgainUndoesNothingSaidMeanwhile() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let dish = try house.row(by: house.mine, item: HouseholdItemID.random())
        let fridge = try house.state(.fridge, of: dish, by: house.mine, at: Self.start + 200)
        _ = board.put(dish, roster: house.view, now: now)
        _ = board.put(fridge, roster: house.view, now: now)
        let gone = try house.state(.gone, of: dish, by: house.rae, at: Self.start + 300)
        for draft in board.draftsAfterBlocking(now: now) { _ = board.put(try sign(draft, house.mine), roster: house.view, now: now) }
        #expect(board.take([gone.bytes], from: house.rae.device, roster: house.view, now: now).taken == 1)
        // The other way round too, on her phone.
        var hers = house.board(of: house.rae)
        _ = hers.put(gone, roster: house.view, now: now)
        let states = board.draftsAfterBlocking(now: now)
        #expect(states.isEmpty)
        let mine = try #require(board.held.values.first { !$0.isState })
        _ = hers.take([mine.row.bytes, fridge.bytes], from: house.mine.device, roster: house.view, now: now)
        #expect(hers.holds(gone))
        for phone in [board, hers] { #expect(phone.shown(.dishState, blocked: [], now: now) == [gone]) }
    }

    /// Both my devices write the same rows again at once: the copies settle.
    @Test func bothDevicesMayWriteAgainAtOnce() async throws {
        let house = try await HouseholdTodayHouse()
        let dish = try house.row(by: house.mine, item: HouseholdItemID.random())
        var phone = house.board()
        var ipad = house.board(of: house.ipad)
        _ = phone.put(dish, roster: house.view, now: now)
        _ = ipad.take([dish.bytes], from: house.mine.device, roster: house.view, now: now)
        for draft in phone.draftsAfterBlocking(now: now) { _ = phone.put(try sign(draft, house.mine), roster: house.view, now: now) }
        for draft in ipad.draftsAfterBlocking(now: now) { _ = ipad.put(try sign(draft, house.ipad), roster: house.view, now: now) }
        let fromPhone = phone.held.values.map(\.row.bytes)
        _ = phone.take(ipad.held.values.map(\.row.bytes), from: house.ipad.device, roster: house.view, now: now)
        _ = ipad.take(fromPhone, from: house.mine.device, roster: house.view, now: now)
        #expect(phone.heldBytes == ipad.heldBytes && phone.count == 1)
    }

    /// This device's clock was three days ahead while it wrote, and is right again: what it writes now counts.
    @Test func whatWasWrittenWithAWrongClockStandsInNoOnesWay() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let item = HouseholdItemID.random()
        let wrong = now + 3 * Self.day
        let early = try sign(try board.draft(.dish, item: item, body: Data(), rank: 2, keepUntil: wrong + Self.day, hasBlockedSomeone: false,
                                             now: wrong), house.mine)
        let isEarlyOn = board.put(early, roster: house.view, now: wrong)
        #expect(isEarlyOn)
        #expect(board.rows(lackedBy: [], partner: house.sam.device, roster: house.view, byteLimit: .max, now: now).rows.isEmpty,
                "nobody would take it, so it is not offered")
        let right = try sign(try board.draft(.dish, item: item, body: Data(), rank: 1, keepUntil: now + Self.day, hasBlockedSomeone: false,
                                             now: now), house.mine)
        #expect(!right.header.stamp.isHeld(at: now) && board.put(right, roster: house.view, now: now))
        #expect(board.heldBytes == [right.bytes])
    }
}
