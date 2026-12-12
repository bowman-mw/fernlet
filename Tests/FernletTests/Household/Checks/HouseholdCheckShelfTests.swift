// HouseholdCheckShelfTests.swift
// Items 6, 7, 10 and 14 of the plan's section 17: shelves that never were, that are all gone, or
// that are one's own and gone.
//   6. A member who never had a shelf: never the keeper, does not hide "every share gone", and
//      their own leaving finishes.
//   7. While every other shelf is gone, the person's own edits are taken and wait.
//  10. "Share again" after a save found the shelf gone puts everything up again.
//  14. (A question, left as it was.) While one's own shelf is gone, adding, taking out and
//      countersigning are refused, and work again after "Share again".

import CryptoKit
import FernletCrypto
import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdCheckShelfTests {
    /// a and b with shelves, and n who never had one (no iCloud).
    private func houseWithAMemberWithoutShelf() async throws -> (SimHouse, SimPhone) {
        let house = SimHouse()
        try await house.found("a")
        await house.refresh(["a"])
        try await house.join("b", host: "a")
        let missing = try await HouseholdCheckKit.joinWithoutShelf("n", host: "a", in: house)
        await house.refresh(["a", "b"], rounds: 3)
        return (house, missing)
    }

    /// Whether `member` has the lowest keeper digest for a record name among `members`: the pick
    /// every phone would make if all of them could keep.
    private func wouldBePicked(_ member: HouseholdMemberID, for name: String, among members: [HouseholdMemberID]) -> Bool {
        let purpose = FernletCryptoPurpose.Hash.householdKeeperV1
        let own = HouseholdDigest.full(purpose, [Data(name.utf8), member.bytes])
        return members.allSatisfy { other in
            other == member || own.lexicographicallyPrecedes(HouseholdDigest.full(purpose, [Data(name.utf8), other.bytes]))
        }
    }

    // MARK: - 6. A member who never had a shelf

    @Test func aMemberWhoNeverHadAShelfIsNeverPickedAsKeeper() async throws {
        let (house, missing) = try await houseWithAMemberWithoutShelf()
        let a = await house.phone("a"), b = await house.phone("b")
        var replica = await a.replica
        #expect(replica.roster.view.isCurrent(missing.member))
        #expect(replica.shelves[missing.member] == nil)
        var picked = Set<HouseholdMemberID>()
        var namesTheyWouldHaveKept = 0
        for _ in 0 ..< 300 {
            let name = replica.namer.name(kind: HouseholdRowKind(.recipe), author: b.member, item: .random())
            if wouldBePicked(missing.member, for: name, among: [a.member, b.member, missing.member]) { namesTheyWouldHaveKept += 1 }
            if let keeper = replica.keeper(of: name) { picked.insert(keeper) }
        }
        #expect(namesTheyWouldHaveKept > 0, "by the digest alone they would have been picked for some")
        #expect(picked == [a.member, b.member])

        // Nor is someone whose shelf has been read and is gone; this phone's own member always may be.
        await house.cloud.deleteShelf(b.member.bytes)
        await house.refresh(["a"])
        replica = await a.replica
        for _ in 0 ..< 100 {
            let name = replica.namer.name(kind: HouseholdRowKind(.recipe), author: b.member, item: .random())
            #expect(replica.keeper(of: name) == a.member)
        }
    }

    @Test func aRowTheMemberWithoutAShelfWouldHaveKeptIsKeptAtOnceBySomeoneWhoCan() async throws {
        let (house, missing) = try await houseWithAMemberWithoutShelf()
        let a = await house.phone("a"), b = await house.phone("b")
        let replica = await a.replica
        var chosen: HouseholdItemID?
        for _ in 0 ..< 600 where chosen == nil {
            let candidate = HouseholdItemID.random()
            let name = replica.namer.name(kind: HouseholdRowKind(.recipe), author: b.member, item: candidate)
            if wouldBePicked(missing.member, for: name, among: [a.member, b.member, missing.member]) { chosen = candidate }
        }
        let item = try #require(chosen)
        try await house.put("b", .recipe, item, "bread")
        await house.refresh(["a", "b"], rounds: 3)
        let name = await house.name(.recipe, item, by: b.member, asSeenBy: "a")
        #expect(await house.cloud.shelvesHolding(name) == [b.member.bytes])

        await house.cloud.deleteShelf(b.member.bytes)
        await house.cloud.setOffline("b", true)
        await house.refresh(["a"], rounds: 2)
        #expect(await house.cloud.shelvesHolding(name) == [a.member.bytes], "a keeps it now, not in 14 days")
        #expect(await HouseholdCheckKit.text(named: name, onShelfOf: a.member, reader: "a", in: house) == "bread")
    }

    @Test func everyShareGoneIsNoticedDespiteAMemberWhoNeverHadAShelf() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let missing = try await HouseholdCheckKit.joinWithoutShelf("n", host: "a", in: house)
        await house.cloud.setOffline("n", true)
        await house.refresh(["a", "b", "c"], rounds: 4)
        let c = await house.phone("c")
        #expect(await c.replica.roster.view.isCurrent(missing.member))
        #expect(await c.replica.shelves[missing.member] == nil)

        // c is taken out while its phone is shut; a day on, it is off both shelves it ever read.
        try await house.phone("a").session.takeOut(c.member, now: await house.now)
        await house.refresh(["a", "b"], rounds: 3)
        await house.advance(days: 2)
        await house.refresh(["a", "b"], rounds: 3)

        await house.refresh(["c"])
        #expect(await c.replica.status.isSuspended, "two read shelves gone, one never there: every share is gone")
        await house.advance(days: 2)
        await house.refresh(["c"])
        #expect(await c.replica.status.isAskingToLeave, "a day on it asks its person")
    }

    @Test func oneReadShelfGoneBesideAMemberWithoutAShelfMeansNothing() async throws {
        let (house, _) = try await houseWithAMemberWithoutShelf()
        let a = await house.phone("a"), b = await house.phone("b")
        await house.cloud.deleteShelf(b.member.bytes)
        await house.cloud.setOffline("b", true)
        await house.refresh(["a"], rounds: 2)
        await house.advance(days: 2)
        await house.refresh(["a"], rounds: 2)
        #expect(await a.replica.status == .active, "one share gone means nothing")
    }

    @Test func theLeavingOfAMemberWhoNeverHadAShelfFinishesADayLater() async throws {
        let (house, _) = try await houseWithAMemberWithoutShelf()
        let n = await house.phone("n")
        await house.refresh(["n"])
        #expect(await n.replica.status == .active)
        try await n.session.leave(now: await house.now)
        #expect(await n.replica.status == .leaving)

        await house.advance(23 * 3600)
        await house.refresh(["n"])
        #expect(await n.replica.status == .leaving, "23 hours on it still tries to write the statement")
        #expect(!(await n.replica.ring.keys.isEmpty))

        await house.advance(2 * 3600)
        await house.refresh(["n"])
        #expect(await n.replica.status.isLeft, "a day on, at the next refresh, the person has left")
        #expect(await n.replica.ring.keys.isEmpty)
        await #expect(throws: HouseholdEditError.notIn) { try await house.putJoint("n", .grocery, .random(), "milk") }

        // The statement stays in what the phone holds and passes in person.
        let replica = await n.replica
        let left = replica.rows.values.filter { row in
            guard case .authored(let authored) = row, let statement = HouseholdStatement(row: authored),
                  case .left = statement.content else { return false }
            return true
        }
        #expect(left.count == 1)
        let now = await house.now
        _ = try await house.phone("a").session.edit { $0.take(handedOver: left.map(\.bytes), now: now) }
        #expect(!(await house.phone("a").replica.roster.view.isCurrent(n.member)), "a has them out once it is handed the `left`")
    }

    @Test func aLeaverWhoseOwnShelfMerelyDoesNotAnswerKeepsTrying() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let c = await house.phone("c")
        await house.cloud.setOffline("c", true)              // a shelf that was read and is out of reach
        try await c.session.leave(now: await house.now)
        await house.advance(days: 3)
        await house.refresh(["c"])
        #expect(await c.replica.status == .leaving, "there is somewhere to write it: the phone waits for the network")
        await house.cloud.setOffline("c", false)
        await house.refresh(["c"])
        #expect(await c.replica.status.isLeft)
        await house.refresh(["a", "b"], rounds: 2)
        #expect(!(await house.phone("a").replica.roster.view.isCurrent(c.member)))
    }

    // MARK: - 7. Edits while every other shelf is gone

    @Test func whileEveryOtherShelfIsGoneEditsAreTakenAndWait() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let c = await house.phone("c")
        await house.cloud.revokeEverywhere(c.member.bytes)
        await house.refresh(["c"])
        #expect(await c.replica.status.isSuspended)

        let writesBefore = await house.cloud.writeCount(c.member.bytes)
        let line = HouseholdItemID.random(), recipe = HouseholdItemID.random(), later = HouseholdItemID.random()
        try await house.putJoint("c", .grocery, line, "milk")
        try await house.put("c", .recipe, recipe, "bread")
        #expect(await house.text("c", .grocery, line) == "milk", "the person sees their own edit")
        #expect(await house.outbox("c").isEmpty, "nothing is written while it lasts")
        var report = await HouseholdCheckKit.refresh("c", in: house)
        #expect(report.recordsSaved == 0)
        report = await c.session.send(now: await house.now)
        #expect(report.recordsSaved == 0)

        // A day on the phone asks its person; edits are still taken, and still wait.
        await house.advance(days: 1.1)
        await house.refresh(["c"])
        #expect(await c.replica.status.isAskingToLeave)
        try await house.putJoint("c", .grocery, later, "eggs")
        await house.refresh(["c"])
        #expect(await house.cloud.writeCount(c.member.bytes) == writesBefore)

        // The others open again, which lists c on their shelves once more: it is over.
        await house.refresh(["a", "b"])
        await house.refresh(["c", "a", "b"], rounds: 2)
        #expect(await c.replica.status == .active)
        #expect(await house.texts("a", .grocery) == ["eggs", "milk"])
        #expect(await house.text("b", .recipe, recipe, by: c.member) == "bread")
    }

    // MARK: - 10. Share again after a save found the shelf gone

    @Test func shareAgainAfterASaveFoundTheShelfGonePutsEverythingUpAgain() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        let a = await house.phone("a")
        for index in 0 ..< 5 {
            try await house.put("a", .recipe, .random(), "r\(index)")
        }
        try await house.putJoint("a", .grocery, .random(), "milk")
        await house.refresh(["a", "b"], rounds: 3)
        let before = await house.cloud.recordNames(on: a.member.bytes)
        #expect(before.count == 10, "the founding, b's joining, two wraps... and six rows, and a's own device row: ten records")

        // The shelf goes between a reading and a save: the save is what finds it gone.
        await house.cloud.deleteShelf(a.member.bytes)
        let unsent = HouseholdItemID.random()
        try await house.put("a", .recipe, unsent, "unsent")
        let report = await a.session.send(now: await house.now)
        #expect(report.saveFailure == .shelfGone)
        #expect(report.status == .ownShelfGone)
        #expect(await a.replica.holdings[a.member]?.isEmpty ?? true, "nothing is taken to be on the shelf any more")

        // Nothing goes up until the person chooses.
        await house.refresh(["a"], rounds: 2)
        #expect(await a.replica.status == .ownShelfGone)
        #expect(await house.cloud.recordNames(on: a.member.bytes).isEmpty)

        try await a.session.edit { $0.shareAgain() }
        await house.refresh(["a"], rounds: 4)
        #expect(await a.replica.status == .active)
        let after = await house.cloud.recordNames(on: a.member.bytes)
        #expect(before.isSubset(of: after), "all ten of ten are up again, not one")
        #expect(after.contains(await house.name(.recipe, unsent, by: a.member, asSeenBy: "a")))
    }

    @Test func shareAgainAfterAReadingFoundTheShelfGonePutsEverythingUpAgain() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        let a = await house.phone("a")
        for index in 0 ..< 5 {
            try await house.put("a", .recipe, .random(), "r\(index)")
        }
        try await house.putJoint("a", .grocery, .random(), "milk")
        await house.refresh(["a", "b"], rounds: 3)
        let before = await house.cloud.recordNames(on: a.member.bytes)
        await house.cloud.deleteShelf(a.member.bytes)
        await house.refresh(["a"])
        #expect(await a.replica.status == .ownShelfGone)
        try await a.session.edit { $0.shareAgain() }
        await house.refresh(["a"], rounds: 4)
        #expect(before.isSubset(of: await house.cloud.recordNames(on: a.member.bytes)))
    }

    // MARK: - 14. Own shelf gone: no adding, taking out or countersigning (left as it was)

    @Test func whileOnesOwnShelfIsGoneAddingTakingOutAndCountersigningAreRefusedUntilShareAgain() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b"), c = await house.phone("c")
        await house.cloud.deleteShelf(a.member.bytes)
        await house.refresh(["a"])
        #expect(await a.replica.status == .ownShelfGone)

        let now = await house.now
        await #expect(throws: HouseholdEditError.notIn) { try await a.session.takeOut(b.member, now: now) }
        await #expect(throws: HouseholdEditError.notIn) {
            try await a.session.takeOut(phone: b.identity.keys.signing, now: now)
        }
        let newcomer = TestHouseholdIdentity()
        let newMember = HouseholdMemberID(firstPhone: newcomer.keys.signing)
        await #expect(throws: HouseholdEditError.notIn) {
            _ = try await a.session.edit { try $0.makeAddRequest(member: newMember, keys: newcomer.keys, access: nil, now: now) }
        }
        await #expect(throws: HouseholdEditError.notIn) {
            try await a.session.announceLink(access: Data("elsewhere".utf8), now: now)
        }
        // Edits are still taken (they wait).
        try await house.putJoint("a", .grocery, .random(), "milk")

        // c leaves; a reads it and countersigns nothing.
        try await house.leave("c")
        await house.refresh(["a"], rounds: 3)
        var membership = try #require(await a.replica.roster.view.memberships.first { $0.member == c.member })
        #expect(membership.endedAt != nil, "a read that c left")
        #expect(!membership.endedBy.contains(a.member), "and did not countersign it")

        // "Share again": all of it works once more.
        try await a.session.edit { $0.shareAgain() }
        await house.refresh(["a"], rounds: 3)
        #expect(await a.replica.status == .active)
        membership = try #require(await a.replica.roster.view.memberships.first { $0.member == c.member })
        #expect(membership.endedBy.contains(a.member), "the going is countersigned now")
        let later = await house.now
        let request = try await a.session.edit {
            try $0.makeAddRequest(member: newMember, keys: newcomer.keys, access: nil, now: later)
        }
        #expect(request.member == newMember)
        try await a.session.takeOut(b.member, now: later)
        #expect(!(await a.replica.roster.view.isCurrent(b.member)))
    }
}
