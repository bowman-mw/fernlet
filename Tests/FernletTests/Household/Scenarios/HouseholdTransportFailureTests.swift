import Foundation
import Testing
@testable import FernletHousehold

/// The ways a carrier might fail that nobody has yet proved or disproved about iCloud (plan section
/// 13). Whatever it does, nothing is lost, and the one rule that reads absence only asks.
@Suite struct HouseholdTransportFailureTests {
    // MARK: - A shelf that vanishes when a second person joins it

    @Test func aShelfThatVanishesWhenASecondReaderJoinsLosesNothing() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        let a = await house.phone("a")
        let soup = HouseholdItemID.random()
        try await house.put("a", .recipe, soup, "a's soup")
        try await house.put("a", .recipe, .random(), "a's stew")
        // A grocery line whose keeper is b, so that b's shelf carries a copy too (the next test is
        // about a line that only a's shelf carried).
        let b = await house.phone("b")
        let leeks = await house.item(.grocery, keptBy: b.member, asSeenBy: "a")
        let leeksName = await house.name(.grocery, leeks, asSeenBy: "a")
        try await house.putJoint("a", .grocery, leeks, "leeks")
        try await house.put("b", .recipe, .random(), "b's bread")
        await house.refresh(["a", "b"], rounds: 3)
        let shownBefore = await house.shown("b")
        let onShelfBefore = await house.cloud.recordNames(on: a.member.bytes)
        #expect(await house.texts("b", .recipe) == ["a's soup", "a's stew", "b's bread"])

        // c joins. The moment a lists a second reader, a's shelf is gone from a's own account.
        await house.cloud.setVanishesOnSecondReader(true)
        let newcomer = await house.newcomerIdentity(asSeenBy: "a", notKeeping: [leeksName])
        try await house.join("c", host: "a", identity: newcomer)
        await house.refresh(["a"])
        await house.cloud.setVanishesOnSecondReader(false)
        #expect(await house.cloud.shelfExists(a.member.bytes) == false)
        #expect(await a.replica.status == .ownShelfGone)

        // Nothing is lost on any phone, and a writes nothing until the person chooses.
        await house.advance(60)
        try await house.put("a", .recipe, .random(), "a's pie, written while the shelf is gone")
        for _ in 0 ..< 3 {
            await house.advance(3_600)
            await house.refresh(["a", "b", "c"])
        }
        #expect(await house.cloud.shelfExists(a.member.bytes) == false, "a made its shelf again without being asked")
        #expect(await house.cloud.recordNames(on: a.member.bytes).isEmpty)
        #expect(await a.replica.status == .ownShelfGone)
        for label in ["a", "b", "c"] {
            let shown = await house.shown(label)
            #expect(Set(shownBefore.keys).isSubset(of: Set(shown.keys)), "\(label) lost rows when a's shelf vanished")
        }
        // a and c signed c's adding. b cannot hear of it yet: it was to reach b by a's shelf.
        #expect(await house.members("a").count == 3)
        #expect(await house.members("c").count == 3)
        #expect(await house.members("b").count == 2)
        #expect(await house.phone("b").replica.status == .active)
        #expect(await house.phone("c").replica.status == .active)

        // Share again: a new shelf, and everything of a's goes up again.
        try await a.session.edit { $0.shareAgain() }
        await house.refresh(["a"], rounds: 2)
        // The new shelf is reached another way. a tells b in person; b then reads a's shelf, learns
        // of c there, and c hears the new way in from b's shelf.
        try await house.handOverNewestLink(from: "a", to: "b")
        await house.refresh(["a", "b", "c"], rounds: 4)
        #expect(await a.replica.status == .active)
        #expect(await house.cloud.shelfExists(a.member.bytes))
        await expectSame(house, ["a", "b", "c"])
        #expect(await house.texts("c", .recipe) == ["a's pie, written while the shelf is gone", "a's soup", "a's stew", "b's bread"])
        #expect(await house.texts("c", .grocery) == ["leeks"])
        let onShelfAfter = await house.cloud.recordNames(on: a.member.bytes)
        let replica = await a.replica
        for (name, row) in replica.rows where row.author == a.member && row.header.kind.known != .keyWrap {
            #expect(onShelfAfter.contains(name), "a row a owns did not go up again: \(row.header.kind.token)")
        }
        for name in replica.rows.keys where replica.rows[name]?.header.kind.known == .roster {
            #expect(onShelfAfter.contains(name), "a roster statement did not go up again")
        }
        // Everything the old shelf carried is on some shelf again.
        var everywhere = Set<String>()
        for label in ["a", "b", "c"] {
            everywhere.formUnion(await house.cloud.recordNames(on: await house.phone(label).member.bytes))
        }
        let missing = onShelfBefore.subtracting(everywhere).filter { name in
            guard let row = replica.rows[name] else { return false }
            return row.header.kind.known != .keyWrap
        }
        #expect(missing.isEmpty, "\(missing.count) records the old shelf carried are on no shelf now")
    }

    @Test func afterSharingAgainTheLinesOnlyTheOldShelfCarriedGoUpAgain() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        let a = await house.phone("a")
        // A line whose keeper is a itself: no other shelf has a copy.
        let line = await house.item(.grocery, keptBy: a.member, asSeenBy: "a")
        let name = await house.name(.grocery, line, asSeenBy: "a")
        try await house.putJoint("a", .grocery, line, "leeks")
        await house.refresh(["a", "b"], rounds: 3)
        #expect(await house.cloud.shelvesHolding(name) == [a.member.bytes])

        await house.cloud.deleteShelf(a.member.bytes)
        await house.refresh(["a", "b"])
        #expect(await a.replica.status == .ownShelfGone)
        try await a.session.edit { $0.shareAgain() }
        for _ in 0 ..< 20 {
            await house.advance(days: 1)
            await house.refresh(["a", "b"])
        }
        #expect(await a.replica.status == .active)
        #expect(await house.texts("a", .grocery) == ["leeks"])
        #expect(await house.texts("b", .grocery) == ["leeks"])
        let holders = await house.cloud.shelvesHolding(name)
        do {
            #expect(!holders.isEmpty, "three weeks after sharing again the line is on no shelf")
        }
    }

    @Test func leavingWhileOnesOwnShelfIsGoneEndsAtOnce() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a")
        await house.cloud.deleteShelf(a.member.bytes)
        await house.refresh(["a"])
        #expect(await a.replica.status == .ownShelfGone)
        // Share again or Leave: the person leaves. There is no shelf to write the statement to.
        try await a.session.leave(now: await house.now)
        await house.refresh(["a"])
        #expect(await a.replica.status.isLeft)
        #expect(await house.cloud.shelfExists(a.member.bytes) == false)
    }

    // MARK: - A shelf deleted outright

    @Test func aDeletedShelfLosesNothingAndAKeeperCarriesItsRows() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let b = await house.phone("b")
        let others = eightPhones.filter { $0 != "b" }
        var items: [HouseholdItemID] = []
        for index in 0 ..< 6 {
            let item = await house.item(.recipe, by: b.member, notKeptBy: b.member, asSeenBy: "a")
            items.append(item)
            try await house.put("b", .recipe, item, "b's recipe \(index)")
        }
        try await house.put("c", .recipe, .random(), "c's curry")
        await house.refresh(eightPhones, rounds: 3)
        let before = await house.shown("a")
        let a = await house.phone("a").replica

        // Delete Everything on b's phone: the shelf goes and the phone is never opened again.
        await house.cloud.deleteShelf(b.member.bytes)
        await house.refresh(others, rounds: 4)
        await expectSame(house, others)
        #expect(await house.shown("a") == before, "rows went when a shelf was deleted")
        for label in others {
            #expect(await house.members(label).count == 8, "\(label): a deleted shelf took its owner off the list")
            #expect(await house.phone(label).replica.status == .active)
        }
        for item in items {
            let name = a.namer.name(kind: HouseholdRowKind(.recipe), author: b.member, item: item)
            let original = try #require(a.rows[name])
            let keeper = try #require(a.keeper(of: name))
            #expect(await house.cloud.shelvesHolding(name) == [keeper.bytes], "not exactly the keeper holds b's row")
            let kept = try #require(await house.openRecord(named: name, on: keeper, reader: "a"))
            #expect(kept == original.bytes, "the kept copy is not the author's bytes")
            let decoded = try HouseholdLastingRow.decode(kept)
            #expect(decoded.author == b.member)
        }
    }

    @Test func theKeeperOfADeletedShelfsRowIsNeverItsOwnOwner() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let b = await house.phone("b")
        let others = eightPhones.filter { $0 != "b" }
        let item = await house.item(.recipe, by: b.member, keptBy: b.member, asSeenBy: "a")
        try await house.put("b", .recipe, item, "the recipe whose keeper would be b")
        await house.refresh(eightPhones, rounds: 3)
        let name = await house.name(.recipe, item, by: b.member, asSeenBy: "a")
        await house.cloud.deleteShelf(b.member.bytes)
        for _ in 0 ..< 3 {
            await house.advance(days: 1)
            await house.refresh(others, rounds: 2)
        }
        let holders = await house.cloud.shelvesHolding(name)
        do {
            #expect(!holders.isEmpty, "three days on, the row is on no shelf")
        }
        // The 14-day rule still catches it.
        await house.advance(days: 14)
        await house.refresh(others, rounds: 2)
        #expect(!(await house.cloud.shelvesHolding(name).isEmpty))
    }

    // MARK: - Every share gone at once

    /// Eight phones, settled, with an edit h has made and not yet sent.
    private func houseWhereHIsAboutToLoseEveryShare() async throws -> (SimHouse, SimPhone, unsent: HouseholdItemID) {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        try await house.put("b", .recipe, .random(), "b's bread")
        try await house.put("h", .recipe, .random(), "h's hash")
        await house.refresh(eightPhones, rounds: 3)
        let unsent = HouseholdItemID.random()
        try await house.put("h", .recipe, unsent, "h's unsent recipe")
        let h = await house.phone("h")
        await house.cloud.revokeEverywhere(h.member.bytes)
        return (house, h, unsent)
    }

    @Test func everyShareGoneSuspendsAndComingBackWithinADayResumes() async throws {
        let (house, h, unsent) = try await houseWhereHIsAboutToLoseEveryShare()
        let writes = await house.cloud.writeCount(h.member.bytes)
        let shownBefore = await house.shown("h")
        await house.refresh(["h"])
        #expect(await h.replica.status.isSuspended)
        // It publishes nothing and keeps nothing while suspended, and holds on to what it has.
        await house.advance(3_600)
        await house.refresh(["h"], rounds: 2)
        #expect(await house.cloud.writeCount(h.member.bytes) == writes, "a suspended phone wrote to its shelf")
        #expect(await house.shown("h") == shownBefore, "a suspended phone dropped rows")
        #expect(!(await h.replica.ring.keys.isEmpty))
        #expect(await house.members("h").count == 8)

        // The shares come back the same afternoon (a fault in the carrier, mended).
        await house.advance(6 * 3_600)
        await house.refresh(eightPhones, rounds: 3)
        #expect(await h.replica.status == .active)
        await expectSame(house, eightPhones)
        #expect(await house.text("a", .recipe, unsent, by: h.member) == "h's unsent recipe")
    }

    @Test func everyShareStillGoneAfterADayAsksAndNeverLeavesByItself() async throws {
        let (house, h, _) = try await houseWhereHIsAboutToLoseEveryShare()
        let writes = await house.cloud.writeCount(h.member.bytes)
        let shownBefore = await house.shown("h")
        await house.refresh(["h"])
        #expect(await h.replica.status.isSuspended)
        await house.advance(23 * 3_600)
        await house.refresh(["h"])
        #expect(await h.replica.status.isSuspended, "asked before a day was up")
        await house.advance(2 * 3_600)
        await house.refresh(["h"])
        #expect(await h.replica.status.isAskingToLeave)

        // Asking is all it does, for as long as nobody answers: it is still in, with keys and rows.
        for _ in 0 ..< 5 {
            await house.advance(days: 7)
            await house.refresh(["h"])
        }
        #expect(await h.replica.status.isAskingToLeave, "a phone with every share gone left by itself")
        #expect(await h.replica.status.isIn)
        #expect(!(await h.replica.ring.keys.isEmpty))
        #expect(await house.shown("h") == shownBefore)
        #expect(await house.cloud.writeCount(h.member.bytes) == writes, "an asking phone wrote to its shelf")

        // Keep waiting: suspended again from now, and asked again a day later.
        let at = await house.now
        try await h.session.edit { $0.keepWaiting(now: at) }
        #expect(await h.replica.status == .suspended(since: at))
        await house.advance(12 * 3_600)
        await house.refresh(["h"])
        #expect(await h.replica.status.isSuspended)
        await house.advance(13 * 3_600)
        await house.refresh(["h"])
        #expect(await h.replica.status.isAskingToLeave)

        // The shares come back while it is asking: straight back to active, and its edit goes up.
        await house.refresh(eightPhones, rounds: 3)
        #expect(await h.replica.status == .active)
        await expectSame(house, eightPhones)
        #expect(await house.texts("a", .recipe) == ["b's bread", "h's hash", "h's unsent recipe"])
    }

    @Test func anAskingPhoneMayLeaveTheOrdinaryWay() async throws {
        let (house, h, _) = try await houseWhereHIsAboutToLoseEveryShare()
        await house.refresh(["h"])
        await house.advance(days: 1.1)
        await house.refresh(["h"])
        #expect(await h.replica.status.isAskingToLeave)
        try await house.leave("h")
        #expect(await h.replica.status.isLeft)
        #expect(await h.replica.ring.keys.isEmpty)
        // The others read the leaving from h's own shelf.
        let others = eightPhones.filter { $0 != "h" }
        await house.refresh(others, rounds: 3)
        #expect(await house.members("a").count == 7)
        #expect(await house.texts("a", .recipe).contains("h's hash"))
    }

    @Test func oneShareGoneOfSeveralMeansNothing() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let b = await house.phone("b")
        let h = await house.phone("h")
        try await house.put("b", .recipe, .random(), "b's bread")
        await house.refresh(eightPhones, rounds: 3)
        let before = await HouseSnapshot(house, eightPhones)

        // b's share stops reaching h, and b's phone is not opened for a week.
        await house.cloud.revoke(h.member.bytes, from: b.member.bytes)
        let withoutB = eightPhones.filter { $0 != "b" }
        try await house.put("h", .recipe, .random(), "h's hash")
        for _ in 0 ..< 7 {
            await house.advance(days: 1)
            await house.refresh(withoutB)
        }
        #expect(await h.replica.status == .active)
        #expect(await house.members("h").count == 8)
        #expect(await house.texts("h", .recipe) == ["b's bread", "h's hash"])
        #expect(await house.texts("a", .recipe) == ["b's bread", "h's hash"])
        let after = await HouseSnapshot(house, ["b"])
        #expect(after.shown["b"] == before.shown["b"])
        // b opens Fernlet; its share reaches h again; everything matches.
        await house.refresh(eightPhones, rounds: 3)
        await expectSame(house, eightPhones)
    }

    @Test func inAHouseholdOfTwoTheOthersShelfGoingAsksNothing() async throws {
        // One share is every share: it means only that the other person's shelf is gone.
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        let a = await house.phone("a")
        let b = await house.phone("b")
        let item = await house.item(.recipe, by: b.member, keptBy: a.member, asSeenBy: "a")
        try await house.put("b", .recipe, item, "b's bread")
        try await house.put("a", .recipe, .random(), "a's soup")
        await house.refresh(["a", "b"], rounds: 3)
        await house.cloud.deleteShelf(b.member.bytes)
        for _ in 0 ..< 5 {
            await house.advance(days: 1)
            await house.refresh(["a"])
        }
        #expect(await a.replica.status == .active, "a household of two was suspended or asked")
        #expect(await house.texts("a", .recipe) == ["a's soup", "b's bread"])
        #expect(await house.members("a").count == 2)
        // The household goes on: a still writes, and keeps b's row on its own shelf.
        try await house.put("a", .recipe, .random(), "a's stew")
        await house.refresh(["a"], rounds: 2)
        let name = await house.name(.recipe, item, by: b.member, asSeenBy: "a")
        #expect(await house.cloud.recordNames(on: a.member.bytes).contains(name))
        // The same when the way to read it goes instead of the shelf.
        let other = SimHouse()
        try await other.foundHousehold(["a", "b"])
        let otherA = await other.phone("a")
        await other.cloud.revokeEverywhere(otherA.member.bytes)
        for _ in 0 ..< 3 {
            await other.advance(days: 1)
            await other.refresh(["a"])
        }
        #expect(await otherA.replica.status == .active)
    }

    @Test func aSuspendedPhoneReturnsToActiveWhenFewerThanTwoOthersRemain() async throws {
        // Three people. c loses every share (both). Then b leaves: one other remains, and one share
        // is every share, which means nothing.
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let c = await house.phone("c")
        let b = await house.phone("b")
        await house.cloud.revokeEverywhere(c.member.bytes)
        await house.refresh(["c"])
        #expect(await c.replica.status.isSuspended)
        // A suspended phone may still take someone out.
        try await c.session.takeOut(b.member, now: await house.now)
        #expect(await c.replica.roster.view.currentMembers.count == 2)
        await house.refresh(["c"])
        #expect(await c.replica.status == .active)
    }

    // MARK: - Deliveries that repeat or come late

    @Test func recordsDeliveredTwiceChangeNothing() async throws {
        let house = SimHouse()
        await house.cloud.setDeliversTwice(true)
        let outcome = try await runBusyDay(house) { await $0.refresh(eightPhones, rounds: 3) }
        #expect(outcome == busyDayOutcome)
        // And nothing is left to write: a repeat is not an edit.
        for label in eightPhones {
            #expect(await house.outbox(label).isEmpty, "\(label) still has something to write after repeated deliveries")
        }
    }

    @Test func supersededCopiesDeliveredLateChangeNothing() async throws {
        let house = SimHouse()
        await house.cloud.setDeliversLate(true)
        let outcome = try await runBusyDay(house) { await $0.refresh(eightPhones, rounds: 3) }
        #expect(outcome == busyDayOutcome)
        // An edit made while old copies keep arriving still gets through.
        let d = await house.phone("d")
        let pie = HouseholdItemID.random()
        try await house.put("d", .recipe, pie, "pie")
        await house.refresh(eightPhones, rounds: 2)
        await house.advance(60)
        try await house.put("d", .recipe, pie, "pie, again")
        await house.advance(60)
        try await house.put("d", .recipe, pie, "pie, a third time")
        await house.refresh(eightPhones, rounds: 3)
        var shown: [String: String] = [:]
        for label in eightPhones { shown[label] = await house.text(label, .recipe, pie, by: d.member) ?? "(none)" }
        #expect(shown.values.allSatisfy { $0 == "pie, a third time" }, "\(shown)")
        await expectSame(house, eightPhones)
    }

    @Test func fullStorageHoldsOnesOwnRowsBackAndLetsOthersIn() async throws {
        // Plan section 9: others' things still arrive; yours wait.
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let g = await house.phone("g")
        await house.cloud.setFullStorage(g.member.bytes, true)
        try await house.put("g", .recipe, .random(), "g's gnocchi")
        try await house.put("a", .recipe, .random(), "a's soup")
        await house.refresh(eightPhones, rounds: 3)
        #expect(await g.replica.storageIsFull)
        #expect(await g.replica.status == .active)
        #expect(await house.texts("g", .recipe) == ["a's soup", "g's gnocchi"])
        #expect(await house.texts("a", .recipe) == ["a's soup"])
        await house.cloud.setFullStorage(g.member.bytes, false)
        await house.refresh(eightPhones, rounds: 3)
        #expect(await g.replica.storageIsFull == false)
        await expectSame(house, eightPhones)
        #expect(await house.texts("a", .recipe) == ["a's soup", "g's gnocchi"])
    }
}
