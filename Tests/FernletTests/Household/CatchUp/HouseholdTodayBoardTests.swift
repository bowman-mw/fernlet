// HouseholdTodayBoardTests.swift
// What one device holds of what passes only in person (household step 3a): that every phone ends with the
// same rows whatever order they came in, that nobody can push out what is somebody else's, and who may
// write once a device is out, unknown or blocked.

import FernletCrypto
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdTodayBoardTests {
    private static let start = HouseholdTodayHouse.start
    private static let day = HouseholdTodayHouse.day
    private var now: Date { Self.start + 3_600 }

    /// Takes rows from Sam's phone in pieces of random size.
    private func take(_ rows: [HouseholdTodayRow], into board: inout HouseholdTodayBoard, _ house: HouseholdTodayHouse,
                      now: Date, using random: inout HouseholdUnitSeededGenerator) {
        var left = rows[...]
        while !left.isEmpty {
            let piece = left.prefix(Int.random(in: 1 ... 9, using: &random))
            left = left.dropFirst(piece.count)
            _ = board.take(piece.map(\.bytes), from: house.sam.device, roster: house.view, now: now)
        }
    }

    /// The same rows in many orders, with repeats, and a part of them first and then all: always the same board.
    private func expectOneOutcome(_ rows: [HouseholdTodayRow], _ house: HouseholdTodayHouse, rounds: Int = 24,
                                  sourceLocation: SourceLocation = #_sourceLocation) -> Set<Data> {
        var first: Set<Data>?
        for seed in 0 ..< rounds {
            var random = HouseholdUnitSeededGenerator(seed: UInt64(seed))
            var order = rows.shuffled(using: &random)
            switch seed % 3 {
            case 1: order += rows.shuffled(using: &random).prefix(rows.count / 2)
            case 2: order = Array(order.prefix(Int.random(in: 0 ... rows.count, using: &random))) + rows.shuffled(using: &random)
            default: break
            }
            var board = house.board()
            take(order, into: &board, house, now: now, using: &random)
            if first == nil { first = board.heldBytes }
            let isSame = board.heldBytes == first
            #expect(isSame, "order \(seed) ends differently", sourceLocation: sourceLocation)
        }
        return first ?? []
    }

    // MARK: - The names two phones compare rows by

    /// Worked out by hand from the layout, in another language.
    @Test func theNamesAndTheMarkAreFrozen() throws {
        let household = HouseholdID(unchecked: HouseholdUnitBytes.run(0x10, 16))
        let author = HouseholdMemberID(unchecked: HouseholdUnitBytes.run(0xa0, 16))
        let other = HouseholdMemberID(unchecked: HouseholdUnitBytes.run(0xd0, 16))
        let item = HouseholdItemID(unchecked: HouseholdUnitBytes.run(0xb0, 16))
        let dish = HouseholdTodayName(household: household, kind: HouseholdRowKind(.dish), owner: author, item: item, author: author)
        #expect(HouseholdUnitBytes.hex(dish.bytes) == "88a7e532b23a28dd12e9f6e377af76ff")
        for writer in [author, other] {
            let state = HouseholdTodayName(household: household, kind: HouseholdRowKind(.dishState), owner: other, item: item, author: writer)
            #expect(HouseholdUnitBytes.hex(state.bytes) == "08b6ba6111d02ddc90fad2a45edfb760", "one place, whoever says it")
        }
        #expect(FernletCryptoPurpose.Hash.householdTodayKeyV1.rawValue == "fernlet.household.today-key.hash.v1")
        #expect(HouseholdTodayEntry.byteCount == 41)
    }

    @Test func aMarkIsOfTheVeryRow() async throws {
        let house = try await HouseholdTodayHouse()
        let item = HouseholdItemID.random()
        let one = try house.row(by: house.sam, item: item)
        let two = try house.row(by: house.sam, item: item, body: Data("x".utf8))
        #expect(HouseholdTodayMark(one).name == HouseholdTodayMark(two).name)
        #expect(HouseholdTodayMark(one).check != HouseholdTodayMark(two).check)
    }

    // MARK: - Any order, any repeat

    @Test func aBusyDayEndsTheSameInAnyOrder() async throws {
        let house = try await HouseholdTodayHouse()
        var random = HouseholdUnitSeededGenerator(seed: 77)
        let people = [house.mine, house.ipad, house.sam, house.rae]
        var rows: [HouseholdTodayRow] = []
        for index in 0 ..< 12 {
            let cook = people[index % people.count]
            let item = HouseholdItemID.random()
            for _ in 0 ..< 3 {
                rows.append(try house.row(by: cook, item: item, at: Self.start + Double.random(in: 0 ... 5, using: &random).rounded(),
                                          counter: UInt32.random(in: 0 ... 1, using: &random), rank: UInt8.random(in: 0 ... 2, using: &random),
                                          body: Data("\(index)".utf8)))
            }
            for _ in 0 ..< 3 {
                let writer = people[Int.random(in: 0 ..< people.count, using: &random)]
                let value = HouseholdTodayDishState(rawValue: UInt8.random(in: 1 ... 4, using: &random)) ?? .gone
                rows.append(try house.state(value, of: rows[rows.count - 1].header.kind.today == .dish ? rows[rows.count - 1] : rows[rows.count - 2],
                                            by: writer, at: Self.start + Double.random(in: 0 ... 3, using: &random).rounded()))
            }
        }
        // Something a later build adds, by its owner and by somebody else.
        let picnic = HouseholdItemID.random()
        rows.append(try house.row("picnic", by: house.rae, item: picnic, body: Data("hers".utf8)))
        rows.append(try house.row("picnic", by: house.sam, owner: house.rae.member, item: picnic, rank: 255, body: Data("his".utf8)))
        let outcome = expectOneOutcome(rows, house, rounds: 60)
        #expect(outcome.count == 12 + 12 + 2)
    }

    /// Equal rank and stamp, and the very same fields: the bytes decide, the same way everywhere.
    @Test func aTieIsBrokenByTheBytes() async throws {
        let house = try await HouseholdTodayHouse()
        let item = HouseholdItemID.random()
        let twins = try (0 ..< 5).map { try house.row(by: house.sam, item: item, body: Data([UInt8($0)])) }
        let outcome = expectOneOutcome(twins, house)
        #expect(outcome == [twins.map(\.bytes).max { $0.lexicographicallyPrecedes($1) }])
    }

    @Test func aHigherRankWinsBeforeANewerStamp() async throws {
        let house = try await HouseholdTodayHouse()
        let item = HouseholdItemID.random()
        let allDone = try house.row(by: house.sam, item: item, at: Self.start, rank: HouseholdTodayRank.allDone, body: Data("recipe".utf8))
        let logged = try house.row(by: house.sam, item: item, at: Self.start + 900, rank: HouseholdTodayRank.loggedMeal, body: Data("meal".utf8))
        #expect(expectOneOutcome([allDone, logged], house) == [allDone.bytes])
        let better = try house.row(by: house.sam, item: item, at: Self.start + 901, rank: HouseholdTodayRank.allDone)
        #expect(expectOneOutcome([allDone, logged, better], house) == [better.bytes])
    }

    /// Of a dish's state the newest stands, whatever rank a changed app gives its own.
    @Test func theNewestStateStandsWhateverItsRank() async throws {
        let house = try await HouseholdTodayHouse()
        let dish = try house.row(by: house.sam, item: HouseholdItemID.random())
        let loud = try house.row("dish-state", by: house.rae, owner: house.sam.member, item: dish.header.item, at: Self.start + 200,
                                 rank: 255, value: 1)
        let gone = try house.state(.gone, of: dish, by: house.ipad, at: Self.start + 300)
        #expect(expectOneOutcome([dish, loud, gone], house) == [dish.bytes, gone.bytes])
    }

    // MARK: - At the bounds

    /// Sam made 40 things. Whatever a phone meets first, it ends with his 24 that count most.
    @Test func pastTheCountEveryPhoneEndsWithTheSameTwentyFour() async throws {
        let house = try await HouseholdTodayHouse()
        var rows: [HouseholdTodayRow] = []
        for index in 0 ..< 40 {
            let item = HouseholdItemID.random()
            rows.append(try house.row(by: house.sam, item: item, at: Self.start + Double(index * 7 % 40), rank: UInt8(index % 3)))
            // A second version of some, so that what had no room at first may count more later.
            if index % 4 == 0 { rows.append(try house.row(by: house.sam, item: item, at: Self.start + 100 + Double(index), rank: 2)) }
        }
        let hers = try house.row(by: house.rae, item: HouseholdItemID.random(), at: Self.start - 1_000)
        let outcome = expectOneOutcome(rows + [hers], house, rounds: 45)
        #expect(outcome.count == HouseholdTodayBounds.maxItemsPerMember + 1 && outcome.contains(hers.bytes))
    }

    /// The same at the bytes: large bodies of many sizes, more than a person's megabyte of them.
    @Test func pastTheBytesEveryPhoneEndsWithTheSameRows() async throws {
        let house = try await HouseholdTodayHouse()
        var random = HouseholdUnitSeededGenerator(seed: 5)
        let rows = try (0 ..< 30).map { index in
            try house.row(by: house.sam, item: HouseholdItemID.random(), at: Self.start + Double(index * 11 % 30),
                          body: Data(count: Int.random(in: 10_000 ... HouseholdTodayBounds.maxBodyBytes, using: &random)))
        }
        let outcome = expectOneOutcome(rows, house)
        let bytes = outcome.reduce(0) { $0 + $1.count }
        #expect(bytes <= HouseholdTodayBounds.maxBytesPerMember && bytes > HouseholdTodayBounds.bytesPerMemberBeforeTheLast)
        let newest = try #require(rows.max { $0.header.stamp < $1.header.stamp })
        #expect(outcome.contains(newest.bytes), "the newest dish is never the one left out")
    }

    /// One member can fill only their own share, with dishes or with anything else, whoever's they say it is.
    @Test func aFloodMovesNothingOfAnybodyElses() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let hers = try (0 ..< 5).map { try house.row(by: house.rae, item: HouseholdItemID.random(), at: Self.start + Double($0)) }
        _ = board.take(hers.map(\.bytes), from: house.rae.device, roster: house.view, now: now)
        let big = Data(count: HouseholdTodayBounds.maxBodyBytes)
        for round in 0 ..< 6 {
            let flood = try (0 ..< 20).map { index in
                try house.row(index % 2 == 0 ? "dish" : "thing-\(index)", by: house.sam, owner: index % 2 == 0 ? nil : house.rae.member,
                              item: HouseholdItemID.random(), at: Self.start + Double(1_000 + round), rank: 255, body: big)
            }
            _ = board.take(flood.map(\.bytes), from: house.sam.device, roster: house.view, now: now)
        }
        #expect(hers.allSatisfy(board.holds))
        let his = board.held.values.filter { $0.row.author == house.sam.member }
        #expect(his.count <= HouseholdTodayBounds.maxItemsPerMember)
        #expect(his.reduce(0) { $0 + $1.row.bytes.count } <= HouseholdTodayBounds.maxBytesPerMember)
    }

    /// States of dishes nobody has: 32 of one person's, and they move no dish and nobody else's state.
    @Test func aFloodOfStatesMovesNoDishAndNobodyElsesState() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let dish = try house.row(by: house.rae, item: HouseholdItemID.random())
        let fridge = try house.state(.fridge, of: dish, by: house.rae, at: Self.start + 200)
        let early = try house.row("dish-state", by: house.rae, owner: house.mine.member, item: HouseholdItemID.random(), keepDays: 5, value: 1)
        _ = board.take([dish, fridge, early].map(\.bytes), from: house.rae.device, roster: house.view, now: now)
        var flood: [HouseholdTodayRow] = []
        for index in 0 ..< 300 {
            flood.append(try house.row("dish-state", by: house.sam, owner: house.rae.member, item: HouseholdItemID.random(),
                                       at: Self.start + 1_000 + Double(index), keepDays: 5, value: 4))
        }
        _ = board.take(flood.map(\.bytes), from: house.sam.device, roster: house.view, now: now)
        #expect([dish, fridge, early].allSatisfy(board.holds))
        let his = board.held.values.filter { $0.row.author == house.sam.member }.map(\.row.bytes)
        #expect(Set(his) == Set(flood.suffix(HouseholdTodayBounds.maxWaitingStatesPerMember).map(\.bytes)), "his newest 32")
    }

    /// A state of a dish that is here counts against nobody, so Sam can say what became of every dish there is.
    @Test func aStateOfADishThatIsHereCountsAgainstNobody() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        var rows: [HouseholdTodayRow] = []
        for cook in [house.mine, house.rae] {
            for index in 0 ..< 24 { rows.append(try house.row(by: cook, item: HouseholdItemID.random(), at: Self.start + Double(index))) }
        }
        rows += try rows.map { try house.state(.gone, of: $0, by: house.sam, at: Self.start + 500) }
        _ = board.take(rows.map(\.bytes), from: house.sam.device, roster: house.view, now: now)
        #expect(board.heldBytes == Set(rows.map(\.bytes)) && rows.count == 96)
    }

    // MARK: - Time

    /// A state that came first waits for its dish, and a dish that is over leaves its "gone" a day longer.
    @Test func aDishCannotComeBackWithoutItsGone() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let dish = try house.row(by: house.rae, item: HouseholdItemID.random(), keepDays: 4)
        let gone = try house.state(.gone, of: dish, by: house.rae, at: Self.start + 200, keepDays: 5)
        _ = board.take([gone.bytes], from: house.rae.device, roster: house.view, now: now)
        #expect(board.heldBytes == [gone.bytes] && board.shown(.dish, blocked: [], now: now).isEmpty, "no dish without its body")
        _ = board.take([dish.bytes], from: house.rae.device, roster: house.view, now: now)
        #expect(board.heldBytes == [gone.bytes, dish.bytes])
        let later = Self.start + 4 * Self.day + 600
        let report = board.settle(roster: house.view, now: later)
        #expect(report.changed && board.heldBytes == [gone.bytes])
        #expect(board.take([dish.bytes], from: house.rae.device, roster: house.view, now: later).taken == 0, "its own time is over")
        // A phone whose clock is a day slow still has it, and has the "gone" with it.
        _ = board.take([dish.bytes], from: house.rae.device, roster: house.view, now: later - Self.day)
        #expect(board.heldBytes == [gone.bytes, dish.bytes])
        board.settle(roster: house.view, now: Self.start + 5 * Self.day + 600)
        #expect(board.heldBytes.isEmpty)
    }

    @Test func aRowDatedMoreThanADayAheadIsRefusedUntilItIsNot() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let ahead = try house.row(by: house.sam, item: HouseholdItemID.random(), at: now + 2 * Self.day)
        #expect(board.take([ahead.bytes], from: house.sam.device, roster: house.view, now: now).refused == 1)
        #expect(board.heldBytes.isEmpty && board.clock.latest.milliseconds == 0, "and it moves no clock")
        #expect(board.take([ahead.bytes], from: house.sam.device, roster: house.view, now: now + Self.day + 60).taken == 1)
        let close = try house.row(by: house.sam, item: HouseholdItemID.random(), at: now + Self.day - 60)
        #expect(board.take([close.bytes], from: house.sam.device, roster: house.view, now: now).taken == 1)
    }

    /// No number a housemate can write traps anything.
    @Test func theLargestNumbersTrapNothing() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let largest = UInt64.max
        var rows: [Data] = []
        for (milliseconds, keepUntil) in [(largest, largest), (largest, 0), (0, 0), (0, 604_800_000), (largest, largest - 1), (largest - 604_800_000, largest)] {
            rows.append(try house.row(by: house.sam, item: HouseholdItemID.random(), counter: .max, tieBreak: .max, rank: 255, value: 255,
                                      milliseconds: milliseconds, keepUntil: keepUntil).bytes)
        }
        #expect(board.take(rows, from: house.sam.device, roster: house.view, now: now).refused == rows.count)
        #expect(board.list(roster: house.view, now: now).count == rows.count)
        // The furthest a stamp may be, with a counter at its end: the next one of my own is above it.
        let last = try house.row(by: house.sam, item: HouseholdItemID.random(), at: now + Self.day - 1, counter: .max, tieBreak: .max)
        #expect(board.take([last.bytes], from: house.sam.device, roster: house.view, now: now).taken == 1)
        let mine = try board.draft(.dish, item: HouseholdItemID.random(), body: Data(), keepUntil: now + 4 * Self.day,
                                   hasBlockedSomeone: false, now: now)
        #expect(last.header.stamp < mine.header.stamp)
        for wild in [Date.distantPast, .distantFuture, Date(timeIntervalSince1970: .infinity), Date(timeIntervalSince1970: .nan)] {
            let draft = try board.draft(.dish, item: HouseholdItemID.random(), body: Data(), keepUntil: wild, hasBlockedSomeone: false, now: now)
            #expect(draft.header.keepUntil <= draft.header.stamp.milliseconds + HouseholdTodayBounds.maxKeepMilliseconds)
        }
    }

    // MARK: - Out, unknown, blocked

    @Test func aDeviceThatIsOutNeverTakesThePlaceOfAnything() async throws {
        var house = try await HouseholdTodayHouse()
        let item = HouseholdItemID.random()
        let kept = try house.row(by: house.rae, item: item, at: Self.start + 100)
        let newer = try house.row(by: house.rae, item: item, at: Self.start + 900, rank: 2)
        let elsewhere = try house.row(by: house.rae, item: HouseholdItemID.random(), at: Self.start + 900)
        try house.takeOut(house.rae)
        var board = house.board()
        #expect(board.take([kept.bytes], from: house.sam.device, roster: house.view, now: now).taken == 1, "taken where nothing is held")
        _ = board.take([newer.bytes, elsewhere.bytes], from: house.sam.device, roster: house.view, now: now)
        #expect(board.heldBytes == [kept.bytes, elsewhere.bytes])
    }

    /// Of one dish, the row by a device that is in stands over a newer one by a device that is out, in any order.
    @Test func aDeviceThatIsInStandsOverOneThatIsOut() async throws {
        var house = try await HouseholdTodayHouse()
        let oldPhone = HouseholdUnitPerson(member: house.mine.member)
        try house.addOwn(oldPhone)
        let item = HouseholdItemID.random()
        let mine = try house.row(by: house.ipad, owner: house.mine.member, item: item, at: Self.start + 100)
        let lost = try house.row(by: oldPhone, owner: house.mine.member, item: item, at: Self.start + 5_000, rank: 255)
        for draft in try house.me.replica.draftTakeOut(phone: oldPhone.device, now: Self.start + 60) {
            try house.me.replica.commit(try house.mine.sign(draft))
        }
        #expect(expectOneOutcome([mine, lost], house) == [mine.bytes])
    }

    /// A lost phone that was taken out writes 24 new dishes and as many states: none moves what is there.
    @Test func whatALostPhoneWritesPushesNothingOut() async throws {
        var house = try await HouseholdTodayHouse()
        let oldPhone = HouseholdUnitPerson(member: house.mine.member)
        try house.addOwn(oldPhone)
        var board = house.board()
        let mine = try (0 ..< 20).map { try house.row(by: house.ipad, owner: house.mine.member, item: HouseholdItemID.random(), at: Self.start + Double($0)) }
        let before = try (0 ..< 4).map { try house.row(by: oldPhone, item: HouseholdItemID.random(), at: Self.start + Double($0)) }
        _ = board.take((mine + before).map(\.bytes), from: house.sam.device, roster: house.view, now: now)
        for draft in try house.me.replica.draftTakeOut(phone: oldPhone.device, now: Self.start + 60) {
            try house.me.replica.commit(try house.mine.sign(draft))
        }
        let after = try (0 ..< 24).map { try house.row(by: oldPhone, item: HouseholdItemID.random(), at: now + Double($0), rank: 255) }
        _ = board.take(after.map(\.bytes), from: house.sam.device, roster: house.view, now: now)
        #expect(board.heldBytes == Set((mine + before).map(\.bytes)))
        // A new dish of mine still finds room, at the cost of what the old phone wrote.
        let next = try house.row(by: house.ipad, owner: house.mine.member, item: HouseholdItemID.random(), at: Self.start + 2_000)
        _ = board.take([next.bytes], from: house.sam.device, roster: house.view, now: now)
        #expect(board.holds(next) && mine.allSatisfy(board.holds) && board.count == 24)
    }

    @Test func aRowByADeviceNobodyKnowsWaitsForTheRoster() async throws {
        var house = try await HouseholdTodayHouse()
        var board = house.board()
        let row = try house.row(by: house.stranger, item: HouseholdItemID.random())
        let report = board.take([row.bytes], from: house.sam.device, roster: house.view, now: now)
        #expect(report.taken == 0 && report.waiting == 1 && report.changed && board.heldBytes.isEmpty)
        #expect(!board.settle(roster: house.view, now: now).changed, "still waiting, and nothing to write down again")
        try house.add(house.stranger)
        let after = board.settle(roster: house.view, now: now)
        #expect(after.taken == 1 && after.changed && board.holds(row) && board.forTheRoster.isEmpty)
        #expect(board.shown(.dish, blocked: [], now: now).count == 1)
    }

    @Test func whatWaitsForTheRosterIsBoundedAndDies() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let small = try (0 ..< 100).map { _ in try house.row(by: HouseholdUnitPerson(), item: HouseholdItemID.random(), keepDays: 1) }
        _ = board.take(small.map(\.bytes), from: house.sam.device, roster: house.view, now: now)
        #expect(board.forTheRoster.count == HouseholdTodayBounds.maxRowsForTheRoster)
        board.settle(roster: house.view, now: now + Self.day)
        #expect(board.forTheRoster.isEmpty)
        for _ in 0 ..< 3 {
            let large = try (0 ..< 8).map { _ in
                try house.row(by: HouseholdUnitPerson(), item: HouseholdItemID.random(), body: Data(count: HouseholdTodayBounds.maxBodyBytes))
            }
            _ = board.take(large.map(\.bytes), from: house.sam.device, roster: house.view, now: now)
        }
        #expect(board.forTheRoster.reduce(0) { $0 + $1.row.bytes.count } <= HouseholdTodayBounds.maxBytesForTheRoster)
        #expect(board.heldBytes.isEmpty)
    }

    /// Sam's own device signing as Rae: the roster knows the device, and as somebody else's.
    @Test func aKnownDeviceCannotWriteAsSomebodyElse() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let header = HouseholdTodayHeader(household: house.household, kind: HouseholdRowKind(.dish), owner: house.rae.member,
                                          item: HouseholdItemID.random(), stamp: handStamp(Self.start), keepUntil: 1_800_000_500_000)
        let draft = try HouseholdTodayDraft(header: header, author: house.rae.member, device: house.sam.device)
        let forged = try draft.signed(with: try house.sam.signature(over: draft.transcript))
        let report = board.take([forged.bytes], from: house.sam.device, roster: house.view, now: now)
        #expect(report.refused == 1 && board.heldBytes.isEmpty && board.forTheRoster.isEmpty)
    }

    @Test func aRowOfAnotherHouseholdOrABrokenOneIsNothing() async throws {
        let house = try await HouseholdTodayHouse()
        let other = try await HouseholdTodayHouse()
        var board = house.board()
        let foreign = try other.row(by: house.sam, item: HouseholdItemID.random())
        let broken = HouseholdUnitBytes.flipped(try house.row(by: house.sam, item: HouseholdItemID.random()).bytes, at: 70)
        let report = board.take([foreign.bytes, broken, Data(), Data(count: 9)], from: house.sam.device, roster: house.view, now: now)
        #expect(report.refused == 4 && !report.changed)
    }

    @Test func somebodyBlockedIsKeptAndPassedOnAndNeverShown() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let dish = try house.row(by: house.sam, item: HouseholdItemID.random())
        _ = board.take([dish.bytes], from: house.rae.device, roster: house.view, now: now)
        #expect(board.shown(.dish, blocked: [house.sam.member], now: now).isEmpty)
        #expect(board.shown(.dish, blocked: [], now: now) == [dish])
        let onward = board.rows(lackedBy: [], partner: house.rae.device, roster: house.view, byteLimit: .max, now: now)
        #expect(onward.rows == [dish] && !onward.leftSome)
    }

    // MARK: - Who may hand a row to whom

    @Test func thePassingRuleHoldsForWhoeverReceives() async throws {
        let house = try await HouseholdTodayHouse()
        let item = HouseholdItemID.random()
        let own = try house.row(by: house.rae, item: item, passing: .ownersDevices)
        let writers = try house.row("walk", by: house.rae, item: item, passing: .writerOnly)
        var board = house.board()
        #expect(board.take([own.bytes, writers.bytes], from: house.sam.device, roster: house.view, now: now).taken == 0, "not from Sam")
        #expect(board.take([own.bytes, writers.bytes], from: house.rae.device, roster: house.view, now: now).taken == 2)
        // To the owner from anybody: my own dish, handed back to my phone by Sam.
        let mine = try house.row(by: house.ipad, owner: house.mine.member, item: item, passing: .ownersDevices)
        #expect(board.take([mine.bytes], from: house.sam.device, roster: house.view, now: now).taken == 1)
        let walk = try house.row("walk", by: house.ipad, owner: house.mine.member, item: item, passing: .writerOnly)
        #expect(board.take([walk.bytes], from: house.sam.device, roster: house.view, now: now).taken == 0)
    }

    @Test func thePassingRuleHoldsForWhoeverSends() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let open = try house.row(by: house.rae, item: HouseholdItemID.random())
        let own = try house.row(by: house.rae, item: HouseholdItemID.random(), passing: .ownersDevices)
        let openState = try house.state(.fridge, of: own, by: house.rae, at: Self.start + 200)
        let walk = try house.row("walk", by: house.rae, item: HouseholdItemID.random(), passing: .writerOnly)
        _ = board.take([open, own, openState, walk].map(\.bytes), from: house.rae.device, roster: house.view, now: now)
        #expect(board.count == 4)
        func given(to partner: HouseholdUnitPerson) -> Set<Data> {
            Set(board.rows(lackedBy: [], partner: partner.device, roster: house.view, byteLimit: .max, now: now).rows.map(\.bytes))
        }
        #expect(given(to: house.sam) == [open.bytes], "and not what became of a dish he may not have")
        #expect(given(to: house.ipad) == [open.bytes], "my own iPad is nobody special")
        #expect(given(to: house.rae) == [open.bytes, own.bytes, openState.bytes])
        #expect(given(to: house.stranger).isEmpty)
    }

    /// A state whose dish is not here goes only to a phone that says it has the dish.
    @Test func aStateWithoutItsDishGoesOnlyToWhoeverHasTheDish() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let dish = try house.row(by: house.rae, item: HouseholdItemID.random())
        let gone = try house.state(.gone, of: dish, by: house.rae, at: Self.start + 200)
        _ = board.take([gone.bytes], from: house.rae.device, roster: house.view, now: now)
        #expect(board.rows(lackedBy: [], partner: house.sam.device, roster: house.view, byteLimit: .max, now: now).rows.isEmpty)
        let hasIt = HouseholdTodayEntry(mark: HouseholdTodayMark(dish), rank: 0, stamp: dish.header.stamp)
        #expect(board.rows(lackedBy: [hasIt], partner: house.sam.device, roster: house.view, byteLimit: .max, now: now).rows == [gone])
    }

    @Test func nothingIsTakenUnlessBothAreIn() async throws {
        var house = try await HouseholdTodayHouse()
        let row = try house.row(by: house.rae, item: HouseholdItemID.random())
        var board = house.board()
        #expect(board.take([row.bytes], from: house.stranger.device, roster: house.view, now: now).taken == 0)
        #expect(board.take([row.bytes], from: house.mine.device, roster: house.view, now: now).taken == 0, "not from itself")
        try house.takeOut(house.sam)
        #expect(board.take([row.bytes], from: house.sam.device, roster: house.view, now: now).taken == 0)
        var his = house.board(of: house.sam)
        #expect(his.take([row.bytes], from: house.rae.device, roster: house.view, now: now).taken == 0)
        #expect(board.heldBytes.isEmpty && his.heldBytes.isEmpty)
    }

    // MARK: - What is not sent again

    /// Whatever the reason a row is refused for, the list says so, and the other phone does not offer it again.
    @Test func whatWasRefusedIsNotOfferedAgain() async throws {
        var house = try await HouseholdTodayHouse()
        let others = try (0 ..< 24).map { try house.row(by: house.sam, item: HouseholdItemID.random(), at: Self.start + 500 + Double($0)) }
        let ahead = try house.row(by: house.sam, item: HouseholdItemID.random(), at: now + 2 * Self.day)
        let over = try house.row(by: house.sam, item: HouseholdItemID.random(), at: Self.start, keepDays: 0.01)
        let noRoom = try house.row(by: house.sam, item: HouseholdItemID.random(), at: Self.start)
        let item = HouseholdItemID.random()
        let held = try house.row(by: house.rae, item: item, at: Self.start)
        let byOneWhoWent = try house.row(by: house.rae, item: item, at: Self.start + 50)
        var board = house.board()
        _ = board.take((others + [held]).map(\.bytes), from: house.sam.device, roster: house.view, now: now)
        try house.takeOut(house.rae)
        let refusedRows = [ahead, over, noRoom, byOneWhoWent]
        let report = board.take(refusedRows.map(\.bytes), from: house.sam.device, roster: house.view, now: now)
        #expect(report.taken == 0)
        // A phone that holds them all, with a clock and a share of its own that let it.
        var his = house.board(of: house.sam)
        for row in refusedRows { his.held[HouseholdTodayName(row)] = HouseholdTodayBoard.Held(row) }
        let before = his.rows(lackedBy: [], partner: house.mine.device, roster: house.view, byteLimit: .max, now: now)
        #expect(before.rows.contains(noRoom) && before.rows.contains(byOneWhoWent))
        let list = board.list(roster: house.view, now: now)
        #expect(his.rows(lackedBy: list, partner: house.mine.device, roster: house.view, byteLimit: .max, now: now).rows.isEmpty)
        for row in refusedRows {
            let isListed = list.contains { $0.mark == HouseholdTodayMark(row) }
            #expect(isListed)
        }
    }

    /// Nobody can use what a phone refuses to keep somebody else's row from it: what Sam may not hand over is
    /// still welcome from Rae, and a row in Rae's name by a key nobody knows is not listed at all.
    @Test func aRefusalCannotBeBroughtAboutForSomebodyElse() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let hers = try house.row(by: house.rae, item: HouseholdItemID.random(), passing: .ownersDevices)
        let herWalk = try house.row("walk", by: house.rae, item: HouseholdItemID.random(), passing: .writerOnly)
        let inHerName = HouseholdUnitPerson(member: house.rae.member)
        let forged = try [now + 2 * Self.day, now, Self.start - 9 * Self.day].map {
            try house.row(by: inHerName, item: HouseholdItemID.random(), at: $0)
        }
        _ = board.take((forged + [hers, herWalk]).map(\.bytes), from: house.sam.device, roster: house.view, now: now)
        #expect(board.heldBytes.isEmpty && board.list(roster: house.view, now: now).isEmpty)
        #expect(board.take([hers.bytes, herWalk.bytes], from: house.rae.device, roster: house.view, now: now).taken == 2)
    }

    /// A refusal is only of that very row, and only for a while.
    @Test func aRefusalStopsNeitherABetterRowNorAnotherDay() async throws {
        let house = try await HouseholdTodayHouse()
        let item = HouseholdItemID.random()
        let ahead = try house.row(by: house.sam, item: item, at: now + 2 * Self.day)
        let right = try house.row(by: house.sam, item: item, at: now)
        var board = house.board()
        _ = board.take([ahead.bytes], from: house.rae.device, roster: house.view, now: now)
        var his = house.board(of: house.sam)
        his.held[HouseholdTodayName(right)] = HouseholdTodayBoard.Held(right)
        let list = board.list(roster: house.view, now: now)
        #expect(his.rows(lackedBy: list, partner: house.mine.device, roster: house.view, byteLimit: .max, now: now).rows == [right])
        #expect(list.count == 1 && board.list(roster: house.view, now: now + 7 * 3_600).isEmpty)
    }

    /// What had no room is welcome again as soon as something leaves.
    @Test func whatHadNoRoomIsWelcomeOnceThereIsSome() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let short = try house.row(by: house.sam, item: HouseholdItemID.random(), at: Self.start + 900, keepDays: 0.1)
        let rest = try (0 ..< 23).map { try house.row(by: house.sam, item: HouseholdItemID.random(), at: Self.start + 500 + Double($0)) }
        let oldest = try house.row(by: house.sam, item: HouseholdItemID.random(), at: Self.start)
        _ = board.take((rest + [short, oldest]).map(\.bytes), from: house.sam.device, roster: house.view, now: now)
        #expect(!board.holds(oldest) && board.list(roster: house.view, now: now).count == 25)
        let later = now + 0.1 * Self.day
        board.settle(roster: house.view, now: later)
        #expect(board.list(roster: house.view, now: later).count == 23)
        #expect(board.take([oldest.bytes], from: house.sam.device, roster: house.view, now: later).taken == 1)
    }

    /// Nor does it stay away where a large dish was written again smaller.
    @Test func whatHadNoRoomIsWelcomeOnceALargerOneShrank() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let most = Data(count: HouseholdTodayBounds.maxBodyBytes)
        let large = try (0 ..< 9).map { try house.row(by: house.sam, item: HouseholdItemID.random(), at: Self.start + 500 + Double($0), body: most) }
        let oldest = try house.row(by: house.sam, item: HouseholdItemID.random(), at: Self.start, body: most)
        _ = board.take((large + [oldest]).map(\.bytes), from: house.sam.device, roster: house.view, now: now)
        #expect(board.heldBytes == Set(large.map(\.bytes)))
        let smaller = try house.row(by: house.sam, item: large[0].header.item, at: Self.start + 900)
        _ = board.take([smaller.bytes], from: house.sam.device, roster: house.view, now: now)
        #expect(board.list(roster: house.view, now: now).count == 9)
        #expect(board.take([oldest.bytes], from: house.sam.device, roster: house.view, now: now).taken == 1)
    }

    @Test func aListIsNeverLongerThanItsBound() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        for round in 0 ..< 4 {
            let rows = try (0 ..< 300).map { index in
                try house.row("dish-state", by: house.sam, owner: house.rae.member, item: HouseholdItemID.random(),
                              at: Self.start + Double(round * 300 + index), value: 4)
            }
            _ = board.take(rows.map(\.bytes), from: house.sam.device, roster: house.view, now: now)
        }
        #expect(board.refused.count == HouseholdTodayBounds.maxRefused)
        #expect(board.list(roster: house.view, now: now).count == HouseholdTodayBounds.maxRefused + HouseholdTodayBounds.maxWaitingStatesPerMember)
    }
}
