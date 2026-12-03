import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Plan section 2, "Echoes": a reading may make a phone write. Such writes always end, the ones of
/// which one copy is enough are dropped when another phone did it first, and the ones that belong on
/// every shelf are never dropped because another phone has them.
@Suite struct HouseholdEchoTests {
    /// How many rounds of everyone refreshing an event may take to go quiet.
    static let roundsAllowed = 6

    /// Expects the household to go quiet and then stay quiet: three more rounds write nothing.
    private func expectSettles(_ house: SimHouse, _ labels: [String], after what: String,
                               sourceLocation: SourceLocation = #_sourceLocation) async {
        let rounds = await house.settle(labels, limit: Self.roundsAllowed)
        #expect(rounds != nil, "after \(what), phones were still writing after \(Self.roundsAllowed) rounds", sourceLocation: sourceLocation)
        let before = await house.totalWrites()
        await house.refresh(labels, rounds: 3)
        let after = await house.totalWrites()
        #expect(after == before, "after \(what), \(after - before) more writes once everything had settled", sourceLocation: sourceLocation)
        for label in labels {
            let outbox = await house.outbox(label)
            #expect(outbox.isEmpty, "after \(what), \(label) still wants to write \(outbox.items.count) rows", sourceLocation: sourceLocation)
        }
    }

    @Test func anEditAJoinALeaveAndAKeyChangeEachSettleWithEightPhonesOpen() async throws {
        let seven = ["a", "b", "c", "d", "e", "f", "g"]
        let house = SimHouse()
        try await house.foundHousehold(seven)
        await expectSettles(house, seven, after: "founding")

        // An edit of each kind.
        let line = HouseholdItemID.random()
        try await house.put("b", .recipe, .random(), "b's bread")
        try await house.putJoint("c", .grocery, line, "leeks")
        await expectSettles(house, seven, after: "an edit")
        await house.advance(60)
        try await house.putJoint("d", .grocery, line, "leeks, three")
        try await house.clear("e", .grocery, [line])
        await expectSettles(house, seven, after: "an edit of someone else's line")

        // A join: the eighth person.
        try await house.join("h", host: "c")
        await expectSettles(house, eightPhones, after: "a join")
        await expectSame(house, eightPhones)

        // A leave, which takes more than one wave: the statement, then a key and its wraps, then
        // repeats and kept rows.
        try await house.put("f", .recipe, .random(), "f's flan")
        await house.refresh(eightPhones)
        try await house.leave("f")
        let afterLeave = eightPhones.filter { $0 != "f" }
        await expectSettles(house, afterLeave, after: "a leave and its key change")
        await expectSame(house, afterLeave)
        #expect(await house.members("a").count == 7)

        // A taking out, the same way.
        try await house.phone("a").session.takeOut(await house.phone("g").member, now: await house.now)
        let afterTakeOut = afterLeave.filter { $0 != "g" }
        await house.refresh(["a", "b", "g"])
        await expectSettles(house, afterTakeOut, after: "a taking out and its key change")
        await expectSame(house, afterTakeOut)
        var writing = Set<HouseholdKeyID>()
        for label in afterTakeOut {
            if let key = await house.phone(label).replica.writeKey { writing.insert(key.certificate.id) }
        }
        #expect(writing.count == 1)
    }

    @Test func takingInTheSameRowsTwiceWritesNothingTheSecondTime() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        try await house.put("b", .recipe, .random(), "b's bread")
        try await house.putJoint("c", .grocery, .random(), "leeks")
        let pet = HouseholdItemID.random()
        let day = UInt32((await house.now).timeIntervalSince1970 / 86_400)
        for label in eightPhones { try await house.setDayFlag(label, pet, day: day, flag: false) }
        await house.refresh(eightPhones, rounds: 2)
        try await house.setDayFlag("d", pet, day: day, flag: true)
        try await house.leave("c")
        let others = eightPhones.filter { $0 != "c" }
        // Each phone takes the news in once and answers it.
        await house.refresh(others, rounds: 2)

        // Then every shelf is delivered to it whole, again, twice over.
        await house.cloud.setDeliversTwice(true)
        for label in others {
            let h = await house.phone(label)
            try await h.session.edit { $0.needsEverything = true }
        }
        _ = await house.settle(others)
        for label in others {
            try await house.phone(label).session.edit { $0.needsEverything = true }
            let writes = await house.totalWrites()
            let report = await house.phone(label).session.refresh(now: await house.now)
            #expect(report.recordsSaved == 0, "\(label) wrote \(report.recordsSaved) records on reading the same rows again")
            #expect(await house.totalWrites() == writes)
            #expect(await house.outbox(label).isEmpty)
        }
        await expectSame(house, others)
    }

    @Test func aKeptRowIsWrittenOnceWhenAnotherPhoneDidItFirst() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let c = await house.phone("c")
        var names: [String] = []
        for index in 0 ..< 6 {
            let item = HouseholdItemID.random()
            try await house.put("c", .recipe, item, "c's recipe \(index)")
            names.append(await house.name(.recipe, item, by: c.member, asSeenBy: "a"))
        }
        await house.refresh(eightPhones, rounds: 2)
        try await house.leave("c")
        let others = eightPhones.filter { $0 != "c" }
        // Everyone learns of the leave but holds their answers back.
        await house.refresh(others, rounds: 2, sending: .editsOnly)
        await house.cloud.deleteShelf(c.member.bytes)
        await house.refresh(others, sending: .editsOnly)
        for name in names {
            #expect(await house.cloud.shelvesHolding(name).isEmpty, "a kept row went up with the edits")
        }
        // Then they all send. Each kept row ends on exactly its keeper's shelf.
        _ = await house.settle(others)
        let a = await house.phone("a").replica
        for name in names {
            let keeper = try #require(a.keeper(of: name))
            #expect(await house.cloud.shelvesHolding(name) == [keeper.bytes])
        }
        // A phone that held back and now sees the keeper's copy has nothing to send for it.
        for label in others {
            let leftover = await house.outbox(label).items.filter { names.contains($0.name) }
            #expect(leftover.isEmpty, "\(label) still wants to keep a row its keeper already holds")
        }
    }

    @Test func aWrapIsDroppedWhenAnotherPhoneAlreadyWrappedThatKeyForThatPhone() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        try await house.leave("c")
        let others = eightPhones.filter { $0 != "c" }
        // a answers at once: a new key, wrapped for everyone. The rest hold back.
        await house.refresh(["a"])
        let newKey = try #require(await house.phone("a").replica.writeKey)
        let rest = others.filter { $0 != "a" }
        await house.refresh(rest, rounds: 2, sending: .editsOnly)
        for label in rest {
            // With no edit of its own waiting, a phone that holds back makes no key and no wrap.
            let replica = await house.phone(label).replica
            #expect(replica.ring.keys[newKey.certificate.id] != nil, "\(label) did not open a's wrap")
            #expect(replica.writeKey?.certificate.id == newKey.certificate.id)
            let pending = await house.outbox(label).items.filter { $0.row.header.kind.known == .keyWrap }
            #expect(pending.isEmpty, "\(label) wants to wrap a key a already wrapped: \(pending.count) wraps")
        }
        _ = await house.settle(others)
        // After settling: one key made, and for every phone at least one wrap of it on a shelf, and
        // nobody but its maker wrapped it.
        var wrapsByRecipient: [Data: Int] = [:]
        var wrappers = Set<HouseholdMemberID>()
        for label in others {
            let owner = await house.phone(label).member
            for row in await house.rows(onShelfOf: owner, reader: "a").values where row.header.kind.known == .keyWrap {
                guard let wrap = try? HouseholdKeyWrap.decode(row.body), wrap.certificate.id == newKey.certificate.id else { continue }
                wrapsByRecipient[wrap.recipient, default: 0] += 1
                if let author = row.author, wrap.recipient != newKey.certificate.maker { wrappers.insert(author) }
            }
        }
        for label in rest {
            let device = await house.phone(label).identity.keys.signing
            #expect(wrapsByRecipient[device] == 1, "\(label) has \(wrapsByRecipient[device] ?? 0) wraps of the new key")
        }
        // (Somebody may have wrapped it for its maker too, whose own copy is on no shelf: one wrap.)
        let maker = await house.phone("a")
        #expect(wrappers == [maker.member], "phones that held back wrapped a key its maker had already wrapped")
        #expect(wrapsByRecipient[maker.identity.keys.signing, default: 0] <= 1)
        for label in others {
            #expect(await house.phone(label).replica.writeKey?.certificate.id == newKey.certificate.id)
        }
    }

    @Test func aPhoneWhoseOwnEditIsWaitingMakesAKeyAtOnceEvenWhenHoldingBack() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let before = try #require(await house.phone("b").replica.writeKey)
        try await house.leave("c")
        // b has an edit waiting; d has none. Both refresh holding echoes back.
        let item = HouseholdItemID.random()
        try await house.put("b", .recipe, item, "b's bread, written as c left")
        await house.refresh(["b", "d"], sending: .editsOnly)
        let b = await house.phone("b")
        let name = await house.name(.recipe, item, by: b.member, asSeenBy: "a")
        let record = try #require(await house.cloud.record(named: name, on: b.member.bytes), "b's edit waited for somebody else's key")
        #expect(HouseholdSealer.keyID(ofPayload: record.payload) != before.certificate.id, "b sealed under the key the leaver holds")
        // The others can read it once everything has gone round.
        let others = eightPhones.filter { $0 != "c" }
        _ = await house.settle(others)
        await expectSame(house, others)
        #expect(await house.text("h", .recipe, item, by: b.member) == "b's bread, written as c left")
    }

    @Test func everyPhonesOwnShelfHoldsEveryRosterStatementThatCounts() async throws {
        let seven = ["a", "b", "c", "d", "e", "f", "g"]
        let house = SimHouse()
        try await house.foundHousehold(seven)
        try await house.join("h", host: "d")
        await house.refresh(eightPhones, rounds: 3)
        try await house.leave("c")
        let others = eightPhones.filter { $0 != "c" }
        // Some phones hold back at first: seeing a statement on other shelves must not excuse them.
        await house.refresh(["a", "b"])
        await house.refresh(["d", "e", "f", "g", "h"], rounds: 2, sending: .editsOnly)
        _ = await house.settle(others)
        try await house.phone("e").session.takeOut(await house.phone("g").member, now: await house.now)
        await house.refresh(["e", "a", "g"])
        let remaining = others.filter { $0 != "g" }
        _ = await house.settle(remaining)

        for label in remaining {
            let phone = await house.phone(label)
            let replica = await phone.replica
            let onShelf = await house.cloud.recordNames(on: phone.member.bytes)
            var counting = 0
            for (name, row) in replica.rows where row.header.kind.known == .roster && replica.roster.view.validStatements.contains(row.header.item) {
                counting += 1
                #expect(onShelf.contains(name), "\(label)'s shelf lacks a roster statement that counts")
            }
            // Founding, seven addings, a leaving, a taking out, at the least.
            #expect(counting >= 10, "\(label) holds only \(counting) statements")
        }
        // So with every other shelf gone, one shelf alone still tells a newcomer who is in.
        await expectSame(house, remaining)
        #expect(await house.members("h").count == 6)
    }
}
