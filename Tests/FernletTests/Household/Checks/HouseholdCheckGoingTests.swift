// HouseholdCheckGoingTests.swift
// Items 1, 3, 4 and 12 of the plan's section 17: what a going may and may not do.
//   1. No stamp decides what a person wrote "while in".
//   3. A phone that reads it was taken out goes on reading for a day and comes back if the
//      statement turns out not to count.
//   4. A taken-out person's shelf is due for deletion after 30 days, like a leaver's.
//  12. A person's other phone is not "another member" for the two countersigns.

import CryptoKit
import FernletCrypto
import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdCheckGoingTests {
    // MARK: - 1. No stamp decides what was written "while in"

    @Test func aBackDatedTakenOutHidesNothingThePersonSigned() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b")
        let early = HouseholdItemID.random(), late = HouseholdItemID.random()
        try await house.put("b", .recipe, early, "soup")
        await house.advance(days: 30)
        try await house.put("b", .recipe, late, "bread")
        await house.refresh(["a", "b", "c"], rounds: 3)
        #expect(await house.texts("c", .recipe) == ["bread", "soup"])

        // A modified app on a's phone takes b out with a statement dated 20 days back: after
        // "soup", before "bread".
        let backDated = handStamp(await house.now, plus: -20 * HouseholdCheckKit.day, tieBreak: 1)
        let statement = try await HouseholdCheckKit.takenOut(of: b, by: a, stamp: backDated)
        try await a.session.edit { try $0.commit(statement) }
        await house.refresh(["a", "c"], rounds: 3)

        for label in ["a", "c"] {
            let replica = await house.phone(label).replica
            let view = replica.roster.view
            #expect(!view.isCurrent(b.member), "\(label) has b out")
            let ended = try #require(view.memberships.first { $0.member == b.member }?.endedAt)
            let lateRow = try #require(replica.rows[replica.namer.name(kind: HouseholdRowKind(.recipe), author: b.member, item: late)])
            #expect(ended < lateRow.header.stamp, "the ending claims to be older than the row")
            #expect(view.accepts(device: b.identity.keys.signing, member: b.member))
            #expect(await house.texts(label, .recipe) == ["bread", "soup"], "\(label) still shows all b signed")
            let allMarkedAsGone = replica.visibleRows(of: .recipe).allSatisfy { $0.authorHasLeft }
            #expect(allMarkedAsGone)
        }
    }

    @Test func aTakenOutSignedByAPhoneThreeDaysSlowHidesNothing() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let b = await house.phone("b")
        await house.setClockOffset("a", seconds: -3 * HouseholdCheckKit.day)
        await house.advance(days: 30)
        // Written an hour ago: after the stamp a's slow clock is about to give its `takenOut`.
        try await house.put("b", .recipe, .random(), "bread")
        await house.advance(3600)
        await house.refresh(["a", "b", "c"], rounds: 3)
        #expect(await house.texts("c", .recipe) == ["bread"])

        try await house.phone("a").session.takeOut(b.member, now: await house.now(for: "a"))
        await house.refresh(["a", "c"], rounds: 3)
        #expect(!(await house.phone("c").replica.roster.view.isCurrent(b.member)))
        #expect(await house.texts("c", .recipe) == ["bread"])
    }

    @Test func theDayToReadIsCountedFromWhenEachPhoneLearnedNotFromTheEndingsStamp() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b")
        await house.advance(days: 30)
        // Dated 20 days back: by its stamp, the day to read ended 19 days ago.
        let backDated = handStamp(await house.now, plus: -20 * HouseholdCheckKit.day, tieBreak: 1)
        let statement = try await HouseholdCheckKit.takenOut(of: b, by: a, stamp: backDated)
        try await a.session.edit { try $0.commit(statement) }
        await house.refresh(["a"])                       // a's reading notes it at T
        #expect(HouseholdCheckKit.names(await HouseholdCheckKit.plan("a", in: house).readers, b.member))

        await house.advance(12 * 3600)
        await house.refresh(["c"])                       // c learns at T + 12 h
        #expect(HouseholdCheckKit.names(await HouseholdCheckKit.plan("c", in: house).readers, b.member))

        await house.advance(13 * 3600)                   // T + 25 h
        #expect(!HouseholdCheckKit.names(await HouseholdCheckKit.plan("a", in: house).readers, b.member))
        #expect(HouseholdCheckKit.names(await HouseholdCheckKit.plan("c", in: house).readers, b.member),
                "c learned 13 hours ago: b still reads c's shelf")

        await house.advance(12 * 3600)                   // T + 37 h
        #expect(!HouseholdCheckKit.names(await HouseholdCheckKit.plan("c", in: house).readers, b.member))
        await house.refresh(["a", "c"])
        #expect(!(await house.cloud.readers(of: a.member.bytes)).contains(b.member.bytes))
    }

    @Test func thePersonTakenOutWithABackDatedStatementStillHasTheirDayToReadWhy() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b")
        await house.advance(days: 30)
        let backDated = handStamp(await house.now, plus: -20 * HouseholdCheckKit.day, tieBreak: 1)
        let statement = try await HouseholdCheckKit.takenOut(of: b, by: a, stamp: backDated)
        try await a.session.edit { try $0.commit(statement) }
        await house.refresh(["a", "c", "a", "c"])
        await house.advance(3600)
        await house.refresh(["b"])
        let replica = await b.replica
        #expect(replica.status.isTakenOut)
        // Its own day runs from its own reading, an hour after the others'.
        guard case .takenOut(let at) = replica.status else { return }
        #expect(at == (await house.now))
        #expect(!(await HouseholdCheckKit.plan("b", in: house).shelves.isEmpty), "b goes on reading for its day")
    }

    /// The same for a phone that had not read the recipe yet: its one and only later reading of b's
    /// shelf (the last) takes it, although the recipe is dated after the back-dated `takenOut` and
    /// no countersign with a truer date exists yet. No stamp is asked.
    @Test func aBackDatedTakenOutDoesNotKeepARecipeFromAPhoneThatHadNotReadItYet() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b"), c = await house.phone("c")
        await house.advance(days: 30)
        // c is the one every phone picks to keep it, so a's shelf does not carry a copy at once.
        let item = await house.item(.recipe, by: b.member, keptBy: c.member, asSeenBy: "a")
        try await house.put("b", .recipe, item, "bread")
        await house.refresh(["b", "a"], rounds: 2)                  // a holds it; c is shut
        let backDated = handStamp(await house.now, plus: -20 * HouseholdCheckKit.day, tieBreak: 1)
        let statement = try await HouseholdCheckKit.takenOut(of: b, by: a, stamp: backDated)
        try await a.session.edit { try $0.commit(statement) }
        await house.refresh(["a"])                                  // the statement goes up; a shuts
        #expect(await house.text("a", .recipe, item, by: b.member) == "bread")

        await house.refresh(["c"], rounds: 3)
        #expect(!(await c.replica.roster.view.isCurrent(b.member)))
        #expect(await c.replica.finalRead.contains(b.member), "c has had its last reading of b's shelf")
        #expect(await house.text("c", .recipe, item, by: b.member) == "bread")
        let row = try #require(await c.replica.rows[await house.name(.recipe, item, by: b.member, asSeenBy: "c")])
        #expect(row.header.stamp > backDated, "it is dated after the ending, and that decided nothing")
    }

    /// The same by accident: a's clock is three days slow and a takes b out honestly. b's recipe of
    /// an hour ago, which nobody had read (and which a's slow clock holds as "ahead"), reaches both.
    @Test func aTakenOutByAPhoneThreeDaysSlowDoesNotLoseARecipeNobodyHadReadYet() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let b = await house.phone("b")
        await house.setClockOffset("a", seconds: -3 * HouseholdCheckKit.day)
        await house.advance(days: 30)
        let item = HouseholdItemID.random()
        try await house.put("b", .recipe, item, "bread")
        await house.refresh(["b"])
        await house.advance(3600)
        try await house.phone("a").session.takeOut(b.member, now: await house.now(for: "a"))
        await house.refresh(["a", "c"], rounds: 3)
        await house.setClockOffset("a", seconds: 0)
        await house.advance(days: 15)
        await house.refresh(["a", "c"], rounds: 3)
        #expect(await house.text("c", .recipe, item, by: b.member) == "bread")
        #expect(await house.text("a", .recipe, item, by: b.member) == "bread")
    }

    // Was open, now fixed: the phone that signs a `takenOut` learned of it when it signed, so the
    // person should stay a reader of its shelf for a day from then. What happens: `commit` does not
    // note the going (`learnedGone` is filled only by a reading), so the plan of the signer's next
    // refresh leaves the person out, and the one after lists them again
    // (HouseholdReplica+Edits.swift `commit`, HouseholdReplica+Outbox.swift `transportPlan`).
    @Test func thePhoneThatSignsATakenOutKeepsThePersonAsAReaderForADay() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b")
        try await a.session.takeOut(b.member, now: await house.now)
        let plan = await HouseholdCheckKit.plan("a", in: house)
        #expect(HouseholdCheckKit.names(plan.readers, b.member))
        // From the first reading on, the day runs.
        await house.refresh(["a"])
        #expect(HouseholdCheckKit.names(await HouseholdCheckKit.plan("a", in: house).readers, b.member))
    }

    // Was open, now fixed: in a household of two, the person taken out
    // should read that they were at their next refresh. What happens: the signer's first refresh
    // takes them off its shelf, their phone finds one share gone ("means nothing") and stays
    // `.active`, writing to its own shelf, until the signer refreshes a second time within the day
    // (HouseholdReplica+Outbox.swift `transportPlan`: `justGone` needs `learnedGone`).
    @Test func inAHouseholdOfTwoThePersonTakenOutReadsThatTheyWere() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        let a = await house.phone("a"), b = await house.phone("b")
        try await a.session.takeOut(b.member, now: await house.now)
        await house.refresh(["a"])
        await house.refresh(["b"])
        let afterOne = await b.replica.status
        #expect(afterOne.isTakenOut)
        // A second refresh of the signer within the day lists them again, and they read it.
        await house.refresh(["a"])
        await house.refresh(["b"])
        #expect(await b.replica.status.isTakenOut)
    }

    // MARK: - 3. Taken out: a day of reading, then the keys go

    @Test func aPhoneThatReadsItWasTakenOutStopsWritingAndComesBackWhenTheStatementDoesNotCount() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c", "d"])
        let a = await house.phone("a"), b = await house.phone("b"), c = await house.phone("c"), d = await house.phone("d")
        // a takes c out; a and d know and have countersigned. b has not read yet.
        try await a.session.takeOut(c.member, now: await house.now)
        await house.refresh(["a", "d", "a", "d"])
        await house.advance(3600)
        // c, out and not knowing it (or with a modified app), signs a `takenOut` of b on its shelf.
        let statement = try await HouseholdCheckKit.takenOut(of: b, by: c, stamp: handStamp(await house.now, tieBreak: 5))
        let cReplica = await c.replica
        let key = try #require(cReplica.ring.keys.values.first)
        try await house.plant(statement.bytes, named: cReplica.namer.name(for: .authored(statement)), on: c.member,
                              key: key, household: cReplica.household)
        // b can reach only c's shelf this once.
        await house.cloud.setBlocked("b", from: [a.member.bytes, d.member.bytes])
        let writesBefore = await house.cloud.writeCount(b.member.bytes)
        try await house.putJoint("b", .grocery, .random(), "unsent")
        await house.refresh(["b"])

        var replica = await b.replica
        #expect(replica.status.isTakenOut)
        #expect(!replica.ring.keys.isEmpty, "the keys stay for the day")
        #expect(await house.cloud.writeCount(b.member.bytes) == writesBefore, "it stops writing at once")
        #expect(await house.outbox("b").isEmpty)
        await #expect(throws: HouseholdEditError.notIn) { try await house.putJoint("b", .grocery, .random(), "milk") }
        #expect(!(await HouseholdCheckKit.plan("b", in: house).shelves.isEmpty), "it goes on reading")

        // The roster says b is in after all: a's `takenOut` of c does not honour c's statement.
        await house.cloud.setBlocked("b", from: [])
        await house.advance(3600)
        await house.refresh(["a", "b", "d"], rounds: 4)
        replica = await b.replica
        #expect(replica.status == .active)
        #expect(!replica.ring.keys.isEmpty)
        #expect(replica.writeKey != nil)
        for label in ["a", "d"] {
            #expect(await house.phone(label).replica.roster.view.isCurrent(b.member), "\(label) has b in")
        }
        // And it writes again, the edit it made before included.
        let item = HouseholdItemID.random()
        try await house.putJoint("b", .grocery, item, "eggs")
        await house.refresh(["b", "a", "d"], rounds: 2)
        #expect(await house.text("a", .grocery, item) == "eggs")
        #expect(await house.texts("a", .grocery) == ["eggs", "unsent"])
    }

    @Test func aPhoneStillOutAfterADayHasAnEmptyKeyRing() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b")
        try await a.session.takeOut(b.member, now: await house.now)
        await house.refresh(["a", "c", "a", "c"])
        await house.refresh(["b"])
        #expect(await b.replica.status.isTakenOut)
        #expect(!(await b.replica.ring.keys.isEmpty))

        await house.advance(23 * 3600)
        await house.refresh(["b"])
        #expect(!(await b.replica.ring.keys.isEmpty), "23 hours on it still holds its keys")
        #expect(!(await HouseholdCheckKit.plan("b", in: house).shelves.isEmpty), "and still reads")

        await house.advance(2 * 3600)
        await house.refresh(["b"])
        let replica = await b.replica
        #expect(replica.status.isTakenOut)
        #expect(replica.ring.keys.isEmpty, "a day on, the key ring is empty")
        #expect(await HouseholdCheckKit.plan("b", in: house).shelves.isEmpty, "and it reads nobody")
        #expect(replica.wrapsToOpen().isEmpty)
    }

    // MARK: - 4. The shelf of someone taken out is deleted after 30 days too

    @Test func aTakenOutPersonsShelfIsDueForDeletionAfterThirtyDays() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b")
        try await a.session.takeOut(b.member, now: await house.now)
        await house.refresh(["a", "c", "a", "c"])
        await house.refresh(["b"])
        #expect(await b.replica.status.isTakenOut)

        await house.advance(days: 29)
        #expect(!(await b.replica.ownShelfDeletionIsDue(now: await house.now)))
        #expect(!(await HouseholdCheckKit.plan("b", in: house).deleteOwnShelf))
        await house.advance(days: 2)
        // The first opening after the 30 days only looks at the shelf.
        #expect(!(await b.replica.ownShelfDeletionIsDue(now: await house.now)))
        await house.refresh(["b"])
        #expect(await house.cloud.shelfExists(b.member.bytes))
        #expect(await b.replica.ownShelfDeletionIsDue(now: await house.now))
        let plan = await HouseholdCheckKit.plan("b", in: house)
        #expect(plan.deleteOwnShelf)
        #expect(plan.shelves.isEmpty)
    }

    @Test func aLeaversShelfIsDueForDeletionAfterThirtyDays() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let c = await house.phone("c")
        try await house.leave("c")
        #expect(await c.replica.status.isLeft)
        await house.advance(days: 29)
        #expect(!(await HouseholdCheckKit.plan("c", in: house).deleteOwnShelf))
        await house.advance(days: 2)
        await house.refresh(["c"])                                   // looks first
        #expect(await c.replica.ownShelfDeletionIsDue(now: await house.now))
        #expect(await HouseholdCheckKit.plan("c", in: house).deleteOwnShelf)
        // Someone who is in never has it due.
        #expect(!(await HouseholdCheckKit.plan("a", in: house).deleteOwnShelf))
    }

    // MARK: - 12. A person's other phone is not "another member"

    @Test func anEndingByThePersonsOtherPhoneIsNotInEndedBy() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "d", "s1"])
        let s1 = await house.phone("s1")
        try await house.join("s2", host: "s1", as: s1.member)
        await house.refresh(["a", "b", "d", "s1", "s2"], rounds: 3)
        try await house.takeOutDevice("s1", signedBy: "s2")

        // On s2 itself, before anyone else has read it: ended, and by no other member.
        var membership = try #require(await house.phone("s2").replica.roster.view.memberships
            .first { $0.keys.signing == s1.identity.keys.signing })
        #expect(membership.endedAt != nil)
        #expect(membership.endedBy.isEmpty)

        // The others countersign until two OTHER members have: the person's own phone was not one.
        await house.refresh(["s2", "a", "b", "d"], rounds: 3)
        membership = try #require(await house.phone("b").replica.roster.view.memberships
            .first { $0.keys.signing == s1.identity.keys.signing })
        #expect(!membership.endedBy.contains(s1.member))
        #expect(membership.endedBy.count >= 2)
        #expect(await house.phone("b").replica.roster.view.isCurrent(s1.member), "the person is still in on s2")
    }

    /// The reader's scenario: a person with one phone, or with two, hides an answer ("a is out")
    /// signed before leaving and shows it afterwards. Two other members have countersigned each of
    /// their phones' leaving, so the answer is a lone one and counts for nobody.
    @Test(arguments: [false, true])
    func aHiddenAnswerByALeaverPutsNobodyOut(twoPhones: Bool) async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "d", "s1"])
        let s1 = await house.phone("s1"), a = await house.phone("a")
        if twoPhones {
            try await house.join("s2", host: "s1", as: s1.member)
            await house.refresh(["a", "b", "d", "s1", "s2"], rounds: 4)
        }
        await house.advance(3600)
        let attacker = twoPhones ? await house.phone("s2") : s1
        let replica = await s1.replica
        let at = await house.now
        // X: "a is out", signed and kept back.
        let hidden = try await HouseholdCheckKit.takenOut(of: a, by: attacker, stamp: handStamp(at, tieBreak: 1))
        // The person leaves on every phone, each `left` honouring X.
        var leaving: [HouseholdAuthoredRow] = []
        let own = replica.roster.view.memberships.filter { $0.member == s1.member }
            .sorted { ($0.keys.signing == s1.identity.keys.signing ? 1 : 0) < ($1.keys.signing == s1.identity.keys.signing ? 1 : 0) }
        for membership in own {
            let honored = replica.roster.honoredStatements(signedBy: membership.keys.signing)
                + [hidden.header.item] + leaving.map(\.header.item)
            let body = HouseholdStatementBody.ending(takenOut: false, target: membership.addID, honored: honored)
            let draft = try HouseholdStatement.draft(body: body, household: replica.household, author: s1.member,
                                                     device: s1.identity.keys.signing,
                                                     stamp: handStamp(at, plus: 1, tieBreak: UInt64(leaving.count + 2)))
            leaving.append(try await s1.identity.sign(draft))
        }
        let key = try #require(replica.ring.keys.values.first)
        for row in leaving {
            try await house.plant(row.bytes, named: replica.namer.name(for: .authored(row)), on: s1.member,
                                  key: key, household: replica.household)
        }
        await house.refresh(["a", "b", "d"], rounds: 4)

        let view = await house.phone("b").replica.roster.view
        #expect(!view.isCurrent(s1.member))
        for membership in view.memberships where membership.member == s1.member {
            #expect(!membership.endedBy.contains(s1.member))
            #expect(membership.endedBy.count >= 2, "two other members countersigned each phone's leaving")
        }

        // X reaches one phone in person, and the rest by repeat.
        let now = await house.now
        _ = try await house.phone("d").session.edit { $0.take(handedOver: [hidden.bytes], now: now) }
        await house.refresh(["d", "b", "a"], rounds: 4)
        let dReplica = await house.phone("d").replica
        #expect(dReplica.roster.statements[hidden.header.item] != nil, "d holds the hidden answer")
        #expect(!dReplica.roster.view.validStatements.contains(hidden.header.item), "and it does not count")
        for label in ["a", "b", "d"] {
            #expect(await house.phone(label).replica.roster.view.isCurrent(a.member), "\(label) has a in")
        }
        #expect(await a.replica.status == .active)
    }
}
