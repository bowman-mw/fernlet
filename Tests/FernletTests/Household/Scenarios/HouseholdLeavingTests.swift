import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Plan section 4, "Leaving, being taken out", and section 5: what a leaver's going does to the
/// leaver's phone and to the others, coming back, and two people taking each other out.
@Suite struct HouseholdLeavingTests {
    static let others = ["a", "b", "d", "e", "f", "g", "h"]

    /// A household of eight in which c has put in two recipes and a grocery line, all settled.
    private func houseWhereCHasRecipes() async throws -> (SimHouse, curry: HouseholdItemID, dal: HouseholdItemID) {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let curry = HouseholdItemID.random()
        let dal = HouseholdItemID.random()
        try await house.put("c", .recipe, curry, "c's curry")
        try await house.put("c", .recipe, dal, "c's dal")
        try await house.putJoint("c", .grocery, .random(), "lentils")
        try await house.put("b", .recipe, .random(), "b's bread")
        await house.refresh(eightPhones, rounds: 3)
        return (house, curry, dal)
    }

    @Test func aLeaverGoesAndTheOthersKeepTheirRecipesTaggedAndFrozen() async throws {
        let (house, curry, _) = try await houseWhereCHasRecipes()
        let c = await house.phone("c")
        let oldRing = await c.replica.ring.keys
        #expect(!oldRing.isEmpty)
        let savedBefore = await house.cloud.everythingEverSaved().count

        try await house.leave("c")
        #expect(await c.replica.status.isLeft)
        #expect(await c.replica.ring.keys.isEmpty)

        await house.refresh(Self.others, rounds: 4)
        await expectSame(house, Self.others)
        for label in Self.others {
            let replica = await house.phone(label).replica
            #expect(replica.roster.view.currentMembers.count == 7)
            #expect(!replica.roster.view.isCurrent(c.member))
            let theirs = replica.visibleRows(of: .recipe).filter { $0.row.author == c.member }
            #expect(theirs.map { String(decoding: $0.row.body, as: UTF8.self) }.sorted() == ["c's curry", "c's dal"])
            #expect(theirs.allSatisfy { $0.authorHasLeft }, "\(label) does not tag c's recipes as a leaver's")
            #expect(replica.visibleRows(of: .grocery).map { String(decoding: $0.row.body, as: UTF8.self) } == ["lentils"])
        }

        // Nobody can change a leaver's recipe: the only way to write an authored row is as oneself.
        let a = await house.phone("a")
        let aReplica = await a.replica
        let stamp = HouseholdStamp(milliseconds: UInt64(await house.now.timeIntervalSince1970 * 1000) + 5_000, counter: 0, tieBreak: 1)
        let header = HouseholdRowHeader(household: aReplica.household, kind: HouseholdRowKind(.recipe), item: curry, stamp: stamp)
        let forged = try await a.identity.sign(HouseholdAuthoredDraft(header: header, author: c.member,
                                                                       device: a.identity.keys.signing, body: Data("a's idea of c's curry".utf8)))
        await #expect(throws: HouseholdEditError.invalid) { try await a.session.edit { try $0.commit(forged) } }
        // Writing "the same recipe" as oneself makes one's own item and leaves the leaver's alone.
        try await house.put("a", .recipe, curry, "a's own curry")
        await house.refresh(Self.others, rounds: 3)
        for label in Self.others {
            #expect(await house.text(label, .recipe, curry, by: c.member) == "c's curry")
            #expect(await house.text(label, .recipe, curry, by: a.member) == "a's own curry")
        }

        // A new key exists that the leaver's ring never held, and every phone writes under it.
        var writeKeys = Set<HouseholdKeyID>()
        for label in Self.others {
            let key = await house.phone(label).replica.writeKey
            #expect(key != nil, "\(label) has no key to write with after the leave")
            if let key { writeKeys.insert(key.certificate.id) }
        }
        #expect(writeKeys.count == 1)
        #expect(writeKeys.allSatisfy { oldRing[$0] == nil })

        // Nothing written since the leave opens with a key the leaver held, apart from repeated
        // roster statements and the wraps that carry the new key to each phone.
        let household = aReplica.household
        let since = await house.cloud.everythingEverSavedByShelf().dropFirst(savedBefore)
        #expect(since.count > 7)
        var openedByLeaver: [String] = []
        for (shelf, record) in since {
            guard let owner = HouseholdMemberID(shelf) else { continue }
            for key in oldRing.values {
                guard let bytes = SimSeal.open(record.payload, name: record.name, shelf: owner, household: household, key: key),
                      let row = try? HouseholdLastingRow.decode(bytes) else { continue }
                if row.header.kind.known != .roster, row.header.kind.known != .keyWrap {
                    openedByLeaver.append(row.header.kind.token)
                }
            }
        }
        #expect(openedByLeaver.isEmpty, "the leaver's old keys open rows written after they left: \(openedByLeaver)")
    }

    @Test func aGoingIsCountersignedByOtherPeoplesPhones() async throws {
        // Once another phone has ended the same `added`, only other phones' lists decide what of the
        // leaver's stays honoured. Up to two other members countersign; more would add nothing.
        let (house, _, _) = try await houseWhereCHasRecipes()
        let c = await house.phone("c")
        try await house.leave("c")
        await house.refresh(Self.others, rounds: 4)
        for label in Self.others {
            let view = await house.phone(label).replica.roster.view
            let membership = try #require(view.memberships.first { $0.member == c.member })
            #expect(membership.endedAt != nil)
            #expect(membership.endedBy.count == 2, "\(label) sees \(membership.endedBy.count) other members' endings of c's phone")
            #expect(!membership.endedBy.contains(c.member))
        }
        // What c signed while in still counts: nobody c did not mean to put out is out.
        #expect(await house.members("a").count == 7)
        await expectSame(house, Self.others)
    }

    /// With iCloud full the `left` has nowhere to go. It is tried for a day, and goes up if there is room by then; after
    /// that the person has left all the same, so they can begin another household.
    @Test(arguments: [false, true]) func leavingWithICloudFullEndsAfterADay(_ roomAgain: Bool) async throws {
        let (house, _, _) = try await houseWhereCHasRecipes()
        let c = await house.phone("c")
        await house.cloud.setFullStorage(c.member.bytes, true)
        try await house.leave("c")
        #expect(await c.replica.status == .leaving)
        await house.advance(3_600)
        await house.refresh(["c"])
        #expect(await c.replica.status == .leaving, "still trying")
        await house.advance(days: 1)
        if roomAgain { await house.cloud.setFullStorage(c.member.bytes, false) }
        await house.refresh(["c"])
        #expect(await c.replica.status != .leaving)
        await house.refresh(["a"])
        #expect(await house.phone("a").replica.roster.view.isCurrent(c.member) == !roomAgain, "told only where there was room")
    }

    @Test func aLeaversPhoneWritesNothingMoreAndRefusesEdits() async throws {
        let (house, curry, _) = try await houseWhereCHasRecipes()
        let c = await house.phone("c")
        try await house.leave("c")
        let writes = await house.cloud.writeCount(c.member.bytes)
        let names = await house.cloud.recordNames(on: c.member.bytes)

        await #expect(throws: HouseholdEditError.notIn) { try await house.put("c", .recipe, curry, "changed after leaving") }
        await #expect(throws: HouseholdEditError.notIn) { try await house.putJoint("c", .grocery, .random(), "after") }
        for _ in 0 ..< 3 {
            await house.advance(days: 1)
            await house.refresh(["c"])
        }
        #expect(await house.cloud.writeCount(c.member.bytes) == writes, "a leaver's shelf stays, with nothing new")
        #expect(await house.cloud.recordNames(on: c.member.bytes) == names)
        #expect(await house.cloud.shelfExists(c.member.bytes))

        // The shelf stays 30 days from the leaving, then the leaver's own phone may delete it.
        await house.advance(days: 25)
        #expect(await c.replica.ownShelfDeletionIsDue(now: await house.now) == false)
        await house.advance(days: 6)
        // The first opening after the 30 days only looks at the shelf; nothing on it changed.
        #expect(await c.replica.ownShelfDeletionIsDue(now: await house.now) == false)
        await house.refresh(["c"])
        #expect(await c.replica.ownShelfDeletionIsDue(now: await house.now) == true)
    }

    @Test func theOthersStillLearnOfALeaveWhenTheLeaversPhoneIsOpenedAgainFirst() async throws {
        let (house, _, _) = try await houseWhereCHasRecipes()
        try await house.leave("c")
        // The leaver opens Fernlet a few more times before anyone else does.
        await house.refresh(["c"], rounds: 3)
        await house.refresh(Self.others, rounds: 3)
        for label in Self.others {
            #expect(await house.members(label).count == 7, "\(label) never learned that c left")
        }
    }

    @Test func aLeaveReachesAPhoneThatCannotReadTheLeaversShelf() async throws {
        // Every phone repeats roster statements on its own shelf, so a leaving outlives the
        // leaver's shelf.
        let (house, _, _) = try await houseWhereCHasRecipes()
        let c = await house.phone("c")
        await house.cloud.setBlocked("h", from: [c.member.bytes])
        try await house.leave("c")
        await house.refresh(["a", "b", "d", "e", "f", "g"], rounds: 2)
        await house.cloud.deleteShelf(c.member.bytes)
        await house.cloud.setBlocked("h", from: [])
        await house.refresh(Self.others, rounds: 3)
        #expect(await house.members("h").count == 7)
        await expectSame(house, Self.others)
        #expect(await house.texts("h", .recipe).contains("c's curry"))
    }

    @Test func theSamePersonComesBackWithTheSameMemberIDAndWritesAgain() async throws {
        let (house, curry, _) = try await houseWhereCHasRecipes()
        let c = await house.phone("c")
        try await house.leave("c")
        await house.refresh(Self.others, rounds: 3)
        await house.advance(days: 2)

        let back = try await house.join("c2", host: "d", as: c.member)
        #expect(back.member == c.member)
        let everyone = Self.others + ["c2"]
        await house.refresh(everyone, rounds: 4)
        await expectSame(house, everyone)
        for label in everyone {
            let replica = await house.phone(label).replica
            #expect(replica.roster.view.currentMembers.count == 8)
            #expect(replica.roster.view.isCurrent(c.member))
            let theirs = replica.visibleRows(of: .recipe).filter { $0.row.author == c.member }
            #expect(theirs.count == 2)
            #expect(theirs.allSatisfy { !$0.authorHasLeft }, "\(label) still tags c's recipes as a leaver's")
        }
        #expect(await back.replica.status == .active)

        // The same person, so the same tag: the new phone edits the old recipe and adds another.
        await house.advance(60)
        try await house.put("c2", .recipe, curry, "c's curry, hotter")
        let korma = HouseholdItemID.random()
        try await house.put("c2", .recipe, korma, "c's korma")
        try await house.putJoint("c2", .grocery, .random(), "cardamom")
        await house.refresh(everyone, rounds: 3)
        await expectSame(house, everyone)
        for label in everyone {
            #expect(await house.text(label, .recipe, curry, by: c.member) == "c's curry, hotter")
            #expect(await house.text(label, .recipe, korma, by: c.member) == "c's korma")
            #expect(await house.texts(label, .grocery) == ["cardamom", "lentils"])
        }
        // The phone that left stays out.
        #expect(await c.replica.status.isLeft)
    }

    @Test func twoPeopleTakingEachOtherOutAtTheSameMomentAreBothOut() async throws {
        let (house, _, _) = try await houseWhereCHasRecipes()
        let b = await house.phone("b")
        let c = await house.phone("c")
        // Neither sees the other's statement before signing and publishing their own.
        await house.cloud.setBlocked("b", from: [c.member.bytes])
        await house.cloud.setBlocked("c", from: [b.member.bytes])
        try await b.session.takeOut(c.member, now: await house.now)
        try await c.session.takeOut(b.member, now: await house.now)
        await house.refresh(["b", "c"])
        #expect(await b.replica.status == .active)
        #expect(await c.replica.status == .active)
        await house.cloud.setBlocked("b", from: [])
        await house.cloud.setBlocked("c", from: [])

        let remaining = ["a", "d", "e", "f", "g", "h"]
        await house.refresh(eightPhones, rounds: 4)
        await expectSame(house, remaining)
        for label in remaining {
            let view = await house.phone(label).replica.roster.view
            #expect(view.currentMembers.count == 6, "\(label) has \(view.currentMembers.count) people in")
            #expect(!view.isCurrent(b.member), "\(label) still has b in")
            #expect(!view.isCurrent(c.member), "\(label) still has c in")
        }
        #expect(await b.replica.status.isTakenOut)
        #expect(await c.replica.status.isTakenOut)
        // Their recipes stay with the others.
        #expect(await house.texts("a", .recipe) == ["b's bread", "c's curry", "c's dal"])

        // Anyone left can add either again.
        await house.advance(days: 1)
        try await house.join("b2", host: "d", as: b.member)
        await house.refresh(remaining + ["b2"], rounds: 3)
        #expect(await house.members("h").count == 7)
        try await house.join("c2", host: "h", as: c.member)
        let everyone = remaining + ["b2", "c2"]
        await house.refresh(everyone, rounds: 4)
        await expectSame(house, everyone)
        #expect(await house.members("a").count == 8)
        #expect(await house.phone("b2").replica.status == .active)
        #expect(await house.phone("c2").replica.status == .active)
        try await house.put("b2", .recipe, .random(), "b's rolls")
        try await house.putJoint("c2", .grocery, .random(), "yeast")
        await house.refresh(everyone, rounds: 3)
        await expectSame(house, everyone)
        #expect(await house.texts("g", .recipe) == ["b's bread", "b's rolls", "c's curry", "c's dal"])
        #expect(await house.texts("b2", .grocery) == ["lentils", "yeast"])
    }

    // "Anyone left can add either again", here both at the same moment by two hosts, each `added`
    // naming as the ending it relies on the take-out that the OTHER returning person signed. (A
    // build of the module on 2026-12-03 counted neither on a phone that held both.)
    @Test func twoPeopleWhoTookEachOtherOutCanBothBeAddedAgainAtTheSameMoment() async throws {
        let (house, _, _) = try await houseWhereCHasRecipes()
        let b = await house.phone("b")
        let c = await house.phone("c")
        await house.cloud.setBlocked("b", from: [c.member.bytes])
        await house.cloud.setBlocked("c", from: [b.member.bytes])
        try await b.session.takeOut(c.member, now: await house.now)
        try await c.session.takeOut(b.member, now: await house.now)
        await house.refresh(["b", "c"])
        await house.cloud.setBlocked("b", from: [])
        await house.cloud.setBlocked("c", from: [])
        let remaining = ["a", "d", "e", "f", "g", "h"]
        await house.refresh(eightPhones, rounds: 4)
        await house.advance(days: 1)

        // The ending of each one's phone that the other signed.
        let roster = await house.phone("a").replica.roster
        func takeOut(of member: HouseholdMemberID, by signer: HouseholdMemberID) -> [HouseholdItemID] {
            let endings = roster.view.memberships.filter { $0.member == member }.flatMap(\.endings)
            return endings.filter { roster.statements[$0]?.signerMember == signer }
        }
        let bEndedByC = takeOut(of: b.member, by: c.member)
        let cEndedByB = takeOut(of: c.member, by: b.member)
        #expect(bEndedByC.count == 1 && cEndedByB.count == 1, "each one's take-out of the other counts")
        let b2 = try await house.join("b2", host: "d", as: b.member, relyingOn: bEndedByC)
        let c2 = try await house.join("c2", host: "h", as: c.member, relyingOn: cEndedByB)
        let everyone = remaining + ["b2", "c2"]
        await house.refresh(everyone, rounds: 4)
        var views: [String: [Bool]] = [:]
        for label in everyone {
            let view = await house.phone(label).replica.roster.view
            views[label] = [view.isCurrent(device: b2.identity.keys.signing), view.isCurrent(device: c2.identity.keys.signing)]
        }
        let agree = await house.agree(everyone)
        #expect(views.values.allSatisfy { $0 == [true, true] }, "who counts b's and c's new phones as in: \(views)")
        #expect(agree, "the phones do not agree on who is in")
    }

    @Test func aRingOfThreeTakingEachOtherOutAreAllOut() async throws {
        let (house, _, _) = try await houseWhereCHasRecipes()
        let ring = ["b", "c", "d"]
        var members: [String: HouseholdMemberID] = [:]
        for label in ring { members[label] = await house.phone(label).member }
        for label in ring {
            await house.cloud.setBlocked(label, from: Set(members.values.map(\.bytes)))
        }
        // b takes out c, c takes out d, d takes out b.
        for (taker, taken) in [("b", "c"), ("c", "d"), ("d", "b")] {
            guard let target = members[taken] else { continue }
            try await house.phone(taker).session.takeOut(target, now: await house.now)
        }
        await house.refresh(ring)
        for label in ring { await house.cloud.setBlocked(label, from: []) }
        let remaining = ["a", "e", "f", "g", "h"]
        await house.refresh(eightPhones, rounds: 4)
        await expectSame(house, remaining)
        for label in remaining {
            #expect(await house.members(label).count == 5, "\(label) does not have all three out")
        }
    }

    @Test func aPersonTakenOutLearnsItAndTheOthersCarryOn() async throws {
        let (house, _, _) = try await houseWhereCHasRecipes()
        let h = await house.phone("h")
        let hRing = await h.replica.ring.keys
        try await house.phone("a").session.takeOut(h.member, now: await house.now)
        // h's phone is open: it reads the statement, here from b's shelf, and does what leaving does.
        await house.refresh(["a", "b", "h"])
        #expect(await h.replica.status.isTakenOut)
        await #expect(throws: HouseholdEditError.notIn) { try await house.put("h", .recipe, .random(), "after") }

        let remaining = ["a", "b", "c", "d", "e", "f", "g"]
        await house.refresh(remaining, rounds: 4)
        await expectSame(house, remaining)
        #expect(await house.members("c").count == 7)
        let key = await house.phone("c").replica.writeKey
        #expect(key != nil)
        if let key { #expect(hRing[key.certificate.id] == nil) }
        // A day later nobody lists the person as a reader of their shelf.
        await house.advance(days: 1.1)
        await house.refresh(remaining, rounds: 2)
        for label in remaining {
            let owner = await house.phone(label).member
            #expect(!(await house.cloud.readers(of: owner.bytes).contains(h.member.bytes)))
        }
    }

    @Test func aPhoneThatIsOutKeepsItsKeyRingEmpty() async throws {
        let (house, _, _) = try await houseWhereCHasRecipes()
        let c = await house.phone("c")
        let h = await house.phone("h")
        try await house.leave("c")
        #expect(await c.replica.ring.keys.isEmpty)
        try await house.phone("a").session.takeOut(h.member, now: await house.now)
        await house.refresh(["a", "b", "h"])
        #expect(await h.replica.status.isTakenOut)
        // For a day a phone that was taken out goes on reading, in case the statement turns out not
        // to count; then it forgets its keys. Both phones are opened a few more times.
        await house.advance(days: 1.1)
        await house.refresh(["c", "h"], rounds: 3)
        let leaverKeys = await c.replica.ring.keys.count
        let takenOutKeys = await h.replica.ring.keys.count
        do {
            #expect(leaverKeys == 0)
            #expect(takenOutKeys == 0)
        }
    }

    // Plan section 4: "The other phones take that person off their shares a day later, so an open
    // phone can read the `takenOut` and do what leaving does."
    @Test func aPersonTakenOutCanStillReadTheStatementForADay() async throws {
        let (house, _, _) = try await houseWhereCHasRecipes()
        let h = await house.phone("h")
        try await house.phone("a").session.takeOut(h.member, now: await house.now)
        let remaining = ["a", "b", "c", "d", "e", "f", "g"]
        // Everyone else has Fernlet open for the next hour; h opens it after that.
        for _ in 0 ..< 4 {
            await house.advance(15 * 60)
            await house.refresh(remaining)
        }
        await house.refresh(["h"], rounds: 2)
        let status = await h.replica.status
        #expect(status.isTakenOut, "h ended as \(status)")
    }
}
