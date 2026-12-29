// HouseholdTodayRoomTests.swift
// Phones in a room (household step 3a), as far as it goes without the radio: a whole household that swaps in
// a random order, agrees, and goes quiet; people who come, go and never met; wrong clocks; and a housemate
// whose app was changed.

import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdTodayRoomTests {
    private static let day: TimeInterval = 86_400

    /// Expects the named phones to hold the same rows and know the same people.
    private func expectAgreement(_ room: HouseholdTodayRoom, _ labels: [String], _ note: String = "",
                                 sourceLocation: SourceLocation = #_sourceLocation) async {
        let odd = await room.disagreeing(labels)
        #expect(odd.isEmpty, "\(odd) differ from \(labels.first ?? "") \(note)", sourceLocation: sourceLocation)
    }

    /// Expects that nothing is sent any more: for half an hour phones still meet, and hand each other nothing.
    private func expectQuiet(_ room: HouseholdTodayRoom, sourceLocation: SourceLocation = #_sourceLocation) async {
        await room.run(120)
        await room.forgetLogs()
        await room.run(1_900)
        let total = await room.total
        #expect(total.swaps > 0 && total.rows == 0 && total.wraps == 0 && total.statements == 0,
                "\(total.swaps) swaps sent \(total.rows) rows, \(total.wraps) wraps, \(total.statements) statements", sourceLocation: sourceLocation)
    }

    // MARK: - A whole household

    @Test(arguments: [1, 2, 3] as [UInt64]) func eightInARoomAgreeAndGoQuiet(seed: UInt64) async throws {
        let room = HouseholdTodayRoom(seed: seed)
        try await room.found(eightPhones)
        var dishes: [(String, HouseholdItemID)] = []
        for label in eightPhones {
            for number in 0 ..< 3 { dishes.append((label, try await room.cook(label, "\(label)\(number)", bytes: 2_000))) }
        }
        await room.run(200)
        await expectAgreement(room, eightPhones, "after everybody cooked")
        #expect(await room.items("a").count == 24)
        for (index, dish) in dishes.enumerated() { try await room.say(eightPhones[(index + 3) % 8], .gone, dish.0, dish.1) }
        await room.run(240)
        await expectAgreement(room, eightPhones, "after everybody cleared up")
        #expect(await room.state("h", dishes[0].0, dishes[0].1) == .gone)
        let total = await room.total
        #expect(total.swaps <= 400, "\(total.swaps) swaps")
        #expect(total.bytes <= 12_000_000, "\(total.bytes) bytes for 24 dishes")
        await expectQuiet(room)
    }

    /// One after another, each near only the next: the first dish reaches the last phone.
    @Test func aChainWhoseEndsNeverMeet() async throws {
        let chain = ["a", "b", "c", "d", "e"]
        let room = HouseholdTodayRoom(seed: 4)
        try await room.found(chain)
        await room.setNear { one, other in
            guard let first = chain.firstIndex(of: one), let second = chain.firstIndex(of: other) else { return false }
            return abs(first - second) == 1
        }
        let soup = try await room.cook("a", "soup")
        let pie = try await room.cook("e", "pie")
        await room.run(300)
        await expectAgreement(room, chain)
        #expect(await room.items("e") == [soup, pie])
        #expect(await !room.met.contains(["a", "e"]))
        await expectQuiet(room)
    }

    /// Everybody with a phone, an iPad and an old phone: twenty-three partners each, none left out.
    @Test func eightPeopleWithThreeDevicesEach() async throws {
        let all = eightPhones + eightPhones.flatMap { ["\($0)/ipad", "\($0)/old"] }
        let room = HouseholdTodayRoom(seed: 9)
        try await room.found(all)
        #expect(await room.side("a").partners.count == 23)
        #expect(await room.side("h/old").partners.count == 23)
        for label in eightPhones { try await room.cook(label, label) }
        await room.run(600)
        await expectAgreement(room, all)
        let met = await room.met
        #expect(met.count == 24 * 23 / 2, "\(met.count) of 276 pairs met")
    }

    /// Past the limits: a fourth device, and twenty-five people one of them made up and dated long before himself. The
    /// phones that were there still look for each other, finish their swaps, pass the key on, agree and go quiet.
    @Test func pastTheLimitsTheOthersGoOn() async throws {
        let room = HouseholdTodayRoom(seed: 19)
        let real = ["me", "rae", "me/ipad"]
        try await room.found(real + ["sam"])
        for label in real { try await room.cook(label, label) }
        try await room.letIn(madeUp: 25, by: "sam")
        _ = await room.swap("sam", "rae")
        _ = await room.house.refresh(["me"])
        await room.run(400)
        await expectAgreement(room, real)
        #expect(await room.items("rae").count == 3)
        for label in real {
            let side = await room.side(label)
            #expect(side.replica.roster.view.currentMembers.count == 28)
            for other in real where other != label {
                let key = await room.key(other)
                #expect(side.partners.contains { $0.signing == key }, "\(label) does not look for \(other)")
            }
        }
        #expect(await room.swap("me", "rae").endings == [.finished(again: false), .finished(again: false)])
        await expectQuiet(room)
    }

    /// Any day in a household of six with two who have blocked somebody: people cook, say what became of things, meet in
    /// any order and are cut off, one is taken out, and one lets in people he made up. Then, in whatever order they meet,
    /// every two phones that may speak end with nothing left to say, the same open dishes, and the same last open word
    /// of each; and nobody blocked holds or is named anything that was written after the block.
    @Test(arguments: [1, 2, 3, 4, 5, 6] as [UInt64]) func anyDayWithBlockersAndGoingsSettles(seed: UInt64) async throws {
        let room = HouseholdTodayRoom(seed: seed)
        var random = HouseholdUnitSeededGenerator(seed: seed &* 77)
        let labels = ["a", "b", "c", "d", "e", "f", "a/ipad"]
        try await room.found(labels)
        try await room.block("c", by: "b")
        try await room.block("e", by: "d")
        var dishes: [(cook: String, item: HouseholdItemID)] = []
        func meet(_ one: String, _ other: String, cut: Bool) async {
            guard one != other else { return }
            _ = await room.swap(one, other, cutAfter: cut ? Int.random(in: 1 ... 8, using: &random) : nil)
        }
        for step in 0 ..< 90 {
            await room.advance(Double.random(in: 1 ... 400, using: &random))
            let who = labels[Int.random(in: 0 ..< labels.count, using: &random)]
            switch Int.random(in: 0 ..< 10, using: &random) {
            case 0 where step < 70, 1 where step < 70:
                dishes.append((String(who.prefix(1)), try await room.cook(who, who)))
            case 2, 3, 4:
                guard let dish = dishes.randomElement(using: &random), await room.items(who).contains(dish.item) else { continue }
                let states: [HouseholdTodayDishState] = [.table, .off, .fridge, .gone]
                try await room.say(who, states[Int.random(in: 0 ..< 4, using: &random)], dish.cook, dish.item)
            default:
                await meet(who, labels[Int.random(in: 0 ..< labels.count, using: &random)], cut: Bool.random(using: &random))
            }
            if step == 40 { try await room.takeOut("f", by: "a") }
            if step == 50 { try await room.letIn(madeUp: 3, by: "c") }
        }
        let here = labels.filter { $0 != "f" }
        // R2: bounded; two rounds in which everybody meets everybody bring all there is to everyone, one more the refusals.
        for _ in 0 ..< 4 {
            for one in here.shuffled(using: &random) { for other in here.shuffled(using: &random) { await meet(one, other, cut: false) } }
        }
        await room.forgetLogs()
        for one in here { for other in here { await meet(one, other, cut: false) } }
        let total = await room.total
        #expect(total.swaps == 30 && total.rows == 0 && total.statements == 0 && total.wraps == 0, "\(total)")
        await expectTheSameOpenWords(room, here)
        await expectNothingFor("c", by: "b", room)
        await expectNothingFor("e", by: "d", room)
    }

    /// Open dishes and, of those, the last open word: the same on every phone.
    private func expectTheSameOpenWords(_ room: HouseholdTodayRoom, _ labels: [String]) async {
        func words(_ label: String) async -> [Data: Data] {
            let rows = await room.desk(label).board.held.values.map(\.row).filter { $0.header.passing == .anyone }
            let dishes = rows.filter { $0.header.kind.today == .dish }
            var out: [Data: Data] = [:]
            for dish in dishes {
                let said = rows.filter { $0.header.kind.today == .dishState && $0.header.item == dish.header.item && $0.header.owner == dish.header.owner }
                out[dish.bytes] = said.max { $0.header.stamp < $1.header.stamp }?.bytes ?? Data()
            }
            return out
        }
        let first = await words(labels[0])
        #expect(!first.isEmpty)
        for label in labels.dropFirst() {
            let theirs = await words(label)
            let isSame = theirs == first
            #expect(isSame, "\(label) differs from \(labels[0])")
        }
    }

    /// Nothing `blocker` wrote is on the phone of somebody they blocked, and no housemate's list names any of it to them.
    private func expectNothingFor(_ blocked: String, by blocker: String, _ room: HouseholdTodayRoom) async {
        let writer = await room.phone(blocker).member, key = await room.key(blocked)
        #expect(await room.desk(blocked).board.held.values.allSatisfy { $0.row.author != writer })
        for label in await room.labels where label != blocked {
            // The blocker's own devices send them no list at all: they do not talk to them.
            guard await room.phone(label).member != writer else {
                #expect(await !room.side(label).partners.contains { $0.signing == key })
                continue
            }
            let side = await room.side(label)
            let named = Set(side.board.list(for: key, roster: side.replica.roster.view, now: side.now).map(\.mark))
            let secret = side.board.held.values.filter { $0.row.author == writer }.map(\.mark)
            #expect(named.isDisjoint(with: secret), "\(label) names \(blocker)'s things to \(blocked)")
        }
    }

    // MARK: - One person, two devices

    @Test func aPhoneAndAnIPadOfOnePerson() async throws {
        let room = HouseholdTodayRoom(seed: 5)
        try await room.found(["me", "me/ipad", "rae"])
        let soup = try await room.cook("me", "soup")
        #expect(await room.swap("me", "me/ipad").endings[0] == .finished(again: false))
        #expect(await room.items("me/ipad") == [soup])
        // What changed on one reaches the other through a housemate.
        try await room.say("me/ipad", .fridge, "me", soup)
        _ = await room.swap("me/ipad", "rae")
        _ = await room.swap("rae", "me")
        #expect(await room.state("me", "me", soup) == .fridge)
        let dish = try #require(await room.desk("me").board.shown(.dish, blocked: [], now: await room.now).first)
        #expect(dish.device == (await room.key("me")))
        #expect(dish.author == (await room.phone("me/ipad").member))
    }

    @Test func aHomeOfTwoDevices() async throws {
        for labels in [["me", "sam"], ["me", "me/ipad"]] {
            let room = HouseholdTodayRoom(seed: 6)
            try await room.found(labels)
            try await room.cook("me", "soup")
            await room.run(60)
            await expectAgreement(room, labels)
            await expectQuiet(room)
        }
    }

    // MARK: - Coming and going

    @Test func somebodyTakenOutWhileTheRoomSwaps() async throws {
        let room = HouseholdTodayRoom(seed: 7)
        try await room.found(["a", "b", "c", "d"])
        for label in ["a", "b", "c", "d"] { try await room.cook(label, label, bytes: 30_000) }
        await room.run(4)
        try await room.takeOut("d", by: "a")
        let late = try await room.cook("a", "only for those who are in")
        await room.run(400)
        await expectAgreement(room, ["a", "b", "c"])
        #expect(await !room.items("d").contains(late))
        #expect(await room.phone("d").session.replica.status.isTakenOut, "and d was told")
        await expectQuiet(room)
    }

    /// A device put in while c was away. c has no partner of that name until a housemate tells.
    @Test func aDeviceAddedWhileAnotherWasAway() async throws {
        let room = HouseholdTodayRoom(seed: 8)
        try await room.found(["a", "b", "c"])
        try await room.add("d", host: "a")
        try await room.add("a/ipad", host: "a")
        let pie = try await room.cook("d", "pie")
        #expect(await room.swap("c", "d").endings[0] == .notAllowed)
        _ = await room.swap("a", "d")
        _ = await room.swap("a", "c")
        #expect(await room.items("c") == [pie], "through a, with who d is")
        #expect(await room.swap("c", "d").endings[0] == .finished(again: false))
        #expect(await room.swap("c", "a/ipad").endings[0] == .finished(again: false))
    }

    /// Somebody who has no iCloud leaves: those they meet in the next days hear it, and get nothing else.
    @Test func leavingIsSaidInPerson() async throws {
        let room = HouseholdTodayRoom(seed: 10)
        try await room.found(["a", "b", "c", "d"])
        try await room.cook("d", "pie")
        try await room.phone("d").session.leave(now: await room.now)
        #expect(await room.phone("d").session.replica.status == .leaving)
        let swap = await room.swap("d", "b")
        #expect(swap.endings == [.onlyTheRoster, .onlyTheRoster] && swap.rowsSent == 0)
        _ = await room.swap("b", "a")
        #expect(await room.house.members("a").count == 3)
        // A day later the leaving is done, and what is left to say is still said, for a week.
        _ = await room.house.refresh(["d"])
        await room.advance(1.5 * Self.day)
        _ = await room.house.refresh(["d"])
        #expect(await room.swap("d", "c").endings == [.onlyTheRoster, .onlyTheRoster])
        #expect(await room.house.members("c").count == 3)
        await room.advance(7 * Self.day)
        #expect(await room.side("d").partners.isEmpty)
    }

    @Test func twoWhoLeaveAtOnceTellEachOther() async throws {
        let room = HouseholdTodayRoom(seed: 11)
        try await room.found(["a", "b", "c"])
        for label in ["a", "b"] { try await room.phone(label).session.leave(now: await room.now) }
        #expect(await room.swap("a", "b").endings == [.onlyTheRoster, .onlyTheRoster])
        _ = await room.swap("b", "c")
        #expect(await room.house.members("c").count == 1, "b brought c the word of both")
    }

    /// Nobody here ever reads a shelf, so this is every household with no iCloud: the key somebody makes reaches
    /// the others by hand as well.
    @Test func aKeyReachesSomebodyWithNoICloud() async throws {
        let room = HouseholdTodayRoom(seed: 12)
        try await room.found(["a", "b", "c"])
        try await room.takeOut("c", by: "a")
        _ = await room.house.refresh(["a"])
        let made = try #require(await room.phone("a").session.replica.writeKey).certificate.id
        #expect(await room.phone("b").session.replica.ring.keys[made] == nil)
        let swap = await room.swap("a", "b")
        #expect(swap.endings == [.finished(again: false), .finished(again: false)] && swap.wrapsSent > 0)
        #expect(await room.phone("b").session.replica.ring.keys[made] != nil)
        #expect(await room.swap("a", "b").wrapsSent == 0, "once")
    }

    // MARK: - Somebody I blocked

    @Test func nothingOfMineReachesSomebodyIBlockedThroughAHousemate() async throws {
        let room = HouseholdTodayRoom(seed: 13)
        try await room.found(["me", "me/ipad", "sam", "rae"])
        let before = try await room.cook("me", "soup")
        let hers = try await room.cook("rae", "pie")
        _ = await room.swap("me", "rae")
        // Who is blocked follows a person between their own devices through their own iCloud.
        for mine in ["me", "me/ipad"] { try await room.block("sam", by: mine) }
        // What was open before the block can still go on until she has heard; she does, before she meets him.
        _ = await room.swap("me", "rae")
        let after = try await room.cook("me", "stew")
        try await room.say("me", .gone, "rae", hers)
        await room.run(400)
        #expect(await room.items("sam") == [hers])
        #expect(await room.state("sam", "rae", hers) == nil)
        #expect(await room.items("rae") == [before, after, hers])
        #expect(await room.state("rae", "rae", hers) == .gone)
        #expect(await room.items("me/ipad") == [before, after, hers])
        #expect(await !room.met.contains(["me", "sam"]))
        await expectQuiet(room)
        // Nor is he told that there is anything: no list names what he may not have, however old what he holds is.
        await expectNothingFor("sam", by: "me", room)
    }

    /// Two say a dish is gone, the cook and somebody who has Sam blocked: everybody hears the cook, and Sam nothing else.
    @Test func aBlockersWordLiesBesideTheCooks() async throws {
        let room = HouseholdTodayRoom(seed: 20)
        try await room.found(["me", "sam", "rae", "ann"])
        try await room.block("sam", by: "me")
        let pie = try await room.cook("rae", "pie")
        await room.run(120)
        try await room.say("rae", .gone, "rae", pie)
        _ = await room.swap("rae", "me")
        try await room.say("me", .fridge, "rae", pie)
        await room.run(300)
        for (label, word) in [("me", HouseholdTodayDishState.fridge), ("rae", .fridge), ("ann", .fridge), ("sam", .gone)] {
            #expect(await room.state(label, "rae", pie) == word, "\(label)")
        }
        await expectNothingFor("sam", by: "me", room)
        await expectQuiet(room)
    }

    // MARK: - Clocks

    /// Of the rows and the talk alone: no clock has to be right for them. There is no radio here. A connection bears far
    /// less, five minutes (ProximityKit's envelopes say when they lapse, and a late introduction or payload ends the
    /// connection), so two phones further apart than that do not get as far as this.
    @Test(arguments: [3 * 3_600.0, -600, -3 * 3_600]) func theRowsBearAClockALittleWrong(offset: TimeInterval) async throws {
        let room = HouseholdTodayRoom(seed: 14)
        await room.house.setClockOffset("b", seconds: offset)
        try await room.found(["a", "b", "c"])
        let soup = try await room.cook("b", "soup")
        try await room.cook("a", "pie")
        await room.run(200)
        try await room.say("c", .gone, "b", soup)
        await room.run(200)
        await expectAgreement(room, ["a", "b", "c"])
        #expect(await room.state("b", "b", soup) == .gone)
        await expectQuiet(room)
    }

    /// Two days ahead: nobody takes b's dish until b's clock is right, nobody is sent it again and again, and
    /// b still gets everybody's.
    @Test func aClockTwoDaysAheadHoldsUpOnlyItsOwner() async throws {
        let room = HouseholdTodayRoom(seed: 15)
        try await room.found(["a", "b", "c"])
        await room.house.setClockOffset("b", seconds: 2 * Self.day)
        let wrong = try await room.cook("b", "soup", keepDays: 5)
        let pie = try await room.cook("a", "pie")
        await room.run(300)
        #expect(await room.items("a") == [pie])
        #expect(await room.items("c") == [pie])
        #expect(await room.items("b") == [pie, wrong])
        await expectQuiet(room)
        await room.house.setClockOffset("b", seconds: 0)
        let right = try await room.cook("b", "stew")
        await room.run(120)
        #expect(await room.items("a") == [pie, right])
    }

    // MARK: - Starting again

    @Test func aPhoneThatStartsAgainInTheMiddle() async throws {
        let room = HouseholdTodayRoom(seed: 16)
        try await room.found(["a", "b", "c"])
        for label in ["a", "b", "c"] { for _ in 0 ..< 4 { try await room.cook(label, label, bytes: 60_000) } }
        for second in 0 ..< 30 {
            await room.run(1)
            if second % 5 == 0 { await room.restart("b") }
        }
        await room.run(700)
        await expectAgreement(room, ["a", "b", "c"])
        #expect(await room.items("b").count == 12)
    }

    /// More than four megabytes to hand over: what did not fit follows in the next ones.
    @Test func whatDoesNotFitInOneSwapFollows() async throws {
        let people = ["a", "b", "c", "d", "e", "f"]
        let room = HouseholdTodayRoom(seed: 17)
        try await room.found(people)
        for label in people.dropLast() { for _ in 0 ..< 9 { try await room.cook(label, label, bytes: 100_000) } }
        for label in people[1 ..< 5] { _ = await room.swap("a", label) }
        #expect(await room.items("a").count == 45)
        let first = await room.swap("a", "f")
        #expect(first.endings == [.finished(again: true), .finished(again: true)])
        #expect(await room.swap("f", "a").endings == [.finished(again: false), .finished(again: false)])
        #expect(await room.items("f").count == 45)
    }

    // MARK: - A housemate with a changed app

    /// Sam floods his share, marks everything gone, writes in Rae's name and dates rows as far ahead as he may.
    /// Everybody still has everybody's dishes, agrees, and is left in peace.
    @Test func aHostileHousemateAtEveryBound() async throws {
        let room = HouseholdTodayRoom(seed: 18)
        try await room.found(["me", "sam", "rae"])
        let mine = try await room.cook("me", "soup")
        let hers = try await room.cook("rae", "pie")
        await room.run(60)
        let sam = await room.phone("sam")
        let desk = await room.desk("sam")
        let household = await sam.session.replica.household
        let now = await room.now
        let people = [await room.phone("me").member, sam.member, await room.phone("rae").member]
        for index in 0 ..< 200 {
            let kind = ["dish", "dish-state", "picnic", "walk"][index % 4]
            let owner = kind == "dish-state" || kind == "picnic" ? people[index % 3] : sam.member
            let item = index < 8 ? [mine, hers][index % 2] : HouseholdItemID.random()
            let ahead = now + [0, 86_000, 80_000 + Double(index)][index % 3]
            let header = HouseholdTodayHeader(household: household, kind: try #require(HouseholdRowKind(token: kind)), owner: owner, item: item,
                                              stamp: handStamp(ahead, tieBreak: UInt64(index)),
                                              keepUntil: UInt64(ahead.timeIntervalSince1970 * 1000) + HouseholdTodayBounds.maxKeepMilliseconds,
                                              rank: 255, value: UInt8(index), passing: kind == "walk" ? .writerOnly : .anyone)
            let draft = try HouseholdTodayDraft(header: header, author: sam.member, device: sam.identity.keys.signing,
                                                body: kind == "dish-state" ? Data() : Data(count: index * 500))
            await desk.plant(try await sam.identity.sign(draft))
        }
        await room.changed("sam")
        await room.run(600)
        for label in ["me", "rae"] {
            #expect(await room.items(label).isSuperset(of: [mine, hers]), "\(label) has the dishes of those who cooked")
            let his = await room.desk(label).board.held.values.filter { $0.row.author == sam.member && !$0.isState }
            #expect(his.count <= HouseholdTodayBounds.maxItemsPerMember)
            #expect(his.reduce(0) { $0 + $1.row.bytes.count } <= HouseholdTodayBounds.maxBytesPerMember)
        }
        await expectAgreement(room, ["me", "rae"])
        #expect(await room.total.bytes <= 24_000_000, "one flood, told to two, is what a few swaps hold")
        await room.forgetLogs()
        await room.run(1_900)
        let between = await room.logs.filter { !$0.labels.contains("sam") }
        #expect(!between.isEmpty && between.allSatisfy { $0.log.rowsSent == 0 }, "nothing goes round between the others")
        let fromSam = await room.logs.filter { $0.labels.contains("sam") }.reduce(0) { $0 + $1.log.rowsSent }
        #expect(fromSam == 0, "\(fromSam) rows came again from Sam")
    }
}

extension HouseholdTodayDesk {
    /// Puts a row on the board past every rule, as a changed app could.
    func plant(_ row: HouseholdTodayRow) {
        board.held[HouseholdTodayName(row)] = HouseholdTodayBoard.Held(row)
    }
}
