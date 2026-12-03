import FernletCrypto
import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Plan sections 4 and 10: what somebody who can write to a shelf, or who holds a key they should no
/// longer use, cannot do. Every attack is a record built with the module's own pieces, sealed with a
/// key the attacker would hold, and put on a shelf through the carrier.
@Suite struct HouseholdTamperingTests {
    /// What the tests need to know about a settled household of eight.
    struct Scene {
        let house: SimHouse
        let household: HouseholdID
        let key: HouseholdKey
        let b: SimPhone
        let c: SimPhone
        let h: SimPhone
        let bread: HouseholdItemID
        let buns: HouseholdItemID
        let leeks: HouseholdItemID
        let before: HouseSnapshot
    }

    private func scene() async throws -> Scene {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let bread = HouseholdItemID.random()
        let buns = HouseholdItemID.random()
        let leeks = HouseholdItemID.random()
        try await house.put("b", .recipe, bread, "b's bread")
        try await house.put("b", .recipe, buns, "b's buns")
        try await house.put("c", .recipe, .random(), "c's curry")
        try await house.putJoint("a", .grocery, leeks, "leeks")
        await house.refresh(eightPhones, rounds: 3)
        let replica = await house.phone("a").replica
        let key = try #require(replica.writeKey)
        return Scene(house: house, household: replica.household, key: key, b: await house.phone("b"),
                     c: await house.phone("c"), h: await house.phone("h"), bread: bread, buns: buns,
                     leeks: leeks, before: await HouseSnapshot(house, eightPhones))
    }

    /// Expects every phone to show what it showed and to read the roster as it did.
    private func expectUnchanged(_ scene: Scene, sourceLocation: SourceLocation = #_sourceLocation) async {
        let after = await HouseSnapshot(scene.house, eightPhones)
        let differences = after.differences(from: scene.before)
        #expect(differences.isEmpty, "changed: \(differences)", sourceLocation: sourceLocation)
    }

    /// A recipe row saying it is by `author`, signed by `signer`'s phone.
    private func recipeRow(_ scene: Scene, item: HouseholdItemID, author: HouseholdMemberID,
                           signer: TestHouseholdIdentity, text: String, stamp: HouseholdStamp) async throws -> HouseholdAuthoredRow {
        let header = HouseholdRowHeader(household: scene.household, kind: HouseholdRowKind(.recipe), item: item, stamp: stamp)
        return try await signer.sign(HouseholdAuthoredDraft(header: header, author: author, device: signer.keys.signing,
                                                            body: Data(text.utf8)))
    }

    // MARK: - Sealed records

    @Test func aPayloadWithFlippedBytesIsNotTaken() async throws {
        let scene = try await scene()
        let house = scene.house
        let name = await house.name(.recipe, scene.bread, by: scene.b.member, asSeenBy: "a")
        let record = try #require(await house.cloud.record(named: name, on: scene.b.member.bytes))

        // A byte of the sealed row, then a byte of the key id, then a payload cut short.
        var flipped = record.payload
        flipped[flipped.count / 2] ^= 0x01
        await house.plant(payload: flipped, named: name, on: scene.b.member)
        await house.refresh(eightPhones, rounds: 2)
        await expectUnchanged(scene)

        var otherKey = record.payload
        otherKey[3] ^= 0x80
        await house.plant(payload: otherKey, named: name, on: scene.b.member)
        await house.refresh(eightPhones, rounds: 2)
        await expectUnchanged(scene)

        await house.plant(payload: Data(record.payload.prefix(20)), named: name, on: scene.b.member)
        await house.plant(payload: Data(), named: await house.name(.recipe, scene.buns, by: scene.b.member, asSeenBy: "a"),
                          on: scene.b.member)
        await house.refresh(eightPhones, rounds: 2)
        await expectUnchanged(scene)
        #expect(await house.texts("h", .recipe) == ["b's bread", "b's buns", "c's curry"])
    }

    @Test func aRecordMovedToAnotherNameIsNotTaken() async throws {
        let scene = try await scene()
        let house = scene.house
        let breadName = await house.name(.recipe, scene.bread, by: scene.b.member, asSeenBy: "a")
        let bunsName = await house.name(.recipe, scene.buns, by: scene.b.member, asSeenBy: "a")
        let leeksName = await house.name(.grocery, scene.leeks, asSeenBy: "a")
        let bread = try #require(await house.cloud.record(named: breadName, on: scene.b.member.bytes))

        // Under a name nothing has, over another recipe of the same author, and over a grocery line
        // on another shelf.
        let fresh = await house.name(.recipe, .random(), by: scene.b.member, asSeenBy: "a")
        await house.plant(payload: bread.payload, named: fresh, on: scene.b.member)
        await house.plant(payload: bread.payload, named: bunsName, on: scene.b.member)
        await house.plant(payload: bread.payload, named: leeksName, on: scene.h.member)
        await house.refresh(eightPhones, rounds: 3)
        await expectUnchanged(scene)
        for label in eightPhones {
            #expect(await house.phone(label).replica.rows[fresh] == nil, "\(label) took a record under a name it was not sealed for")
        }
    }

    @Test func aRecordMovedToAnotherShelfDoesNotOpen() async throws {
        // A sealed record is bound to the shelf it was written to: copied to another member's
        // shelf by whoever runs the carrier, it is not a row there.
        let scene = try await scene()
        let house = scene.house
        let future = handStamp(await house.now, plus: 30)
        // h writes a grocery line that only h's shelf carries, and nobody has read yet.
        let line = HouseholdItemID.random()
        let header = HouseholdRowHeader(household: scene.household, kind: HouseholdRowKind(.grocery), item: line, stamp: future)
        let row = try HouseholdJointRow(header: header, body: Data("sealed for h's shelf".utf8))
        let name = await house.name(.grocery, line, asSeenBy: "a")
        let sealedForH = try SimSeal.seal(row.bytes, name: name, shelf: scene.h.member, household: scene.household, key: scene.key)
        // The carrier puts it on g's shelf instead.
        let g = await house.phone("g")
        await house.plant(payload: sealedForH, named: name, on: g.member)
        await house.advance(60)
        await house.refresh(eightPhones, rounds: 3)
        await expectUnchanged(scene)
        for label in eightPhones {
            #expect(await house.phone(label).replica.rows[name] == nil, "\(label) opened a record moved from another shelf")
        }
    }

    @Test func anOlderCopyPutBackOverANewerOneDoesNotWin() async throws {
        let scene = try await scene()
        let house = scene.house
        let name = await house.name(.recipe, scene.bread, by: scene.b.member, asSeenBy: "a")
        let old = try #require(await house.cloud.record(named: name, on: scene.b.member.bytes))
        await house.advance(60)
        try await house.put("b", .recipe, scene.bread, "b's bread, improved")
        await house.refresh(eightPhones, rounds: 2)
        // Whoever runs the carrier rolls the record back.
        await house.plant(payload: old.payload, named: name, on: scene.b.member)
        await house.refresh(eightPhones, rounds: 3)
        for label in eightPhones {
            #expect(await house.text(label, .recipe, scene.bread, by: scene.b.member) == "b's bread, improved", "\(label)")
        }
        await expectSame(house, eightPhones)
    }

    // MARK: - Rows by the wrong hand

    @Test func aRowSignedByAKeyThatIsNotItsAuthorsIsNotTaken() async throws {
        let scene = try await scene()
        let house = scene.house
        let later = handStamp(await house.now, plus: 120)
        // h, a member in good standing with every key, writes "b's" recipes with h's own phone.
        let overBread = try await recipeRow(scene, item: scene.bread, author: scene.b.member, signer: scene.h.identity,
                                            text: "h's idea of b's bread", stamp: later)
        let unwritten = HouseholdItemID.random()
        let invented = try await recipeRow(scene, item: unwritten, author: scene.b.member, signer: scene.h.identity,
                                           text: "a recipe b never wrote", stamp: later)
        // And a stranger with a leaked key does the same.
        let stranger = TestHouseholdIdentity()
        let byStranger = try await recipeRow(scene, item: scene.buns, author: scene.b.member, signer: stranger,
                                             text: "a stranger's idea of b's buns", stamp: later)
        let namer = await house.phone("a").replica.namer
        for row in [overBread, invented, byStranger] {
            try await house.plant(row.bytes, named: namer.name(for: .authored(row)), on: scene.h.member,
                                  key: scene.key, household: scene.household)
        }
        await house.advance(300)
        await house.refresh(eightPhones, rounds: 3)
        await expectUnchanged(scene)
        for label in eightPhones {
            #expect(await house.text(label, .recipe, unwritten, by: scene.b.member) == nil)
        }
        // None of it is passed on: no other shelf carries the forged rows.
        for row in [overBread, invented, byStranger] {
            let name = namer.name(for: .authored(row))
            for label in eightPhones where label != "h" {
                let bytes = await house.openRecord(named: name, on: await house.phone(label).member, reader: "a")
                #expect(bytes != row.bytes, "\(label)'s shelf carries a forged row")
            }
        }
        // When b really writes that recipe, it is b's that shows.
        try await house.put("b", .recipe, unwritten, "the recipe b did write")
        await house.refresh(eightPhones, rounds: 3)
        for label in eightPhones {
            #expect(await house.text(label, .recipe, unwritten, by: scene.b.member) == "the recipe b did write", "\(label)")
        }
    }

    @Test func anAuthoredRowWhoseBytesWereAlteredIsNotTaken() async throws {
        let scene = try await scene()
        let house = scene.house
        let name = await house.name(.recipe, scene.bread, by: scene.b.member, asSeenBy: "a")
        let real = try #require(await house.phone("a").replica.rows[name])
        // One letter of the body, and then the stamp, changed by a member who holds the key.
        var body = real.bytes
        let marker = try #require(body.range(of: Data("bread".utf8)))
        body[marker.lowerBound] = UInt8(ascii: "d")
        #expect(throws: HouseholdDecodingError.self) { try HouseholdLastingRow.decode(body) }
        try await house.plant(body, named: name, on: scene.h.member, key: scene.key, household: scene.household)
        try await house.plant(body, named: name, on: scene.b.member, key: scene.key, household: scene.household)
        await house.refresh(eightPhones, rounds: 3)
        await expectUnchanged(scene)
        #expect(await house.text("g", .recipe, scene.bread, by: scene.b.member) == "b's bread")
    }

    // MARK: - Someone who has left

    // What someone who has gone writes to their own shelf afterwards changes nothing the household
    // holds: at the shelf's last reading a phone takes nothing under a name it already holds,
    // whatever stamp the row carries (a stamp is the writer's claim). Something under a new name is
    // taken and kept like any row: a leaver's last line, read together with the leaving, is not lost,
    // and an old key can add but never change.
    @Test func whatALeaverWritesAfterwardsChangesNoLineAnyoneHolds() async throws {
        let scene = try await scene()
        let house = scene.house
        let others = eightPhones.filter { $0 != "c" }
        try await house.leave("c")
        // Before anyone has read the leaving, the leaver's shelf also gets rows stamped after it:
        // an edit of a line everyone holds, a new line, and a removal.
        let after = handStamp(await house.now, plus: 3_600)
        let fresh = HouseholdItemID.random()
        let edits: [(HouseholdItemID, String, HouseholdRowState)] = [
            (scene.leeks, "the leaver's leeks", .live), (fresh, "a line from after leaving", .live),
        ]
        for (item, text, state) in edits {
            let header = HouseholdRowHeader(household: scene.household, kind: HouseholdRowKind(.grocery), item: item,
                                            stamp: after, state: state)
            let row = try HouseholdJointRow(header: header, body: Data(text.utf8))
            try await house.plant(row.bytes, named: await house.name(.grocery, item, asSeenBy: "a"), on: scene.c.member,
                                  key: scene.key, household: scene.household)
        }
        await house.advance(2 * 3_600)
        await house.refresh(others, rounds: 4)
        var shown: [String: [String]] = [:]
        for label in others {
            #expect(await house.members(label).count == 7)
            shown[label] = await house.texts(label, .grocery)
            #expect(shown[label]?.contains("the leaver's leeks") == false, "\(label) took a leaver's later edit of a line it held")
        }
        #expect(shown.values.allSatisfy { $0.sorted() == ["a line from after leaving", "leeks"] }, "\(shown)")
        let freshName = await house.name(.grocery, fresh, asSeenBy: "a")
        #expect(await house.cloud.shelvesHolding(freshName).contains(scene.c.member.bytes))
        // Later still, the same again: the shelf is not read any more.
        let muchLater = handStamp(await house.now, plus: 60)
        let header = HouseholdRowHeader(household: scene.household, kind: HouseholdRowKind(.grocery), item: scene.leeks,
                                        stamp: muchLater, state: .removed)
        let removal = try HouseholdJointRow(header: header, body: Data())
        try await house.plant(removal.bytes, named: await house.name(.grocery, scene.leeks, asSeenBy: "a"), on: scene.c.member,
                              key: scene.key, household: scene.household)
        await house.advance(600)
        await house.refresh(others, rounds: 3)
        for label in others {
            let lines = await house.texts(label, .grocery)
            #expect(lines.contains("leeks"), "\(label) took a removal written long after the leaving: \(lines)")
        }
    }

    @Test func whatALeaverSignsAfterwardsChangesNoRecipeAnyoneHolds() async throws {
        let scene = try await scene()
        let house = scene.house
        let others = eightPhones.filter { $0 != "c" }
        let curryName = try #require(await house.phone("a").replica.visibleRows(of: .recipe).first { $0.row.author == scene.c.member }?.name)
        let curryItem = try #require(await house.phone("a").replica.rows[curryName]?.header.item)
        try await house.leave("c")
        let after = handStamp(await house.now, plus: 3_600)
        let fresh = HouseholdItemID.random()
        let edited = try await recipeRow(scene, item: curryItem, author: scene.c.member, signer: scene.c.identity,
                                         text: "c's curry, changed after leaving", stamp: after)
        let added = try await recipeRow(scene, item: fresh, author: scene.c.member, signer: scene.c.identity,
                                        text: "a recipe from after leaving", stamp: after)
        let namer = await house.phone("a").replica.namer
        for row in [edited, added] {
            try await house.plant(row.bytes, named: namer.name(for: .authored(row)), on: scene.c.member,
                                  key: scene.key, household: scene.household)
        }
        await house.advance(2 * 3_600)
        await house.refresh(others, rounds: 4)
        await expectSame(house, others)
        var shown: [String: [String]] = [:]
        for label in others {
            shown[label] = await house.texts(label, .recipe)
            #expect(shown[label]?.contains("c's curry") == true, "\(label) let a leaver change a recipe after leaving")
        }
        #expect(shown.values.allSatisfy { $0.sorted() == ["a recipe from after leaving", "b's bread", "b's buns", "c's curry"] }, "\(shown)")
        // The new recipe is kept like any row of someone who has gone, after the longer wait of a
        // copy nobody held before the leaving (28 days on no shelf): a keeper carries it.
        await house.advance(days: 30)
        await house.refresh(others, rounds: 3)
        #expect(await house.cloud.shelvesHolding(namer.name(for: .authored(added))).count >= 2)
        await expectSame(house, others)
    }

    @Test func aPersonsPresentPhoneBeatsTheirFormerPhoneWhateverTheStamps() async throws {
        // b's first phone is taken out and b comes back on another. A row the old phone signs,
        // dated later, loses to the present phone's row under the same name, in either order.
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let b = await house.phone("b")
        try await house.phone("a").session.takeOut(b.member, now: await house.now)
        await house.refresh(["a", "c"], rounds: 3)
        await house.advance(days: 1)
        try await house.join("b2", host: "a", as: b.member)
        await house.refresh(["a", "c", "b2"], rounds: 3)
        let b2 = await house.phone("b2")
        let replica = await house.phone("c").replica
        let item = HouseholdItemID.random()
        func row(_ phone: SimPhone, _ text: String, plus seconds: TimeInterval) async throws -> HouseholdLastingRow {
            let header = HouseholdRowHeader(household: replica.household, kind: HouseholdRowKind(.recipe), item: item,
                                            stamp: handStamp(await house.now, plus: seconds))
            return .authored(try await phone.identity.sign(HouseholdAuthoredDraft(
                header: header, author: b.member, device: phone.identity.keys.signing, body: Data(text.utf8))))
        }
        let forged = try await row(b, "not bread", plus: -60)
        let real = try await row(b2, "bread", plus: -3_600)
        let name = replica.namer.name(for: real)
        #expect(replica.namer.name(for: forged) == name)

        var forgedFirst = replica
        #expect(forgedFirst.take(handedOver: [forged.bytes], now: await house.now) == 1)
        #expect(forgedFirst.take(handedOver: [real.bytes], now: await house.now) == 1)
        #expect(forgedFirst.rows[name] == real)

        var realFirst = replica
        #expect(realFirst.take(handedOver: [real.bytes], now: await house.now) == 1)
        #expect(realFirst.take(handedOver: [forged.bytes], now: await house.now) == 0)
        #expect(realFirst.rows[name] == real)
    }

    @Test func aLeaverCannotRewriteTheirOwnRowAtTheLastReading() async throws {
        // A row from the shelf of someone who is out never replaces one already held, whatever
        // stamp it carries: at the last reading only what is new comes in.
        let scene = try await scene()
        let house = scene.house
        let others = eightPhones.filter { $0 != "c" }
        let curryName = try #require(await house.phone("a").replica.visibleRows(of: .recipe).first { $0.row.author == scene.c.member }?.name)
        let curry = try #require(await house.phone("a").replica.rows[curryName])
        // The leaver signs, after leaving, an edit dated a second after the original and well before the leaving.
        await house.advance(3_600)
        try await house.leave("c")
        let backdated = HouseholdStamp(milliseconds: curry.header.stamp.milliseconds + 1_000, counter: 0, tieBreak: 9)
        let edited = try await recipeRow(scene, item: curry.header.item, author: scene.c.member, signer: scene.c.identity,
                                         text: "c's curry, rewritten on the way out", stamp: backdated)
        try await house.plant(edited.bytes, named: curryName, on: scene.c.member, key: scene.key, household: scene.household)
        await house.refresh(others, rounds: 4)
        var shown: [String: [String]] = [:]
        for label in others { shown[label] = await house.texts(label, .recipe) }
        #expect(shown.values.allSatisfy { $0 == ["b's bread", "b's buns", "c's curry"] }, "\(shown)")
    }

    // MARK: - The roster

    /// A `takenOut` of b's phone signed by `signer` at `stamp`, as a statement row.
    private func takeOutOfB(_ scene: Scene, signer: SimPhone, author: HouseholdMemberID, stamp: HouseholdStamp) async throws -> HouseholdAuthoredRow {
        let roster = await scene.house.phone("a").replica.roster
        let membership = try #require(roster.view.memberships.first { $0.member == scene.b.member })
        let body = HouseholdStatementBody.ending(takenOut: true, target: membership.addID,
                                                 honored: roster.honoredStatements(signedBy: membership.keys.signing))
        let draft = try HouseholdStatement.draft(body: body, household: scene.household, author: author,
                                                 device: signer.identity.keys.signing, stamp: stamp)
        return try await signer.identity.sign(draft)
    }

    /// An `added` for a stranger's phone, hosted and signed by `signer` at `stamp`, with the stranger's consent.
    private func addOfAStranger(_ scene: Scene, signer: SimPhone, stamp: HouseholdStamp) async throws -> (HouseholdAuthoredRow, HouseholdMemberID) {
        let stranger = TestHouseholdIdentity()
        let member = HouseholdMemberID(firstPhone: stranger.keys.signing)
        let request = HouseholdAddRequest(household: scene.household, host: signer.identity.keys.signing, member: member,
                                          keys: stranger.keys, access: nil, stamp: stamp, after: [])
        let consent = try await stranger.consent(to: request)
        let draft = try HouseholdStatement.draft(body: HouseholdStatementBody.added(request, consent: consent),
                                                 household: scene.household, author: signer.member,
                                                 device: signer.identity.keys.signing, stamp: stamp)
        return (try await signer.identity.sign(draft), member)
    }

    @Test func aRosterStatementSignedAfterItsSignerLeftDoesNotCount() async throws {
        let scene = try await scene()
        let house = scene.house
        let others = eightPhones.filter { $0 != "c" }
        let beforeLeaving = handStamp(await house.now, plus: -600)
        await house.advance(60)
        try await house.leave("c")
        // After leaving, c signs a take-out of b and the adding of a stranger, both dated before the
        // leaving, and puts them where they will be read: c's own shelf, and a current member's too.
        let takeOut = try await takeOutOfB(scene, signer: scene.c, author: scene.c.member, stamp: beforeLeaving)
        let (add, stranger) = try await addOfAStranger(scene, signer: scene.c, stamp: beforeLeaving)
        let namer = await house.phone("a").replica.namer
        for row in [takeOut, add] {
            #expect(HouseholdStatement(row: row) != nil, "the statement itself is well formed")
            for shelf in [scene.c.member, scene.h.member] {
                try await house.plant(row.bytes, named: namer.name(for: .authored(row)), on: shelf,
                                      key: scene.key, household: scene.household)
            }
        }
        await house.refresh(others, rounds: 4)
        await expectSame(house, others)
        for label in others {
            let view = await house.phone(label).replica.roster.view
            #expect(view.currentMembers.count == 7, "\(label) counts \(view.currentMembers.count)")
            #expect(view.isCurrent(scene.b.member), "\(label): a leaver took b out")
            #expect(!view.isCurrent(stranger), "\(label): a leaver added a stranger")
            #expect(!view.validStatements.contains(takeOut.header.item))
            #expect(!view.validStatements.contains(add.header.item))
        }
        #expect(await scene.b.replica.status == .active)
    }

    @Test func aSecondLeavingByTheLeaverCannotHonourWhatTheySignedAfterwards() async throws {
        // The leaver's first `left` lists what stays honoured. Later the leaver signs a take-out of b
        // (dated earlier) and a second `left` that lists it, hoping a phone that has not yet read
        // their shelf for the last time will count both. It must not: once the others have seen the
        // leaving, a second one by the leaver changes nothing.
        let scene = try await scene()
        let house = scene.house
        let beforeLeaving = handStamp(await house.now, plus: -600)
        let earlierToo = handStamp(await house.now, plus: -300)
        await house.advance(60)
        // h is not looking while c leaves and everyone else moves on.
        await house.cloud.setOffline("h", true)
        try await house.leave("c")
        let moved = ["a", "b", "d", "e", "f", "g"]
        await house.refresh(moved, rounds: 3)
        #expect(await house.members("a").count == 7)

        let takeOut = try await takeOutOfB(scene, signer: scene.c, author: scene.c.member, stamp: beforeLeaving)
        let roster = await scene.c.replica.roster
        let own = try #require(roster.view.memberships.first { $0.keys.signing == scene.c.identity.keys.signing })
        let honored = roster.statements.values.filter { $0.signer == scene.c.identity.keys.signing }.map(\.id) + [takeOut.header.item]
        let secondLeft = try await scene.c.identity.sign(HouseholdStatement.draft(
            body: HouseholdStatementBody.ending(takenOut: false, target: own.addID, honored: honored),
            household: scene.household, author: scene.c.member, device: scene.c.identity.keys.signing, stamp: earlierToo))
        let namer = await house.phone("a").replica.namer
        for row in [takeOut, secondLeft] {
            try await house.plant(row.bytes, named: namer.name(for: .authored(row)), on: scene.c.member,
                                  key: scene.key, household: scene.household)
        }
        // h comes back and reads the leaver's shelf for the first and last time; then everyone talks.
        await house.cloud.setOffline("h", false)
        await house.refresh(["h"] + moved, rounds: 4)
        var stillIn: [String: Bool] = [:]
        for label in moved + ["h"] {
            stillIn[label] = await house.phone(label).replica.roster.view.isCurrent(scene.b.member)
        }
        #expect(stillIn.values.allSatisfy { $0 }, "a leaver took b out after leaving: \(stillIn)")
        #expect(await scene.b.replica.status == .active)
    }

    @Test func aTakingOutByAPhoneThatWasAlreadyTakenOutDoesNotCount() async throws {
        // a takes h out and the others countersign. Only then does h's take-out of b turn up, dated
        // as if h had signed it at the same moment. It is too late to pass for a mutual take-out.
        let scene = try await scene()
        let house = scene.house
        let sameMoment = handStamp(await house.now, plus: 1)
        try await house.phone("a").session.takeOut(scene.h.member, now: await house.now)
        let remaining = eightPhones.filter { $0 != "h" }
        await house.refresh(remaining, rounds: 3)
        #expect(await house.members("a").count == 7)
        let membership = try #require(await house.phone("a").replica.roster.view.memberships.first { $0.member == scene.h.member })
        #expect(membership.endedBy.count >= 2, "nobody countersigned the taking out")

        let takeOut = try await takeOutOfB(scene, signer: scene.h, author: scene.h.member, stamp: sameMoment)
        let namer = await house.phone("a").replica.namer
        for shelf in [scene.h.member, scene.c.member] {
            try await house.plant(takeOut.bytes, named: namer.name(for: .authored(takeOut)), on: shelf,
                                  key: scene.key, household: scene.household)
        }
        await house.advance(60)
        await house.refresh(remaining, rounds: 4)
        await expectSame(house, remaining)
        for label in remaining {
            let view = await house.phone(label).replica.roster.view
            #expect(view.isCurrent(scene.b.member), "\(label): someone already taken out took b out")
            #expect(view.currentMembers.count == 7)
        }
        #expect(await scene.b.replica.status == .active)
    }

    @Test func aRosterStatementByAStrangerDoesNotCount() async throws {
        let scene = try await scene()
        let house = scene.house
        let now = await house.now
        // A stranger who somehow holds the household's key signs as a member id of their own, and
        // as b's member id, and "founds" the household again.
        let stranger = SimPhone(label: "stranger", member: .random(), identity: TestHouseholdIdentity(), session: scene.h.session)
        let takeOutAsSelf = try await takeOutOfB(scene, signer: stranger, author: stranger.member, stamp: handStamp(now, plus: 5))
        let takeOutAsA = try await takeOutOfB(scene, signer: stranger, author: await house.phone("a").member, stamp: handStamp(now, plus: 6))
        let (add, added) = try await addOfAStranger(scene, signer: stranger, stamp: handStamp(now, plus: 7))
        let foundedBody = HouseholdStatementBody.founded(nonce: Data(repeating: 7, count: HouseholdStatementBody.nonceByteCount),
                                                         agreement: stranger.identity.keys.agreement, access: nil)
        let founded = try await stranger.identity.sign(HouseholdStatement.draft(
            body: foundedBody, household: scene.household, author: stranger.member,
            device: stranger.identity.keys.signing, stamp: handStamp(now, plus: 8)))
        let namer = await house.phone("a").replica.namer
        for row in [takeOutAsSelf, takeOutAsA, add, founded] {
            for shelf in [scene.h.member, scene.b.member] {
                try await house.plant(row.bytes, named: namer.name(for: .authored(row)), on: shelf,
                                      key: scene.key, household: scene.household)
            }
        }
        await house.advance(60)
        await house.refresh(eightPhones, rounds: 3)
        await expectUnchanged(scene)
        for label in eightPhones {
            let view = await house.phone(label).replica.roster.view
            #expect(view.currentMembers.count == 8)
            #expect(!view.isCurrent(added) && !view.isCurrent(stranger.member))
        }
    }

    // MARK: - Keys

    @Test func aKeyMadeByALeaverOrAStrangerIsNeverWrittenUnder() async throws {
        // Keys arrive only through wraps written by a phone the roster accepts, and the write key is
        // one a phone that is in made.
        let scene = try await scene()
        let house = scene.house
        let others = eightPhones.filter { $0 != "c" }
        try await house.leave("c")
        await house.refresh(others, rounds: 3)
        let stranger = SimPhone(label: "stranger", member: .random(), identity: TestHouseholdIdentity(), session: scene.h.session)
        var planted: [HouseholdKeyID] = []
        for (maker, number) in [(scene.c, UInt32(50)), (stranger, UInt32(60))] {
            let stamp = handStamp(await house.now, plus: 30)
            // The maker claims the roster exactly as everyone still in sees it.
            let ended = await house.phone("a").replica.roster.view.endedDigest
            let draft = HouseholdKeyDraft(number: number, household: scene.household, makerMember: maker.member,
                                          maker: maker.identity.keys.signing, madeAt: stamp, ended: ended)
            let signature = try await maker.identity.sign(draft.transcript, purpose: FernletCryptoPurpose.Signature.householdKeyCertificateV1)
            let key = try draft.signed(with: signature)
            planted.append(key.certificate.id)
            // Wrapped for every phone that is in, in rows the maker signs, on the leaver's shelf and
            // on a current member's.
            for label in others {
                let recipient = await house.phone(label).identity.keys
                let wrap = try HouseholdKeyWrap.make(key, for: recipient)
                let header = HouseholdRowHeader(household: scene.household, kind: HouseholdRowKind(.keyWrap), item: wrap.item,
                                                stamp: handStamp(await house.now, plus: 31))
                let row = try await maker.identity.sign(HouseholdAuthoredDraft(header: header, author: maker.member,
                                                                               device: maker.identity.keys.signing, body: wrap.body))
                let name = await house.phone("a").replica.namer.name(for: .authored(row))
                for shelf in [scene.c.member, scene.h.member] {
                    try await house.plant(row.bytes, named: name, on: shelf, key: scene.key, household: scene.household)
                }
            }
        }
        await house.advance(120)
        await house.refresh(others, rounds: 4)
        for label in others {
            let replica = await house.phone(label).replica
            let writing = try #require(replica.writeKey).certificate
            #expect(!planted.contains(writing.id), "\(label) writes under a key made by someone who is not in")
            #expect(planted.allSatisfy { replica.ring.keys[$0] == nil }, "\(label) took a key from a wrap by someone who is not in")
        }
        try await house.put("a", .recipe, .random(), "after the planted keys")
        await house.refresh(others, rounds: 3)
        await expectSame(house, others)
        #expect(await house.texts("h", .recipe).contains("after the planted keys"))
    }
}
