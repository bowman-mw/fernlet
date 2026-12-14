// CatchUpReviewTests.swift
// What an independent review of the catch-up in person found (household step 3a, 2026-12-13), as tests: each says
// what has to hold, and all but the last failed when they were written. Kept as the reviewer wrote them, but for
// the identity that is slow to sign, which is checked as sendable here.

import CryptoKit
import FernletCrypto
import Foundation
import Synchronization
import Testing
@testable import FernletHousehold

@Suite struct CatchUpReviewTests {
    private static let start = HouseholdTodayHouse.start
    private static let day: TimeInterval = 86_400
    private var now: Date { Self.start + 3_600 }

    /// An `added` as a housemate with a changed app writes it: no bound asked, for a newcomer they made up.
    private func forcedAdd(_ newcomer: HouseholdUnitPerson, by host: HouseholdUnitPerson, _ household: HouseholdID, at: Date) throws -> Data {
        let stamp = HouseholdStamp(milliseconds: UInt64(at.timeIntervalSince1970 * 1000), counter: 0, tieBreak: 9)
        let request = HouseholdAddRequest(household: household, host: host.device, member: newcomer.member, keys: newcomer.keys,
                                          access: nil, stamp: stamp, after: [])
        let body = HouseholdStatementBody.added(request, consent: try newcomer.signature(over: request.consentTranscript))
        return try host.sign(try HouseholdStatement.draft(body: body, household: household, author: host.member, device: host.device, stamp: stamp)).bytes
    }

    private func low(_ byte: UInt8) -> HouseholdMemberID { HouseholdMemberID(unchecked: Data(count: 15) + Data([byte])) }

    // MARK: - More people than there is room for

    @Test func aHousemateWhoAddsMadeUpPeoplePushesNobodysDishOut() async throws {
        var house = try await HouseholdTodayHouse()
        var board = house.board()
        let mine = try house.row(by: house.ipad, owner: house.mine.member, item: .random())
        let hers = try house.row(by: house.rae, item: .random())
        _ = board.take([mine.bytes], from: house.ipad.device, roster: house.view, now: now)
        _ = board.take([hers.bytes], from: house.rae.device, roster: house.view, now: now)
        #expect(board.count == 2)
        let fakes = try (1 ... 8).map { try forcedAdd(HouseholdUnitPerson(member: low($0)), by: house.sam, house.household, at: Self.start + 50) }
        house.me.replica.take(handedOver: fakes, now: now)
        #expect(house.view.currentMembers.count == 11, "all of them count")
        board.settle(roster: house.view, now: now)
        #expect(board.holds(mine) && board.holds(hers), "left: \(board.count) of 2")
    }

    /// No hostility: two hosts each let an eighth person in at the same moment.
    @Test func nineHonestPeopleAllKeepTheirDishes() async throws {
        var house = try await HouseholdTodayHouse()
        var people = [house.mine, house.sam, house.rae]
        for _ in 0 ..< 4 { let one = HouseholdUnitPerson(); people.append(one); try house.add(one) }
        for _ in 0 ..< 2 {
            let one = HouseholdUnitPerson()
            people.append(one)
            house.me.replica.take(handedOver: [try forcedAdd(one, by: house.sam, house.household, at: Self.start + 50)], now: now)
        }
        #expect(house.view.currentMembers.count == 9)
        var board = house.board()
        let rows = try people.map { try house.row(by: $0, item: .random()) }
        _ = board.take(rows.map(\.bytes), from: house.sam.device, roster: house.view, now: now)
        #expect(board.count == 9, "one person's dish is on nobody's phone: \(board.count)")
    }

    @Test func madeUpDevicesDoNotHideARealHousemate() async throws {
        var house = try await HouseholdTodayHouse()
        var fakes: [Data] = []
        while fakes.count < 24 {
            let one = HouseholdUnitPerson()
            guard one.device.first == 0 else { continue }
            fakes.append(try forcedAdd(one, by: house.sam, house.household, at: Self.start + 50))
        }
        house.me.replica.take(handedOver: fakes, now: now)
        let side = HouseholdTodaySide(replica: house.me.replica, board: house.board(), now: now)
        #expect(side.partners.contains(house.rae.keys), "Rae is looked for no more")
        #expect(side.partners.contains(house.ipad.keys), "nor my own iPad")
    }

    /// What a phone says it holds has to be a message the other can read.
    @Test func theListOfWrapsIsNeverTooLongForTheOther() async throws {
        var house = try await HouseholdTodayHouse()
        let fakes = try (0 ..< 24).map { _ in try forcedAdd(HouseholdUnitPerson(), by: house.sam, house.household, at: Self.start + 50) }
        house.me.replica.take(handedOver: fakes, now: now)
        for _ in 0 ..< 2 {
            try house.me.makeKey(now: now)
            for draft in try house.me.replica.draftMissingWraps(now: now) { try house.me.replica.commit(try house.mine.sign(draft)) }
        }
        let wraps = house.me.replica.wrapsToPassOn().keys.sorted()
        let message = HouseholdTodayMessage.have(wraps: wraps, entries: []).encoded
        #expect(throws: Never.self, "\(wraps.count) wraps") { _ = try HouseholdTodayMessage.decode(message) }
    }

    // MARK: - What became of a dish

    /// Rae (the cook) says gone, for everybody. I, who have Sam blocked, say it too. Rae meets Ann.
    @Test func theCooksOwnGoneReachesTheOthersThoughABlockerSaidItToo() async throws {
        let room = HouseholdTodayRoom(seed: 1)
        try await room.found(["me", "sam", "rae", "ann"])
        try await room.block("sam", by: "me")
        let pie = try await room.cook("rae", "pie")
        _ = await room.swap("rae", "me")
        _ = await room.swap("rae", "ann")
        await room.advance(60)
        try await room.say("rae", .gone, "rae", pie)
        _ = await room.swap("rae", "me")
        await room.advance(60)
        try await room.say("me", .gone, "rae", pie)
        _ = await room.swap("me", "rae")
        #expect(await room.state("rae", "rae", pie) == .gone)
        _ = await room.swap("rae", "ann")
        #expect(await room.items("ann") == [pie])
        #expect(await room.state("ann", "rae", pie) == .gone, "Ann still has the pie on the table")
    }

    // MARK: - The list

    /// What Rae's phone, with nothing changed on it, tells Sam's about what I wrote after I blocked him.
    @Test func theListDoesNotTellSomebodyBlockedWhatIsKeptFromHim() async throws {
        let room = HouseholdTodayRoom(seed: 2)
        try await room.found(["me", "sam", "rae"])
        let soup = try await room.cook("me", "soup")
        _ = await room.swap("me", "sam")
        _ = await room.swap("me", "rae")
        try await room.block("sam", by: "me")
        await room.advance(600)
        try await room.cook("me", "stew")
        try await room.say("me", .fridge, "me", soup)
        _ = await room.swap("me", "rae")
        let rae = await room.side("rae")
        let sam = await room.key("sam")
        var talk = HouseholdTodayTalk(partner: sam)
        _ = talk.begin(rae)
        _ = talk.receive(HouseholdTodayMessage.who(version: 1, reader: 1, household: rae.replica.household,
                                                   statements: Array(rae.replica.roster.statements.keys)).encoded, rae)
        var told: [HouseholdTodayEntry] = []
        for case .send(let bytes) in talk.receive(HouseholdTodayMessage.statements([], more: false).encoded, rae) {
            if case .have(_, let entries) = try HouseholdTodayMessage.decode(bytes) { told = entries }
        }
        let secret = rae.board.held.values.filter { $0.row.header.passing == .ownersDevices }
        #expect(secret.count == 3)
        let named = secret.filter { thing in told.contains { $0.mark == thing.mark && $0.stamp == thing.row.header.stamp } }
        #expect(named.isEmpty, "\(named.count) of 3 are named to Sam, with the very time I wrote them")
    }

    // MARK: - Gone, and back

    @Test func aGoneSaidByADeviceThatWentStays() async throws {
        var house = try await HouseholdTodayHouse()
        var board = house.board()
        let pie = try house.row(by: house.sam, item: .random())
        let table = try house.state(.table, of: pie, by: house.sam, at: Self.start + 200)
        let gone = try house.state(.gone, of: pie, by: house.rae, at: Self.start + 900)
        _ = board.take([pie, table, gone].map(\.bytes), from: house.rae.device, roster: house.view, now: now)
        #expect(board.holds(gone))
        // Rae leaves the household in the evening. Ann's phone, which missed the "gone", meets mine.
        try house.takeOut(house.rae, at: now)
        _ = board.take([table.bytes], from: house.sam.device, roster: house.view, now: now + 60)
        #expect(board.holds(gone), "the pie is on the table again")
    }

    @Test func aStateOutlivesItsDishByTheDayItShould() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        let item = HouseholdItemID.random()
        let dish = try board.draft(.dish, item: item, body: Data(), keepUntil: now + 7 * Self.day, hasBlockedSomeone: false, now: now)
        let row = try dish.signed(with: try house.mine.signature(over: dish.transcript))
        let isThere = board.put(row, roster: house.view, now: now)
        #expect(isThere)
        let state = try board.draftState(.gone, owner: house.mine.member, item: item, hasBlockedSomeone: false, now: now + 60)
        #expect(state.header.keepUntil >= row.header.keepUntil + HouseholdTodayBounds.stateOutlivesDishMilliseconds)
    }

    // MARK: - A clock that was wrong for a moment

    @Test func aClockThatWasAheadForAMomentGetsEverythingOnceItIsRight() async throws {
        let room = HouseholdTodayRoom(seed: 3)
        try await room.found(["a", "b"])
        let pie = try await room.cook("a", "pie")
        await room.house.setClockOffset("b", seconds: 30 * Self.day)
        _ = await room.swap("a", "b")
        #expect(await room.items("b").isEmpty)
        await room.house.setClockOffset("b", seconds: 0)
        await room.advance(7 * 3_600)
        _ = await room.swap("a", "b")
        #expect(await room.items("b") == [pie], "refused for thirty days and six hours")
    }

    // MARK: - A block while a row is being signed

    private final class SlowIdentity: HouseholdDeviceIdentity, Sendable {
        let inner: TestHouseholdIdentity
        var keys: HouseholdDeviceKeys { inner.keys }
        private let next = Mutex<(@Sendable () async -> Void)?>(nil)
        init(_ inner: TestHouseholdIdentity) { self.inner = inner }
        func whileSigning(_ happens: @escaping @Sendable () async -> Void) { next.withLock { $0 = happens } }
        func sign(_ transcript: Data, purpose: CryptographicPurpose) async throws -> Data {
            let happens = next.withLock { next in
                defer { next = nil }
                return next
            }
            await happens?()
            return try await inner.sign(transcript, purpose: purpose)
        }
        func sharedSecret(withEphemeralPublicKey ephemeral: Data) async throws -> SharedSecret {
            try await inner.sharedSecret(withEphemeralPublicKey: ephemeral)
        }
    }

    @Test func aBlockMadeWhileADishIsSignedHoldsForTheDish() async throws {
        let room = HouseholdTodayRoom(seed: 4)
        try await room.found(["me", "sam", "rae"])
        let phone = await room.phone("me")
        let sam = await room.phone("sam").member
        let identity = SlowIdentity(phone.identity)
        let session = HouseholdSession(replica: await phone.session.replica, identity: identity,
                                       transport: HouseholdFakeTransport(cloud: HouseholdFakeCloud(), member: phone.member.bytes, client: "me"))
        let board = HouseholdTodayBoard(household: await session.replica.household, me: phone.member, device: identity.keys.signing)
        let desk = HouseholdTodayDesk(board: board, session: session, store: nil, mayRun: { true })
        let now = await room.now
        identity.whileSigning {
            do {
                try await session.edit { $0.setBlocked(sam, true) }
                _ = try await desk.applyBlocks(now: now)
            } catch {
                Issue.record(error)
            }
        }
        #expect(try await desk.put(.dish, item: .random(), body: Data("stew".utf8), keepUntil: now + Self.day, now: now))
        let row = try #require(await desk.board.held.values.first).row
        #expect(row.header.passing == .ownersDevices, "Rae will hand it to Sam")
    }

    // MARK: - Who is out

    @Test func somebodyTakenOutDoesNotHearWhoCameAfterwards() async throws {
        let room = HouseholdTodayRoom(seed: 5)
        try await room.found(["a", "b", "d"])
        try await room.takeOut("d", by: "a")
        await room.advance(2 * Self.day)
        try await room.add("e", host: "a")
        let e = await room.phone("e")
        let swap = await room.swap("a", "d")
        #expect(swap.endings == [.onlyTheRoster, .onlyTheRoster])
        let heard = await room.phone("d").session.replica.roster
        #expect(heard.view.access(for: e.member) == nil, "d has the way in to the shelf of somebody who came two days after d went")
        #expect(!heard.view.currentMembers.contains(e.member))
    }

    /// The core's own rule (HouseholdReplica+Outbox.sealingKey): "How a shelf is reached is for those who are in, and for nobody who has gone".
    @Test func somebodyTakenOutIsNotToldTheNewWayToAShelf() async throws {
        let room = HouseholdTodayRoom(seed: 7)
        try await room.found(["a", "b", "d"])
        try await room.takeOut("d", by: "a")
        await room.advance(Self.day)
        let a = await room.phone("a"), at = await room.now
        let secret = Data("the new link".utf8)
        let draft = try await a.session.edit { try $0.draftLink(access: secret, now: at) }
        let row = try await a.identity.sign(draft)
        try await a.session.edit { try $0.commit(row) }
        #expect(await room.swap("a", "d").endings == [.onlyTheRoster, .onlyTheRoster])
        let d = await room.phone("d").session.replica.roster
        #expect(d.view.access(for: a.member) != secret, "d can read where a's shelf is now")
    }

    // MARK: - Keys

    @Test func aHousemateCannotKeepARealKeyFromBeingPassedOn() async throws {
        var house = try await HouseholdTodayHouse()
        let real = try house.me.makeKey(now: now)
        for draft in try house.me.replica.draftMissingWraps(now: now) { try house.me.replica.commit(try house.mine.sign(draft)) }
        let wanted = HouseholdKeyWrap.item(key: real.certificate.id, recipient: house.rae.device)
        #expect(house.me.replica.wrapsToPassOn()[wanted] != nil)
        var junk: [Data] = []
        for index in 0 ..< 2 {
            let stamp = HouseholdStamp(milliseconds: UInt64(now.timeIntervalSince1970 * 1000), counter: UInt32(index), tieBreak: 1)
            let key = try house.sam.makeKey(number: .max, household: house.household, madeAt: stamp, ended: house.view.endedDigest)
            let sealed = try HouseholdKeyWrap.make(key, for: house.rae.keys)
            let broken = HouseholdKeyWrap(certificate: sealed.certificate, recipient: sealed.recipient, ephemeral: sealed.ephemeral, sealed: Data(count: 60))
            junk.append(try house.sam.row(HouseholdRowKind(.keyWrap), household: house.household, item: broken.item, stamp: stamp, body: broken.body).bytes)
        }
        house.me.replica.take(handedOver: junk, now: now)
        #expect(house.me.replica.wrapsToPassOn()[wanted] != nil, "Rae gets two keys that do not open and not the real one")
    }

    // MARK: - A later build's first message

    @Test func aLaterFernletMayAddToItsFirstMessage() async throws {
        let room = HouseholdTodayRoom(seed: 6)
        try await room.found(["a", "b"])
        let side = await room.side("a")
        for (reader, want) in [(UInt16(2), HouseholdTodayEnding?.some(.newerFernlet)), (1, nil)] {
            var talk = HouseholdTodayTalk(partner: await room.key("b"))
            _ = talk.begin(side)
            let who = HouseholdTodayMessage.who(version: 2, reader: reader, household: side.replica.household, statements: []).encoded + Data([0, 1, 2])
            let ending = talk.receive(who, side).compactMap { if case .end(let ending) = $0 { ending } else { nil } }.last
            #expect(ending == want, "reader \(reader): \(String(describing: ending))")
        }
    }

    // MARK: - Time

    @Test func theWorstTakeIsQuick() async throws {
        var house = try await HouseholdTodayHouse()
        var board = house.board()
        var flood: [Data] = []
        for index in 0 ..< 768 { flood.append(try house.row(index % 2 == 0 ? "dish" : "dish-state", by: house.sam, owner: index % 2 == 0 ? nil : house.rae.member,
                                                           item: .random(), at: Self.start + Double(index), keepDays: 5).bytes) }
        try house.takeOut(house.sam)
        let clock = ContinuousClock()
        let took = clock.measure { _ = board.take(flood, from: house.rae.device, roster: house.view, now: now) }
        #expect(took < .seconds(3))
    }
}
