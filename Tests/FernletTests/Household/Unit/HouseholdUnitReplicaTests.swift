// HouseholdUnitReplicaTests.swift
// The replica's rules that need no network: which copy of a row wins, clearing and removing, the
// ledger of what a person shares, the key that may seal new rows, what is written to the shelf and
// why, and writing a replica down and reading it back (plan sections 2, 4 and 6).

import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdUnitReplicaTests {
    private let start = HouseholdUnitFounder.start
    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    private func jointName(_ replica: HouseholdReplica, _ kind: HouseholdKnownKind, _ item: HouseholdItemID) -> String {
        replica.namer.name(kind: HouseholdRowKind(kind), author: nil, item: item)
    }

    private func jointRow(_ replica: HouseholdReplica, _ kind: HouseholdKnownKind, _ item: HouseholdItemID, body: String,
                          stamp: HouseholdStamp, state: HouseholdRowState = .live) throws -> HouseholdLastingRow {
        let header = HouseholdRowHeader(household: replica.household, kind: HouseholdRowKind(kind), item: item,
                                        stamp: stamp, state: state)
        return .joint(try HouseholdJointRow(header: header, body: Data(body.utf8)))
    }

    private func stamp(_ date: Date, _ tieBreak: UInt64 = 5) -> HouseholdStamp {
        HouseholdStamp(milliseconds: UInt64(date.timeIntervalSince1970 * 1000), counter: 0, tieBreak: tieBreak)
    }

    // MARK: - Founding

    @Test func aFoundersReplicaStartsActiveWithTheFounderInAndOneKey() async throws {
        let founder = try await HouseholdUnitFounder()
        let replica = founder.replica
        #expect(replica.status == .active)
        #expect(replica.me == founder.person.member)
        #expect(replica.device == founder.person.keys)
        #expect(replica.roster.view.currentMembers == [founder.person.member])
        #expect(replica.otherMembers.isEmpty)
        #expect(replica.rows.count == 1)
        #expect(replica.ring.keys.count == 1)
        #expect(replica.writeKey?.certificate.number == 1)
        #expect(replica.writeKey?.certificate.maker == founder.person.device)
        #expect(replica.roster.view.access(for: replica.me) == Data("founder-shelf".utf8))
        // The household's id is the digest of its one founding statement.
        let founding = try #require(replica.roster.statements.values.first)
        #expect(replica.household == HouseholdStatement.householdID(founder: founding.signer, member: founding.signerMember,
                                                                    stamp: founding.stamp, body: founding.row.body))
        // The first key was made after the founding statement, so it may seal it.
        #expect(try #require(replica.writeKey).certificate.madeAt > founding.stamp)
    }

    @Test func twoHouseholdsFoundedByOnePhoneAreDifferentHouseholds() async throws {
        let person = HouseholdUnitPerson()
        let one = try HouseholdFoundingDraft(keys: person.keys, access: nil, now: start)
        let two = try HouseholdFoundingDraft(keys: person.keys, access: nil, now: start)
        #expect(one.member == HouseholdMemberID(firstPhone: person.device))
        #expect(one.household != two.household)
        // A founding statement signed for one does not found the other.
        let statement = try person.sign(one.statement)
        let key = try person.sign(two.key)
        #expect(throws: HouseholdEditError.self) { try two.replica(statement: statement, key: key) }
    }

    // MARK: - Joint rows: the newest stamp wins

    @Test func theNewestStampWinsForAJointRow() async throws {
        var founder = try await HouseholdUnitFounder()
        let item = HouseholdItemID.random()
        try founder.replica.putJoint(.grocery, item: item, body: Data("leeks".utf8), now: at(10))
        try founder.replica.putJoint(.grocery, item: item, body: Data("two leeks".utf8), now: at(10))
        #expect(founder.replica.visibleRows(of: .grocery).map(\.row.body) == [Data("two leeks".utf8)])
        // A wall clock that went backwards does not make the later edit lose.
        try founder.replica.putJoint(.grocery, item: item, body: Data("three leeks".utf8), now: at(-3_600))
        #expect(founder.replica.visibleRows(of: .grocery).map(\.row.body) == [Data("three leeks".utf8)])
        #expect(founder.replica.rows.values.filter { $0.header.kind.known == .grocery }.count == 1)
    }

    @Test func anOlderCopyFromAnotherPhoneLosesAndANewerOneWins() async throws {
        var founder = try await HouseholdUnitFounder()
        let item = HouseholdItemID.random()
        try founder.replica.putJoint(.grocery, item: item, body: Data("mine".utf8), now: at(100))
        let name = jointName(founder.replica, .grocery, item)

        let older = try jointRow(founder.replica, .grocery, item, body: "older", stamp: stamp(at(50)))
        #expect(founder.replica.take(handedOver: [older.bytes], now: at(101)) == 0)
        #expect(founder.replica.rows[name]?.body == Data("mine".utf8))

        let newer = try jointRow(founder.replica, .grocery, item, body: "newer", stamp: stamp(at(200)))
        #expect(founder.replica.take(handedOver: [newer.bytes], now: at(201)) == 1)
        #expect(founder.replica.rows[name]?.body == Data("newer".utf8))
        // The same bytes again change nothing.
        #expect(founder.replica.take(handedOver: [newer.bytes, older.bytes], now: at(202)) == 0)
        // The phone's clock moved past the stamp it applied.
        try founder.replica.putJoint(.grocery, item: item, body: Data("after".utf8), now: at(150))
        #expect(founder.replica.rows[name]?.body == Data("after".utf8))
        #expect(try #require(founder.replica.rows[name]).header.stamp > newer.header.stamp)
    }

    @Test func twoCopiesWithOneStampAreOrderedTheSameWayOnEveryPhone() async throws {
        let founder = try await HouseholdUnitFounder()
        let item = HouseholdItemID.random()
        let same = stamp(at(50))
        let one = try jointRow(founder.replica, .grocery, item, body: "one", stamp: same)
        let two = try jointRow(founder.replica, .grocery, item, body: "two", stamp: same)
        let name = jointName(founder.replica, .grocery, item)
        #expect(founder.replica.beats(one, two) != founder.replica.beats(two, one))
        var first = founder.replica
        first.take(handedOver: [one.bytes, two.bytes], now: at(60))
        var second = founder.replica
        second.take(handedOver: [two.bytes, one.bytes], now: at(60))
        #expect(first.rows[name] == second.rows[name])
        // On one stamp, removed beats cleared beats live.
        let cleared = try jointRow(founder.replica, .grocery, item, body: "", stamp: same, state: .cleared)
        let removed = try jointRow(founder.replica, .grocery, item, body: "", stamp: same, state: .removed)
        #expect(founder.replica.beats(cleared, one) && founder.replica.beats(cleared, two))
        #expect(founder.replica.beats(removed, cleared))
        #expect(!founder.replica.beats(one, cleared))
    }

    @Test func aRowStampedMoreThanADayAheadIsNotTakenFromAHandOver() async throws {
        var founder = try await HouseholdUnitFounder()
        let item = HouseholdItemID.random()
        let future = try jointRow(founder.replica, .grocery, item, body: "from tomorrow", stamp: stamp(at(86_400 + 60)))
        #expect(founder.replica.take(handedOver: [future.bytes], now: start) == 0)
        #expect(founder.replica.visibleRows(of: .grocery).isEmpty)
        let before = founder.replica.clock.latest
        #expect(before.milliseconds < future.header.stamp.milliseconds)
        // Exactly a day ahead is taken.
        let edge = try jointRow(founder.replica, .grocery, item, body: "edge", stamp: stamp(at(86_400)))
        #expect(founder.replica.take(handedOver: [edge.bytes], now: start) == 1)
    }

    // MARK: - Clearing

    @Test func aClearedRowCarriesTheStampOfTheRowItSaw() async throws {
        var founder = try await HouseholdUnitFounder()
        let item = HouseholdItemID.random()
        try founder.replica.putJoint(.grocery, item: item, body: Data("leeks".utf8), now: at(10))
        let name = jointName(founder.replica, .grocery, item)
        let seen = try #require(founder.replica.rows[name])
        let clockBefore = founder.replica.clock

        #expect(try founder.replica.clear(.grocery, items: [item]) == 1)
        let cleared = try #require(founder.replica.rows[name])
        #expect(cleared.header.state == .cleared)
        #expect(cleared.header.stamp == seen.header.stamp)
        #expect(cleared.body.isEmpty)
        #expect(founder.replica.visibleRows(of: .grocery).isEmpty)
        // Clearing reads no clock.
        #expect(founder.replica.clock == clockBefore)
        // Two phones clearing the same thing write the same row, byte for byte.
        let expected = try jointRow(founder.replica, .grocery, item, body: "", stamp: seen.header.stamp, state: .cleared)
        #expect(cleared.bytes == expected.bytes)
        // Clearing what is already cleared, or what was never there, clears nothing.
        #expect(try founder.replica.clear(.grocery, items: [item, .random()]) == 0)
    }

    @Test func aClearedRowLosesToALaterEdit() async throws {
        var founder = try await HouseholdUnitFounder()
        let item = HouseholdItemID.random()
        try founder.replica.putJoint(.grocery, item: item, body: Data("leeks".utf8), now: at(10))
        #expect(try founder.replica.clear(.grocery, items: [item]) == 1)
        try founder.replica.putJoint(.grocery, item: item, body: Data("leeks again".utf8), now: at(20))
        #expect(founder.replica.visibleRows(of: .grocery).map(\.row.body) == [Data("leeks again".utf8)])
    }

    @Test func aRowWrittenAtTheSameMomentAsAClearStays() async throws {
        var founder = try await HouseholdUnitFounder()
        let item = HouseholdItemID.random()
        try founder.replica.putJoint(.grocery, item: item, body: Data("leeks".utf8), now: at(10))
        let name = jointName(founder.replica, .grocery, item)
        let seen = try #require(founder.replica.rows[name])
        var other = founder.replica
        // This phone clears what it saw; another phone edits the line at the same moment.
        #expect(try founder.replica.clear(.grocery, items: [item]) == 1)
        try other.putJoint(.grocery, item: item, body: Data("three leeks".utf8), now: at(10.5))
        let edit = try #require(other.rows[name])
        let cleared = try #require(founder.replica.rows[name])

        // Whichever order they meet in, the edit is what both show.
        #expect(founder.replica.take(handedOver: [edit.bytes], now: at(11)) == 1)
        #expect(other.take(handedOver: [cleared.bytes], now: at(11)) == 0)
        #expect(founder.replica.rows[name] == other.rows[name])
        #expect(founder.replica.visibleRows(of: .grocery).map(\.row.body) == [Data("three leeks".utf8)])
        // And a clear does beat the row it saw, on a phone that still shows it.
        var third = other
        third.rows[name] = seen
        #expect(third.take(handedOver: [cleared.bytes], now: at(11)) == 1)
    }

    @Test func onlyListsCanBeCleared() async throws {
        var founder = try await HouseholdUnitFounder()
        #expect(throws: HouseholdEditError.notAllowed) { try founder.replica.clear(.walkLine, items: [.random()]) }
        #expect(throws: HouseholdEditError.notAllowed) { try founder.replica.clear(.departedRemoval, items: [.random()]) }
    }

    // MARK: - Removing

    @Test func removingAnOwnRowIsARowAndSharingAgainLaterWins() async throws {
        var founder = try await HouseholdUnitFounder()
        let item = HouseholdItemID.random()
        let first = try founder.put(.recipe, item: item, body: Data("soup".utf8), now: at(10))
        let rowsBefore = founder.replica.rows.count
        #expect(founder.replica.visibleRows(of: .recipe).map(\.row.body) == [Data("soup".utf8)])

        try founder.replica.commit(try founder.person.sign(try founder.replica.draftRemoval(.recipe, item: item, now: at(20))))
        let removal = try #require(founder.replica.ownRow(.recipe, item: item))
        #expect(removal.header.state == .removed)
        #expect(removal.body.isEmpty)
        #expect(removal.header.stamp > first.header.stamp)
        #expect(founder.replica.visibleRows(of: .recipe).isEmpty)
        // A removal is a value under the same name, not an absence.
        #expect(founder.replica.rows.count == rowsBefore)
        // The old copy turning up again does not bring it back.
        #expect(founder.replica.take(handedOver: [first.bytes], now: at(21)) == 0)
        #expect(founder.replica.visibleRows(of: .recipe).isEmpty)

        try founder.put(.recipe, item: item, body: Data("soup, again".utf8), now: at(30))
        #expect(founder.replica.visibleRows(of: .recipe).map(\.row.body) == [Data("soup, again".utf8)])
        #expect(founder.replica.ownRow(.recipe, item: item)?.header.state == .live)
    }

    @Test func aRemovalOfSomethingNeverSharedIsRefused() async throws {
        var founder = try await HouseholdUnitFounder()
        #expect(throws: HouseholdEditError.notFound) { try founder.replica.draftRemoval(.recipe, item: .random(), now: at(1)) }
    }

    @Test func removingAJointRowIsAValueAndWritingItAgainLaterWins() async throws {
        var founder = try await HouseholdUnitFounder()
        let item = HouseholdItemID.random()
        try founder.replica.putJoint(.basic, item: item, body: Data("salt".utf8), now: at(10))
        let name = jointName(founder.replica, .basic, item)
        let live = try #require(founder.replica.rows[name])
        try founder.replica.removeJoint(.basic, item: item, now: at(20))
        #expect(founder.replica.rows[name]?.header.state == .removed)
        #expect(founder.replica.visibleRows(of: .basic).isEmpty)
        #expect(founder.replica.take(handedOver: [live.bytes], now: at(21)) == 0)
        try founder.replica.putJoint(.basic, item: item, body: Data("sea salt".utf8), now: at(30))
        #expect(founder.replica.visibleRows(of: .basic).map(\.row.body) == [Data("sea salt".utf8)])
    }

    // MARK: - The ledger

    @Test func ownRowIsTheLedgerOfWhatThisPersonShares() async throws {
        var founder = try await HouseholdUnitFounder()
        let item = HouseholdItemID.random()
        #expect(founder.replica.ownRow(.recipe, item: item) == nil)
        let row = try founder.put(.recipe, item: item, body: Data("soup".utf8), now: at(10))
        #expect(founder.replica.ownRow(.recipe, item: item) == .authored(row))
        #expect(founder.replica.ownRow(.recipe, item: .random()) == nil)
        #expect(founder.replica.ownRow(.product, item: item) == nil)
        #expect(founder.replica.ownRow(.food, item: item) == nil)
        // After a removal the ledger still answers, and says removed.
        try founder.replica.commit(try founder.person.sign(try founder.replica.draftRemoval(.recipe, item: item, now: at(20))))
        #expect(founder.replica.ownRow(.recipe, item: item)?.header.state == .removed)
    }

    @Test func twoPeoplesRowsWithOneItemIdAreTwoItems() async throws {
        var founder = try await HouseholdUnitFounder()
        let other = HouseholdUnitPerson()
        try founder.add(other, now: at(5))
        let item = HouseholdItemID.random()
        let mine = try founder.put(.recipe, item: item, body: Data("my soup".utf8), now: at(10))
        let theirs = try other.row(HouseholdRowKind(.recipe), household: founder.replica.household, item: item,
                                   stamp: stamp(at(11)), body: Data("their soup".utf8))
        #expect(founder.replica.take(handedOver: [theirs.bytes], now: at(12)) == 1)
        #expect(founder.replica.ownRow(.recipe, item: item) == .authored(mine))
        let shown = founder.replica.visibleRows(of: .recipe)
        #expect(Set(shown.map(\.row.body)) == [Data("my soup".utf8), Data("their soup".utf8)])
        #expect(shown.allSatisfy { !$0.authorHasLeft && $0.isReadable })
    }

    @Test func aRowByAPhoneTheRosterDoesNotKnowIsNotShownAndNeverReplacesTheAuthorsOwn() async throws {
        var founder = try await HouseholdUnitFounder()
        let item = HouseholdItemID.random()
        // A phone nobody added, writing under the founder's member id, with a later stamp.
        let impostor = HouseholdUnitPerson(member: founder.person.member)
        let forged = try impostor.row(HouseholdRowKind(.recipe), household: founder.replica.household, item: item,
                                      stamp: stamp(at(500)), body: Data("not soup".utf8))
        var early = founder.replica
        // Arriving first, it is not taken and not shown.
        #expect(early.take(handedOver: [forged.bytes], now: at(501)) == 0)
        #expect(early.visibleRows(of: .recipe).isEmpty)

        let real = try founder.put(.recipe, item: item, body: Data("soup".utf8), now: at(10))
        #expect(founder.replica.take(handedOver: [forged.bytes], now: at(501)) == 0)
        #expect(founder.replica.ownRow(.recipe, item: item) == .authored(real))
        // And the real row is taken where the forged one arrived first, older stamp and all.
        #expect(early.take(handedOver: [real.bytes], now: at(502)) == 1)
        #expect(early.visibleRows(of: .recipe).map(\.row.body) == [Data("soup".utf8)])
    }

    @Test func anEditIsRefusedWhenItIsNotThisPersonsToMake() async throws {
        var founder = try await HouseholdUnitFounder()
        let item = HouseholdItemID.random()
        #expect(throws: HouseholdEditError.notAllowed) { try founder.replica.draftAuthored(.grocery, item: item, body: Data(), now: at(1)) }
        #expect(throws: HouseholdEditError.notAllowed) { try founder.replica.draftAuthored(.roster, item: item, body: Data(), now: at(1)) }
        #expect(throws: HouseholdEditError.notAllowed) { try founder.replica.draftAuthored(.keyWrap, item: item, body: Data(), now: at(1)) }
        #expect(throws: HouseholdEditError.notAllowed) {
            try founder.replica.draftAuthored(.recipe, item: item, body: Data(), state: .cleared, now: at(1))
        }
        #expect(throws: HouseholdEditError.tooLarge) {
            try founder.replica.draftAuthored(.recipe, item: item, body: Data(count: HouseholdBounds.maxBodyBytes + 1), now: at(1))
        }
        #expect(throws: HouseholdEditError.tooLarge) {
            try founder.replica.draftAuthored(.recipe, item: item, body: Data(), photo: Data(count: HouseholdBounds.maxPhotoBytes + 1), now: at(1))
        }
        #expect(throws: HouseholdEditError.notAllowed) { try founder.replica.putJoint(.recipe, item: item, body: Data(), now: at(1)) }
        #expect(throws: HouseholdEditError.notAllowed) { try founder.replica.putJoint(.departedRemoval, item: item, body: Data(), now: at(1)) }
        #expect(throws: HouseholdEditError.notAllowed) { try founder.replica.putJoint(.walkLine, item: item, body: Data(), now: at(1)) }
        #expect(throws: HouseholdEditError.tooLarge) {
            try founder.replica.putJoint(.grocery, item: item, body: Data(count: HouseholdBounds.maxBodyBytes + 1), now: at(1))
        }
        // A row signed by somebody else, or for another household, is not committed as this phone's.
        let other = HouseholdUnitPerson()
        let theirs = try other.row(HouseholdRowKind(.recipe), household: founder.replica.household, item: item,
                                   stamp: stamp(at(2)), body: Data())
        #expect(throws: HouseholdEditError.invalid) { try founder.replica.commit(theirs) }
        let elsewhere = try founder.person.row(HouseholdRowKind(.recipe), household: .random(), item: item,
                                               stamp: stamp(at(2)), body: Data())
        #expect(throws: HouseholdEditError.invalid) { try founder.replica.commit(elsewhere) }
        #expect(founder.replica.rows.count == 1)
    }

    @Test func aPhoneThatIsOutEditsNothing() async throws {
        var founder = try await HouseholdUnitFounder()
        founder.replica.status = .left(at: at(1))
        #expect(throws: HouseholdEditError.notIn) { try founder.replica.putJoint(.grocery, item: .random(), body: Data(), now: at(2)) }
        #expect(throws: HouseholdEditError.notIn) { try founder.replica.draftAuthored(.recipe, item: .random(), body: Data(), now: at(2)) }
        #expect(throws: HouseholdEditError.notIn) { try founder.replica.draftLink(access: Data("x".utf8), now: at(2)) }
        #expect(founder.replica.outbox(now: at(3)).isEmpty)
    }

    // MARK: - Day flags

    @Test func aDayFlagIsADayAndTrueOrFalseAndTrueWinsOnItsDay() async throws {
        var founder = try await HouseholdUnitFounder()
        let pet = HouseholdItemID.random()
        let day: UInt32 = 20_833
        #expect(!founder.replica.dayFlag(.walkLine, item: pet, day: day))
        try founder.replica.setDayFlag(.walkLine, item: pet, day: day, flag: false)
        #expect(!founder.replica.dayFlag(.walkLine, item: pet, day: day))
        try founder.replica.setDayFlag(.walkLine, item: pet, day: day, flag: true)
        #expect(founder.replica.dayFlag(.walkLine, item: pet, day: day))
        // False on the same day does not take it back.
        try founder.replica.setDayFlag(.walkLine, item: pet, day: day, flag: false)
        #expect(founder.replica.dayFlag(.walkLine, item: pet, day: day))
        #expect(!founder.replica.dayFlag(.walkLine, item: pet, day: day + 1))
        #expect(!founder.replica.dayFlag(.walkLine, item: .random(), day: day))
        // The row carries no clock reading.
        let row = try #require(founder.replica.rows[jointName(founder.replica, .walkLine, pet)])
        #expect(row.header.stamp == .dayFlag(day: day, flag: true))
        #expect(row.body.isEmpty)
        // The next day starts false, and yesterday's true is gone.
        try founder.replica.setDayFlag(.walkLine, item: pet, day: day + 1, flag: false)
        #expect(!founder.replica.dayFlag(.walkLine, item: pet, day: day + 1))
        #expect(!founder.replica.dayFlag(.walkLine, item: pet, day: day))
        // An earlier day's true does not come back over it.
        try founder.replica.setDayFlag(.walkLine, item: pet, day: day, flag: true)
        #expect(!founder.replica.dayFlag(.walkLine, item: pet, day: day))
    }

    @Test func onlyAWalkLineIsADayFlag() async throws {
        var founder = try await HouseholdUnitFounder()
        #expect(throws: HouseholdEditError.notAllowed) { try founder.replica.setDayFlag(.grocery, item: .random(), day: 1, flag: true) }
        #expect(throws: HouseholdEditError.notAllowed) { try founder.replica.setDayFlag(.pet, item: .random(), day: 1, flag: true) }
        #expect(!founder.replica.dayFlag(.grocery, item: .random(), day: 1))
    }

    @Test func aDayFlagDoesNotMoveThePhonesClock() async throws {
        var founder = try await HouseholdUnitFounder()
        let before = founder.replica.clock
        // A day far in the future: were it a clock stamp it would drag every later edit with it.
        try founder.replica.setDayFlag(.walkLine, item: .random(), day: 40_000, flag: true)
        #expect(founder.replica.clock == before)
        let flagged = try jointRow(founder.replica, .walkLine, .random(), body: "", stamp: .dayFlag(day: 40_001, flag: true))
        #expect(founder.replica.take(handedOver: [flagged.bytes], now: at(1)) == 0 || founder.replica.clock == before)
        #expect(founder.replica.clock == before)
    }

    // MARK: - The key that may seal new rows

    @Test func theWriteKeyIsNilRightAfterSomeoneIsTakenOutAndTheNewKeyBecomesIt() async throws {
        var founder = try await HouseholdUnitFounder()
        let other = HouseholdUnitPerson()
        let first = try #require(founder.replica.writeKey)
        try founder.add(other, now: at(10))
        // Adding someone changes no key.
        #expect(founder.replica.writeKey == first)
        try founder.put(.recipe, item: .random(), body: Data("soup".utf8), now: at(20))
        #expect(founder.replica.outbox(now: at(21)).needsKey == false)

        try founder.takeOut(other.member, now: at(30))
        #expect(founder.replica.roster.view.currentMembers == [founder.person.member])
        #expect(founder.replica.writeKey == nil)
        // The person's own edits wait for a key; the statement that says who went does not.
        let waiting = founder.replica.outbox(now: at(31))
        #expect(waiting.needsKey)
        #expect(!waiting.items.contains { $0.row.header.kind.known == .recipe })
        #expect(waiting.items.contains { $0.row.header.kind.known == .roster })

        let second = try founder.makeKey(now: at(32))
        #expect(second.certificate.number == 2)
        #expect(founder.replica.writeKey == second)
        let ready = founder.replica.outbox(now: at(33))
        #expect(!ready.needsKey)
        #expect(ready.items.contains { $0.row.header.kind.known == .recipe })
        // The old key is kept, so old rows stay readable.
        #expect(founder.replica.ring.keys[first.certificate.id] == first)
    }

    @Test func theWriteKeyIsNilAfterSomeoneLeavesToo() async throws {
        var founder = try await HouseholdUnitFounder()
        let other = HouseholdUnitPerson()
        let added = try founder.add(other, now: at(10))
        let left = try other.sign(try HouseholdStatement.draft(
            body: HouseholdStatementBody.ending(takenOut: false, target: added.header.item, honored: []),
            household: founder.replica.household, author: other.member, device: other.device, stamp: stamp(at(20))))
        #expect(founder.replica.take(handedOver: [left.bytes], now: at(21)) == 1)
        #expect(!founder.replica.roster.view.isCurrent(other.member))
        #expect(founder.replica.writeKey == nil)
        try founder.makeKey(now: at(22))
        #expect(founder.replica.writeKey?.certificate.number == 2)
    }

    @Test func aKeyMadeBeforeSomeoneWentOrByAPhoneThatIsOutIsNeverTheWriteKey() async throws {
        var founder = try await HouseholdUnitFounder()
        let other = HouseholdUnitPerson()
        try founder.add(other, now: at(10))
        let nobodyGone = founder.replica.roster.view.endedDigest
        #expect(nobodyGone == HouseholdRosterView.empty.endedDigest)
        try founder.takeOut(other.member, now: at(30))
        let household = founder.replica.household
        let oneGone = founder.replica.roster.view.endedDigest
        #expect(oneGone != nobodyGone)
        // A key whose maker saw nobody gone: a higher number does not help it, and neither does a
        // stamp that claims it was made after the ending. No clock is asked.
        let early = try #require(try HouseholdUnitCertificate.key(number: 50, id: .random(), household: household,
                                                                  maker: founder.person, madeAt: stamp(at(999)),
                                                                  secret: HouseholdUnitBytes.run(1, 32), ended: nobodyGone))
        #expect(founder.replica.accept(early) == true)
        #expect(founder.replica.writeKey == nil)
        // A key the taken-out phone makes afterwards, with the right digest.
        let byLeaver = try #require(try HouseholdUnitCertificate.key(number: 60, id: .random(), household: household,
                                                                     maker: other, madeAt: stamp(at(40)),
                                                                     secret: HouseholdUnitBytes.run(2, 32), ended: oneGone))
        #expect(founder.replica.accept(byLeaver) == true)
        #expect(founder.replica.writeKey == nil)
        // One by a phone nobody ever added, and one by a phone under somebody else's member id.
        let byStranger = try #require(try HouseholdUnitCertificate.key(number: 70, id: .random(), household: household,
                                                                       maker: HouseholdUnitPerson(), madeAt: stamp(at(40)),
                                                                       secret: HouseholdUnitBytes.run(3, 32), ended: oneGone))
        #expect(founder.replica.accept(byStranger) == true)
        let borrowed = HouseholdUnitPerson(member: founder.person.member)
        let byBorrowed = try #require(try HouseholdUnitCertificate.key(number: 80, id: .random(), household: household,
                                                                       maker: borrowed, madeAt: stamp(at(40)),
                                                                       secret: HouseholdUnitBytes.run(4, 32), ended: oneGone))
        #expect(founder.replica.accept(byBorrowed) == true)
        #expect(founder.replica.writeKey == nil)
        // This phone's next key is numbered above all of them, carries what it sees, and becomes the write key.
        let mine = try founder.makeKey(now: at(50))
        #expect(mine.certificate.number == 81)
        #expect(mine.certificate.ended == oneGone)
        #expect(founder.replica.writeKey == mine)
    }

    @Test func aKeyOfAnotherHouseholdIsNotTakenIn() async throws {
        var founder = try await HouseholdUnitFounder()
        let foreign = try founder.person.makeKey(number: 9, household: .random(), madeAt: stamp(at(5)))
        #expect(founder.replica.accept(foreign) == false)
        #expect(founder.replica.ring.keys.count == 1)
        #expect(founder.replica.ring.nextNumber == 2)
    }

    @Test func twoKeysMadeAtOnceSettleOnTheLargerId() async throws {
        var founder = try await HouseholdUnitFounder()
        let other = HouseholdUnitPerson()
        let third = HouseholdUnitPerson()
        try founder.add(other, now: at(10))
        try founder.add(third, now: at(11))
        try founder.takeOut(third.member, now: at(30))
        let household = founder.replica.household
        let gone = founder.replica.roster.view.endedDigest
        let low = try #require(try HouseholdUnitCertificate.key(number: 2, id: HouseholdKeyID(unchecked: Data(repeating: 0x11, count: 16)),
                                                                household: household, maker: founder.person, madeAt: stamp(at(40)),
                                                                secret: HouseholdUnitBytes.run(1, 32), ended: gone))
        let high = try #require(try HouseholdUnitCertificate.key(number: 2, id: HouseholdKeyID(unchecked: Data(repeating: 0xee, count: 16)),
                                                                 household: household, maker: other, madeAt: stamp(at(41)),
                                                                 secret: HouseholdUnitBytes.run(2, 32), ended: gone))
        var one = founder.replica
        one.accept(low)
        #expect(one.writeKey == low)
        one.accept(high)
        var two = founder.replica
        two.accept(high)
        two.accept(low)
        #expect(one.writeKey == high)
        #expect(two.writeKey == high)
    }

    // MARK: - What goes on the shelf, and why

    @Test func ownRowsOwnStatementsAndJointRowsJustWrittenGoUpAsEdits() async throws {
        var founder = try await HouseholdUnitFounder()
        let recipe = try founder.put(.recipe, item: .random(), body: Data("soup".utf8), now: at(10))
        let grocery = HouseholdItemID.random()
        try founder.replica.putJoint(.grocery, item: grocery, body: Data("leeks".utf8), now: at(11))
        let outbox = founder.replica.outbox(now: at(12))
        #expect(outbox.items.count == 3)
        #expect(outbox.items.allSatisfy { $0.reason == .edit })
        #expect(outbox.items.allSatisfy { $0.changeTag == nil })
        #expect(outbox.removals.isEmpty)
        #expect(!outbox.needsKey)
        let names = Set(outbox.items.map(\.name))
        #expect(names.contains(founder.replica.namer.name(for: .authored(recipe))))
        #expect(names.contains(jointName(founder.replica, .grocery, grocery)))
        #expect(outbox.items.contains { $0.row.header.kind.known == .roster })
        #expect(outbox.items.map(\.name) == outbox.items.map(\.name).sorted())
        // Edits only is the same list here.
        #expect(founder.replica.outbox(now: at(12), sending: .editsOnly) == outbox)
    }

    @Test func whatIsOnTheShelfIsNotSentAgain() async throws {
        var founder = try await HouseholdUnitFounder()
        let item = HouseholdItemID.random()
        try founder.put(.recipe, item: item, body: Data("soup".utf8), now: at(10))
        let sent = try founder.upload(now: at(11))
        #expect(sent.items.count == 2)
        #expect(founder.replica.outbox(now: at(12)).isEmpty)
        #expect(founder.replica.holdings[founder.replica.me]?.count == 2)
        // An edit goes up again, with the version mark of the copy it replaces.
        try founder.put(.recipe, item: item, body: Data("better soup".utf8), now: at(13))
        let next = founder.replica.outbox(now: at(14))
        #expect(next.items.count == 1)
        #expect(next.items.first?.reason == .edit)
        #expect(next.items.first?.changeTag?.hasPrefix("saved-") == true)
    }

    @Test func aStatementSomeoneElseSignedIsRepeatedOnEveryShelfAndAWrapNeedsOneCopy() async throws {
        var founder = try await HouseholdUnitFounder()
        let other = HouseholdUnitPerson()
        try founder.add(other, now: at(10))
        try founder.upload(now: at(11))
        // The newcomer announces a link; this phone hears of it.
        let link = try other.sign(try HouseholdStatement.draft(body: HouseholdStatementBody.link(access: Data("new".utf8)),
                                                               household: founder.replica.household, author: other.member,
                                                               device: other.device, stamp: stamp(at(20))))
        #expect(founder.replica.take(handedOver: [link.bytes], now: at(21)) == 1)
        #expect(founder.replica.roster.view.access(for: other.member) == Data("new".utf8))
        // And it wraps the key for the newcomer's phone.
        let wraps = try founder.replica.draftMissingWraps(now: at(22))
        #expect(wraps.count == 1)
        for draft in wraps { try founder.replica.commit(try founder.person.sign(draft)) }
        #expect(try founder.replica.draftMissingWraps(now: at(23)).isEmpty)

        let outbox = founder.replica.outbox(now: at(24))
        let repeated = try #require(outbox.items.first { $0.name == founder.replica.namer.name(for: .authored(link)) })
        #expect(repeated.reason == .everyShelf)
        #expect(repeated.row.bytes == link.bytes)
        let wrap = try #require(outbox.items.first { $0.row.header.kind.known == .keyWrap })
        // A wrap of a key this phone made goes up with whatever is sealed under it (step 2b): it is not
        // held back with the echoes. The repeated statement is.
        #expect(wrap.reason == .edit)
        #expect(outbox.items.count == 2)
        #expect(founder.replica.outbox(now: at(24), sending: .editsOnly).items.map(\.name) == [wrap.name])
        // The wrap is for the newcomer's phone and opens there.
        let decoded = try HouseholdKeyWrap.decode(wrap.row.body)
        #expect(decoded.recipient == other.device)
        let secret = try await other.identity.sharedSecret(withEphemeralPublicKey: decoded.ephemeral)
        #expect(try decoded.open(sharedSecret: secret, recipient: other.keys) == founder.replica.writeKey)
    }

    @Test func aStatementThatDoesNotCountIsNotRepeated() async throws {
        var founder = try await HouseholdUnitFounder()
        let stranger = HouseholdUnitPerson()
        let link = try stranger.sign(try HouseholdStatement.draft(body: HouseholdStatementBody.link(access: Data("x".utf8)),
                                                                  household: founder.replica.household, author: stranger.member,
                                                                  device: stranger.device, stamp: stamp(at(20))))
        try founder.upload(now: at(5))
        founder.replica.take(handedOver: [link.bytes], now: at(21))
        #expect(founder.replica.outbox(now: at(22)).isEmpty)
    }

    @Test func anOwnJointRowThatSomeoneElsesNewerRowOvertookIsLeftAloneOnTheShelf() async throws {
        var founder = try await HouseholdUnitFounder()
        let item = HouseholdItemID.random()
        try founder.replica.putJoint(.grocery, item: item, body: Data("leeks".utf8), now: at(10))
        try founder.upload(now: at(11))
        let name = jointName(founder.replica, .grocery, item)
        let mine = try #require(founder.replica.holdings[founder.replica.me]?[name])

        let newer = try jointRow(founder.replica, .grocery, item, body: "three leeks", stamp: stamp(at(20)))
        #expect(founder.replica.take(handedOver: [newer.bytes], now: at(21)) == 1)
        #expect(founder.replica.visibleRows(of: .grocery).map(\.row.body) == [Data("three leeks".utf8)])
        // Nothing is rewritten and nothing is taken off: the old copy loses on every phone anyway.
        let outbox = founder.replica.outbox(now: at(22))
        #expect(!outbox.items.contains { $0.name == name })
        #expect(!outbox.removals.contains(name))
        #expect(founder.replica.holdings[founder.replica.me]?[name] == mine)
        // Editing it again here is an edit, and goes up.
        try founder.replica.putJoint(.grocery, item: item, body: Data("four leeks".utf8), now: at(30))
        let edited = founder.replica.outbox(now: at(31))
        #expect(edited.items.first { $0.name == name }?.reason == .edit)
    }

    /// Reads `row` as if it sat on `member`'s shelf, sealed under the replica's write key.
    private func read(_ row: HouseholdLastingRow, onShelfOf member: HouseholdMemberID, into replica: inout HouseholdReplica,
                      now: Date) throws -> HouseholdIngestReport {
        // Any key the phone holds will do: right after someone went there is no key for new rows yet.
        let key = try #require(replica.writeKey ?? replica.ring.keys.values.first)
        let name = replica.namer.name(for: row)
        let payload = try HouseholdSealer.seal(row.bytes, name: name, shelf: member, household: replica.household, key: key)
        let theirs = HouseholdShelfChanges(member: member.bytes, state: .readable,
                                           changed: [HouseholdSealedRecord(name: name, payload: payload, changeTag: "t1")])
        let own = HouseholdShelfChanges(member: replica.me.bytes, state: .readable)
        return replica.ingest(HouseholdFetchResult(own: own, others: [theirs]), now: now)
    }

    @Test func anOvertakenJointRowIsRewrittenByTheKeeperOnlyAndThenOnlyOnce() async throws {
        var founder = try await HouseholdUnitFounder()
        let other = HouseholdUnitPerson()
        try founder.add(other, now: at(5))
        // The other member's shelf has been read: only someone with a shelf can be picked as keeper.
        let theirShelf = HouseholdShelfChanges(member: other.member.bytes, state: .readable)
        let ownShelf = HouseholdShelfChanges(member: founder.replica.me.bytes, state: .readable)
        _ = founder.replica.ingest(HouseholdFetchResult(own: ownShelf, others: [theirShelf]), now: at(6))
        // Two grocery lines: one this phone is the keeper of, one the other member is.
        var mine: HouseholdItemID?
        var theirs: HouseholdItemID?
        for _ in 0 ..< 200 where mine == nil || theirs == nil {
            let item = HouseholdItemID.random()
            if founder.replica.keeper(of: jointName(founder.replica, .grocery, item)) == founder.replica.me {
                mine = mine ?? item
            } else {
                theirs = theirs ?? item
            }
        }
        let kept = try #require(mine)
        let notKept = try #require(theirs)
        try founder.replica.putJoint(.grocery, item: kept, body: Data("leeks".utf8), now: at(10))
        try founder.replica.putJoint(.grocery, item: notKept, body: Data("milk".utf8), now: at(10))
        try founder.upload(now: at(11))
        #expect(founder.replica.outbox(now: at(12)).isEmpty)

        // The other member edits both lines; this phone reads them from that member's shelf.
        for (item, body) in [(kept, "three leeks"), (notKept, "oat milk")] {
            let newer = try jointRow(founder.replica, .grocery, item, body: body, stamp: stamp(at(20)))
            let report = try read(newer, onShelfOf: other.member, into: &founder.replica, now: at(21))
            #expect(report.rowsTaken == 1)
        }
        #expect(Set(founder.replica.visibleRows(of: .grocery).map(\.row.body)) == [Data("three leeks".utf8), Data("oat milk".utf8)])
        let outbox = founder.replica.outbox(now: at(22))
        // The line this phone does not keep is left exactly as it is on the shelf.
        #expect(!outbox.items.contains { $0.name == jointName(founder.replica, .grocery, notKept) })
        #expect(outbox.removals.isEmpty)
        // The one it keeps goes up once, as an echo, not as an edit.
        let echo = outbox.items.filter { $0.name == jointName(founder.replica, .grocery, kept) }
        #expect(echo.count == 1)
        #expect(echo.first?.reason == .once)
        #expect(echo.first?.row.body == Data("three leeks".utf8))
        #expect(outbox.items.count == 1)
        #expect(founder.replica.outbox(now: at(22), sending: .editsOnly).items.isEmpty)
        try founder.upload(now: at(23))
        #expect(founder.replica.outbox(now: at(24)).isEmpty)
    }

    @Test func aRowReadFromAShelfIsNotedAsHeldThere() async throws {
        var founder = try await HouseholdUnitFounder()
        let other = HouseholdUnitPerson()
        try founder.add(other, now: at(5))
        _ = founder.replica.drainChanges()
        let item = HouseholdItemID.random()
        let row = try jointRow(founder.replica, .basic, item, body: "salt", stamp: stamp(at(20)))
        let report = try read(row, onShelfOf: other.member, into: &founder.replica, now: at(21))
        #expect(report.rowsTaken == 1)
        #expect(report.recordsRefused == 0)
        let name = jointName(founder.replica, .basic, item)
        let holding = try #require(founder.replica.holdings[other.member]?[name])
        #expect(holding.digest == row.digest)
        #expect(holding.stamp == row.header.stamp)
        #expect(holding.keyID == founder.replica.writeKey?.certificate.id)
        #expect(holding.changeTag == "t1")
        #expect(founder.replica.shelves[other.member] == .readable)
        // The store hears of the row and of the holding.
        let changes = founder.replica.drainChanges()
        #expect(Array(changes.rows.keys) == [name])
        #expect(changes.holdings[HouseholdHoldingKey(shelf: other.member, name: name)] == .some(holding))
        // The same reading again takes nothing and writes nothing.
        let again = try read(row, onShelfOf: other.member, into: &founder.replica, now: at(22))
        #expect(again.rowsTaken == 0)
        #expect(founder.replica.drainChanges().rows.isEmpty)
    }

    @Test func aDayFlagThisShelfCarriesIsRepeatedWhenANewerOneArrives() async throws {
        var founder = try await HouseholdUnitFounder()
        let pet = HouseholdItemID.random()
        try founder.replica.setDayFlag(.walkLine, item: pet, day: 20_833, flag: false)
        try founder.upload(now: at(11))
        let name = jointName(founder.replica, .walkLine, pet)
        let walked = try jointRow(founder.replica, .walkLine, pet, body: "", stamp: .dayFlag(day: 20_833, flag: true))
        #expect(founder.replica.take(handedOver: [walked.bytes], now: at(20)) == 1)
        let outbox = founder.replica.outbox(now: at(21))
        let item = try #require(outbox.items.first { $0.name == name })
        #expect(item.reason == .everyShelf)
        #expect(item.row.bytes == walked.bytes)
    }

    @Test func anOldRemovalIsDroppedAfterSixtyDaysAndComesOffTheShelf() async throws {
        var founder = try await HouseholdUnitFounder()
        let item = HouseholdItemID.random()
        try founder.replica.putJoint(.grocery, item: item, body: Data("leeks".utf8), now: at(10))
        try founder.replica.removeJoint(.grocery, item: item, now: at(20))
        try founder.upload(now: at(21))
        let name = jointName(founder.replica, .grocery, item)
        _ = founder.replica.drainChanges()

        let day: TimeInterval = 86_400
        // The phone goes on reading its shelf meanwhile (a phone with no reading for 60 days writes
        // nothing until it has read everything again; that is another test).
        func readOwnShelf(_ now: Date) {
            let own = HouseholdShelfChanges(member: founder.replica.me.bytes, state: .readable)
            _ = founder.replica.ingest(HouseholdFetchResult(own: own, others: []), now: now)
        }
        // One second short of 60 days it stays.
        readOwnShelf(at(20 + 30 * day))
        readOwnShelf(at(20 + 60 * day - 2))
        #expect(founder.replica.outbox(now: at(20 + 60 * day - 1)).isEmpty)
        #expect(founder.replica.rows[name] != nil)
        _ = founder.replica.drainChanges()
        let outbox = founder.replica.outbox(now: at(20 + 60 * day))
        #expect(founder.replica.rows[name] == nil)
        #expect(outbox.removals == [name])
        // The store hears of the drop as a deletion.
        let changes = founder.replica.drainChanges()
        #expect(changes.rows.count == 1)
        #expect(changes.rows.keys.contains(name))
        #expect(changes.rows[name] == .some(nil))
    }

    // MARK: - Adding and countersigning

    @Test func anAddRequestNamesTheEndingsItReliesOnAndRefusesWhatRuleFiveWouldNotCount() async throws {
        var founder = try await HouseholdUnitFounder()
        let other = HouseholdUnitPerson()
        // A new person: their id is the digest of the phone they join with, and nothing is named.
        let first = try founder.replica.makeAddRequest(member: other.member, keys: other.keys, access: nil, now: at(5))
        #expect(first.after.isEmpty)
        #expect(first.member == HouseholdMemberID(firstPhone: other.device))
        #expect(first.host == founder.person.device)
        let added = try founder.add(other, now: at(6))

        // Another phone under their id while they are in: not this phone's to add.
        let secondPhone = HouseholdUnitPerson(member: other.member)
        #expect(throws: HouseholdEditError.notAllowed) {
            try founder.replica.makeAddRequest(member: other.member, keys: secondPhone.keys, access: nil, now: at(7))
        }
        // The phone that is already in cannot be added again.
        #expect(throws: HouseholdEditError.notAllowed) {
            try founder.replica.makeAddRequest(member: other.member, keys: other.keys, access: nil, now: at(7))
        }
        // This person's own second phone: hosted by their own phone, naming the `added` it hosts from.
        let mySecond = HouseholdUnitPerson(member: founder.person.member)
        let hostedFrom = try #require(founder.replica.roster.openMemberships(of: founder.person.member).first?.addID)
        #expect(try founder.replica.makeAddRequest(member: founder.person.member, keys: mySecond.keys, access: nil, now: at(8)).after == [hostedFrom])

        // Once they have gone, anyone may add a new phone under the old id; the request names the ending.
        try founder.takeOut(other.member, now: at(10))
        let ending = try #require(founder.replica.roster.view.memberships.first { $0.addID == added.header.item }?.endings.first)
        let comeback = try founder.replica.makeAddRequest(member: other.member, keys: secondPhone.keys, access: nil, now: at(11))
        #expect(comeback.after == [ending])
        let consent = try secondPhone.signature(over: comeback.consentTranscript)
        try founder.replica.commit(try founder.person.sign(try founder.replica.draftAdd(comeback, consent: consent)))
        #expect(founder.replica.roster.view.isCurrent(device: secondPhone.device))
        #expect(founder.replica.roster.view.currentDevices(of: other.member) == [secondPhone.keys])
        // While the new phone is in, their first phone is theirs to add, not this phone's.
        #expect(throws: HouseholdEditError.notAllowed) {
            try founder.replica.makeAddRequest(member: other.member, keys: other.keys, access: nil, now: at(12))
        }
        // A phone under a made-up id that is not the digest of that phone is refused.
        #expect(throws: HouseholdEditError.notAllowed) {
            try founder.replica.makeAddRequest(member: .random(), keys: HouseholdUnitPerson().keys, access: nil, now: at(12))
        }
        // A token too long for a statement is refused.
        #expect(throws: HouseholdEditError.tooLarge) {
            try founder.replica.makeAddRequest(member: HouseholdMemberID(firstPhone: mySecond.device), keys: mySecond.keys,
                                               access: Data(count: HouseholdBounds.maxAccessBytes + 1), now: at(13))
        }
    }

    @Test func aRequestSignedForAnotherHostOrHouseholdIsNotDrafted() async throws {
        var founder = try await HouseholdUnitFounder()
        let other = HouseholdUnitPerson()
        let request = try founder.replica.makeAddRequest(member: other.member, keys: other.keys, access: nil, now: at(5))
        let consent = try other.signature(over: request.consentTranscript)
        let wrongHost = HouseholdAddRequest(household: request.household, host: other.device, member: request.member,
                                            keys: request.keys, access: nil, stamp: request.stamp, after: [])
        #expect(throws: HouseholdEditError.invalid) { try founder.replica.draftAdd(wrongHost, consent: consent) }
        let wrongHousehold = HouseholdAddRequest(household: .random(), host: request.host, member: request.member,
                                                 keys: request.keys, access: nil, stamp: request.stamp, after: [])
        #expect(throws: HouseholdEditError.invalid) { try founder.replica.draftAdd(wrongHousehold, consent: consent) }
        // A consent that is not the newcomer's makes a row that is not a statement, and it is not committed.
        let badConsent = try founder.person.signature(over: request.consentTranscript)
        let row = try founder.person.sign(try founder.replica.draftAdd(request, consent: badConsent))
        #expect(throws: HouseholdEditError.invalid) { try founder.replica.commit(row) }
        #expect(!founder.replica.roster.view.isCurrent(other.member))
    }

    @Test func aPhoneCountersignsAGoingItLearnsOfOnceAndNeverItsOwn() async throws {
        var founder = try await HouseholdUnitFounder()
        let other = HouseholdUnitPerson()
        let third = HouseholdUnitPerson()
        let added = try founder.add(other, now: at(5))
        try founder.add(third, now: at(6))
        #expect(founder.replica.draftCountersigns(now: at(7)).isEmpty)

        // The other person leaves; this phone hears of it.
        let left = try other.sign(try HouseholdStatement.draft(
            body: HouseholdStatementBody.ending(takenOut: false, target: added.header.item, honored: []),
            household: founder.replica.household, author: other.member, device: other.device, stamp: stamp(at(20))))
        #expect(founder.replica.take(handedOver: [left.bytes], now: at(21)) == 1)
        #expect(!founder.replica.roster.view.isCurrent(other.member))
        #expect(founder.replica.roster.view.memberships.first { $0.addID == added.header.item }?.endedBy.isEmpty == true)

        let drafts = founder.replica.draftCountersigns(now: at(22))
        #expect(drafts.count == 1)
        for draft in drafts { try founder.replica.commit(try founder.person.sign(draft)) }
        let countersign = try #require(founder.replica.roster.statements.values.first {
            if case .takenOut = $0.content { return true } else { return false }
        })
        #expect(countersign.ending?.target == added.header.item)
        #expect(countersign.signer == founder.person.device)
        // It honours the leaver's own `left`, so the leaving itself still stands.
        #expect(countersign.ending?.honored.contains(left.header.item) == true)
        #expect(founder.replica.roster.view.memberships.first { $0.addID == added.header.item }?.endedBy == [founder.person.member])
        // Once is enough.
        #expect(founder.replica.draftCountersigns(now: at(23)).isEmpty)
        // It goes to the shelf as this person's own statement.
        #expect(founder.replica.outbox(now: at(24)).items.contains { $0.row.header.item == countersign.id && $0.reason == .edit })
        // The key that sealed new rows no longer may: someone has gone since it was made.
        #expect(founder.replica.writeKey == nil)
    }

    // MARK: - Parts

    @Test func aPartSwitchedOffIsNotShownAndSwitchingItBackOnAsksForEverything() async throws {
        var founder = try await HouseholdUnitFounder()
        try founder.put(.recipe, item: .random(), body: Data("soup".utf8), now: at(10))
        try founder.replica.putJoint(.grocery, item: .random(), body: Data("leeks".utf8), now: at(11))
        founder.replica.needsEverything = false

        // Switching on a part that was never off asks for nothing.
        founder.replica.setPart(.recipes, on: true)
        #expect(!founder.replica.needsEverything)

        founder.replica.setPart(.recipes, on: false)
        #expect(founder.replica.disabledParts == [.recipes])
        #expect(!founder.replica.isOn(HouseholdRowKind(.recipe)))
        #expect(founder.replica.visibleRows(of: .recipe).isEmpty)
        #expect(founder.replica.visibleRows(of: .grocery).count == 1)
        #expect(!founder.replica.needsEverything)
        #expect(!founder.replica.outbox(now: at(12)).items.contains { $0.row.header.kind.known == .recipe })
        // What a household cannot work without has no switch.
        #expect(founder.replica.isOn(HouseholdRowKind(.roster)))
        #expect(founder.replica.isOn(HouseholdRowKind(.keyWrap)))

        founder.replica.setPart(.recipes, on: true)
        #expect(founder.replica.disabledParts.isEmpty)
        #expect(founder.replica.visibleRows(of: .recipe).count == 1)
        // Rows of the part were opened and dropped while it was off: every shelf is read from the start.
        #expect(founder.replica.needsEverything)
        #expect(founder.replica.transportPlan(now: at(13)).needsEverything)
    }

    // MARK: - Someone who is out

    @Test func aDepartedMembersRowStaysIsMarkedAndCanBeRemovedForEveryone() async throws {
        var founder = try await HouseholdUnitFounder()
        let other = HouseholdUnitPerson()
        try founder.add(other, now: at(5))
        let theirs = try other.row(HouseholdRowKind(.recipe), household: founder.replica.household, item: .random(),
                                   stamp: stamp(at(11)), body: Data("their soup".utf8))
        founder.replica.take(handedOver: [theirs.bytes], now: at(12))
        let name = founder.replica.namer.name(for: .authored(theirs))
        // While they are in, nobody else may remove it.
        #expect(throws: HouseholdEditError.notAllowed) { try founder.replica.removeDeparted(rowNamed: name, now: at(13)) }

        try founder.takeOut(other.member, now: at(20))
        let shown = founder.replica.visibleRows(of: .recipe)
        #expect(shown.map(\.row.body) == [Data("their soup".utf8)])
        #expect(shown.first?.authorHasLeft == true)
        // What they sign after they went, read from their own shelf, is not taken over the row the
        // household already holds, whatever stamp it carries.
        let late = try other.row(HouseholdRowKind(.recipe), household: founder.replica.household, item: theirs.header.item,
                                 stamp: stamp(at(60)), body: Data("changed after leaving".utf8))
        #expect(try read(.authored(late), onShelfOf: other.member, into: &founder.replica, now: at(61)).rowsTaken == 0)
        #expect(founder.replica.visibleRows(of: .recipe).map(\.row.body) == [Data("their soup".utf8)])

        try founder.replica.removeDeparted(rowNamed: name, now: at(70))
        #expect(founder.replica.visibleRows(of: .recipe).isEmpty)
        // The row itself is still held: the removal is a row of its own.
        #expect(founder.replica.rows[name] == .authored(theirs))
        #expect(founder.replica.rows.values.contains { $0.header.kind.known == .departedRemoval })
        #expect(throws: HouseholdEditError.notFound) { try founder.replica.removeDeparted(rowNamed: "nothing", now: at(71)) }
    }

    // MARK: - Hand-over

    @Test func aNewcomerHoldsWhatTheHostHeldAndIsInOnceTheAddedStatementArrives() async throws {
        var founder = try await HouseholdUnitFounder()
        try founder.put(.recipe, item: .random(), body: Data("soup".utf8), now: at(10))
        try founder.replica.putJoint(.grocery, item: .random(), body: Data("leeks".utf8), now: at(11))
        let newcomer = HouseholdUnitPerson()
        let handover = founder.replica.handover()
        #expect(handover.rows.count == 3)
        var joined = try HouseholdReplica(joining: handover, me: newcomer.member, device: newcomer.keys, now: at(12))
        #expect(joined.household == founder.replica.household)
        #expect(joined.rows == founder.replica.rows)
        #expect(joined.ring == founder.replica.ring)
        #expect(joined.namer.nameKey == founder.replica.namer.nameKey)
        #expect(joined.visibleRows(of: .recipe).map(\.row.body) == [Data("soup".utf8)])
        // Not in yet: nothing can be written.
        #expect(!joined.roster.view.isCurrent(newcomer.member))
        #expect(throws: HouseholdEditError.notIn) { try joined.putJoint(.grocery, item: .random(), body: Data(), now: at(13)) }

        let added = try founder.add(newcomer, now: at(14))
        #expect(joined.take(handedOver: [added.bytes], now: at(15)) == 1)
        #expect(joined.roster.view.isCurrent(newcomer.member))
        #expect(joined.roster.view == founder.replica.roster.view)
        try joined.putJoint(.grocery, item: .random(), body: Data("milk".utf8), now: at(16))
        #expect(joined.visibleRows(of: .grocery).count == 2)
    }

    @Test func aHandOverWithAChangedRowOrAForeignKeyIsNotBelieved() async throws {
        var founder = try await HouseholdUnitFounder()
        let recipe = try founder.put(.recipe, item: .random(), body: Data("soup".utf8), now: at(10))
        let newcomer = HouseholdUnitPerson()
        let honest = founder.replica.handover()
        // The host changes a byte of the recipe: that row is left out, the rest is taken.
        let changed = honest.rows.map { $0 == recipe.bytes ? HouseholdUnitBytes.flipped($0, at: $0.count - 80) : $0 }
        let tampered = HouseholdHandover(household: honest.household, nameKey: honest.nameKey, ring: honest.ring, rows: changed)
        let joined = try HouseholdReplica(joining: tampered, me: newcomer.member, device: newcomer.keys, now: at(12))
        #expect(joined.rows.count == honest.rows.count - 1)
        #expect(joined.visibleRows(of: .recipe).isEmpty)
        // A ring with a key of another household is refused whole.
        var ring = HouseholdKeyRing()
        ring.add(try founder.person.makeKey(number: 1, household: .random(), madeAt: stamp(at(1))))
        let foreign = HouseholdHandover(household: honest.household, nameKey: honest.nameKey, ring: ring.encoded(), rows: honest.rows)
        #expect(throws: HouseholdDecodingError.malformed) {
            try HouseholdReplica(joining: foreign, me: newcomer.member, device: newcomer.keys, now: at(12))
        }
        let badNameKey = HouseholdHandover(household: honest.household, nameKey: Data(count: 16), ring: honest.ring, rows: honest.rows)
        #expect(throws: HouseholdDecodingError.malformed) {
            try HouseholdReplica(joining: badNameKey, me: newcomer.member, device: newcomer.keys, now: at(12))
        }
    }

    // MARK: - Written down and read back

    /// A replica with a little of everything in it.
    private func busyReplica() async throws -> HouseholdUnitFounder {
        var founder = try await HouseholdUnitFounder()
        let other = HouseholdUnitPerson()
        let third = HouseholdUnitPerson()
        try founder.add(other, now: at(5))
        try founder.add(third, now: at(6))
        try founder.put(.recipe, item: .random(), body: Data("soup".utf8), now: at(10))
        let gone = HouseholdItemID.random()
        try founder.put(.product, item: gone, body: Data("beans".utf8), now: at(11))
        try founder.replica.commit(try founder.person.sign(try founder.replica.draftRemoval(.product, item: gone, now: at(12))))
        let cleared = HouseholdItemID.random()
        try founder.replica.putJoint(.grocery, item: cleared, body: Data("leeks".utf8), now: at(13))
        try founder.replica.putJoint(.grocery, item: .random(), body: Data("milk".utf8), now: at(14))
        try founder.replica.putJoint(.householdName, item: .random(), body: Data("The Burrow".utf8), now: at(15))
        try founder.replica.setDayFlag(.walkLine, item: .random(), day: 20_833, flag: true)
        try founder.upload(now: at(16))
        _ = try founder.replica.clear(.grocery, items: [cleared])
        let theirs = try other.row(HouseholdRowKind(.recipe), household: founder.replica.household, item: .random(),
                                   stamp: stamp(at(17)), body: Data("their soup".utf8))
        founder.replica.take(handedOver: [theirs.bytes], now: at(18))
        try founder.takeOut(third.member, now: at(19))
        try founder.makeKey(now: at(20))
        founder.replica.setPart(.homeGym, on: false)
        return founder
    }

    private func expectSame(_ restored: HouseholdReplica, _ original: HouseholdReplica, now: Date) {
        #expect(restored.household == original.household)
        #expect(restored.me == original.me)
        #expect(restored.device == original.device)
        #expect(restored.namer.nameKey == original.namer.nameKey)
        #expect(restored.rows == original.rows)
        #expect(restored.roster == original.roster)
        #expect(restored.roster.view == original.roster.view)
        #expect(restored.status == original.status)
        #expect(restored.ring.keys == original.ring.keys)
        #expect(restored.clock == original.clock)
        #expect(restored.holdings == original.holdings)
        #expect(restored.shelves == original.shelves)
        #expect(restored.disabledParts == original.disabledParts)
        #expect(restored.finalRead == original.finalRead)
        #expect(restored.orphanSince == original.orphanSince)
        #expect(restored.recreateOwnShelf == original.recreateOwnShelf)
        #expect(restored.storageIsFull == original.storageIsFull)
        #expect(restored.writeKey == original.writeKey)
        #expect(restored.unreadableRowCount == original.unreadableRowCount)
        #expect(restored.transportPlan(now: now) == original.transportPlan(now: now))
        for kind in HouseholdKnownKind.allCases {
            #expect(restored.visibleRows(of: kind) == original.visibleRows(of: kind), "\(kind.rawValue)")
        }
        var left = restored
        var right = original
        #expect(left.outbox(now: now) == right.outbox(now: now))
    }

    @Test func aReplicaWrittenDownAndReadBackShowsTheSameRowsRosterAndStatus() async throws {
        let founder = try await busyReplica()
        let original = founder.replica
        #expect(original.rows.count >= 10)
        #expect(original.roster.view.memberships.count == 3)
        #expect(original.holdings[original.me]?.isEmpty == false)

        let state = original.persistedState
        // Beside the rows, the last live form of each own thing that was removed (step 2d), under a mark of its own.
        let rows = state.rows.filter { !$0.key.hasPrefix(HouseholdReplica.lastLivePrefix) }
        #expect(rows.count == original.rows.count)
        #expect(rows.allSatisfy { original.rows[$0.key]?.bytes == $0.value })
        #expect(state.rows.count - rows.count == original.lastLive.count)
        let restored = try HouseholdReplica(restoring: state)
        expectSame(restored, original, now: at(30))
        // Written down again it is the same bytes, and nothing is waiting to be saved.
        #expect(restored.persistedState == state)
        var drained = restored
        #expect(drained.drainChanges().isEmpty)
        // And it goes on working: the next edit lands above everything applied before.
        var next = restored
        let item = HouseholdItemID.random()
        try next.putJoint(.grocery, item: item, body: Data("eggs".utf8), now: at(-500))
        #expect(try #require(next.rows[jointName(next, .grocery, item)]).header.stamp > original.clock.latest)
    }

    @Test func everyStatusIsWrittenDownAndReadBack() async throws {
        let founder = try await busyReplica()
        let statuses: [HouseholdStatus] = [.active, .ownShelfGone, .suspended(since: at(100)), .askingToLeave(since: at(200)),
                                           .leaving, .left(at: at(300)), .takenOut(at: at(400.25))]
        for status in statuses {
            var replica = founder.replica
            replica.status = status
            let restored = try HouseholdReplica(restoring: replica.persistedState)
            #expect(restored.status == status)
            #expect(restored.status.isIn == status.isIn)
            #expect(restored.rows == replica.rows)
            #expect(restored.roster.view == replica.roster.view)
        }
        #expect(HouseholdStatus.askingToLeave(since: start).isIn)
        #expect(!HouseholdStatus.leaving.isIn)
    }

    @Test func aPhoneAskingToLeaveGoesBackToWaitingWhenThePersonSaysSo() async throws {
        var founder = try await busyReplica()
        founder.replica.status = .askingToLeave(since: at(100))
        _ = founder.replica.drainChanges()
        founder.replica.keepWaiting(now: at(500))
        #expect(founder.replica.status == .suspended(since: at(500)))
        // The store hears of it, and it survives a restart.
        #expect(founder.replica.drainChanges().meta != nil)
        #expect(try HouseholdReplica(restoring: founder.replica.persistedState).status == .suspended(since: at(500)))
        // It answers only that question.
        for status in [HouseholdStatus.active, .ownShelfGone, .suspended(since: at(1)), .leaving, .left(at: at(1)), .takenOut(at: at(1))] {
            founder.replica.status = status
            founder.replica.keepWaiting(now: at(900))
            #expect(founder.replica.status == status)
        }
    }

    @Test func theFlagsAndShelfStandingsAreWrittenDownAndReadBack() async throws {
        var founder = try await busyReplica()
        let other = try #require(founder.replica.otherMembers.first)
        founder.replica.shelves[other] = .gone(since: at(40))
        founder.replica.shelves[founder.replica.me] = .readable
        founder.replica.finalRead.insert(.random())
        founder.replica.orphanSince["some-record-name"] = at(41)
        founder.replica.recreateOwnShelf = true
        founder.replica.storageIsFull = true
        founder.replica.needsEverything = true
        founder.replica.setPart(.house, on: false)
        let restored = try HouseholdReplica(restoring: founder.replica.persistedState)
        expectSame(restored, founder.replica, now: at(50))
        #expect(restored.needsEverything)
        #expect(restored.disabledParts == [.homeGym, .house])
        #expect(restored.shelves[other] == .gone(since: at(40)))
    }

    @Test func aStoredReplicaThatIsCutShortOrOfAnotherLayoutIsRefused() async throws {
        let founder = try await busyReplica()
        let state = founder.replica.persistedState
        var otherLayout = state
        otherLayout.meta[otherLayout.meta.startIndex] = 9
        #expect(throws: HouseholdDecodingError.unknownLayout) { try HouseholdReplica(restoring: otherLayout) }
        var short = state
        short.meta = Data(short.meta.dropLast())
        #expect(throws: HouseholdDecodingError.self) { try HouseholdReplica(restoring: short) }
        var long = state
        long.meta.append(0)
        #expect(throws: HouseholdDecodingError.trailingBytes) { try HouseholdReplica(restoring: long) }
        var noSecrets = state
        noSecrets.secrets = Data()
        #expect(throws: HouseholdDecodingError.truncated) { try HouseholdReplica(restoring: noSecrets) }
        var badSecret = state
        badSecret.secrets[badSecret.secrets.startIndex + badSecret.secrets.count - 1] ^= 1
        #expect(throws: HouseholdDecodingError.self) { try HouseholdReplica(restoring: badSecret) }
        var badRow = state
        let name = try #require(badRow.rows.keys.sorted().first)
        badRow.rows[name] = Data([1, 2, 3])
        #expect(throws: HouseholdDecodingError.self) { try HouseholdReplica(restoring: badRow) }
    }

    // MARK: - What changed

    @Test func theFirstDrainIsEverythingAndTheSecondIsEmpty() async throws {
        var founder = try await HouseholdUnitFounder()
        let whole = founder.replica.persistedState
        let first = founder.replica.drainChanges()
        #expect(first.meta == whole.meta)
        #expect(first.secrets == whole.secrets)
        #expect(first.rows.count == 1)
        #expect(first.rows.compactMapValues { $0 } == whole.rows)
        #expect(first.holdings.isEmpty)
        let second = founder.replica.drainChanges()
        #expect(second.isEmpty)
        #expect(second == HouseholdStoreChanges())
    }

    @Test func drainReportsExactlyWhatChangedAndIsEmptyTheSecondTime() async throws {
        var founder = try await HouseholdUnitFounder()
        _ = founder.replica.drainChanges()

        // A joint row: that row, the small state, nothing else.
        let grocery = HouseholdItemID.random()
        try founder.replica.putJoint(.grocery, item: grocery, body: Data("leeks".utf8), now: at(10))
        let name = jointName(founder.replica, .grocery, grocery)
        var changes = founder.replica.drainChanges()
        #expect(Array(changes.rows.keys) == [name])
        #expect(changes.rows[name] == .some(founder.replica.rows[name]?.bytes))
        #expect(changes.meta != nil)
        #expect(changes.secrets == nil)
        #expect(changes.holdings.isEmpty)
        #expect(founder.replica.drainChanges().isEmpty)

        // An own row.
        let recipe = try founder.put(.recipe, item: .random(), body: Data("soup".utf8), now: at(11))
        changes = founder.replica.drainChanges()
        #expect(changes.rows == [founder.replica.namer.name(for: .authored(recipe)): .some(recipe.bytes)])
        #expect(changes.secrets == nil)
        #expect(founder.replica.drainChanges().isEmpty)

        // A save: the shelf's holdings, and no row.
        let sent = try founder.upload(now: at(12))
        changes = founder.replica.drainChanges()
        #expect(changes.rows.isEmpty)
        #expect(Set(changes.holdings.keys) == Set(sent.items.map { HouseholdHoldingKey(shelf: founder.replica.me, name: $0.name) }))
        #expect(changes.holdings.values.allSatisfy { $0?.digest != nil && $0?.changeTag != nil && $0?.keyID != nil })
        #expect(changes.secrets == nil)
        #expect(founder.replica.drainChanges().isEmpty)

        // A switch: the small state only.
        founder.replica.setPart(.house, on: false)
        changes = founder.replica.drainChanges()
        #expect(changes.meta != nil)
        #expect(changes.rows.isEmpty && changes.holdings.isEmpty && changes.secrets == nil)
        #expect(founder.replica.drainChanges().isEmpty)

        // A new key: the secrets.
        try founder.makeKey(now: at(13))
        changes = founder.replica.drainChanges()
        #expect(changes.secrets != nil)
        #expect(changes.rows.isEmpty)
        #expect(founder.replica.drainChanges().isEmpty)

        // A row that loses changes nothing.
        let older = try jointRow(founder.replica, .grocery, grocery, body: "older", stamp: stamp(at(1)))
        #expect(founder.replica.take(handedOver: [older.bytes], now: at(14)) == 0)
        changes = founder.replica.drainChanges()
        #expect(changes.rows.isEmpty)
        #expect(changes.holdings.isEmpty)
        #expect(founder.replica.drainChanges().isEmpty)

        // Reading asks nothing of the store.
        _ = founder.replica.visibleRows(of: .grocery)
        _ = founder.replica.writeKey
        _ = founder.replica.transportPlan(now: at(15))
        _ = founder.replica.persistedState
        #expect(founder.replica.drainChanges().isEmpty)
    }

    @Test func aStoreThatAppliesEveryDrainHoldsTheWholeReplica() async throws {
        var founder = try await HouseholdUnitFounder()
        var stored = HouseholdPersistedState(meta: Data(), secrets: Data(), rows: [:], holdings: [:])
        func sync(_ replica: inout HouseholdReplica, _ step: String) {
            HouseholdUnitStore.apply(replica.drainChanges(), to: &stored)
            #expect(stored == replica.persistedState, "the store fell behind after: \(step)")
        }
        sync(&founder.replica, "founding")
        let other = HouseholdUnitPerson()
        try founder.add(other, now: at(5))
        sync(&founder.replica, "adding someone")
        let item = HouseholdItemID.random()
        try founder.put(.recipe, item: item, body: Data("soup".utf8), now: at(10))
        sync(&founder.replica, "an own row")
        let grocery = HouseholdItemID.random()
        try founder.replica.putJoint(.grocery, item: grocery, body: Data("leeks".utf8), now: at(11))
        sync(&founder.replica, "a joint row")
        try founder.upload(now: at(12))
        sync(&founder.replica, "a save")
        _ = try founder.replica.clear(.grocery, items: [grocery])
        sync(&founder.replica, "a clear")
        try founder.replica.commit(try founder.person.sign(try founder.replica.draftRemoval(.recipe, item: item, now: at(13))))
        sync(&founder.replica, "a removal")
        for draft in try founder.replica.draftMissingWraps(now: at(14)) { try founder.replica.commit(try founder.person.sign(draft)) }
        sync(&founder.replica, "wraps")
        try founder.takeOut(other.member, now: at(15))
        sync(&founder.replica, "taking someone out")
        try founder.makeKey(now: at(16))
        sync(&founder.replica, "a new key")
        try founder.upload(now: at(17))
        sync(&founder.replica, "a second save")
        _ = founder.replica.outbox(now: at(17 + 61 * 86_400))
        sync(&founder.replica, "dropping an old cleared row")
        try founder.upload(now: at(18 + 61 * 86_400))
        sync(&founder.replica, "taking it off the shelf")
        founder.replica.setPart(.recipes, on: false)
        sync(&founder.replica, "a switch")

        let restored = try HouseholdReplica(restoring: stored)
        expectSame(restored, founder.replica, now: at(20 + 61 * 86_400))
    }
}
