// HouseholdCheckAbsenceTests.swift
// Item 2 of the plan's section 17: a person away for 60 days revives nothing, and a shelf that can
// never be read costs nothing.
//   (a) a missing shelf does not make every later reading ask for everything;
//   (b) a phone knows it was away even if it never had a full reading;
//   (c) a save conflict is not a reading of the other shelves;
//   (d) a phone back after 60 days writes nothing until it has read every reachable shelf whole.

import CryptoKit
import FernletCrypto
import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdCheckAbsenceTests {
    /// A household of a and b plus one member whose shelf can never be read: `n`, who never had one
    /// (no iCloud), or `g`, whose shelf is gone (Delete Everything, phone shut for good).
    private func houseWithAMissingShelf(neverHadOne: Bool) async throws -> (SimHouse, missing: SimPhone) {
        let house = SimHouse()
        if neverHadOne {
            try await house.found("a")
            await house.refresh(["a"])
            try await house.join("b", host: "a")
            let missing = try await HouseholdCheckKit.joinWithoutShelf("n", host: "a", in: house)
            await house.cloud.setOffline("n", true)
            await house.refresh(["a", "b"], rounds: 3)
            #expect(await house.phone("a").replica.shelves[missing.member] == nil, "never read, never gone")
            return (house, missing)
        }
        try await house.foundHousehold(["a", "b", "g"])
        let missing = await house.phone("g")
        await house.cloud.deleteShelf(missing.member.bytes)
        await house.cloud.setOffline("g", true)
        await house.refresh(["a", "b"], rounds: 2)
        return (house, missing)
    }

    // MARK: - (a) A shelf that can never be read

    @Test(arguments: [true, false])
    func aShelfThatCanNeverBeReadDoesNotMakeEveryReadingAskForEverything(neverHadOne: Bool) async throws {
        let (house, missing) = try await houseWithAMissingShelf(neverHadOne: neverHadOne)
        #expect(await house.phone("a").replica.roster.view.isCurrent(missing.member))
        for _ in 0 ..< 8 {
            await house.advance(days: 10)
            await house.refresh(["a", "b"], rounds: 2)
        }
        // 80 days on, at three readings in a row.
        for _ in 0 ..< 3 {
            await house.advance(3600)
            for label in ["a", "b"] {
                #expect(!(await HouseholdCheckKit.plan(label, in: house).needsEverything), "\(label) asks only for what is new")
                #expect(!(await house.phone(label).replica.isBackFromAbsence(now: await house.now)))
            }
            await house.refresh(["a", "b"], rounds: 2)
        }
        // And the two go on writing to each other.
        let item = HouseholdItemID.random()
        try await house.putJoint("a", .grocery, item, "milk")
        await house.refresh(["a", "b"], rounds: 2)
        #expect(await house.text("b", .grocery, item) == "milk")
    }

    @Test(arguments: [true, false])
    func afterAWholeReadingOfTheShelvesThatCanBeReadNothingMoreIsAskedFor(neverHadOne: Bool) async throws {
        let (house, _) = try await houseWithAMissingShelf(neverHadOne: neverHadOne)
        let a = await house.phone("a")
        // Switching a part back on asks every shelf for everything, once.
        try await a.session.edit { replica in
            replica.setPart(.recipes, on: false)
            replica.setPart(.recipes, on: true)
        }
        #expect(await HouseholdCheckKit.plan("a", in: house).needsEverything)
        await house.refresh(["a"])
        #expect(!(await HouseholdCheckKit.plan("a", in: house).needsEverything), "one whole reading is enough")
        #expect(!(await a.replica.needsEverything))
        await house.refresh(["a", "b"], rounds: 3)
        #expect(!(await HouseholdCheckKit.plan("a", in: house).needsEverything))
    }

    @Test func aDeleteEverythingFollowedByATakeOutDoesNotStickEither() async throws {
        let (house, gone) = try await houseWithAMissingShelf(neverHadOne: false)
        try await house.phone("a").session.takeOut(gone.member, now: await house.now)
        await house.refresh(["a", "b"], rounds: 3)
        for _ in 0 ..< 8 {
            await house.advance(days: 10)
            await house.refresh(["a", "b"], rounds: 2)
        }
        await house.advance(3600)
        for label in ["a", "b"] {
            #expect(!(await HouseholdCheckKit.plan(label, in: house).needsEverything))
        }
    }

    @Test func aLeaversShelfDeletedBeforeOnePhonesLastReadingDoesNotStick() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let c = await house.phone("c")
        try await house.leave("c")
        await house.refresh(["a"], rounds: 2)              // a reads the `left`
        await house.cloud.deleteShelf(c.member.bytes)      // gone before b opened
        await house.refresh(["b", "a"], rounds: 3)
        #expect(!(await house.phone("b").replica.roster.view.isCurrent(c.member)), "b learned it from a's repeat")
        for _ in 0 ..< 8 {
            await house.advance(days: 10)
            await house.refresh(["a", "b"], rounds: 2)
        }
        await house.advance(3600)
        for label in ["a", "b"] {
            #expect(!(await HouseholdCheckKit.plan(label, in: house).needsEverything))
        }
    }

    /// A shelf that was read once and then stops answering (not gone) holds nobody up either.
    @Test func aShelfReadOnceAndThenUnreachableHoldsNobodyUp() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let c = await house.phone("c")
        await house.cloud.setUnreachable([c.member.bytes])
        try await house.phone("a").session.edit { replica in
            replica.setPart(.recipes, on: false)
            replica.setPart(.recipes, on: true)
        }
        await house.refresh(["a", "b"], rounds: 2)
        #expect(!(await house.phone("a").replica.needsEverything))
        for _ in 0 ..< 7 {
            await house.advance(days: 10)
            await house.refresh(["a", "b"], rounds: 2)
        }
        for label in ["a", "b"] {
            #expect(!(await HouseholdCheckKit.plan(label, in: house).needsEverything))
            #expect(!(await house.phone(label).replica.isBackFromAbsence(now: await house.now)))
        }
        let item = HouseholdItemID.random()
        try await house.putJoint("a", .grocery, item, "milk")
        await house.refresh(["a", "b"], rounds: 3)
        #expect(await house.text("b", .grocery, item) == "milk", "70 days on, phones that were never away still write")
    }

    // MARK: - (b) Away without ever having had a full reading

    @Test func absenceIsCountedFromFoundingOrJoining() async throws {
        let house = SimHouse()
        let founder = try await house.found("a")
        let start = await house.now
        #expect(await founder.replica.lastReadAt != nil)
        #expect(!(await founder.replica.isBackFromAbsence(now: start.addingTimeInterval(59 * HouseholdCheckKit.day))))
        #expect(await founder.replica.isBackFromAbsence(now: start.addingTimeInterval(61 * HouseholdCheckKit.day)))

        await house.refresh(["a"])
        await house.advance(days: 5)
        let joinedAt = await house.now
        // Joined in person, never refreshed.
        let newcomer = try await house.join("b", host: "a")
        #expect(await newcomer.replica.lastReadAt == joinedAt)
        #expect(!(await newcomer.replica.isBackFromAbsence(now: joinedAt.addingTimeInterval(59 * HouseholdCheckKit.day))))
        #expect(await newcomer.replica.isBackFromAbsence(now: joinedAt.addingTimeInterval(61 * HouseholdCheckKit.day)))
        #expect(await newcomer.replica.transportPlan(now: joinedAt.addingTimeInterval(61 * HouseholdCheckKit.day)).needsEverything)
    }

    /// d joins a household where one member has no shelf, so d never has a reading that reached
    /// every member. A line removed while d was away for half a year does not stay on d.
    @Test func aPhoneThatNeverHadAFullReadingStillKnowsItWasAway() async throws {
        let (house, _) = try await houseWithAMissingShelf(neverHadOne: true)
        try await house.join("d", host: "a")
        await house.refresh(["a", "b", "d"], rounds: 4)
        // A line whose second copy (the keeper's) is not on d's own shelf.
        let item = await house.item(.grocery, keptBy: await house.phone("a").member, asSeenBy: "d")
        try await house.putJoint("b", .grocery, item, "milk")
        await house.refresh(["a", "b", "d"], rounds: 3)
        #expect(await house.text("d", .grocery, item) == "milk")

        try await house.removeJoint("b", .grocery, item)
        await house.refresh(["a", "b"], rounds: 3)
        for _ in 0 ..< 6 {
            await house.advance(days: 30)
            await house.refresh(["a", "b"], rounds: 2)
        }
        let name = await house.name(.grocery, item, asSeenBy: "a")
        #expect(await house.cloud.shelvesHolding(name).isEmpty, "the others dropped the removal long ago")
        #expect(await house.phone("d").replica.rows[name] != nil, "d still holds the line as it was")

        #expect(await house.phone("d").replica.isBackFromAbsence(now: await house.now))
        #expect(await HouseholdCheckKit.plan("d", in: house).needsEverything)
        await house.refresh(["d"])
        #expect(await house.text("d", .grocery, item) == nil, "d drops what no shelf shows")
        await house.refresh(["a", "b", "d"], rounds: 3)
        for label in ["a", "b", "d"] {
            #expect(await house.text(label, .grocery, item) == nil, "\(label) does not get the line back")
        }
        #expect(await house.cloud.shelvesHolding(name).isEmpty)
    }

    // MARK: - (c) A save conflict is not a reading

    @Test func aSaveConflictFedBackIsNotAReadingOfTheOtherShelves() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        let a = await house.phone("a")
        let item = HouseholdItemID.random()
        try await house.put("a", .recipe, item, "soup")
        await house.refresh(["a", "b"], rounds: 2)
        let before = try #require(await a.replica.lastReadAt)
        let name = await house.name(.recipe, item, by: a.member, asSeenBy: "a")
        let onShelf = try #require(await house.cloud.record(named: name, on: a.member.bytes))

        await house.advance(days: 5)
        let now = await house.now
        try await a.session.edit { replica in
            replica.apply(HouseholdSaveOutcome(conflicts: [onShelf]), sent: HouseholdOutbox(), now: now)
        }
        #expect(await a.replica.lastReadAt == before)

        #expect(await a.replica.isBackFromAbsence(now: before.addingTimeInterval(60 * HouseholdCheckKit.day)))
        #expect(!(await a.replica.isBackFromAbsence(now: before.addingTimeInterval(59 * HouseholdCheckKit.day))))
    }

    // MARK: - (d) Back after 60 days: nothing is written before everything is read

    /// The reader's scenario up to the moment d comes back: b's line, d's unsent edit of it, b's
    /// removal, and half a year in which a and b drop the removal. `keeper` is who every phone picks
    /// to hold the line's second copy.
    private func houseWithAnOldUnsentEdit(keptBy keeper: String) async throws -> (SimHouse, item: HouseholdItemID, name: String) {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "d"])
        let item = await house.item(.grocery, keptBy: await house.phone(keeper).member, asSeenBy: "a")
        try await house.putJoint("b", .grocery, item, "milk")
        await house.refresh(["a", "b", "d"], rounds: 3)
        await house.advance(3600)
        try await house.putJoint("d", .grocery, item, "two milk")   // made offline, never sent
        await house.advance(3600)
        try await house.removeJoint("b", .grocery, item)
        await house.refresh(["a", "b"], rounds: 3)
        for _ in 0 ..< 6 {
            await house.advance(days: 30)
            await house.refresh(["a", "b"], rounds: 2)
        }
        let name = await house.name(.grocery, item, asSeenBy: "a")
        #expect(await house.text("a", .grocery, item) == nil)
        #expect(await house.text("d", .grocery, item) == "two milk", "d still holds its unsent edit")
        return (house, item, name)
    }

    /// The phones whose shelf holds a live row under a name.
    private func shelvesShowing(_ name: String, in house: SimHouse) async -> [String] {
        var out: [String] = []
        for label in ["a", "b", "d"] {
            let owner = await house.phone(label).member
            guard let bytes = await house.openRecord(named: name, on: owner, reader: label),
                  let row = try? HouseholdLastingRow.decode(bytes), row.header.state == .live else { continue }
            out.append(label)
        }
        return out
    }

    /// Whoever keeps the line's second copy (a, the line's writer b, or d itself, in which case b
    /// never dropped the removal), d's old edit comes back for nobody.
    @Test(arguments: ["a", "b", "d"])
    func aPhoneBackAfterSixtyDaysDoesNotBringBackALineRemovedLongAgo(keptBy keeper: String) async throws {
        let (house, item, name) = try await houseWithAnOldUnsentEdit(keptBy: keeper)
        let d = await house.phone("d")
        if keeper != "d" {
            #expect(await house.cloud.shelvesHolding(name).isEmpty, "the others dropped the removal long ago")
        }
        // Before it has read anything: the plan asks for everything, and there is nothing to write.
        #expect(await d.replica.isBackFromAbsence(now: await house.now))
        #expect(await HouseholdCheckKit.plan("d", in: house).needsEverything)
        #expect(await house.outbox("d").isEmpty)
        #expect(await house.outbox("d", sending: .editsOnly).isEmpty)
        let writesBefore = await house.cloud.writeCount(d.member.bytes)
        let sent = await d.session.send(now: await house.now)
        #expect(sent.recordsSaved == 0, "a send without a read writes nothing either")
        #expect(await house.cloud.writeCount(d.member.bytes) == writesBefore)

        await house.refresh(["d"])
        #expect(await shelvesShowing(name, in: house).isEmpty, "d's first refresh did not put the line up")
        #expect(await house.text("d", .grocery, item) == nil, "d no longer shows it")
        await house.refresh(["a", "b", "d"], rounds: 4)
        for label in ["a", "b", "d"] {
            #expect(await house.text(label, .grocery, item) == nil, "\(label) does not show the line")
        }
        #expect(await shelvesShowing(name, in: house).isEmpty)
        #expect(!(await HouseholdCheckKit.plan("d", in: house).needsEverything))
        #expect(!(await d.replica.isBackFromAbsence(now: await house.now)))
    }

    // Was open, now fixed: a phone back after 60 days should bring back for nobody its unsent old edit of a
    // line removed long ago, whichever shelves answer at its first reading. What happens: a reading
    // in which a shelf it has read before does not answer (here the line's own shelf, or every other
    // shelf) still counts as the whole reading that ends the absence; the line is kept because the
    // phone's months-old note says the silent shelf holds it, the same refresh writes the edit, and
    // the line is back for everyone (HouseholdReplica+Ingest.swift `noteCaughtUp`, which takes only
    // the shelves that answered, and `dropJointRowsNoShelfShows`, which trusts what it last knew of
    // the ones that did not).
    @Test(arguments: [["b"], ["a", "b"]])
    func anOldUnsentEditStaysDownWhenAShelfDoesNotAnswerAtTheFirstReadingBack(silent: [String]) async throws {
        let (house, item, name) = try await houseWithAnOldUnsentEdit(keptBy: "a")
        var cannotReach = Set<Data>()
        for label in silent { cannotReach.insert(await house.phone(label).member.bytes) }
        await house.cloud.setBlocked("d", from: cannotReach)
        await house.refresh(["d"])
        let putUp = await shelvesShowing(name, in: house)
        #expect(putUp.isEmpty)
        await house.cloud.setBlocked("d", from: [])
        await house.refresh(["a", "b", "d"], rounds: 4)
        var showing: [String] = []
        for label in ["a", "b", "d"] where await house.text(label, .grocery, item) != nil { showing.append(label) }
        #expect(showing.isEmpty)
    }

    @Test func aPhoneBackAfterSixtyDaysWritesAgainAfterOneWholeReadingAndKeepsEditsMadeOnComingBack() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "d"])
        let d = await house.phone("d")
        for _ in 0 ..< 7 {
            await house.advance(days: 10)
            await house.refresh(["a", "b"], rounds: 2)
        }
        // d is back, and its person edits at once, before any reading.
        let recipe = HouseholdItemID.random(), line = HouseholdItemID.random()
        try await house.put("d", .recipe, recipe, "bread")
        try await house.putJoint("d", .grocery, line, "eggs")
        #expect(await house.outbox("d").isEmpty, "nothing goes up before the whole reading")
        #expect(await HouseholdCheckKit.plan("d", in: house).needsEverything)

        let report = await HouseholdCheckKit.refresh("d", in: house)
        #expect(report.recordsSaved > 0, "one whole reading, and the same refresh writes")
        #expect(!(await HouseholdCheckKit.plan("d", in: house).needsEverything))
        await house.refresh(["a", "b"], rounds: 2)
        #expect(await house.text("a", .recipe, recipe, by: d.member) == "bread")
        #expect(await house.text("a", .grocery, line) == "eggs", "an edit made on coming back is not dropped")
    }
}
