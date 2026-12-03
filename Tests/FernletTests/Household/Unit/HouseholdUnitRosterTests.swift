// HouseholdUnitRosterTests.swift
// Who is in: roster statements and the evaluator that reads a set of them (plan section 2, "Roster",
// and section 4; the rules at the top of HouseholdRoster.swift). Statements are built by hand here,
// including ones no honest phone would sign.

import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdUnitRosterTests {
    private func t(_ n: UInt64) -> HouseholdStamp {
        HouseholdStamp(milliseconds: 1_800_000_000_000 + n * 1_000, counter: 0, tieBreak: n)
    }

    /// A founder and the founding statement.
    private func house() throws -> (kit: HouseholdUnitRosterKit, a: HouseholdUnitPerson, founded: HouseholdStatement) {
        let kit = HouseholdUnitRosterKit(foundedAt: t(1), access: Data("a-shelf".utf8))
        let founded = try #require(try kit.founded())
        return (kit, kit.founder, founded)
    }

    // MARK: - Well-formed statements

    @Test func theFoundingStatementPutsTheFounderIn() throws {
        let (kit, a, founded) = try house()
        let roster = kit.roster([founded])
        #expect(roster.view.currentMembers == [a.member])
        #expect(roster.view.currentDevices == [a.keys])
        #expect(roster.view.isCurrent(a.member))
        #expect(roster.view.isCurrent(device: a.device))
        #expect(roster.view.validStatements == [founded.id])
        #expect(roster.view.endedDigest == HouseholdRosterView.empty.endedDigest)
        #expect(founded.signerMember == a.member)
        #expect(founded.signer == a.device)
        #expect(founded.stamp == t(1))
    }

    @Test func theFoundingStatementMustMatchTheHouseholdId() throws {
        let (kit, a, founded) = try house()
        // The household id is the digest of the founder's key and member id and the statement's stamp
        // and body, and nothing else.
        #expect(kit.household == HouseholdStatement.householdID(founder: a.device, member: a.member, stamp: t(1),
                                                                body: founded.row.body))
        // Another nonce: the id of some other household.
        #expect(try kit.founded(nonce: HouseholdUnitBytes.run(0x41, 32)) == nil)
        // The same body, signed by a phone that is not the founder's.
        #expect(try kit.founded(by: HouseholdUnitPerson()) == nil)
    }

    // A household has exactly one founding statement: its id is a digest of the whole of it. So a
    // founder who left or was taken out cannot found "again" (a new stamp is a new statement and
    // another household's id), cannot give themselves another access token, and cannot sign a
    // founding under another member's id to make their phone that member's phone.
    @Test func nothingButTheOneFoundingStatementIsAFoundingOfThisHousehold() throws {
        let (kit, a, founded) = try house()
        #expect(try kit.founded(at: t(9)) == nil)
        #expect(try kit.founded(at: HouseholdStamp(milliseconds: t(1).milliseconds, counter: 1, tieBreak: 1)) == nil)
        #expect(try kit.founded(access: .some(Data("elsewhere".utf8))) == nil)
        #expect(try kit.founded(access: .some(nil)) == nil)
        let other = HouseholdUnitPerson()
        let draft = try HouseholdStatement.draft(body: founded.row.body, household: kit.household, author: other.member,
                                                 device: a.device, stamp: t(1))
        #expect(HouseholdStatement(row: try a.sign(draft)) == nil)
        // Signed again with the same fields it is the same statement, with the same id.
        #expect(try kit.founded()?.id == founded.id)
    }

    @Test func aStatementForAnotherHouseholdIsLeftOut() throws {
        let (kit, _, founded) = try house()
        let (otherKit, otherFounder, otherFounded) = try house()
        var roster = kit.roster([founded])
        #expect(roster.insert([otherFounded]) == 0)
        #expect(!roster.view.isCurrent(otherFounder.member))
        #expect(roster.statements.count == 1)
        #expect(otherKit.household != kit.household)
    }

    @Test func aStatementsIdIsTheDigestOfItsSignerStampAndBody() throws {
        let (kit, a, founded) = try house()
        #expect(founded.id == HouseholdStatement.id(signer: a.device, stamp: t(1), body: founded.row.body))
        let body = HouseholdStatementBody.link(access: Data("x".utf8))
        // A roster row filed under any other item is not a statement.
        let stray = try a.row(HouseholdRowKind(.roster), household: kit.household, item: .random(), stamp: t(2), body: body)
        #expect(HouseholdStatement(row: stray) == nil)
        let right = HouseholdStatement.id(signer: a.device, stamp: t(2), body: body)
        let good = try a.row(HouseholdRowKind(.roster), household: kit.household, item: right, stamp: t(2), body: body)
        #expect(HouseholdStatement(row: good)?.content == .link(access: Data("x".utf8)))
        // Nor is a removed one, one with a photo, or a row of another kind.
        let removed = try a.row(HouseholdRowKind(.roster), household: kit.household, item: right, stamp: t(2), body: body, state: .removed)
        #expect(HouseholdStatement(row: removed) == nil)
        let photo = try a.row(HouseholdRowKind(.roster), household: kit.household, item: right, stamp: t(2), body: body,
                              photoDigest: Data(count: 32))
        #expect(HouseholdStatement(row: photo) == nil)
        let recipe = try a.row(HouseholdRowKind(.recipe), household: kit.household, item: right, stamp: t(2), body: body)
        #expect(HouseholdStatement(row: recipe) == nil)
    }

    @Test func aStatementBodyWithAnUnknownTypeOrTrailingBytesIsNotAStatement() throws {
        let (kit, a, _) = try house()
        #expect(try kit.statement(Data([9]), by: a, at: t(2)) == nil)
        #expect(try kit.statement(Data(), by: a, at: t(2)) == nil)
        #expect(try kit.statement(HouseholdStatementBody.link(access: Data("x".utf8)) + Data([0]), by: a, at: t(2)) == nil)
        // An ending that names more honoured statements than the bound.
        var writer = HouseholdByteWriter()
        writer.appendByte(4)
        writer.appendFixed(HouseholdItemID.random().bytes)
        writer.appendUInt16(UInt16(HouseholdBounds.maxHonoredStatements + 1))
        writer.appendFixed(Data(count: 16 * (HouseholdBounds.maxHonoredStatements + 1)))
        #expect(try kit.statement(writer.bytes, by: a, at: t(2)) == nil)
    }

    // MARK: - Added

    @Test func anAddedWithTheNewcomersConsentByAHostThatIsInPutsThemIn() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let added = try #require(try kit.added(b, host: a, at: t(2), access: Data("b-shelf".utf8)))
        #expect(added.content == .added(member: b.member, keys: b.keys, access: Data("b-shelf".utf8), after: []))
        #expect(b.member == HouseholdMemberID(firstPhone: b.device))
        let roster = kit.roster([founded, added])
        #expect(roster.view.currentMembers == [a.member, b.member].sorted())
        #expect(roster.view.isCurrent(device: b.device))
        #expect(roster.view.memberships.first { $0.member == b.member }?.addID == added.id)
        #expect(roster.view.memberships.first { $0.member == b.member }?.addedAt == t(2))
        // The newcomer can host in turn.
        let c = HouseholdUnitPerson()
        var grown = roster
        grown.insert([try #require(try kit.added(c, host: b, at: t(3)))])
        #expect(grown.view.isCurrent(c.member))
        #expect(grown.view.currentMembers.count == 3)
    }

    @Test func anAddedWithoutTheNewcomersOwnConsentIsNotAStatement() throws {
        let (kit, a, _) = try house()
        let b = HouseholdUnitPerson()
        // The host signs the consent for them.
        #expect(try kit.added(b, host: a, at: t(2), consentBy: a) == nil)
        // Some third phone signs it.
        #expect(try kit.added(b, host: a, at: t(2), consentBy: HouseholdUnitPerson()) == nil)
        // The newcomer consented to a statement with another stamp.
        #expect(try kit.added(b, host: a, at: t(2), consentStamp: t(3)) == nil)
        // An empty consent.
        let request = HouseholdAddRequest(household: kit.household, host: a.device, member: b.member, keys: b.keys,
                                          access: nil, stamp: t(2), after: [])
        #expect(try kit.statement(HouseholdStatementBody.added(request, consent: Data()), by: a, at: t(2)) == nil)
    }

    @Test func aConsentGivenToOneHostCannotBeUsedByAnother() throws {
        let (kit, a, _) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let request = HouseholdAddRequest(household: kit.household, host: a.device, member: b.member, keys: b.keys,
                                          access: nil, stamp: t(2), after: [])
        let consent = try b.signature(over: request.consentTranscript)
        let body = HouseholdStatementBody.added(request, consent: consent)
        #expect(try kit.statement(body, by: a, at: t(2)) != nil)
        #expect(try kit.statement(body, by: c, at: t(2)) == nil)
        // Nor for another member id, other keys, another access token or another household.
        let variants = [
            HouseholdAddRequest(household: kit.household, host: a.device, member: .random(), keys: b.keys, access: nil,
                                stamp: t(2), after: []),
            HouseholdAddRequest(household: kit.household, host: a.device, member: b.member, keys: c.keys, access: nil,
                                stamp: t(2), after: []),
            HouseholdAddRequest(household: kit.household, host: a.device, member: b.member, keys: b.keys,
                                access: Data("elsewhere".utf8), stamp: t(2), after: []),
            HouseholdAddRequest(household: kit.household, host: a.device, member: b.member, keys: b.keys, access: nil,
                                stamp: t(2), after: [.random()]),
        ]
        for variant in variants {
            #expect(try kit.statement(HouseholdStatementBody.added(variant, consent: consent), by: a, at: t(2)) == nil)
        }
        let otherHousehold = HouseholdID.random()
        #expect(try kit.statement(body, by: a, at: t(2), household: otherHousehold) == nil)
    }

    @Test func anAddedByAHostThatIsNotInDoesNotCount() throws {
        let (kit, _, founded) = try house()
        let stranger = HouseholdUnitPerson()
        let friend = HouseholdUnitPerson()
        // Well formed: the friend did consent. The host is nobody.
        let added = try #require(try kit.added(friend, host: stranger, at: t(2)))
        let roster = kit.roster([founded, added])
        #expect(!roster.view.isCurrent(friend.member))
        #expect(!roster.view.validStatements.contains(added.id))
        #expect(roster.view.memberships.count == 1)
        #expect(roster.statements.count == 2)
    }

    // MARK: - Order

    /// A household with a history: leaving, coming back, taking out, a mutual take-out, links, and
    /// statements that must not count.
    private func history() throws -> (kit: HouseholdUnitRosterKit, statements: [HouseholdStatement]) {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson(), c = HouseholdUnitPerson(), d = HouseholdUnitPerson(), e = HouseholdUnitPerson()
        let g = HouseholdUnitPerson(), h = HouseholdUnitPerson(), stranger = HouseholdUnitPerson()
        let bNewPhone = HouseholdUnitPerson(member: b.member)
        var all = [founded]
        var roster = kit.roster(all)
        func add(_ statement: HouseholdStatement?) throws -> HouseholdStatement {
            let statement = try #require(statement)
            all.append(statement)
            roster.insert([statement])
            return statement
        }
        let addB = try add(try kit.added(b, host: a, at: t(2), access: Data("b".utf8)))
        _ = try add(try kit.added(c, host: b, at: t(3), access: Data("c".utf8)))
        let addD = try add(try kit.added(d, host: c, at: t(4)))
        let addG = try add(try kit.added(g, host: a, at: t(5)))
        let addH = try add(try kit.added(h, host: a, at: t(6)))
        _ = try add(try kit.link(Data("b-link".utf8), by: b, at: t(7)))
        _ = try add(try kit.link(Data("d-link".utf8), by: d, at: t(8)))
        // B leaves, honouring what B's phone signed; then comes back on a new phone.
        let leftB = try add(try kit.left(addB.id, by: b, at: t(9), honoring: roster.honoredStatements(signedBy: b.device)))
        _ = try add(try kit.added(bNewPhone, host: a, at: t(10), access: Data("b2".utf8), after: [leftB.id]))
        // A takes D out; D, already out, adds E and takes C out. Neither counts.
        let honoredOfD = roster.honoredStatements(signedBy: d.device)
        _ = try add(try kit.takenOut(addD.id, by: a, at: t(11), honoring: honoredOfD))
        _ = try add(try kit.added(e, host: d, at: t(12)))
        // G and H take each other out.
        let honoredOfG = roster.honoredStatements(signedBy: g.device)
        let honoredOfH = roster.honoredStatements(signedBy: h.device)
        _ = try add(try kit.takenOut(addH.id, by: g, at: t(13), honoring: honoredOfH))
        _ = try add(try kit.takenOut(addG.id, by: h, at: t(14), honoring: honoredOfG))
        // Noise from outside.
        _ = try add(try kit.takenOut(founded.id, by: stranger, at: t(15)))
        _ = try add(try kit.link(Data("stranger".utf8), by: stranger, at: t(16)))
        _ = try add(try kit.left(founded.id, by: c, at: t(17)))
        return (kit, all)
    }

    @Test func theHistoryReadsAsExpected() throws {
        let (kit, statements) = try history()
        let view = kit.roster(statements).view
        // In: A, B (on the new phone), C. Out: D (taken out), G and H (each other), E (never validly added).
        #expect(view.currentMembers.count == 3)
        #expect(view.currentDevices.count == 3)
        #expect(view.everMembers.count == 6)
        #expect(view.memberships.count == 7)
        #expect(view.memberships.filter { $0.endedAt != nil }.count == 4)
        #expect(view.endedDigest != HouseholdRosterView.empty.endedDigest)
    }

    @Test func theResultDoesNotDependOnInsertionOrder() throws {
        let (kit, statements) = try history()
        let expected = kit.roster(statements).view
        var generator = HouseholdUnitSeededGenerator(seed: 20_261_203)
        for round in 0 ..< 300 {
            let shuffled = statements.shuffled(using: &generator)
            var roster = HouseholdRoster(household: kit.household)
            if round % 3 == 0 {
                // One at a time.
                for statement in shuffled { roster.insert([statement]) }
            } else if round % 3 == 1 {
                // In two readings, with repeats.
                let cut = Int.random(in: 0 ... shuffled.count, using: &generator)
                roster.insert(Array(shuffled.prefix(cut)))
                roster.insert(shuffled)
            } else {
                roster.insert(shuffled)
            }
            #expect(roster.view == expected, "order \(round) read differently")
            #expect(roster.statements.count == statements.count)
        }
        var reversed = HouseholdRoster(household: kit.household)
        for statement in statements.reversed() { reversed.insert([statement]) }
        #expect(reversed.view == expected)
    }

    @Test func insertingAStatementTwiceChangesNothing() throws {
        let (kit, statements) = try history()
        var roster = kit.roster(statements)
        let before = roster.view
        #expect(roster.insert(statements) == 0)
        #expect(roster.view == before)
    }

    // MARK: - Leaving and coming back

    @Test func aLeftEndsOneAddedAndThePersonIsOutOnlyWhenAllOfTheirsAreEnded() throws {
        let (kit, a, founded) = try house()
        let phone1 = HouseholdUnitPerson()
        let phone2 = HouseholdUnitPerson(member: phone1.member)
        let add1 = try #require(try kit.added(phone1, host: a, at: t(2)))
        // A second phone is added by the person's own phone, naming the `added` it hosts from (rule 5).
        let add2 = try #require(try kit.added(phone2, host: phone1, at: t(3), after: [add1.id]))
        var roster = kit.roster([founded, add1, add2])
        #expect(roster.view.currentDevices(of: phone1.member).count == 2)
        #expect(roster.view.currentMembers.count == 2)

        // Leaving on one phone honours what that phone signed, the other phone's `added` included.
        let left1 = try #require(try kit.left(add1.id, by: phone1, at: t(4), honoring: roster.honoredStatements(signedBy: phone1.device)))
        roster.insert([left1])
        #expect(roster.view.isCurrent(phone1.member))
        #expect(!roster.view.isCurrent(device: phone1.device))
        #expect(roster.view.isCurrent(device: phone2.device))
        #expect(roster.view.currentDevices(of: phone1.member) == [phone2.keys])
        #expect(roster.openMemberships(of: phone1.member).map(\.addID) == [add2.id])
        #expect(roster.view.endedDigest != HouseholdRosterView.empty.endedDigest)

        let left2 = try #require(try kit.left(add2.id, by: phone2, at: t(5)))
        roster.insert([left2])
        #expect(!roster.view.isCurrent(phone1.member))
        #expect(roster.view.currentMembers == [a.member])
        #expect(roster.view.everMembers.count == 2)
        #expect(roster.openMemberships(of: phone1.member).isEmpty)
        #expect(roster.view.endedDigest != HouseholdRosterView.empty.endedDigest)
    }

    @Test func oneOfAPersonsPhonesMayEndAnotherOfTheirs() throws {
        let (kit, a, founded) = try house()
        let phone1 = HouseholdUnitPerson()
        let phone2 = HouseholdUnitPerson(member: phone1.member)
        let add1 = try #require(try kit.added(phone1, host: a, at: t(2)))
        // A second phone is added by the person's own phone, naming the `added` it hosts from (rule 5).
        let add2 = try #require(try kit.added(phone2, host: phone1, at: t(3), after: [add1.id]))
        // As leaving does: this phone ends the other first.
        let left = try #require(try kit.left(add2.id, by: phone1, at: t(4)))
        let roster = kit.roster([founded, add1, add2, left])
        #expect(roster.view.validStatements.contains(left.id))
        #expect(!roster.view.isCurrent(device: phone2.device))
        #expect(roster.view.isCurrent(device: phone1.device))
    }

    @Test func comingBackIsANewAddedWithTheSameMemberId() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let add = try #require(try kit.added(b, host: a, at: t(2)))
        let left = try #require(try kit.left(add.id, by: b, at: t(3)))
        var roster = kit.roster([founded, add, left])
        #expect(!roster.view.isCurrent(b.member))

        // On a new phone.
        let newPhone = HouseholdUnitPerson(member: b.member)
        // It is not their first phone, so the statement names the ending it relies on (rule 5).
        let again = try #require(try kit.added(newPhone, host: a, at: t(4), after: [left.id]))
        roster.insert([again])
        #expect(roster.view.isCurrent(b.member))
        #expect(roster.view.currentMembers.count == 2)
        #expect(roster.view.everMembers.count == 2)
        #expect(roster.view.memberships.filter { $0.member == b.member }.count == 2)
        #expect(!roster.view.isCurrent(device: b.device))
        #expect(roster.view.isCurrent(device: newPhone.device))
        #expect(again.id != add.id)

        // On the same phone: a new stamp makes a new `added`, and it names the ending of the old one too.
        #expect(try #require(try kit.added(b, host: a, at: t(5))).id != add.id)
        // Naming nothing, it does not count.
        let bareAgain = try #require(try kit.added(b, host: a, at: t(5)))
        #expect(!kit.roster([founded, add, left, bareAgain]).view.isCurrent(b.member))
        let samePhone = try #require(try kit.added(b, host: a, at: t(5), after: [left.id]))
        var other = kit.roster([founded, add, left, samePhone])
        #expect(other.view.isCurrent(b.member))
        #expect(other.view.isCurrent(device: b.device))
        // And they can leave again: that ends the new one.
        other.insert([try #require(try kit.left(samePhone.id, by: b, at: t(6)))])
        #expect(!other.view.isCurrent(b.member))
    }

    @Test func aStatementSignedAfterALeftAndNotOnItsHonouredListDoesNotCountWhateverItsStamp() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let d = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        // B's phone signs this after leaving, and stamps it before.
        let addD = try #require(try kit.added(d, host: b, at: t(3)))
        let left = try #require(try kit.left(addB.id, by: b, at: t(5), honoring: []))
        let roster = kit.roster([founded, addB, addD, left])
        #expect(addD.stamp < left.stamp)
        #expect(!roster.view.isCurrent(d.member))
        #expect(!roster.view.validStatements.contains(addD.id))
        #expect(roster.view.currentMembers == [a.member])
        // Until the `left` is known, the statement counts.
        #expect(kit.roster([founded, addB, addD]).view.isCurrent(d.member))
    }

    @Test func aStatementThatALeftHonoursStillCounts() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let d = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addD = try #require(try kit.added(d, host: b, at: t(3)))
        let link = try #require(try kit.link(Data("b-link".utf8), by: b, at: t(4)))
        let before = kit.roster([founded, addB, addD, link])
        // What puts people in or out comes first, the newest link last.
        #expect(before.honoredStatements(signedBy: b.device) == [addD.id, link.id])
        let left = try #require(try kit.left(addB.id, by: b, at: t(5), honoring: before.honoredStatements(signedBy: b.device)))
        let roster = kit.roster([founded, addB, addD, link, left])
        #expect(!roster.view.isCurrent(b.member))
        #expect(roster.view.isCurrent(d.member))
        #expect(roster.view.validStatements.contains(addD.id))
        #expect(roster.view.validStatements.contains(link.id))
        #expect(roster.view.currentMembers == [a.member, d.member].sorted())
    }

    @Test func aTakenOutHonoursTheSameWay() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let d = HouseholdUnitPerson()
        let e = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addD = try #require(try kit.added(d, host: b, at: t(3)))
        let addE = try #require(try kit.added(e, host: b, at: t(4)))
        // A knew of D when taking B out, and not of E.
        let takenOut = try #require(try kit.takenOut(addB.id, by: a, at: t(5), honoring: [addD.id]))
        let roster = kit.roster([founded, addB, addD, addE, takenOut])
        #expect(roster.view.currentMembers == [a.member, d.member].sorted())
        #expect(!roster.view.validStatements.contains(addE.id))
    }

    // MARK: - Taking out

    @Test func aTakenOutByAMemberEndsThePhoneAndMovesTheEndedDigest() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        // Any member may: here one newcomer takes the other out.
        let takenOut = try #require(try kit.takenOut(addB.id, by: c, at: t(4)))
        let roster = kit.roster([founded, addB, addC, takenOut])
        #expect(roster.view.currentMembers == [a.member, c.member].sorted())
        #expect(roster.view.validStatements.contains(takenOut.id))
        #expect(roster.view.endedDigest != HouseholdRosterView.empty.endedDigest)
        #expect(roster.view.memberships.first { $0.member == b.member }?.endedAt == t(4))
        #expect(roster.view.everMembers.count == 3)
    }

    // Plan section 4: "any member can [take someone out], with the same effect as leaving". B's
    // `added` was signed by the founder, so once the founder is ended it counts only because the
    // ending honours it; and the only ending is B's own `takenOut`, which counts only if B's `added`
    // does. The two stand together. (The first evaluator left both open and then cancelled both: the
    // founder stayed and B was put out.)
    @Test func aMemberCanTakeOutThePhoneThatAddedThem() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let before = kit.roster([founded, addB])
        #expect(before.honoredStatements(signedBy: a.device) == [founded.id, addB.id].sorted())
        let takenOut = try #require(try kit.takenOut(founded.id, by: b, at: t(3),
                                                     honoring: before.honoredStatements(signedBy: a.device)))
        let roster = kit.roster([founded, addB, takenOut])
        #expect(roster.view.currentMembers == [b.member])
        #expect(roster.view.validStatements.contains(takenOut.id))
        #expect(roster.view.validStatements.contains(addB.id))
        #expect(roster.view.endedDigest != HouseholdRosterView.empty.endedDigest)
        #expect(roster.view.memberships.first { $0.member == a.member }?.endedAt == t(3))
    }

    // Taking the founder out puts out nobody the founder added, directly or through others.
    @Test func takingOutTheFounderPutsNobodyElseOut() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let d = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let addD = try #require(try kit.added(d, host: c, at: t(4)))
        let before = kit.roster([founded, addB, addC, addD])
        #expect(before.view.currentMembers.count == 4)
        let takenOut = try #require(try kit.takenOut(founded.id, by: b, at: t(5),
                                                     honoring: before.honoredStatements(signedBy: a.device)))
        let roster = kit.roster([founded, addB, addC, addD, takenOut])
        #expect(roster.view.currentMembers == [b.member, c.member, d.member].sorted())
        #expect(!roster.view.isCurrent(a.member))
        // Someone the founder added at the same moment, whom the take-out did not know of, is not in.
        let e = HouseholdUnitPerson()
        let addE = try #require(try kit.added(e, host: a, at: t(4)))
        let later = kit.roster([founded, addB, addC, addD, takenOut, addE])
        #expect(!later.view.isCurrent(e.member))
        #expect(later.view.currentMembers == [b.member, c.member, d.member].sorted())
    }

    // The same away from the founder, and through a chain: D, whom C added, takes C out; and D takes
    // the founder out, two hosts up.
    @Test func aMemberCanTakeOutAHostFurtherUpTheChain() throws {
        let (kit, a, founded) = try house()
        let c = HouseholdUnitPerson()
        let d = HouseholdUnitPerson()
        let addC = try #require(try kit.added(c, host: a, at: t(2)))
        let addD = try #require(try kit.added(d, host: c, at: t(3)))
        let before = kit.roster([founded, addC, addD])
        let takesC = try #require(try kit.takenOut(addC.id, by: d, at: t(4),
                                                   honoring: before.honoredStatements(signedBy: c.device)))
        #expect(kit.roster([founded, addC, addD, takesC]).view.currentMembers == [a.member, d.member].sorted())
        let takesA = try #require(try kit.takenOut(founded.id, by: d, at: t(4),
                                                   honoring: before.honoredStatements(signedBy: a.device)))
        #expect(kit.roster([founded, addC, addD, takesA]).view.currentMembers == [c.member, d.member].sorted())
    }

    @Test func aTakenOutByANonMemberDoesNotCount() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let stranger = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let byStranger = try #require(try kit.takenOut(addB.id, by: stranger, at: t(3)))
        // Somebody outside who borrows a member's id is still outside: their phone was never added.
        let borrowed = HouseholdUnitPerson(member: a.member)
        let byBorrowed = try #require(try kit.takenOut(addB.id, by: borrowed, at: t(4)))
        let roster = kit.roster([founded, addB, byStranger, byBorrowed])
        #expect(roster.view.isCurrent(b.member))
        #expect(roster.view.validStatements == [founded.id, addB.id])
        #expect(roster.view.endedDigest == HouseholdRosterView.empty.endedDigest)
    }

    @Test func twoMembersTakingEachOtherOutAreBothOut() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let before = kit.roster([founded, addB, addC])
        let bTakesC = try #require(try kit.takenOut(addC.id, by: b, at: t(4), honoring: before.honoredStatements(signedBy: c.device)))
        let cTakesB = try #require(try kit.takenOut(addB.id, by: c, at: t(5), honoring: before.honoredStatements(signedBy: b.device)))
        var roster = kit.roster([founded, addB, addC, bTakesC, cTakesB])
        #expect(roster.view.currentMembers == [a.member])
        #expect(!roster.view.isCurrent(b.member))
        #expect(!roster.view.isCurrent(c.member))
        #expect(roster.view.validStatements.contains(bTakesC.id))
        #expect(roster.view.validStatements.contains(cTakesB.id))
        #expect(roster.view.endedDigest != HouseholdRosterView.empty.endedDigest)
        // Anyone left can add either again.
        roster.insert([try #require(try kit.added(b, host: a, at: t(6), after: [cTakesB.id]))])
        #expect(roster.view.currentMembers == [a.member, b.member].sorted())
        #expect(!roster.view.isCurrent(c.member))
    }

    @Test func aRingOfThreeTakingEachOtherOutAreAllOut() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let d = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let addD = try #require(try kit.added(d, host: a, at: t(4)))
        let before = kit.roster([founded, addB, addC, addD])
        let aTakesB = try #require(try kit.takenOut(addB.id, by: a, at: t(5), honoring: before.honoredStatements(signedBy: b.device)))
        let bTakesC = try #require(try kit.takenOut(addC.id, by: b, at: t(6), honoring: before.honoredStatements(signedBy: c.device)))
        let cTakesA = try #require(try kit.takenOut(founded.id, by: c, at: t(7), honoring: before.honoredStatements(signedBy: a.device)))
        let roster = kit.roster([founded, addB, addC, addD, aTakesB, bTakesC, cTakesA])
        #expect(!roster.view.isCurrent(a.member))
        #expect(!roster.view.isCurrent(b.member))
        #expect(!roster.view.isCurrent(c.member))
        // The bystander the founder added before any of it stays: that `added` was honoured.
        #expect(roster.view.currentMembers == [d.member])
        #expect(roster.view.memberships.count == 4)
    }

    @Test func aTakenOutPhonesLaterTakeOutOfAThirdPersonDoesNotCountOnceTheRemovalIsKnown() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let before = kit.roster([founded, addB, addC])
        let aTakesB = try #require(try kit.takenOut(addB.id, by: a, at: t(10), honoring: before.honoredStatements(signedBy: b.device)))
        // Signed afterwards by B's phone, with a stamp from before.
        let bTakesC = try #require(try kit.takenOut(addC.id, by: b, at: t(5)))

        // A phone that has only heard B's statement believes it.
        #expect(!kit.roster([founded, addB, addC, bTakesC]).view.isCurrent(c.member))
        // Once B's removal is known, it does not count and C is in.
        let roster = kit.roster([founded, addB, addC, bTakesC, aTakesB])
        #expect(roster.view.isCurrent(c.member))
        #expect(!roster.view.isCurrent(b.member))
        #expect(!roster.view.validStatements.contains(bTakesC.id))
        #expect(roster.view.endedDigest != HouseholdRosterView.empty.endedDigest)
        #expect(roster.view.currentMembers == [a.member, c.member].sorted())
    }

    // Rule 3 at the top of HouseholdRoster.swift ("Neither can be shown to have come first, so both
    // stand") has this consequence: a phone that was taken out can still take out the one member who
    // removed it, until a third phone has countersigned. Written down so a change to it is seen.
    @Test func aTakenOutPhoneThatTakesItsRemoverOutEndsBoth() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let before = kit.roster([founded, addB, addC])
        let aTakesB = try #require(try kit.takenOut(addB.id, by: a, at: t(10), honoring: before.honoredStatements(signedBy: b.device)))
        let bTakesA = try #require(try kit.takenOut(founded.id, by: b, at: t(11), honoring: before.honoredStatements(signedBy: a.device)))
        let roster = kit.roster([founded, addB, addC, aTakesB, bTakesA])
        #expect(!roster.view.isCurrent(a.member))
        #expect(!roster.view.isCurrent(b.member))
        #expect(roster.view.currentMembers == [c.member])
    }

    @Test func aLeftSignedBySomeoneElsesPhoneForAnotherMemberIsRefused() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        // A member may take B out, and may not say B left.
        let forged = try #require(try kit.left(addB.id, by: a, at: t(3)))
        let roster = kit.roster([founded, addB, forged])
        #expect(roster.view.isCurrent(b.member))
        #expect(!roster.view.validStatements.contains(forged.id))
        #expect(roster.view.endedDigest == HouseholdRosterView.empty.endedDigest)
        #expect(roster.view.memberships.allSatisfy { $0.endedAt == nil })
    }

    @Test func aPhoneMayAlwaysEndItsOwnAdded() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        // A takes B out and honours nothing; B's own `left`, signed after, still counts.
        let takenOut = try #require(try kit.takenOut(addB.id, by: a, at: t(10), honoring: []))
        let left = try #require(try kit.left(addB.id, by: b, at: t(12)))
        let roster = kit.roster([founded, addB, takenOut, left])
        #expect(roster.view.validStatements.contains(left.id))
        #expect(roster.view.validStatements.contains(takenOut.id))
        #expect(!roster.view.isCurrent(b.member))
        // The earliest valid ending is when the phone went.
        #expect(roster.view.memberships.first { $0.member == b.member }?.endedAt == t(10))
        #expect(roster.view.endedDigest != HouseholdRosterView.empty.endedDigest)

        // With nobody else involved, it is simply leaving.
        let alone = kit.roster([founded, addB, left])
        #expect(alone.view.validStatements.contains(left.id))
        #expect(alone.view.memberships.first { $0.member == b.member }?.endedAt == t(12))
    }

    @Test func endingAnAddedThatNeverCountedDoesNotCountEither() throws {
        let (kit, _, founded) = try house()
        let stranger = HouseholdUnitPerson()
        let friend = HouseholdUnitPerson()
        let added = try #require(try kit.added(friend, host: stranger, at: t(2)))
        let left = try #require(try kit.left(added.id, by: friend, at: t(3)))
        let roster = kit.roster([founded, added, left])
        #expect(!roster.view.validStatements.contains(left.id))
        #expect(roster.view.endedDigest == HouseholdRosterView.empty.endedDigest)
    }

    // MARK: - Accepts

    @Test func acceptsCoversAPhonesTimeInUpToTheStampThatEndedIt() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let left = try #require(try kit.left(addB.id, by: b, at: t(10)))
        let inView = kit.roster([founded, addB]).view
        let outView = kit.roster([founded, addB, left]).view

        // While in: any stamp.
        #expect(inView.accepts(device: b.device, member: b.member, stamp: t(9)))
        #expect(inView.accepts(device: b.device, member: b.member, stamp: t(1_000_000)))

        // After the end: up to the end's stamp and no further.
        #expect(outView.accepts(device: b.device, member: b.member, stamp: t(9)))
        #expect(outView.accepts(device: b.device, member: b.member, stamp: t(10)))
        let justPast = HouseholdStamp(milliseconds: t(10).milliseconds, counter: 0, tieBreak: t(10).tieBreak + 1)
        #expect(!outView.accepts(device: b.device, member: b.member, stamp: justPast))
        #expect(!outView.accepts(device: b.device, member: b.member, stamp: t(11)))

        // The right phone under another member's id, or a phone nobody added, never.
        #expect(!inView.accepts(device: b.device, member: a.member, stamp: t(5)))
        #expect(!inView.accepts(device: a.device, member: b.member, stamp: t(5)))
        #expect(!inView.accepts(device: HouseholdUnitPerson().device, member: b.member, stamp: t(5)))
        // The founder is in throughout.
        #expect(outView.accepts(device: a.device, member: a.member, stamp: t(11)))
    }

    @Test func acceptsOpensAgainWhenThePhoneComesBack() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let left = try #require(try kit.left(addB.id, by: b, at: t(10)))
        let again = try #require(try kit.added(b, host: a, at: t(20), after: [left.id]))
        let view = kit.roster([founded, addB, left, again]).view
        #expect(view.accepts(device: b.device, member: b.member, stamp: t(25)))
    }

    // MARK: - Access

    @Test func accessIsTheNewestValidLinkElseTheNewestAddedThatGaveOne() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2), access: Data("b-added".utf8)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        var roster = kit.roster([founded, addB, addC])
        #expect(roster.view.access(for: a.member) == Data("a-shelf".utf8))
        #expect(roster.view.access(for: b.member) == Data("b-added".utf8))
        #expect(roster.view.access(for: c.member) == nil)
        #expect(roster.view.access(for: .random()) == nil)

        let older = try #require(try kit.link(Data("b-link-1".utf8), by: b, at: t(5)))
        let newer = try #require(try kit.link(Data("b-link-2".utf8), by: b, at: t(7)))
        roster.insert([newer])
        #expect(roster.view.access(for: b.member) == Data("b-link-2".utf8))
        roster.insert([older])
        #expect(roster.view.access(for: b.member) == Data("b-link-2".utf8))
        #expect(kit.roster([founded, addB, addC, older]).view.access(for: b.member) == Data("b-link-1".utf8))
        // Nobody else's access moved.
        #expect(roster.view.access(for: a.member) == Data("a-shelf".utf8))
        // Someone who had none gets one by a link.
        roster.insert([try #require(try kit.link(Data("c-link".utf8), by: c, at: t(8)))])
        #expect(roster.view.access(for: c.member) == Data("c-link".utf8))
    }

    @Test func aLinkThatDoesNotCountIsNotUsed() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2), access: Data("b-added".utf8)))
        // A phone nobody added, signing under B's member id.
        let impostor = HouseholdUnitPerson(member: b.member)
        let forged = try #require(try kit.link(Data("evil".utf8), by: impostor, at: t(9)))
        // B's own phone, after B left without honouring it.
        let left = try #require(try kit.left(addB.id, by: b, at: t(4)))
        let late = try #require(try kit.link(Data("late".utf8), by: b, at: t(3)))
        #expect(kit.roster([founded, addB, forged]).view.access(for: b.member) == Data("b-added".utf8))
        #expect(kit.roster([founded, addB, left, late, forged]).view.access(for: b.member) == Data("b-added".utf8))
    }

    @Test func aPersonWithTwoAddedsIsReachedByTheNewerOnesAccess() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2), access: Data("b-first".utf8)))
        let left = try #require(try kit.left(addB.id, by: b, at: t(3)))
        let again = try #require(try kit.added(HouseholdUnitPerson(member: b.member), host: a, at: t(4),
                                               access: Data("b-second".utf8), after: [left.id]))
        #expect(kit.roster([founded, addB, left, again]).view.access(for: b.member) == Data("b-second".utf8))
    }

    // A leaver's shelf is deleted after 30 days, so someone who comes back has a new shelf and their
    // new `added` says how to reach it (plan section 4). An older `link`, which their `left` honoured,
    // must not win over it. (The first `access(for:)` returned any link ahead of any `added`.)
    @Test func afterComingBackAPersonIsReachedByTheNewAddedNotAnOlderLink() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2), access: Data("b-first".utf8)))
        let link = try #require(try kit.link(Data("b-old-link".utf8), by: b, at: t(3)))
        let left = try #require(try kit.left(addB.id, by: b, at: t(4), honoring: [link.id]))
        let newPhone = HouseholdUnitPerson(member: b.member)
        let again = try #require(try kit.added(newPhone, host: a, at: t(6), access: Data("b-new-shelf".utf8), after: [left.id]))
        var roster = kit.roster([founded, addB, link, left, again])
        #expect(roster.view.isCurrent(b.member))
        #expect(roster.view.access(for: b.member) == Data("b-new-shelf".utf8))
        // And a link made after coming back wins again.
        roster.insert([try #require(try kit.link(Data("b-newest-link".utf8), by: newPhone, at: t(7)))])
        #expect(roster.view.access(for: b.member) == Data("b-newest-link".utf8))
    }

    // MARK: - What a phone that is out can still do

    // Rule 2 at the top of HouseholdRoster.swift. A takes B out and honours nothing. B's phone then
    // signs a `takenOut` of C, an `added` of D, and a `left` for its own `added` whose honoured list
    // names both. The `left` counts ("a phone may always end its own added"), and its list is not
    // used, because another phone has already ended the same `added`. (The first evaluator let any
    // counting ending honour a statement, so the late `left` put C out and D in.)
    @Test func aPhoneThatIsOutCannotHonourItsOwnLateStatementsBackInWithALeft() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let d = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let aTakesB = try #require(try kit.takenOut(addB.id, by: a, at: t(10), honoring: []))
        let settled = kit.roster([founded, addB, addC, aTakesB])
        #expect(settled.view.currentMembers == [a.member, c.member].sorted())

        let bTakesC = try #require(try kit.takenOut(addC.id, by: b, at: t(11)))
        let bAddsD = try #require(try kit.added(d, host: b, at: t(12)))
        let bLeft = try #require(try kit.left(addB.id, by: b, at: t(13), honoring: [bTakesC.id, bAddsD.id]))
        let roster = kit.roster([founded, addB, addC, aTakesB, bTakesC, bAddsD, bLeft])
        #expect(!roster.view.isCurrent(b.member))
        #expect(roster.view.isCurrent(c.member))
        #expect(!roster.view.isCurrent(d.member))
        #expect(!roster.view.validStatements.contains(bTakesC.id))
        #expect(!roster.view.validStatements.contains(bAddsD.id))
        #expect(roster.view.validStatements.contains(bLeft.id))
        // The same with stamps that claim the late statements came first.
        let early = try #require(try kit.takenOut(addC.id, by: b, at: t(4)))
        let earlyLeft = try #require(try kit.left(addB.id, by: b, at: t(5), honoring: [early.id]))
        #expect(kit.roster([founded, addB, addC, aTakesB, early, earlyLeft]).view.isCurrent(c.member))
    }

    // Rule 2: "a phone that left cannot sign a second `left` that honours something new", once
    // another phone has countersigned the first.
    @Test func aSecondLeftAfterACountersignChangesNothing() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let d = HouseholdUnitPerson()
        let e = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let addD = try #require(try kit.added(d, host: b, at: t(4)))
        var roster = kit.roster([founded, addB, addC, addD])
        // B leaves, honouring what B's phone signed. A learns of it and countersigns.
        let left = try #require(try kit.left(addB.id, by: b, at: t(5), honoring: roster.honoredStatements(signedBy: b.device)))
        roster.insert([left])
        #expect(roster.view.currentMembers == [a.member, c.member, d.member].sorted())
        #expect(roster.view.memberships.first { $0.addID == addB.id }?.endedBy.isEmpty == true)
        let countersign = try #require(try kit.takenOut(addB.id, by: a, at: t(6),
                                                        honoring: roster.honoredStatements(signedBy: b.device)))
        roster.insert([countersign])
        #expect(roster.view.currentMembers == [a.member, c.member, d.member].sorted())
        #expect(roster.view.memberships.first { $0.addID == addB.id }?.endedBy == [a.member])
        let settled = roster.view

        // Months later B's phone signs more, and a second `left` that honours it.
        let lateAdd = try #require(try kit.added(e, host: b, at: t(7)))
        let lateTakeOut = try #require(try kit.takenOut(addC.id, by: b, at: t(8)))
        let secondLeft = try #require(try kit.left(addB.id, by: b, at: t(9), honoring: [addD.id, lateAdd.id, lateTakeOut.id]))
        roster.insert([lateAdd, lateTakeOut, secondLeft])
        #expect(roster.view.currentMembers == settled.currentMembers)
        #expect(!roster.view.isCurrent(e.member))
        #expect(roster.view.isCurrent(c.member))
        #expect(roster.view.isCurrent(d.member))
        #expect(!roster.view.validStatements.contains(lateAdd.id))
        #expect(!roster.view.validStatements.contains(lateTakeOut.id))
        #expect(roster.view.endedDigest == settled.endedDigest)
    }

    // Rule 2: a phone's "own list of what stays honoured is used only until another phone has ended
    // the same `added` too. From then on only other phones' lists decide". A added V; V added P3; P3
    // added P4 and P5. P4 takes V out and honours V's `added` of P3; P5 and P3 countersign with the
    // same list. V's phone then signs a `left` whose list leaves out its `added` of P3. Everyone who
    // ended V hangs on that `added`, and still V's own list does not decide it: nothing changes.
    // (An earlier evaluator let the late `left` cancel P3, P4, P5 and all three `takenOut`s. Found
    // by the seeded fuzz in HouseholdUnitRosterAttackTests.)
    @Test func aLeftSignedAfterBeingTakenOutCannotCancelThePeopleThatPhoneAdded() throws {
        let (kit, a, founded) = try house()
        let v = HouseholdUnitPerson()
        let p2 = HouseholdUnitPerson(), p3 = HouseholdUnitPerson(), p4 = HouseholdUnitPerson(), p5 = HouseholdUnitPerson()
        let addV = try #require(try kit.added(v, host: a, at: t(2)))
        let addP2 = try #require(try kit.added(p2, host: a, at: t(3)))
        let addP3 = try #require(try kit.added(p3, host: v, at: t(4)))
        let addP4 = try #require(try kit.added(p4, host: p3, at: t(5)))
        let addP5 = try #require(try kit.added(p5, host: p3, at: t(6)))
        var roster = kit.roster([founded, addV, addP2, addP3, addP4, addP5])
        let honored = roster.honoredStatements(signedBy: v.device)
        #expect(honored == [addP3.id])
        for (signer, n) in [(p4, UInt64(10)), (p5, 11), (p3, 12)] {
            roster.insert([try #require(try kit.takenOut(addV.id, by: signer, at: t(n), honoring: honored))])
        }
        let settled = roster.view
        #expect(settled.currentMembers == [a.member, p2.member, p3.member, p4.member, p5.member].sorted())
        #expect(settled.memberships.first { $0.addID == addV.id }?.endedBy.count == 3)

        let lateLeft = try #require(try kit.left(addV.id, by: v, at: t(20), honoring: [founded.id, addV.id, addP2.id]))
        roster.insert([lateLeft])
        #expect(!roster.view.isCurrent(v.member))
        #expect(roster.view.currentMembers == settled.currentMembers)
        #expect(roster.view.validStatements.contains(addP3.id))
        #expect(roster.view.memberships.first { $0.addID == addV.id }?.endedBy.count == 3)
        #expect(roster.view.everMembers.count == 6)
        // With one honest ending by one phone downstream of V it is the same.
        let single = try #require(try kit.takenOut(addV.id, by: p4, at: t(10), honoring: honored))
        let one = kit.roster([founded, addV, addP2, addP3, addP4, addP5, single, lateLeft])
        #expect(one.view.currentMembers == settled.currentMembers)
    }

    // Rule 2, the other half, written down so a change is seen: until another phone has ended the
    // same `added`, the leaver's own lists decide, a second one included. That is why a phone that
    // learns of a `left` countersigns it.
    @Test func untilSomeoneCountersignsALeaversOwnListsDecide() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let e = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let left = try #require(try kit.left(addB.id, by: b, at: t(5), honoring: []))
        let lateAdd = try #require(try kit.added(e, host: b, at: t(7)))
        #expect(!kit.roster([founded, addB, left, lateAdd]).view.isCurrent(e.member))
        let secondLeft = try #require(try kit.left(addB.id, by: b, at: t(9), honoring: [lateAdd.id]))
        let open = kit.roster([founded, addB, left, lateAdd, secondLeft])
        #expect(open.view.isCurrent(e.member))
        // The countersign closes it, whenever it arrives.
        let countersign = try #require(try kit.takenOut(addB.id, by: a, at: t(6), honoring: []))
        let closed = kit.roster([founded, addB, left, lateAdd, secondLeft, countersign])
        #expect(!closed.view.isCurrent(e.member))
        #expect(closed.view.currentMembers == [a.member])
    }

    // Rule 3: "Each keeps the list it was written with, so what neither honours does not count: that
    // can put out people one of them added, which is mended by adding them again, and can never let
    // anyone in." A took B out. B's phone then signs a `takenOut` of A (the two stand together), a
    // `takenOut` of C and an `added` of D. A's list did not name those two, so they do not count: C
    // stays, D is not in. (For a while a ring made A's `takenOut` honour everything B signed.)
    @Test func aRetaliationDoesNotMakeTheRemovedPhonesOtherLateStatementsCount() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let d = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let before = kit.roster([founded, addB, addC])
        let aTakesB = try #require(try kit.takenOut(addB.id, by: a, at: t(10), honoring: before.honoredStatements(signedBy: b.device)))
        let bTakesA = try #require(try kit.takenOut(founded.id, by: b, at: t(11), honoring: before.honoredStatements(signedBy: a.device)))
        let bTakesC = try #require(try kit.takenOut(addC.id, by: b, at: t(12)))
        let bAddsD = try #require(try kit.added(d, host: b, at: t(13)))
        let roster = kit.roster([founded, addB, addC, aTakesB, bTakesA, bTakesC, bAddsD])
        #expect(!roster.view.isCurrent(b.member))
        #expect(!roster.view.isCurrent(a.member))
        #expect(roster.view.isCurrent(c.member))
        #expect(!roster.view.isCurrent(d.member))
        #expect(!roster.view.validStatements.contains(bTakesC.id))
        #expect(!roster.view.validStatements.contains(bAddsD.id))
        #expect(roster.view.currentMembers == [c.member])
    }

    // Rule 3 again, the cost it names, written down so a change is seen: before any third phone has
    // countersigned, a removed phone that answers with a `takenOut` of its remover, honouring only
    // its own `added`, puts out the remover and everyone the remover added. Nobody new gets in. In
    // a household of two that is the end of the household: nobody is left to add anyone.
    @Test func beforeACountersignARetaliationPutsOutTheRemoverAndThoseTheRemoverAdded() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let d = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let before = kit.roster([founded, addB, addC])
        let aTakesB = try #require(try kit.takenOut(addB.id, by: a, at: t(10), honoring: before.honoredStatements(signedBy: b.device)))
        let retaliation = try #require(try kit.takenOut(founded.id, by: b, at: t(500), honoring: [addB.id]))
        let bAddsD = try #require(try kit.added(d, host: b, at: t(501)))
        let roster = kit.roster([founded, addB, addC, aTakesB, retaliation, bAddsD])
        #expect(!roster.view.isCurrent(b.member))
        #expect(!roster.view.isCurrent(d.member))
        #expect(!roster.view.isCurrent(a.member))
        #expect(!roster.view.isCurrent(c.member))
        #expect(roster.view.currentMembers.isEmpty)
        // Two people: the one who was taken out ends the household for the one who stayed.
        let two = kit.roster([founded, addB, aTakesB, retaliation])
        #expect(two.view.currentMembers.isEmpty)
    }

    // Rule 4: "An ending that would cancel the `added` of its own signer defeats itself and does not
    // count." B was added by A. B's `takenOut` of A with an EMPTY list does not honour B's own
    // `added`, so it defeats itself, whether or not A had taken B out first. A and C stay, B is out.
    // (An earlier evaluator looked for rings before rule 4, counted it, and ended with nobody in.)
    @Test func aRetaliationThatDoesNotHonourItsOwnAddedDefeatsItselfEvenInARing() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let before = kit.roster([founded, addB, addC])
        let aTakesB = try #require(try kit.takenOut(addB.id, by: a, at: t(10), honoring: before.honoredStatements(signedBy: b.device)))
        let retaliation = try #require(try kit.takenOut(founded.id, by: b, at: t(500), honoring: []))
        let roster = kit.roster([founded, addB, addC, aTakesB, retaliation])
        #expect(!roster.view.isCurrent(b.member))
        #expect(!roster.view.validStatements.contains(retaliation.id))
        #expect(roster.view.currentMembers == [a.member, c.member].sorted())
        // Every statement that counts was signed by a phone whose own `added` counts.
        for id in roster.view.validStatements {
            let statement = try #require(roster.statements[id])
            #expect(roster.view.memberships.contains { $0.keys.signing == statement.signer && $0.member == statement.signerMember },
                    "a statement counts whose signer was never validly added")
        }
    }

    // Rule 3: "Every other phone countersigns a going at once. From then on an answer by the phone
    // that went does not count". The usual household: the founder A added B and C. A takes B out, C
    // countersigns. B's phone then answers A (honouring its own `added`, so rule 4 does not apply),
    // takes C out, adds D, and signs a `left` that honours all of it. Nothing changes. (An earlier
    // evaluator could not decide C's countersign first, because C's `added` hangs on A, and ended
    // with nobody in.)
    @Test func afterAThirdPhoneCountersignsARemovalTheRemovedPhoneCanDoNothing() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let d = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let before = kit.roster([founded, addB, addC])
        let honored = before.honoredStatements(signedBy: b.device)
        let aTakesB = try #require(try kit.takenOut(addB.id, by: a, at: t(10), honoring: honored))
        let cCountersigns = try #require(try kit.takenOut(addB.id, by: c, at: t(11), honoring: honored))
        let settled = kit.roster([founded, addB, addC, aTakesB, cCountersigns])
        #expect(settled.view.currentMembers == [a.member, c.member].sorted())
        #expect(settled.view.memberships.first { $0.addID == addB.id }?.endedBy == [a.member, c.member])

        // The retaliation honours B's own `added` and nothing else, so rule 4 does not apply to it.
        let bTakesA = try #require(try kit.takenOut(founded.id, by: b, at: t(12), honoring: [addB.id]))
        let bTakesC = try #require(try kit.takenOut(addC.id, by: b, at: t(13)))
        let bAddsD = try #require(try kit.added(d, host: b, at: t(14)))
        let bLeft = try #require(try kit.left(addB.id, by: b, at: t(15), honoring: [bTakesA.id, bTakesC.id, bAddsD.id]))
        let roster = kit.roster([founded, addB, addC, aTakesB, cCountersigns, bTakesA, bTakesC, bAddsD, bLeft])
        #expect(!roster.view.isCurrent(b.member))
        #expect(!roster.view.isCurrent(d.member))
        #expect(roster.view.currentMembers == [a.member, c.member].sorted())
        #expect(!roster.view.validStatements.contains(bTakesA.id))
        #expect(!roster.view.validStatements.contains(bTakesC.id))
        #expect(!roster.view.validStatements.contains(bAddsD.id))
        #expect(roster.view.memberships.first { $0.addID == addB.id }?.endedBy == [a.member, c.member])
        // Answering only one of the two who signed is no better.
        let onlyA = kit.roster([founded, addB, addC, aTakesB, cCountersigns, bTakesA])
        #expect(onlyA.view.currentMembers == [a.member, c.member].sorted())
        let onlyC = kit.roster([founded, addB, addC, aTakesB, cCountersigns, bTakesC])
        #expect(onlyC.view.currentMembers == [a.member, c.member].sorted())
    }

    // The same, where it does hold today: the countersigner does not hang on the remover. B added C
    // and D; C takes D out; B (who is upstream of C) countersigns; D's retaliation against C does
    // not count.
    @Test func aCountersignByAPhoneThatDoesNotHangOnTheRemoverStopsARetaliation() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let d = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: b, at: t(3)))
        let addD = try #require(try kit.added(d, host: b, at: t(4)))
        let cTakesD = try #require(try kit.takenOut(addD.id, by: c, at: t(10)))
        let bCountersigns = try #require(try kit.takenOut(addD.id, by: b, at: t(11)))
        let dTakesC = try #require(try kit.takenOut(addC.id, by: d, at: t(12)))
        let roster = kit.roster([founded, addB, addC, addD, cTakesD, bCountersigns, dTakesC])
        #expect(roster.view.currentMembers == [a.member, b.member, c.member].sorted())
        #expect(!roster.view.validStatements.contains(dTakesC.id))
        // Without the countersign the two stand together and both are out.
        let without = kit.roster([founded, addB, addC, addD, cTakesD, dTakesC])
        #expect(without.view.currentMembers == [a.member, b.member].sorted())
    }

    // Rule 4: "An ending that would cancel the `added` of its own signer defeats itself and does not
    // count." B, whom the founder added, takes the founder out and does not honour its own `added`.
    // Nobody goes: not the founder, not B, and not the bystanders.
    @Test func aTakenOutThatWouldCancelItsOwnSignerDefeatsItselfAndPutsNobodyOut() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let d = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let addD = try #require(try kit.added(d, host: b, at: t(4)))
        let all = [a.member, b.member, c.member, d.member].sorted()
        let emptyList = try #require(try kit.takenOut(founded.id, by: b, at: t(5), honoring: []))
        let roster = kit.roster([founded, addB, addC, addD, emptyList])
        #expect(roster.view.currentMembers == all)
        #expect(!roster.view.validStatements.contains(emptyList.id))
        #expect(roster.view.endedDigest == HouseholdRosterView.empty.endedDigest)
        // Honouring the bystander and not itself is the same.
        let notItself = try #require(try kit.takenOut(founded.id, by: b, at: t(6), honoring: [addC.id]))
        #expect(kit.roster([founded, addB, addC, addD, notItself]).view.currentMembers == all)
        // Further up the chain: D, whom B added, takes the founder out and honours only C.
        let fromBelow = try #require(try kit.takenOut(founded.id, by: d, at: t(7), honoring: [addC.id]))
        #expect(kit.roster([founded, addB, addC, addD, fromBelow]).view.currentMembers == all)
        // With the right list the same statement works.
        let right = try #require(try kit.takenOut(founded.id, by: d, at: t(8), honoring: [addB.id, addC.id]))
        #expect(kit.roster([founded, addB, addC, addD, right]).view.currentMembers == [b.member, c.member, d.member].sorted())
    }

    // MARK: - One person's id on more than one phone (rule 5)

    @Test func aPersonsIdIsTheDigestOfTheirFirstPhone() throws {
        let (kit, a, founded) = try house()
        #expect(a.member == HouseholdMemberID(firstPhone: a.device))
        #expect(founded.signerMember == HouseholdMemberID(firstPhone: founded.signer))
        #expect(HouseholdMemberID(firstPhone: a.device) != HouseholdMemberID(firstPhone: HouseholdUnitPerson().device))
        // A founding statement authored under any other id is not one.
        let body = HouseholdStatementBody.founded(nonce: kit.nonce, agreement: a.keys.agreement, access: nil)
        let other = HouseholdMemberID.random()
        let household = HouseholdStatement.householdID(founder: a.device, member: other, stamp: t(1), body: body)
        let draft = try HouseholdStatement.draft(body: body, household: household, author: other, device: a.device, stamp: t(1))
        #expect(HouseholdStatement(row: try a.sign(draft)) == nil)
    }

    @Test func aSecondPhoneHostedByThePersonsOwnPhoneCounts() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let second = HouseholdUnitPerson(member: b.member)
        let third = HouseholdUnitPerson(member: b.member)
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        // Hosted by the person's own phone, an `added` names the `added` that put the hosting phone in.
        let addSecond = try #require(try kit.added(second, host: b, at: t(3), after: [addB.id]))
        // And a phone hosted by the second, which hangs on it in turn.
        let addThird = try #require(try kit.added(third, host: second, at: t(4), after: [addSecond.id]))
        let roster = kit.roster([founded, addB, addSecond, addThird])
        #expect(roster.view.currentDevices(of: b.member).count == 3)
        #expect(roster.view.currentMembers == [a.member, b.member].sorted())
        #expect(roster.view.validStatements.contains(addSecond.id))
        #expect(roster.view.validStatements.contains(addThird.id))
        // The founder's own second phone, hosted by the founder.
        let foundersSecond = HouseholdUnitPerson(member: a.member)
        let addFoundersSecond = try #require(try kit.added(foundersSecond, host: a, at: t(5), after: [founded.id]))
        #expect(kit.roster([founded, addFoundersSecond]).view.currentDevices(of: a.member).count == 2)
        // Without naming what it hosts from, an own-hosted phone does not count, and disturbs nothing.
        let bare = try #require(try kit.added(HouseholdUnitPerson(member: b.member), host: b, at: t(6)))
        let withBare = kit.roster([founded, addB, addSecond, addThird, bare])
        #expect(!withBare.view.validStatements.contains(bare.id))
        #expect(withBare.view.currentDevices(of: b.member).count == 3)
        // Nor naming some other `added`.
        let wrong = try #require(try kit.added(HouseholdUnitPerson(member: b.member), host: second, at: t(7), after: [addB.id]))
        #expect(!kit.roster([founded, addB, addSecond, addThird, wrong]).view.validStatements.contains(wrong.id))
    }

    @Test func aPhoneAddedUnderTheIdOfSomeoneStillInByAnotherMemberDoesNotCountAndDisturbsNothing() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let d = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let addD = try #require(try kit.added(d, host: b, at: t(4)))
        let honest = kit.roster([founded, addB, addC, addD]).view
        // C makes up a phone and adds it as B's, naming nothing. B's own phone had no part in it.
        let forgedPhone = HouseholdUnitPerson(member: b.member)
        let forged = try #require(try kit.added(forgedPhone, host: c, at: t(5)))
        // The same with a stamp from before B joined, and one from the far future.
        let backdated = try #require(try kit.added(HouseholdUnitPerson(member: b.member), host: c, at: t(0)))
        let postdated = try #require(try kit.added(HouseholdUnitPerson(member: b.member), host: c, at: t(9_000)))
        for extra in [[forged], [backdated], [postdated], [forged, backdated, postdated]] {
            let roster = kit.roster([founded, addB, addC, addD] + extra)
            #expect(!roster.view.isCurrent(device: forgedPhone.device))
            #expect(extra.allSatisfy { !roster.view.validStatements.contains($0.id) })
            #expect(!roster.view.accepts(device: forgedPhone.device, member: b.member, stamp: t(6)))
            // B, B's phone, and D whom B added are exactly as they were.
            #expect(roster.view.memberships == honest.memberships)
            #expect(roster.view.currentDevices(of: b.member) == [b.keys])
            #expect(roster.view.isCurrent(d.member))
            #expect(roster.view.everMembers == honest.everMembers)
            #expect(roster.view.endedDigest == honest.endedDigest)
        }
    }

    @Test func anAddedUnderSomeonesIdMustNameACountingEndingOfEveryOtherPhoneOfTheirs() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let bSecond = HouseholdUnitPerson(member: b.member)
        let c = HouseholdUnitPerson()
        let e = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addSecond = try #require(try kit.added(bSecond, host: b, at: t(3), after: [addB.id]))
        let addC = try #require(try kit.added(c, host: a, at: t(4)))
        let addE = try #require(try kit.added(e, host: a, at: t(5)))
        let base = [founded, addB, addSecond, addC, addE]
        func counts(_ after: [HouseholdItemID], with extra: [HouseholdStatement], host: HouseholdUnitPerson? = nil) throws -> Bool {
            let phone = HouseholdUnitPerson(member: b.member)
            let added = try #require(try kit.added(phone, host: host ?? c, at: t(50), after: after))
            let roster = kit.roster(base + extra + [added])
            // Whatever the answer, a phone of B's that nothing has ended is still in.
            for membership in roster.view.memberships where membership.member == b.member && membership.addID != added.id {
                #expect(membership.endedAt != nil || roster.view.isCurrent(device: membership.keys.signing))
            }
            return roster.view.isCurrent(device: phone.device)
        }
        // An ending that targets somebody else's phone.
        let eTakenOut = try #require(try kit.takenOut(addE.id, by: a, at: t(10)))
        #expect(try counts([eTakenOut.id], with: [eTakenOut]) == false)
        // An id that is no statement at all, and the id of a statement that is not an ending.
        #expect(try counts([.random()], with: []) == false)
        #expect(try counts([addB.id, addSecond.id], with: []) == false)
        // An ending of B's phone that does not count: signed by a stranger, or a `left` forged by C.
        let byStranger = try #require(try kit.takenOut(addB.id, by: HouseholdUnitPerson(), at: t(11)))
        let forgedLeft = try #require(try kit.left(addB.id, by: c, at: t(12)))
        #expect(try counts([byStranger.id, forgedLeft.id], with: [byStranger, forgedLeft]) == false)
        // A real ending of one of B's two phones: the other is still in.
        let firstTakenOut = try #require(try kit.takenOut(addB.id, by: a, at: t(13), honoring: [addSecond.id]))
        #expect(try counts([firstTakenOut.id], with: [firstTakenOut]) == false)
        // Nothing named, with both of B's phones ended.
        let secondTakenOut = try #require(try kit.takenOut(addSecond.id, by: a, at: t(14)))
        #expect(try counts([], with: [firstTakenOut, secondTakenOut]) == false)
        // Both named: it counts, whoever in the household hosts it.
        #expect(try counts([firstTakenOut.id, secondTakenOut.id], with: [firstTakenOut, secondTakenOut]) == true)
        #expect(try counts([secondTakenOut.id, firstTakenOut.id, .random()], with: [firstTakenOut, secondTakenOut], host: e) == true)
        // Named, but the endings themselves have not reached this phone yet: not yet.
        #expect(try counts([firstTakenOut.id, secondTakenOut.id], with: [firstTakenOut]) == false)
    }

    // Rule 5: a phone not hosted by the person's own phone counts only if "its `added` names an
    // ending of every other phone of theirs that counts". B is in on two phones: the first, and a
    // second that the first hosted. C takes out the SECOND only, and then adds a phone of C's own
    // under B's id, naming that one ending. It does not name an ending of B's first phone, so it
    // does not count, and B's first phone is untouched. (An earlier evaluator weighed how many
    // endings each named, 1 against 0: the forged phone held and B's real phone was cancelled.)
    @Test func aPhoneUnderSomeonesIdMustNameAnEndingOfTheirFirstPhoneTooWhileItIsIn() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let bSecond = HouseholdUnitPerson(member: b.member)
        let c = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addSecond = try #require(try kit.added(bSecond, host: b, at: t(3), after: [addB.id]))
        let addC = try #require(try kit.added(c, host: a, at: t(4)))
        let cTakesSecond = try #require(try kit.takenOut(addSecond.id, by: c, at: t(5)))
        let settled = kit.roster([founded, addB, addSecond, addC, cTakesSecond])
        #expect(settled.view.currentDevices(of: b.member) == [b.keys])
        let forgedPhone = HouseholdUnitPerson(member: b.member)
        let forged = try #require(try kit.added(forgedPhone, host: c, at: t(6), after: [cTakesSecond.id]))
        let roster = kit.roster([founded, addB, addSecond, addC, cTakesSecond, forged])
        #expect(!roster.view.isCurrent(device: bSecond.device))
        #expect(roster.view.isCurrent(device: b.device))
        #expect(roster.view.validStatements.contains(addB.id))
        #expect(!roster.view.isCurrent(device: forgedPhone.device))
        #expect(!roster.view.validStatements.contains(forged.id))
        #expect(roster.view.currentDevices(of: b.member) == [b.keys])
        #expect(!roster.view.accepts(device: forgedPhone.device, member: b.member, stamp: t(7)))
        #expect(roster.view.memberships == settled.view.memberships)
    }

    @Test func aPhoneUnderSomeonesIdNamesAnEndingOfEachOfTheirPhones() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let bSecond = HouseholdUnitPerson(member: b.member)
        let c = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addSecond = try #require(try kit.added(bSecond, host: b, at: t(3), after: [addB.id]))
        let addC = try #require(try kit.added(c, host: a, at: t(4)))
        let firstTakenOut = try #require(try kit.takenOut(addB.id, by: a, at: t(5), honoring: [addSecond.id]))
        let secondTakenOut = try #require(try kit.takenOut(addSecond.id, by: a, at: t(6)))
        let base = [founded, addB, addSecond, addC, firstTakenOut, secondTakenOut]
        let both = HouseholdUnitPerson(member: b.member)
        let namesBoth = try #require(try kit.added(both, host: c, at: t(7), after: [firstTakenOut.id, secondTakenOut.id]))
        #expect(kit.roster(base + [namesBoth]).view.isCurrent(device: both.device))
        let firstOnly = HouseholdUnitPerson(member: b.member)
        let namesFirst = try #require(try kit.added(firstOnly, host: c, at: t(8), after: [firstTakenOut.id]))
        #expect(!kit.roster(base + [namesFirst]).view.isCurrent(device: firstOnly.device))
        let secondOnly = HouseholdUnitPerson(member: b.member)
        let namesSecond = try #require(try kit.added(secondOnly, host: c, at: t(9), after: [secondTakenOut.id]))
        #expect(!kit.roster(base + [namesSecond]).view.isCurrent(device: secondOnly.device))
    }

    @Test func someoneWhoIsOutMayBeAddedAgainUnderTheirIdByAnyone() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        // A lost phone: someone takes it out, and then anyone adds the new one under the old id.
        let takenOut = try #require(try kit.takenOut(addB.id, by: a, at: t(4)))
        let newPhone = HouseholdUnitPerson(member: b.member)
        let again = try #require(try kit.added(newPhone, host: c, at: t(5), after: [takenOut.id]))
        let roster = kit.roster([founded, addB, addC, takenOut, again])
        #expect(roster.view.isCurrent(device: newPhone.device))
        #expect(!roster.view.isCurrent(device: b.device))
        #expect(roster.view.currentDevices(of: b.member) == [newPhone.keys])
        #expect(roster.view.everMembers.count == 3)
        // No stamp is consulted: the same statement stamped before the ending it names reads the same.
        let oddStamp = try #require(try kit.added(newPhone, host: c, at: t(1), after: [takenOut.id]))
        #expect(kit.roster([founded, addB, addC, takenOut, oddStamp]).view.isCurrent(device: newPhone.device))
    }

    // B's first phone was lost and taken out, and B came back on a new phone whose `added` names
    // that ending. Later the old phone turns up and another member adds it again.
    @Test func puttingAPersonsFirstPhoneBackDoesNotPutTheirOtherPhoneOut() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let c = HouseholdUnitPerson()
        let d = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let takenOut = try #require(try kit.takenOut(addB.id, by: a, at: t(4)))
        let newPhone = HouseholdUnitPerson(member: b.member)
        let again = try #require(try kit.added(newPhone, host: c, at: t(5), after: [takenOut.id]))
        let addD = try #require(try kit.added(d, host: newPhone, at: t(6)))
        let base = [founded, addB, addC, takenOut, again, addD]
        let settled = kit.roster(base)
        #expect(settled.view.isCurrent(device: newPhone.device))
        #expect(settled.view.isCurrent(d.member))

        // Naming nothing: it does not name its own earlier ending, so it does not count. The newer
        // phone stays, and so does everyone it added.
        let bare = try #require(try kit.added(b, host: c, at: t(7)))
        let withBare = kit.roster(base + [bare])
        #expect(!withBare.view.validStatements.contains(bare.id))
        #expect(!withBare.view.isCurrent(device: b.device))
        #expect(withBare.view.isCurrent(device: newPhone.device))
        #expect(withBare.view.isCurrent(d.member))
        #expect(withBare.view.memberships == settled.view.memberships)

        // Hosted by B's own new phone, naming the `added` it hosts from, the old one is in beside it.
        let byOwnPhone = try #require(try kit.added(b, host: newPhone, at: t(8), after: [again.id]))
        let both = kit.roster(base + [byOwnPhone])
        #expect(both.view.currentDevices(of: b.member).count == 2)
        #expect(both.view.isCurrent(d.member))

        // Naming its own earlier ending but nothing of the newer phone (which has no ending to name):
        // neither shows it came after the other, and both give way. Honest software cannot write
        // this (`makeAddRequest` refuses while the person is in on another phone). The person is
        // out and can be added again; nobody else's membership moves.
        let named = try #require(try kit.added(b, host: c, at: t(9), after: [takenOut.id]))
        let clash = kit.roster(base + [named])
        #expect(!clash.view.isCurrent(device: b.device))
        #expect(!clash.view.isCurrent(device: newPhone.device))
        #expect(!clash.view.isCurrent(b.member))
        #expect(clash.view.isCurrent(a.member))
        #expect(clash.view.isCurrent(c.member))
        // D, whom the newer phone added, goes with it: an `added` that does not count hosts nobody.
        // A member can already take both out one by one; this is that, in one statement.
        #expect(!clash.view.isCurrent(d.member))
        // With nobody else of theirs in, the first phone goes back in once it names its earlier ending.
        let alone = kit.roster([founded, addB, addC, takenOut, named])
        #expect(alone.view.isCurrent(device: b.device))
        // Naming nothing, it does not: it has to name its own earlier ending.
        #expect(!kit.roster([founded, addB, addC, takenOut, bare]).view.isCurrent(device: b.device))
    }

    // MARK: - Bounds

    @Test func aFullRosterDropsWhatDoesNotCountToMakeRoom() throws {
        let (kit, a, founded) = try house()
        let stranger = HouseholdUnitPerson()
        var roster = kit.roster([founded])
        var junk: [HouseholdStatement] = []
        for n in 0 ..< HouseholdBounds.maxRosterStatements - 1 {
            junk.append(try #require(try kit.link(Data("junk\(n)".utf8), by: stranger, at: t(UInt64(100 + n)))))
        }
        #expect(roster.insert(junk) == HouseholdBounds.maxRosterStatements - 1)
        #expect(roster.statements.count == HouseholdBounds.maxRosterStatements)
        #expect(roster.view.validStatements == [founded.id])
        // A real statement still gets in, and still counts.
        let b = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        #expect(roster.insert([addB]) == 1)
        #expect(roster.view.isCurrent(b.member))
        #expect(roster.statements[founded.id] != nil)
        #expect(roster.statements.count <= HouseholdBounds.maxRosterStatements)
        let left = try #require(try kit.left(addB.id, by: b, at: t(3)))
        roster.insert(junk)
        #expect(roster.insert([left]) == 1)
        #expect(!roster.view.isCurrent(b.member))
    }

    @Test func anHonouredListPutsWhatMattersFirstAndNeverRunsPastItsBound() throws {
        let (kit, a, founded) = try house()
        let b = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        var statements = [founded, addB]
        var newestLink: HouseholdStatement?
        for n in 0 ..< 200 {
            let link = try #require(try kit.link(Data("link\(n)".utf8), by: a, at: t(UInt64(100 + n))))
            statements.append(link)
            newestLink = link
        }
        let roster = kit.roster(statements)
        let honored = roster.honoredStatements(signedBy: a.device)
        #expect(honored.count <= HouseholdBounds.maxHonoredStatements)
        // The founding and the `added` are there, and of 200 links only the newest: older ones say nothing any more.
        #expect(honored.contains(founded.id))
        #expect(honored.contains(addB.id))
        #expect(honored.last == newestLink?.id)
        #expect(honored.count == 3)
        #expect(roster.honoredStatements(signedBy: a.device, alsoHonoring: [addB.id, .random()]).count == 5)
        // A body written with more than the bound is cut, not refused, and still reads.
        let long = (0 ..< 200).map { _ in HouseholdItemID.random() }
        let cut = try #require(try kit.takenOut(addB.id, by: a, at: t(900), honoring: long))
        #expect(cut.ending?.honored.count == HouseholdBounds.maxHonoredStatements)
    }

    @Test func aRosterHoldsNoMoreThanItsBound() throws {
        let (kit, a, founded) = try house()
        var statements = [founded]
        for n in 0 ..< HouseholdBounds.maxRosterStatements + 20 {
            statements.append(try #require(try kit.link(Data("l\(n)".utf8), by: a, at: t(UInt64(100 + n)))))
        }
        var roster = HouseholdRoster(household: kit.household)
        #expect(roster.insert(statements) == HouseholdBounds.maxRosterStatements)
        #expect(roster.statements.count == 512)
        #expect(roster.view.isCurrent(a.member))
    }
}
