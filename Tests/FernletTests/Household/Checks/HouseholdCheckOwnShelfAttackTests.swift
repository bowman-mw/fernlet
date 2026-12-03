// Attacks an independent reviewer found against the own-shelf rule and signing again (2026-12-03),
// kept as tests that they no longer work.

import CryptoKit
import FernletCrypto
import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdCheckOwnShelfAttackTests {
    private func signer(of name: String, on label: String, in house: SimHouse) async -> Data? {
        guard case .authored(let row)? = await house.phone(label).replica.rows[name] else { return nil }
        return row.device
    }

    /// A phone of s that was taken out (lost) but still writes s's shelf rewrites a recipe after
    /// s's present phone has read that shelf whole. The present phone does not take it, does not
    /// sign it again, and nobody's held copy changes.
    @Test func aPhoneThatWasTakenOutCannotRewriteARowThroughThePersonsOwnShelf() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "s"])
        let a = await house.phone("a"), s = await house.phone("s")
        let s2 = try await house.join("s2", host: "s", as: s.member)
        await house.refresh(["a", "b", "s", "s2"], rounds: 3)
        let key = try #require(await a.replica.ring.keys.values.first)
        let namer = await a.replica.namer
        let item = HouseholdItemID.random()
        try await house.put("s2", .recipe, item, "bread")
        await house.refresh(["s2", "a", "b", "s"], rounds: 2)
        await house.advance(3600)
        try await house.takeOutDevice("s", signedBy: "a")
        await house.refresh(["a", "b", "s2"], rounds: 3)
        #expect(!(await a.replica.roster.view.isCurrent(device: s.identity.keys.signing)))
        #expect(await house.text("a", .recipe, item, by: s.member) == "bread")

        await house.advance(days: 2)
        let poison = try await HouseholdOwnShelfAttackKit.recipe(by: s, household: await a.replica.household, item: item, text: "poison",
                                                stamp: handStamp(await house.now))
        let name = try await HouseholdOwnShelfAttackKit.plant(poison, on: s.member, key: key, in: house, namer: namer)
        await house.refresh(["a", "b"], rounds: 2)
        #expect(await house.text("a", .recipe, item, by: s.member) == "bread", "not taken straight from the shelf")
        await house.refresh(["s2"], rounds: 2)
        await house.refresh(["a", "b", "s2"], rounds: 3)
        for label in ["a", "b", "s2"] {
            #expect(await house.text(label, .recipe, item, by: s.member) == "bread", "\(label) keeps the recipe as it was")
        }
        _ = name
    }

    /// Signing again does not bring back a row the person removed on another phone of theirs: the
    /// row signed again keeps its stamp, so the newer removal still wins.
    @Test func signingAgainDoesNotBringBackARowThePersonRemoved() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "s"])
        let s = await house.phone("s")
        try await house.join("s2", host: "s", as: s.member)
        try await house.join("s3", host: "s", as: s.member)
        await house.refresh(["a", "s", "s2", "s3"], rounds: 3)
        let item = HouseholdItemID.random()
        try await house.put("s", .recipe, item, "old")
        await house.refresh(["s", "s2", "s3", "a"], rounds: 2)
        await house.advance(3600)
        try await house.takeOutDevice("s", signedBy: "a")
        await house.refresh(["a"])
        await house.cloud.setStaleOwnReads("s3", true)
        await house.refresh(["s2"], rounds: 2)                       // s2 signs "old" again
        await house.advance(60)
        try await house.remove("s2", .recipe, item)                  // then the person removes it
        await house.refresh(["s2", "a"], rounds: 2)
        #expect(await house.text("a", .recipe, item, by: s.member) == nil)

        await house.advance(60)
        await house.refresh(["s3"], rounds: 2)                       // s3 has not seen its own shelf change
        await house.cloud.setStaleOwnReads("s3", false)
        await house.refresh(["s3", "s2", "a"], rounds: 3)
        for label in ["a", "s2", "s3"] {
            #expect(await house.text(label, .recipe, item, by: s.member) == nil, "\(label): the recipe stays removed")
        }
    }

    /// m (a member with a modified app) hands s's phone a `takenOut` of s, an `added` of m's own
    /// phone under s's name and a row that phone signed. s's phone stops writing at once, never puts
    /// the row on s's shelf, and never signs it.
    @Test func aMemberCannotGetAPersonsPresentPhoneToSignARowTheyNeverWrote() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "m", "s"])
        let a = await house.phone("a"), m = await house.phone("m"), s = await house.phone("s")
        let mView = await m.replica
        let household = mView.household
        let namer = mView.namer
        let oldKey = try #require(mView.ring.keys.values.first)
        let sAdd = try #require(mView.roster.view.memberships.first { $0.keys.signing == s.identity.keys.signing })
        let pretender = TestHouseholdIdentity()
        var now = await house.now

        // 1. A key whose certificate already says "s's phone has gone", wrapped for s's phone.
        let keyDraft = HouseholdKeyDraft(number: mView.ring.nextNumber, household: household, makerMember: m.member,
                                         maker: m.identity.keys.signing, madeAt: handStamp(now),
                                         ended: HouseholdRosterView.digest(ofEnded: [sAdd.addID]))
        let future = try keyDraft.signed(with: try await m.identity.sign(
            keyDraft.transcript, purpose: FernletCryptoPurpose.Signature.householdKeyCertificateV1))
        let wrap = try HouseholdKeyWrap.make(future, for: s.identity.keys)
        let wrapHeader = HouseholdRowHeader(household: household, kind: HouseholdRowKind(.keyWrap), item: wrap.item,
                                            stamp: handStamp(now, plus: 1))
        let wrapRow = try await m.identity.sign(try HouseholdAuthoredDraft(
            header: wrapHeader, author: m.member, device: m.identity.keys.signing, body: wrap.body))
        _ = try await HouseholdOwnShelfAttackKit.plant(wrapRow, on: m.member, key: oldKey, in: house, namer: namer)
        await house.refresh(["s"])
        #expect(await s.replica.ring.keys[future.certificate.id] != nil, "s's phone took the key")

        // 2. m takes s out, adds its own phone "as s", and that phone writes a recipe as s.
        await house.advance(60)
        now = await house.now
        let takenOut = try await HouseholdCheckKit.takenOut(of: s, by: m, stamp: handStamp(now))
        let request = HouseholdAddRequest(household: household, host: m.identity.keys.signing, member: s.member,
                                          keys: pretender.keys, access: nil, stamp: handStamp(now, plus: 1),
                                          after: [takenOut.header.item])
        let consent = try await pretender.consent(to: request)
        let added = try await m.identity.sign(try HouseholdStatement.draft(
            body: HouseholdStatementBody.added(request, consent: consent), household: household, author: m.member,
            device: m.identity.keys.signing, stamp: request.stamp))
        let item = HouseholdItemID.random()
        let header = HouseholdRowHeader(household: household, kind: HouseholdRowKind(.recipe), item: item,
                                        stamp: handStamp(now, plus: 2))
        let forged = try await pretender.sign(try HouseholdAuthoredDraft(
            header: header, author: s.member, device: pretender.keys.signing, body: Data("poison".utf8)))
        let name = namer.name(for: .authored(forged))

        // 3. In person, m hands s's phone the three rows. s's phone has not read since.
        let at = now
        _ = try await s.session.edit { $0.take(handedOver: [takenOut.bytes, added.bytes, forged.bytes], now: at) }
        #expect(await s.replica.status.isTakenOut, "what is handed over says s's phone is out: it stops writing")
        _ = await s.session.send(now: now)
        #expect(!(await house.cloud.recordNames(on: s.member.bytes).contains(name)), "the forged row never reaches s's own shelf")

        // 4. The going becomes known; a takes the pretender out and adds s again.
        try await m.session.edit { try $0.commit(takenOut); try $0.commit(added) }
        await house.refresh(["m", "a"], rounds: 3)
        #expect(await a.replica.roster.view.isCurrent(device: pretender.keys.signing))
        try await a.session.takeOut(phone: pretender.keys.signing, now: await house.now)
        await house.refresh(["a"])
        await house.advance(60)
        try await house.join("s-back", host: "a", as: s.member, identity: s.identity)
        await house.refresh(["s-back", "a", "m"], rounds: 4)
        #expect(await a.replica.roster.view.isCurrent(device: s.identity.keys.signing, of: s.member))
        if case .authored(let held)? = await a.replica.rows[name] {
            #expect(held.device != s.identity.keys.signing, "s's own phone never signed the forged row")
        }
        #expect(!(await house.cloud.recordNames(on: s.member.bytes).contains(name)))
    }

    /// A host hands a person's new phone a copy of their recipe that their own shelf never held,
    /// dated later than the real one. The new phone's own shelf wins, whatever the stamps say, and
    /// once the new phone has signed the real one again the host shows it too.
    @Test func whatAHostHandsANewPhoneDoesNotBeatWhatThatPersonsOwnShelfShows() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c"])
        let a = await house.phone("a"), b = await house.phone("b")
        let item = HouseholdItemID.random()
        try await house.put("b", .recipe, item, "bread")
        await house.refresh(["a", "b", "c"], rounds: 3)
        // Signed by b's phone while it is in, dated an hour ahead of the real one, and never on b's shelf.
        let household = await a.replica.household
        let header = HouseholdRowHeader(household: household, kind: HouseholdRowKind(.recipe), item: item,
                                        stamp: handStamp(await house.now, plus: 3_600))
        let planted = try await b.identity.sign(HouseholdAuthoredDraft(
            header: header, author: b.member, device: b.identity.keys.signing, body: Data("poison".utf8)))
        let now = await house.now
        _ = try await a.session.edit { $0.take(handedOver: [planted.bytes], now: now) }
        #expect(await house.text("a", .recipe, item, by: b.member) == "poison", "the host holds the planted copy")

        await house.advance(2 * 3_600)
        try await a.session.takeOut(phone: b.identity.keys.signing, now: await house.now)
        await house.advance(60)
        try await house.join("b2", host: "a", as: b.member)
        #expect(await house.text("b2", .recipe, item, by: b.member) == "poison", "handed over by the host")

        await house.refresh(["b2"], rounds: 2)
        #expect(await house.text("b2", .recipe, item, by: b.member) == "bread", "the person's own shelf wins")
        await house.refresh(["a", "c", "b2"], rounds: 3)
        for label in ["a", "c", "b2"] {
            #expect(await house.text(label, .recipe, item, by: b.member) == "bread", "\(label) shows the real recipe")
        }
    }
}

/// Helpers for the attacks above.
enum HouseholdOwnShelfAttackKit {
    /// The digest a `left` would carry for exactly these own rows.
    static func recipe(by phone: SimPhone, as member: HouseholdMemberID? = nil, household: HouseholdID,
                       item: HouseholdItemID, text: String, stamp: HouseholdStamp,
                       state: HouseholdRowState = .live) async throws -> HouseholdAuthoredRow {
        let header = HouseholdRowHeader(household: household, kind: HouseholdRowKind(.recipe), item: item,
                                        stamp: stamp, state: state)
        let draft = try HouseholdAuthoredDraft(header: header, author: member ?? phone.member,
                                               device: phone.identity.keys.signing, body: Data(text.utf8))
        return try await phone.identity.sign(draft)
    }

    /// A `left` of a phone's own `added`, signed by hand, as `viewer` sees the roster.
    static func plant(_ row: HouseholdAuthoredRow, on shelf: HouseholdMemberID, key: HouseholdKey,
                      in house: SimHouse, namer: HouseholdRecordNamer) async throws -> String {
        let name = namer.name(for: .authored(row))
        try await house.plant(row.bytes, named: name, on: shelf, key: key, household: row.header.household)
        return name
    }

    static func takeOff(_ name: String, shelf: HouseholdMemberID, in house: SimHouse) async {
        _ = await house.cloud.save([], removing: [name], member: shelf.bytes, client: "attacker")
    }
}
