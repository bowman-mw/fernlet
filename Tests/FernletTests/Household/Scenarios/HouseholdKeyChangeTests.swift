import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Plan section 4, "The key": any phone that learns of a leave makes a key, two made at once need no
/// coordinator, old keys still read, and a key reaches a phone whose maker has vanished.
@Suite struct HouseholdKeyChangeTests {
    static let afterCLeft = ["a", "b", "d", "e", "f", "g", "h"]

    @Test func twoKeyChangesAtOnceConvergeOnOneWriteKey() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        try await house.put("c", .recipe, .random(), "c's curry")
        await house.refresh(eightPhones, rounds: 2)
        let a = await house.phone("a")
        let b = await house.phone("b")
        let firstKey = try #require(await a.replica.writeKey)
        try await house.leave("c")

        // a learns of the leave and makes a key. b learns of it without seeing a's key, and makes one.
        await house.refresh(["a"])
        await house.cloud.setBlocked("b", from: [a.member.bytes])
        await house.cloud.setBlocked("a", from: [b.member.bytes])
        await house.refresh(["b"])
        let keyA = try #require(await a.replica.writeKey)
        let keyB = try #require(await b.replica.writeKey)
        #expect(keyA.certificate.id != keyB.certificate.id)
        #expect(keyA.certificate.id != firstKey.certificate.id && keyB.certificate.id != firstKey.certificate.id)
        #expect(keyA.certificate.number == firstKey.certificate.number + 1)
        #expect(keyB.certificate.number == firstKey.certificate.number + 1)

        // Each writes a row under its own new key before they meet.
        let fromA = HouseholdItemID.random()
        let fromB = HouseholdItemID.random()
        try await house.put("a", .recipe, fromA, "sealed under a's key")
        try await house.put("b", .recipe, fromB, "sealed under b's key")
        await house.refresh(["a", "b"])
        let nameA = await house.name(.recipe, fromA, by: a.member, asSeenBy: "a")
        let nameB = await house.name(.recipe, fromB, by: b.member, asSeenBy: "a")
        let recordA = try #require(await house.cloud.record(named: nameA, on: a.member.bytes))
        let recordB = try #require(await house.cloud.record(named: nameB, on: b.member.bytes))
        #expect(HouseholdSealer.keyID(ofPayload: recordA.payload) == keyA.certificate.id)
        #expect(HouseholdSealer.keyID(ofPayload: recordB.payload) == keyB.certificate.id)

        await house.cloud.setBlocked("b", from: [])
        await house.cloud.setBlocked("a", from: [])
        await house.refresh(Self.afterCLeft, rounds: 4)

        // One write key everywhere: the higher number, then the larger id.
        let winner = keyA.certificate.isNewer(than: keyB.certificate) ? keyA : keyB
        #expect(winner.certificate.id == max(keyA.certificate.id, keyB.certificate.id))
        for label in Self.afterCLeft {
            let replica = await house.phone(label).replica
            #expect(replica.writeKey?.certificate.id == winner.certificate.id, "\(label) writes under another key")
            #expect(replica.ring.keys[keyA.certificate.id] != nil, "\(label) cannot read rows under a's key")
            #expect(replica.ring.keys[keyB.certificate.id] != nil, "\(label) cannot read rows under b's key")
            #expect(replica.ring.keys[firstKey.certificate.id] != nil, "\(label) dropped the first key")
            #expect(await house.texts(label, .recipe) == ["c's curry", "sealed under a's key", "sealed under b's key"])
        }
        await expectSame(house, Self.afterCLeft)
        // The rows sealed under the losing key are still on their shelves as they were.
        #expect(await house.cloud.record(named: nameA, on: a.member.bytes)?.payload == recordA.payload)
        #expect(await house.cloud.record(named: nameB, on: b.member.bytes)?.payload == recordB.payload)
    }

    @Test func everyPhoneMakingAKeyAtOnceStillConverges() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        try await house.leave("c")
        // Nobody can see anybody else's shelf, only the leaver's, while each learns of the leave.
        var members: [String: Data] = [:]
        for label in Self.afterCLeft { members[label] = await house.phone(label).member.bytes }
        for label in Self.afterCLeft {
            await house.cloud.setBlocked(label, from: Set(members.filter { $0.key != label }.values))
        }
        await house.refresh(Self.afterCLeft)
        var made = Set<HouseholdKeyID>()
        for label in Self.afterCLeft {
            if let key = await house.phone(label).replica.writeKey { made.insert(key.certificate.id) }
            try await house.put(label, .recipe, .random(), "from \(label)")
        }
        #expect(made.count == 7)
        await house.refresh(Self.afterCLeft)
        for label in Self.afterCLeft { await house.cloud.setBlocked(label, from: []) }
        await house.refresh(Self.afterCLeft, rounds: 4)
        var writing = Set<HouseholdKeyID>()
        for label in Self.afterCLeft {
            if let key = await house.phone(label).replica.writeKey { writing.insert(key.certificate.id) }
            #expect(await house.texts(label, .recipe).count == 7, "\(label) cannot read every row")
        }
        #expect(writing.count == 1)
        #expect(writing.first == made.max(), "the write key is not the largest id among keys of one number")
        await expectSame(house, Self.afterCLeft)
    }

    /// The phone that made the newest key writes it, and then is never seen again, with or without
    /// its shelf, before a newly added phone gets a wrap. Another phone holding the key wraps it.
    @Test(arguments: [true, false])
    func aKeyReachesANewcomerAfterItsMakerVanished(makersShelfIsDeleted: Bool) async throws {
        // Seven people, so that d, which still counts the leaver, has a seat for the newcomer.
        let seven = ["a", "b", "c", "d", "e", "f", "g"]
        let house = SimHouse()
        try await house.foundHousehold(seven)
        try await house.put("c", .recipe, .random(), "c's curry")
        try await house.put("e", .recipe, .random(), "e's eggs")
        await house.refresh(seven, rounds: 2)
        let a = await house.phone("a")
        let b = await house.phone("b")
        let firstKey = try #require(await a.replica.writeKey)
        try await house.leave("c")

        // a makes the new key and wraps it; b picks it up. d has not opened Fernlet since before.
        await house.refresh(["a", "b"])
        let newKey = try #require(await a.replica.writeKey)
        #expect(newKey.certificate.id != firstKey.certificate.id)
        #expect(newKey.certificate.maker == a.identity.keys.signing)
        #expect(await b.replica.ring.keys[newKey.certificate.id] != nil)

        // d, which has never heard of the new key, adds a newcomer. Then a vanishes.
        let n = try await house.join("n", host: "d")
        #expect(await n.replica.ring.keys[newKey.certificate.id] == nil)
        if makersShelfIsDeleted { await house.cloud.deleteShelf(a.member.bytes) }
        try await house.put("b", .recipe, .random(), "b's bread, under the new key")

        let stillHere = ["b", "d", "e", "f", "g", "n"]
        await house.refresh(["b", "d", "b", "n"])
        await house.refresh(stillHere, rounds: 4)

        let newcomer = await n.replica
        #expect(newcomer.ring.keys[newKey.certificate.id] != nil, "the newcomer never got the key a made")
        #expect(newcomer.waitingCount == 0, "the newcomer still has records it cannot open")
        // No wrap of that key for the newcomer was ever made by a.
        let wrapsForNewcomer = newcomer.rows.values.compactMap { row -> HouseholdMemberID? in
            guard row.header.kind.known == .keyWrap, let wrap = try? HouseholdKeyWrap.decode(row.body),
                  wrap.recipient == n.identity.keys.signing, wrap.certificate.id == newKey.certificate.id else { return nil }
            return row.author
        }
        #expect(!wrapsForNewcomer.isEmpty)
        #expect(!wrapsForNewcomer.contains(a.member))
        #expect(await house.texts("n", .recipe) == ["b's bread, under the new key", "c's curry", "e's eggs"])
        await expectSame(house, stillHere)
        // Whatever key the household writes under now, everyone still here holds it.
        var writing = Set<HouseholdKeyID>()
        for label in stillHere {
            if let key = await house.phone(label).replica.writeKey { writing.insert(key.certificate.id) }
        }
        #expect(writing.count == 1)
        try await house.put("n", .recipe, .random(), "n's noodles")
        await house.refresh(stillHere, rounds: 3)
        #expect(await house.texts("g", .recipe).contains("n's noodles"))
    }

    @Test func anEditMadeOfflineBeforeAKeyChangeGoesUpUnderTheNewKey() async throws {
        // Plan section 2: rows are signed when edited and sealed when uploaded.
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let g = await house.phone("g")
        let oldKey = try #require(await g.replica.writeKey)
        await house.cloud.setOffline("g", true)
        let item = HouseholdItemID.random()
        try await house.put("g", .recipe, item, "written before the leave")
        await house.refresh(["g"])
        try await house.leave("c")
        await house.refresh(["a", "b", "d", "e", "f", "h"], rounds: 2)
        await house.cloud.setOffline("g", false)
        await house.refresh(Self.afterCLeft, rounds: 3)

        let name = await house.name(.recipe, item, by: g.member, asSeenBy: "a")
        let record = try #require(await house.cloud.record(named: name, on: g.member.bytes))
        #expect(HouseholdSealer.keyID(ofPayload: record.payload) != oldKey.certificate.id)
        #expect(await house.texts("a", .recipe) == ["written before the leave"])
    }
}
