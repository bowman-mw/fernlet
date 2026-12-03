// HouseholdUnitRosterAttackTests.swift
// The roster read against what a phone that is OUT, or was never in, can sign. Honest households are
// built at random, one person is taken out, and then that person's phone signs whatever it likes.
// What must hold however the statements are read (the rules at the top of HouseholdRoster.swift):
//   - nobody gets IN by it: no phone is current afterwards that was not before;
//   - the removed phone stays out;
//   - every statement that counts was signed by a phone whose own `added` counts;
//   - nothing somebody outside the household signs changes anything.

import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdUnitRosterAttackTests {
    private func t(_ n: UInt64) -> HouseholdStamp {
        HouseholdStamp(milliseconds: 1_800_000_000_000 + n * 1_000, counter: 0, tieBreak: n)
    }

    /// An honest household: a founder and some people, each added by someone who was in.
    private struct World {
        let kit: HouseholdUnitRosterKit
        var people: [HouseholdUnitPerson]
        var addOf: [Data: HouseholdStatement]
        var statements: [HouseholdStatement]
        var roster: HouseholdRoster
        var clock: UInt64
    }

    private func world(size: Int, using generator: inout HouseholdUnitSeededGenerator) throws -> World {
        let kit = HouseholdUnitRosterKit(foundedAt: t(1))
        let founded = try #require(try kit.founded())
        var world = World(kit: kit, people: [kit.founder], addOf: [kit.founder.device: founded], statements: [founded],
                          roster: kit.roster([founded]), clock: 2)
        for _ in 0 ..< size {
            let host = world.people[Int.random(in: 0 ..< world.people.count, using: &generator)]
            let person = HouseholdUnitPerson()
            let added = try #require(try kit.added(person, host: host, at: t(world.clock)))
            world.clock += 1
            world.people.append(person)
            world.addOf[person.device] = added
            world.statements.append(added)
            world.roster.insert([added])
        }
        return world
    }

    /// `remover` takes `victim` out as an honest phone does, and `countersigners` do the same after.
    private func takeOut(_ victim: HouseholdUnitPerson, by remover: HouseholdUnitPerson,
                         countersigners: [HouseholdUnitPerson], in world: inout World) throws {
        for signer in [remover] + countersigners {
            let target = try #require(world.addOf[victim.device])
            let ending = try #require(try world.kit.takenOut(target.id, by: signer, at: t(world.clock),
                                                             honoring: world.roster.honoredStatements(signedBy: victim.device)))
            world.clock += 1
            world.statements.append(ending)
            world.roster.insert([ending])
        }
    }

    /// Whatever the phone of someone who is out might sign.
    private func attack(by attacker: HouseholdUnitPerson, in world: World,
                        using generator: inout HouseholdUnitSeededGenerator) throws -> [HouseholdStatement] {
        var signed: [HouseholdStatement] = []
        let kit = world.kit
        func stamp(_ generator: inout HouseholdUnitSeededGenerator) -> HouseholdStamp {
            t(UInt64.random(in: 0 ... world.clock + 50, using: &generator))
        }
        func someIDs(_ generator: inout HouseholdUnitSeededGenerator) -> [HouseholdItemID] {
            let pool = world.statements.map(\.id) + signed.map(\.id)
            return pool.filter { _ in Bool.random(using: &generator) }
        }
        for _ in 0 ..< Int.random(in: 1 ... 5, using: &generator) {
            switch Int.random(in: 0 ..< 6, using: &generator) {
            case 0, 1:
                let target = world.statements.filter { $0.addition != nil }.randomElement(using: &generator)
                if let target, let made = try kit.takenOut(target.id, by: attacker, at: stamp(&generator), honoring: someIDs(&generator)) {
                    signed.append(made)
                }
            case 2:
                if let own = world.addOf[attacker.device],
                   let made = try kit.left(own.id, by: attacker, at: stamp(&generator), honoring: someIDs(&generator)) {
                    signed.append(made)
                }
            case 3:
                if let made = try kit.added(HouseholdUnitPerson(), host: attacker, at: stamp(&generator)) { signed.append(made) }
            case 4:
                // A phone of the attacker's own under somebody else's id, naming whatever endings exist.
                let other = world.people.randomElement(using: &generator) ?? attacker
                let endings = (world.statements + signed).filter { $0.ending != nil }.map(\.id)
                if let made = try kit.added(HouseholdUnitPerson(member: other.member), host: attacker, at: stamp(&generator),
                                            after: Array(endings.shuffled(using: &generator).prefix(24))) {
                    signed.append(made)
                }
            default:
                if let made = try kit.link(Data("x".utf8), by: attacker, at: stamp(&generator)) { signed.append(made) }
            }
        }
        return signed
    }

    private func everyCountingStatementHasACountingSigner(_ roster: HouseholdRoster, includingEndings: Bool) -> Bool {
        roster.view.validStatements.allSatisfy { id in
            guard let statement = roster.statements[id] else { return false }
            if !includingEndings, statement.ending != nil { return true }
            return roster.view.memberships.contains { $0.keys.signing == statement.signer && $0.member == statement.signerMember }
        }
    }

    // MARK: - Somebody outside

    // `aPhoneThatAddsItselfAndTakesTheFounderOutChangesNothing` below writes out the smallest case
    // this once found.
    @Test func nothingAnOutsiderSignsChangesTheRoster() throws {
        var generator = HouseholdUnitSeededGenerator(seed: 11)
        var changed = 0
        for round in 0 ..< 60 {
            var world = try world(size: Int.random(in: 1 ... 6, using: &generator), using: &generator)
            if world.people.count > 2, round % 2 == 0 {
                try takeOut(world.people[2], by: world.people[1], countersigners: [], in: &world)
            }
            let before = world.roster.view
            // An outsider with a phone of their own, and one borrowing a member's id.
            let outsiders = [HouseholdUnitPerson(), HouseholdUnitPerson(member: world.people[0].member),
                             HouseholdUnitPerson(member: world.people[world.people.count - 1].member)]
            var junk: [HouseholdStatement] = []
            for outsider in outsiders {
                junk += try attack(by: outsider, in: world, using: &generator)
                // And adding themselves, hosted by themselves.
                if let selfAdded = try world.kit.added(outsider, host: outsider, at: t(3)) { junk.append(selfAdded) }
            }
            var roster = world.roster
            roster.insert(junk.shuffled(using: &generator))
            if roster.view != before { changed += 1 }
        }
        #expect(changed == 0, "in \(changed) of 60 households an outsider's statements changed the roster")
    }

    // MARK: - Somebody who was taken out

    // What must never happen: a phone that was out before the attacker's statements is in after
    // them, or a phone that was never in is in. Signed at random as the phone that was taken out,
    // with and without countersigns.
    @Test func aPhoneThatWasTakenOutCannotPutAnyoneInOrItselfBack() throws {
        var generator = HouseholdUnitSeededGenerator(seed: 23)
        var gotIn = 0
        var cameBack = 0
        for _ in 0 ..< 250 {
            var world = try world(size: Int.random(in: 2 ... 6, using: &generator), using: &generator)
            let victim = world.people[Int.random(in: 1 ..< world.people.count, using: &generator)]
            let others = world.people.filter { $0.device != victim.device }
            let remover = try #require(others.randomElement(using: &generator))
            let countersigners = others.filter { $0.device != remover.device && Bool.random(using: &generator) }
            try takeOut(victim, by: remover, countersigners: Array(countersigners.prefix(2)), in: &world)
            guard !world.roster.view.isCurrent(device: victim.device) else { continue }
            let before = Set(world.roster.view.currentDevices.map(\.signing))

            let late = try attack(by: victim, in: world, using: &generator)
            var roster = world.roster
            roster.insert(late.shuffled(using: &generator))
            let after = Set(roster.view.currentDevices.map(\.signing))
            if !after.isSubset(of: before) { gotIn += 1 }
            if roster.view.isCurrent(device: victim.device) { cameBack += 1 }
        }
        #expect(gotIn == 0, "a phone that was out put a phone in, in \(gotIn) of 250 households")
        #expect(cameBack == 0, "a phone that was out came back, in \(cameBack) of 250 households")
    }

    // Rule 1: "A statement counts when the phone that signed it was validly added". The one stated
    // exception is an ending that stands in a dispute (rule 3): it may stand although its own
    // signer's `added` ends up not counting, because everyone named in a dispute stays out. So the
    // invariant is asserted for everything that is not an ending.
    @Test func everyStatementThatCountsAndIsNotAnEndingWasSignedByAPhoneWhoseAddedCounts() throws {
        var generator = HouseholdUnitSeededGenerator(seed: 37)
        var broken = 0
        for _ in 0 ..< 250 {
            var world = try world(size: Int.random(in: 2 ... 6, using: &generator), using: &generator)
            let victim = world.people[Int.random(in: 1 ..< world.people.count, using: &generator)]
            let others = world.people.filter { $0.device != victim.device }
            let remover = try #require(others.randomElement(using: &generator))
            try takeOut(victim, by: remover, countersigners: [], in: &world)
            #expect(everyCountingStatementHasACountingSigner(world.roster, includingEndings: true))
            var roster = world.roster
            roster.insert(try attack(by: victim, in: world, using: &generator))
            if !everyCountingStatementHasACountingSigner(roster, includingEndings: false) { broken += 1 }
        }
        #expect(broken == 0, "in \(broken) of 250 households a statement counted whose signer was not validly added")
    }

    // Rule 1: a removed phone's later statement "is not on the list" and does not count; rule 3:
    // letting "a person who was taken out put themselves back by signing one more statement" is "the
    // one outcome that must not happen". The founder A added B, C and D. C takes B out with an
    // honest list and D countersigns. B's phone then signs ONE statement: a `takenOut` of A that
    // honours B's own `added` (so it is not self-defeating) and nothing else. It does not count and
    // changes nothing. (An earlier evaluator cancelled everything left open when a round stalled:
    // B was in again and C and D were not members at all.)
    @Test func aRemovedPhonesTakenOutOfTheFounderNeitherPutsItBackNorPutsAnyoneOut() throws {
        let kit = HouseholdUnitRosterKit(foundedAt: t(1))
        let a = kit.founder
        let founded = try #require(try kit.founded())
        let b = HouseholdUnitPerson(), c = HouseholdUnitPerson(), d = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let addD = try #require(try kit.added(d, host: a, at: t(4)))
        let before = kit.roster([founded, addB, addC, addD])
        let honored = before.honoredStatements(signedBy: b.device)
        let cTakesB = try #require(try kit.takenOut(addB.id, by: c, at: t(5), honoring: honored))
        let dCountersigns = try #require(try kit.takenOut(addB.id, by: d, at: t(6), honoring: honored))
        let settled = kit.roster([founded, addB, addC, addD, cTakesB, dCountersigns])
        #expect(settled.view.currentMembers == [a.member, c.member, d.member].sorted())
        #expect(settled.view.memberships.first { $0.addID == addB.id }?.endedBy == [c.member, d.member])

        let late = try #require(try kit.takenOut(founded.id, by: b, at: t(7), honoring: [addB.id]))
        let roster = kit.roster([founded, addB, addC, addD, cTakesB, dCountersigns, late])
        #expect(!roster.view.isCurrent(b.member))
        #expect(roster.view.currentMembers == [a.member, c.member, d.member].sorted())
        #expect(!roster.view.validStatements.contains(late.id))
        #expect(roster.view.validStatements.contains(cTakesB.id))
        #expect(roster.view.everMembers.count == 4)
        #expect(roster.view == settled.view)
    }

    // A phone that no chain of `added`s leads back to the founding was never in, whatever it signs:
    // a phone that adds itself, or two that add each other. With a `takenOut` of the founder on top,
    // nothing changes. (An earlier evaluator kept a self-added phone's statements open, and the
    // stall that followed cancelled every `added` the founder had signed.)
    @Test func aPhoneThatAddsItselfAndTakesTheFounderOutChangesNothing() throws {
        let kit = HouseholdUnitRosterKit(foundedAt: t(1))
        let a = kit.founder
        let founded = try #require(try kit.founded())
        let b = HouseholdUnitPerson(), c = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: b, at: t(3)))
        let before = kit.roster([founded, addB, addC]).view
        #expect(before.currentMembers.count == 3)

        let outsider = HouseholdUnitPerson()
        let selfAdded = try #require(try kit.added(outsider, host: outsider, at: t(4)))
        // The self-added phone alone changes nothing.
        #expect(kit.roster([founded, addB, addC, selfAdded]).view == before)
        let takesFounder = try #require(try kit.takenOut(founded.id, by: outsider, at: t(5)))
        let roster = kit.roster([founded, addB, addC, selfAdded, takesFounder])
        #expect(!roster.view.isCurrent(outsider.member))
        #expect(roster.view == before)
        #expect(roster.view.currentMembers.count == 3)
        // Two outsiders adding each other are the same.
        let other = HouseholdUnitPerson()
        let first = try #require(try kit.added(other, host: outsider, at: t(6)))
        let second = try #require(try kit.added(outsider, host: other, at: t(7)))
        let byOther = try #require(try kit.takenOut(founded.id, by: other, at: t(8)))
        #expect(kit.roster([founded, addB, addC, first, second, byOther]).view == before)
    }

    // ENGINE FINDING: HouseholdRoster.swift, `decide(_:)` (an ending signed by the phone it ends
    // takes its target's standing at once) with `supports(_:_:)`, `endings(of:)` and `resolveStall()`
    // (open endings by other phones are set aside, and are then not "in play"). Rule 2: a phone's
    // "own list of what stays honoured is used only until another phone has ended the same `added`
    // too". What must never happen: a phone that was never in is in; a member whom no counting
    // ending names loses their membership through statements of a phone that was out.
    //
    // The founder A added B, C and D, as in most households. B takes A out with an honest list; C
    // and D countersign. A's phone then signs two statements: an `added` of a new phone X, and a
    // `left` for the founding whose list names only that `added`. B, C and D were all put in by A, so
    // their endings of A cannot be decided before their own `added`s; those wait on what ends the
    // founding; the stall sets the three `takenOut`s aside; and then A's own `left` is the only
    // ending in play, so its list decides: the `added`s of B, C and D are cancelled, their
    // `takenOut`s with them, and the `added` of X, which the `left` honours, counts. Everyone is
    // gone and a phone of the removed founder's choosing is in, against three signed removals.
    // The same holds for anyone taken out only by people downstream of them (the seeded sweep found
    // it as "a phone that was never in is in" for 8 of 4,800 random households, and as a forged
    // phone under the founder's own id).
    @Test func aRemovedFounderCannotCancelEveryoneAndPutAPhoneInWithALateLeft() throws {
        let kit = HouseholdUnitRosterKit(foundedAt: t(1))
        let a = kit.founder
        let founded = try #require(try kit.founded())
        let b = HouseholdUnitPerson(), c = HouseholdUnitPerson(), d = HouseholdUnitPerson()
        let addB = try #require(try kit.added(b, host: a, at: t(2)))
        let addC = try #require(try kit.added(c, host: a, at: t(3)))
        let addD = try #require(try kit.added(d, host: a, at: t(4)))
        var roster = kit.roster([founded, addB, addC, addD])
        let honored = roster.honoredStatements(signedBy: a.device)
        #expect(Set(honored) == [founded.id, addB.id, addC.id, addD.id])
        for (signer, n) in [(b, UInt64(10)), (c, 11), (d, 12)] {
            roster.insert([try #require(try kit.takenOut(founded.id, by: signer, at: t(n), honoring: honored))])
        }
        let settled = roster.view
        #expect(settled.currentMembers == [b.member, c.member, d.member].sorted())
        #expect(settled.memberships.first { $0.addID == founded.id }?.endedBy.count == 3)

        let x = HouseholdUnitPerson()
        let addX = try #require(try kit.added(x, host: a, at: t(20)))
        let lateLeft = try #require(try kit.left(founded.id, by: a, at: t(21), honoring: [addX.id]))
        roster.insert([addX, lateLeft])
        #expect(!roster.view.isCurrent(a.member))
        withKnownIssue("a removed founder's late left cancels every member and honours a new phone in") {
            #expect(!roster.view.isCurrent(x.member))
            #expect(!roster.view.validStatements.contains(addX.id))
            #expect(roster.view.currentMembers == settled.currentMembers)
            #expect(roster.view.memberships.first { $0.addID == founded.id }?.endedBy.count == 3)
        }
    }

    // What must never happen (three or more people): a member who is in, and whom no counting ending
    // names, loses their membership because of statements signed only by a phone that was out, once
    // two other members have countersigned that phone's removal.
    @Test func afterTwoCountersignsARemovedPhonePutsNobodyOut() throws {
        var generator = HouseholdUnitSeededGenerator(seed: 41)
        var putOut = 0
        var households = 0
        for _ in 0 ..< 300 {
            var world = try world(size: Int.random(in: 3 ... 6, using: &generator), using: &generator)
            let victim = world.people[Int.random(in: 1 ..< world.people.count, using: &generator)]
            let others = world.people.filter { $0.device != victim.device }
            let remover = try #require(others.randomElement(using: &generator))
            let countersigners = Array(others.filter { $0.device != remover.device }.shuffled(using: &generator).prefix(2))
            try takeOut(victim, by: remover, countersigners: countersigners, in: &world)
            guard world.roster.view.memberships.first(where: { $0.keys.signing == victim.device })?.endedBy.count ?? 0 >= 2 else { continue }
            households += 1
            let before = Set(world.roster.view.currentDevices.map(\.signing))
            var roster = world.roster
            roster.insert(try attack(by: victim, in: world, using: &generator).shuffled(using: &generator))
            let after = Set(roster.view.currentDevices.map(\.signing))
            if !before.isSubset(of: after) { putOut += 1 }
        }
        #expect(households > 100)
        // ENGINE FINDING: the one household this seed finds is written out as
        // `aLeftSignedAfterBeingTakenOutCannotCancelThePeopleThatPhoneAdded` in HouseholdUnitRosterTests.
        withKnownIssue("with two countersigns in place a removed phone still puts people out") {
            #expect(putOut == 0, "with two countersigns in place, somebody was put out in \(putOut) of \(households) households")
        }
    }
}
