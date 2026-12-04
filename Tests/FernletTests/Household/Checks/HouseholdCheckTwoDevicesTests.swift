// Two present devices of one person (a phone and a tablet) writing one shelf: the everyday case
// behind the rules that a device puts on the shelf only what it signed itself, and takes its
// person's rows from their own shelf by the ordinary rule.

import Foundation
import FernletDomainModel
import Testing
@testable import FernletHousehold

@Suite struct HouseholdCheckTwoDevicesTests {
    private func house() async throws -> (SimHouse, HouseholdMemberID) {
        let house = SimHouse()
        try await house.foundHousehold(["a", "p", "c"])
        let person = await house.phone("p").member
        try await house.join("t", host: "p", as: person)
        await house.refresh(["a", "p", "c", "t"], rounds: 3)
        return (house, person)
    }

    private func expectAll(_ house: SimHouse, _ item: HouseholdItemID, by person: HouseholdMemberID, show text: String?,
                           _ comment: Comment) async {
        for label in ["a", "c", "p", "t"] {
            #expect(await house.text(label, .recipe, item, by: person) == text, "\(label): \(comment)")
        }
    }

    @Test func eachDevicesEditOfTheSameRecipeReachesTheOtherAndEveryoneElse() async throws {
        let (house, person) = try await house()
        let item = HouseholdItemID.random()
        try await house.put("p", .recipe, item, "bread")
        await house.refresh(["p", "t", "a", "c"], rounds: 2)
        await expectAll(house, item, by: person, show: "bread", "written on the phone")

        await house.advance(60)
        try await house.put("t", .recipe, item, "bread, with rye")
        await house.refresh(["t", "p", "a", "c"], rounds: 2)
        await expectAll(house, item, by: person, show: "bread, with rye", "edited on the tablet")

        await house.advance(60)
        try await house.put("p", .recipe, item, "bread, with rye and seeds")
        await house.refresh(["p", "t", "a", "c"], rounds: 2)
        await expectAll(house, item, by: person, show: "bread, with rye and seeds", "edited on the phone again")
    }

    @Test func twoEditsMadeBeforeEitherDeviceReadTheOtherEndOnTheLaterOneEverywhere() async throws {
        let (house, person) = try await house()
        let item = HouseholdItemID.random()
        try await house.put("p", .recipe, item, "soup")
        await house.refresh(["p", "t", "a", "c"], rounds: 2)

        await house.advance(60)
        try await house.put("p", .recipe, item, "soup, phone")
        await house.advance(60)
        try await house.put("t", .recipe, item, "soup, tablet")
        // The phone sends first, the tablet's later edit then goes over it; and the other way round.
        await house.refresh(["p", "t", "p", "a", "c", "t"], rounds: 2)
        await expectAll(house, item, by: person, show: "soup, tablet", "the later edit")

        await house.advance(60)
        try await house.put("t", .recipe, item, "soup, tablet again")
        await house.advance(60)
        try await house.put("p", .recipe, item, "soup, phone last")
        await house.refresh(["t", "p", "t", "a", "c", "p"], rounds: 2)
        await expectAll(house, item, by: person, show: "soup, phone last", "the later edit, sent second")
    }

    @Test func aRecipeRemovedOnOneDeviceIsGoneOnTheOtherAndStaysGone() async throws {
        let (house, person) = try await house()
        let item = HouseholdItemID.random()
        try await house.put("p", .recipe, item, "stew")
        await house.refresh(["p", "t", "a", "c"], rounds: 2)
        await house.advance(60)
        try await house.remove("t", .recipe, item)
        await house.refresh(["t", "p", "a", "c"], rounds: 3)
        await expectAll(house, item, by: person, show: nil, "removed on the tablet")
        // Nothing the phone still holds brings it back.
        await house.advance(days: 1)
        await house.refresh(["p", "t", "a", "c"], rounds: 3)
        await expectAll(house, item, by: person, show: nil, "a day on")
    }

    @Test func aRecipeOneDeviceWroteStaysWhenTheOtherDeviceIsTheOnlyOneOpen() async throws {
        let (house, person) = try await house()
        let item = HouseholdItemID.random()
        try await house.put("p", .recipe, item, "pie")
        await house.refresh(["p", "t", "a", "c"], rounds: 2)
        // For a week only the tablet is opened. It did not sign the recipe; the shelf keeps it.
        for _ in 0 ..< 7 {
            await house.advance(days: 1)
            await house.refresh(["t", "a", "c"])
        }
        await expectAll(house, item, by: person, show: "pie", "still there")
        let names = await house.cloud.recordNames(on: person.bytes)
        let name = await house.name(.recipe, item, by: person, asSeenBy: "a")
        #expect(names.contains(name), "and still on the person's shelf")
    }

    @Test func afterShareAgainOnOneDeviceTheOtherDevicesRecipesGoBackUpToo() async throws {
        // The shelf is made anew by the phone while the tablet stays shut. Whichever device is opened
        // first puts back the recipes of both.
        let (house, person) = try await house()
        let fromPhone = HouseholdItemID.random(), fromTablet = HouseholdItemID.random()
        try await house.put("p", .recipe, fromPhone, "phone's")
        try await house.put("t", .recipe, fromTablet, "tablet's")
        await house.refresh(["a", "p", "c", "t"], rounds: 4)
        await house.cloud.deleteShelf(person.bytes)
        await house.refresh(["p"])
        try await house.phone("p").session.edit { $0.shareAgain() }
        await house.refresh(["p"], rounds: 3)
        let phoneName = await house.name(.recipe, fromPhone, by: person, asSeenBy: "p")
        let tabletName = await house.name(.recipe, fromTablet, by: person, asSeenBy: "p")
        var names = await house.cloud.recordNames(on: person.bytes)
        #expect(names.contains(phoneName), "the phone's own recipe is back")
        #expect(names.contains(tabletName), "and the tablet's, put back by the phone")
        await house.refresh(["t"], rounds: 3)
        names = await house.cloud.recordNames(on: person.bytes)
        #expect(names.contains(phoneName) && names.contains(tabletName), "still both once the tablet has opened")
    }

    // MARK: - One device out, the person still in on the other

    @Test func aDeviceTakenOutWhileItsPersonStaysInNeverAsksForTheirShelfToBeDeleted() async throws {
        // The tablet is taken out of the household (sold, or not wanted there) and stays signed in to
        // the same account. The shelf is the person's: the phone goes on writing it.
        let (house, person) = try await house()
        let tablet = await house.phone("t")
        let item = HouseholdItemID.random()
        try await house.put("p", .recipe, item, "bread")
        await house.refresh(["p", "t", "a", "c"], rounds: 2)
        try await house.phone("a").session.takeOut(phone: tablet.identity.keys.signing, now: await house.now)
        await house.refresh(["a", "p", "c", "t"], rounds: 3)
        #expect(await tablet.replica.status.isTakenOut)
        #expect(await house.phone("p").replica.status == .active, "the person is still in on the phone")
        for _ in 0 ..< 3 {
            await house.advance(days: 31)
            await house.refresh(["t", "p", "a", "c"])
            let plan = await tablet.replica.transportPlan(now: await house.now)
            #expect(!plan.deleteOwnShelf, "the tablet never asks for the person's shelf to go")
            #expect(await house.cloud.shelfExists(person.bytes))
        }
        try await house.put("p", .recipe, .random(), "soup")
        await house.refresh(["p", "a", "c"], rounds: 2)
        #expect(await house.texts("a", .recipe).sorted() == ["bread", "soup"], "and the phone's shelf still works")
    }

    @Test func aPersonTakenOutOnEveryDeviceHasTheirShelfDeletedAfterThirtyDays() async throws {
        let (house, person) = try await house()
        try await house.phone("a").session.takeOut(person, now: await house.now)
        await house.refresh(["a", "c", "p", "t"], rounds: 3)
        #expect(await house.phone("p").replica.status.isTakenOut)
        await house.advance(days: 29)
        await house.refresh(["p", "t"])
        #expect(await house.cloud.shelfExists(person.bytes), "not before 30 days")
        await house.advance(days: 3)
        await house.refresh(["p"])
        #expect(await house.cloud.shelfExists(person.bytes), "the first opening after 30 days only looks")
        await house.refresh(["p"])
        #expect(!(await house.cloud.shelfExists(person.bytes)), "then it goes, as after leaving")
    }

    @Test func aDeviceThatIsOutNeverSetsWhoMayReadItsPersonsShelfAgain() async throws {
        // Unlike a device that was merely shut, a device that is out never reads again, so its
        // roster never moves. It must not go on arranging the readers of the phone's live shelf.
        let (house, person) = try await house()
        let tablet = await house.phone("t"), c = await house.phone("c")
        try await house.phone("a").session.takeOut(phone: tablet.identity.keys.signing, now: await house.now)
        await house.refresh(["a", "p", "c", "t"], rounds: 3)
        await house.advance(days: 2)
        await house.refresh(["t"])
        let before = await house.cloud.arrangements["t"]?.count ?? 0
        // c leaves and d joins while the tablet knows nothing of either.
        try await house.leave("c")
        await house.refresh(["a", "p", "c"], rounds: 3)
        let d = try await house.join("d", host: "a")
        await house.advance(days: 2)
        await house.refresh(["a", "p", "d"], rounds: 3)
        let wanted: Set<Data> = [await house.phone("a").member.bytes, d.member.bytes]
        #expect(await house.cloud.readers(of: person.bytes) == wanted, "the phone arranged them")
        for _ in 0 ..< 3 {
            await house.advance(days: 1)
            await house.refresh(["t"])
        }
        #expect(await house.cloud.arrangements["t"]?.count ?? 0 == before, "the tablet arranged nothing more")
        #expect(await house.cloud.readers(of: person.bytes) == wanted, "c is not put back and d is not taken off")
        _ = c
    }

    @Test func aDeviceShutForWeeksArrangesReadersFromTheRosterItHasJustRead() async throws {
        let (house, person) = try await house()
        // The tablet is shut. c leaves and d joins; the phone arranges the readers.
        try await house.leave("c")
        await house.refresh(["a", "p", "c"], rounds: 3)
        let d = try await house.join("d", host: "a")
        await house.advance(days: 20)
        await house.refresh(["a", "p", "d"], rounds: 3)
        let wanted: Set<Data> = [await house.phone("a").member.bytes, d.member.bytes]
        #expect(await house.cloud.readers(of: person.bytes) == wanted)
        // The tablet opens with the roster of 20 days ago. It arranges nothing until it has read its
        // person's shelf whole, which it asks for at its next reading; then it arranges from that.
        let before = await house.cloud.arrangements["t"]?.count ?? 0
        await house.refresh(["t"])
        #expect(await house.cloud.arrangements["t"]?.count ?? 0 == before, "not from what it knew before")
        #expect(await house.cloud.readers(of: person.bytes) == wanted, "nobody taken off, nobody put back")
        await house.refresh(["t"])
        #expect(await house.cloud.arrangements["t"]?.last == wanted, "arranged from what it has now read")
        #expect(await house.cloud.readers(of: person.bytes) == wanted)
    }

    @Test func aDeviceThatIsNotInByItsOwnRosterArrangesNoReaders() async throws {
        let (house, _) = try await house()
        let phone = await house.phone("p")
        #expect(await phone.replica.arrangesReaders, "a device that is in does")
        // The same device with a roster it cannot read anything in: nobody is in, itself included.
        var empty = await phone.replica
        empty.roster = HouseholdRoster(household: empty.household)
        #expect(empty.transportPlan(now: await house.now).readers.isEmpty, "its list would take everyone off")
        #expect(!empty.arrangesReaders, "so it arranges nothing")
    }

    // MARK: - An older Fernlet on the person's other device

    @Test func aRowANewerFernletWroteIsNotWrittenOverByAnOlderOne() async throws {
        // The phone runs a newer Fernlet than the tablet. What the phone wrote in a newer form, the
        // tablet keeps and passes on, and may not change: its older form would drop what was added.
        let (house, person) = try await house()
        let phone = await house.phone("p"), tablet = await house.phone("t")
        let household = await phone.replica.household
        let needsNewer = HouseholdItemID.random(), onlyNewerBody = HouseholdItemID.random()
        for (item, minReader) in [(needsNewer, HouseholdFormat.reader + 1), (onlyNewerBody, HouseholdFormat.reader)] {
            let at = await house.now
            let stamp = try await phone.session.edit { $0.clock.tick(now: at) }
            let header = HouseholdRowHeader(format: HouseholdFormat.body + 1, minReader: minReader, household: household,
                                            kind: HouseholdRowKind(.recipe), item: item, stamp: stamp)
            let row = try await phone.identity.sign(HouseholdAuthoredDraft(
                header: header, author: person, device: phone.identity.keys.signing, body: Data("from next year".utf8)))
            try await phone.session.edit { try $0.commit(row) }
        }
        let milk = HouseholdItemID.random()
        let at = await house.now
        let jointHeader = HouseholdRowHeader(format: HouseholdFormat.body + 1, household: household,
                                             kind: HouseholdRowKind(.grocery), item: milk,
                                             stamp: try await phone.session.edit { $0.clock.tick(now: at) })
        let joint = try HouseholdJointRow(header: jointHeader, body: Data("milk, in next year's form".utf8))
        // The newer phone wrote it: it holds it and it is waiting to go up.
        try await phone.session.edit { replica in
            _ = replica.take(handedOver: [joint.bytes], now: at)
            replica.pendingOwn.insert(replica.namer.name(for: .joint(joint)))
        }
        await house.refresh(["p", "t", "a", "c"], rounds: 3)
        await house.advance(60)

        for item in [needsNewer, onlyNewerBody] {
            await #expect(throws: HouseholdEditError.newerFormat) { try await house.put("t", .recipe, item, "older form") }
        }
        let jointName = await tablet.replica.namer.name(for: .joint(joint))
        for label in ["t", "a"] {
            await #expect(throws: HouseholdEditError.newerFormat) { try await house.putJoint(label, .grocery, milk, "milk") }
            #expect(!(await house.phone(label).replica.mayChange(rowNamed: jointName)))
        }
        await house.refresh(["p", "t", "a", "c"], rounds: 3)
        #expect(await house.phone("a").replica.rows[jointName]?.bytes == joint.bytes, "kept exactly, on everyone")
        // A joint row is not signed, so anyone could write one that claims a newer form. It can
        // always be removed or cleared, and then written afresh: nobody can fix a line in place.
        try await house.removeJoint("a", .grocery, milk)
        try await house.putJoint("a", .grocery, milk, "milk")
        await house.refresh(["a", "p", "t", "c"], rounds: 3)
        #expect(await house.texts("c", .grocery) == ["milk"])
        // Removing one's own item is allowed, from the older device too.
        try await house.remove("t", .recipe, needsNewer)
        await house.refresh(["t", "p", "a", "c"], rounds: 3)
        #expect(await house.text("a", .recipe, needsNewer, by: person) == nil)
        #expect(await house.text("a", .recipe, onlyNewerBody, by: person) == "from next year")
    }

    // MARK: - Remove this device only

    @Test func removingOnlyThisDeviceLeavesThePersonInOnTheOther() async throws {
        let (house, person) = try await house()
        let tablet = await house.phone("t"), phone = await house.phone("p")
        let item = HouseholdItemID.random()
        try await house.put("p", .recipe, item, "bread")
        await house.refresh(["p", "t", "a", "c"], rounds: 2)

        try await tablet.session.removeThisDevice(now: await house.now)
        await house.refresh(["t", "p", "a", "c"], rounds: 3)
        let view = await house.phone("a").replica.roster.view
        #expect(view.isCurrent(person), "the person is still in")
        #expect(!view.isCurrent(device: tablet.identity.keys.signing, of: person), "the tablet is not")
        #expect(view.isCurrent(device: phone.identity.keys.signing, of: person))
        #expect(await phone.replica.status == .active)
        #expect(await tablet.replica.status.isTakenOut, "out, and reading on for a day like any device that was taken out")
        #expect(!(await tablet.replica.personIsOut), "one device out is not the person out")
        #expect(!(await tablet.replica.arrangesReaders))

        // The tablet holds no key for what is written from now on, and never touches the shelf.
        try await house.put("p", .recipe, .random(), "soup")
        await house.refresh(["p", "a", "c"], rounds: 3)
        #expect(await house.texts("a", .recipe).sorted() == ["bread", "soup"])
        for _ in 0 ..< 3 {
            await house.advance(days: 31)
            await house.refresh(["t", "p", "a", "c"])
            #expect(!(await tablet.replica.transportPlan(now: await house.now).deleteOwnShelf))
            #expect(await house.cloud.shelfExists(person.bytes))
        }
        let onTheTablet = await house.texts("t", .recipe)
        #expect(!onTheTablet.contains("soup"), "the tablet reads nothing written since")
        // The phone, now the person's only device, cannot be removed this way: that is leaving.
        await #expect(throws: HouseholdEditError.notAllowed) { try await phone.session.removeThisDevice(now: await house.now) }
    }

    // MARK: - Delete Everything on the other device

    /// The person's other device deleted everything: the account's shelf is gone and the account
    /// left every other member's share.
    private func otherDeviceDeletesEverything(_ house: SimHouse, _ person: HouseholdMemberID, zoneFirst: Bool) async {
        let others = [await house.phone("a").member, await house.phone("c").member]
        if zoneFirst {
            await house.cloud.deleteShelf(person.bytes)
            await house.refresh(["p"])
        }
        for other in others {
            await house.cloud.revoke(person.bytes, from: other.bytes)
        }
        if !zoneFirst {
            await house.refresh(["p"])
            await house.cloud.deleteShelf(person.bytes)
        }
        await house.refresh(["p"])
    }

    @Test(arguments: [true, false])
    func shareAgainAfterTheOtherDeviceDeletedEverythingIsOfferedAndSendsEverything(zoneFirst: Bool) async throws {
        let (house, person) = try await house()
        let phone = await house.phone("p")
        let item = HouseholdItemID.random()
        try await house.put("p", .recipe, item, "bread")
        await house.refresh(["p", "t", "a", "c"], rounds: 2)
        let name = await house.name(.recipe, item, by: person, asSeenBy: "p")

        await otherDeviceDeletesEverything(house, person, zoneFirst: zoneFirst)
        #expect(await phone.replica.status == .ownShelfGone, "the question is offered: share again, or leave")

        try await phone.session.edit { $0.shareAgain() }
        await house.refresh(["p"], rounds: 2)
        #expect(await phone.replica.status == .active, "not waiting: the person has just chosen")
        #expect(await house.cloud.shelfExists(person.bytes))
        #expect(await house.cloud.recordNames(on: person.bytes).contains(name), "what is theirs went up")

        // If the others stay gone, the waiting and then the question come a day later, as always.
        await house.advance(days: 1.1)
        await house.refresh(["p"])
        #expect(await phone.replica.status.isSuspended)
        await house.advance(days: 1.1)
        await house.refresh(["p"])
        #expect(await phone.replica.status.isAskingToLeave)
    }

    // MARK: - What an independent review broke on the first try (2026-12-03), kept as tests

    @Test func signingAgainNeverRewritesARowInANewerForm() async throws {
        // The phone, on a newer Fernlet, wrote a recipe in a newer form and is then lost. The tablet
        // signs again what the lost phone signed, but not this: its own older form would drop
        // what the newer one added.
        let (house, person) = try await house()
        let phone = await house.phone("p")
        let item = HouseholdItemID.random()
        let at = await house.now
        let header = HouseholdRowHeader(format: HouseholdFormat.body + 1, household: await phone.replica.household,
                                        kind: HouseholdRowKind(.recipe), item: item,
                                        stamp: try await phone.session.edit { $0.clock.tick(now: at) })
        let row = try await phone.identity.sign(HouseholdAuthoredDraft(
            header: header, author: person, device: phone.identity.keys.signing, body: Data("from next year".utf8)))
        try await phone.session.edit { try $0.commit(row) }
        await house.refresh(["p", "t", "a", "c"], rounds: 3)
        try await house.phone("a").session.takeOut(phone: phone.identity.keys.signing, now: await house.now)
        await house.refresh(["a", "t", "c"], rounds: 4)
        let name = await house.name(.recipe, item, by: person, asSeenBy: "a")
        for label in ["a", "c", "t"] {
            #expect(await house.phone(label).replica.rows[name]?.bytes == row.bytes, "\(label) keeps the newer form exactly")
        }
    }

    @Test func aDeviceThatStayedOutNeverDeletesOrRearrangesTheShelfOfAPersonWhoCameBack() async throws {
        // The whole person is taken out, tablet included. Two days later they are added again on a
        // new phone, on the same shelf. The old tablet, opened months later, knows none of that.
        let (house, person) = try await house()
        try await house.phone("a").session.takeOut(person, now: await house.now)
        await house.refresh(["a", "c", "p", "t"], rounds: 3)
        await house.advance(days: 2)
        await house.refresh(["t"])
        let arrangedBefore = await house.cloud.arrangements["t"]?.count ?? 0
        try await house.join("p2", host: "a", as: person)
        await house.refresh(["a", "c", "p2"], rounds: 3)
        try await house.put("p2", .recipe, .random(), "bread")
        await house.refresh(["p2", "a", "c"], rounds: 2)
        let readers = await house.cloud.readers(of: person.bytes)
        for _ in 0 ..< 4 {
            await house.advance(days: 20)
            await house.refresh(["t"])
            #expect(!(await house.phone("t").replica.transportPlan(now: await house.now).deleteOwnShelf))
            #expect(await house.cloud.shelfExists(person.bytes))
        }
        #expect(await house.phone("t").replica.ownShelfUsedByAnother, "it saw that another device writes the shelf")
        #expect(await house.cloud.arrangements["t"]?.count ?? 0 == arrangedBefore, "and it arranged nothing")
        #expect(await house.cloud.readers(of: person.bytes) == readers)
        #expect(await house.texts("a", .recipe) == ["bread"])
    }

    @Test func whenBothDevicesRemoveThemselvesAtOnceEachLearnsThatThePersonIsOut() async throws {
        let (house, person) = try await house()
        let phone = await house.phone("p"), tablet = await house.phone("t")
        let now = await house.now
        try await phone.session.removeThisDevice(now: now)
        try await tablet.session.removeThisDevice(now: now)
        await house.refresh(["p", "t", "a", "c", "p", "t"], rounds: 2)
        #expect(!(await house.phone("a").replica.roster.view.isCurrent(person)), "the others have the person out")
        // Each went on reading for its day, so each knows: nothing is left believing the other is in.
        #expect(await phone.replica.personIsOut)
        #expect(await tablet.replica.personIsOut)
        // And 30 days on, after one look, the shelf goes.
        await house.advance(days: 32)
        await house.refresh(["p", "t"])
        #expect(await house.cloud.shelfExists(person.bytes))
        await house.refresh(["p", "t"])
        #expect(!(await house.cloud.shelfExists(person.bytes)))
    }

    @Test func removingThisDeviceIsRefusedWhileThePersonsShelfIsGone() async throws {
        // There would be nowhere to say it, and nobody would learn that the device went.
        let (house, person) = try await house()
        let tablet = await house.phone("t")
        await house.cloud.deleteShelf(person.bytes)
        await house.refresh(["t"])
        #expect(await tablet.replica.status == .ownShelfGone)
        await #expect(throws: HouseholdEditError.notIn) { try await tablet.session.removeThisDevice(now: await house.now) }
    }

    @Test func aDeviceThatIsOutTakesNothingHandedToIt() async throws {
        // One unpublished `takenOut` of the phone, handed to a tablet that removed itself, must not
        // make the tablet believe its person went.
        let (house, person) = try await house()
        let tablet = await house.phone("t"), phone = await house.phone("p")
        try await tablet.session.removeThisDevice(now: await house.now)
        await house.refresh(["t", "p", "a", "c"], rounds: 3)
        await house.advance(days: 3)
        await house.refresh(["t"])
        var forger = await house.phone("a").replica
        let drafts = try forger.draftTakeOut(phone: phone.identity.keys.signing, now: await house.now)
        var rows: [Data] = []
        for draft in drafts { rows.append(try await house.phone("a").identity.sign(draft).bytes) }
        let now = await house.now
        let handed = rows
        let taken = try await tablet.session.edit { $0.take(handedOver: handed, now: now) }
        #expect(taken == 0)
        #expect(!(await tablet.replica.personIsOut))
        #expect(await house.cloud.shelfExists(person.bytes))
    }

    // MARK: - Seen by the plan session in scratch tests (2026-12-03)

    @Test func readersAreNotArrangedAfterAReadingThatHasMoreToCome() async throws {
        // d joins. The tablet's next reading comes in parts and lacks the statement that put d in.
        // Arranging from that would take d off the person's shelf until the reading after.
        let (house, person) = try await house()
        let d = try await house.join("d", host: "a")
        await house.refresh(["a", "p", "d", "c"], rounds: 3)
        #expect(await house.cloud.readers(of: person.bytes).contains(d.member.bytes), "the phone listed d")
        let a = await house.phone("a")
        let namer = await a.replica.namer
        let addedD = await a.replica.roster.statements.values.filter { $0.addition?.member == d.member }
        await house.cloud.setDelayed(Set(addedD.map { namer.name(for: .authored($0.row)) }))
        await house.cloud.setStaleOwnReads("t", true)       // nor has its own shelf shown it yet
        let before = await house.cloud.arrangements["t"]?.count ?? 0
        await house.refresh(["t"])
        await house.cloud.setStaleOwnReads("t", false)
        #expect(!(await house.phone("t").replica.roster.view.isCurrent(d.member)), "the tablet has not read that d is in")
        #expect(await house.cloud.arrangements["t"]?.count ?? 0 == before, "so it arranges nothing")
        #expect(await house.cloud.readers(of: person.bytes).contains(d.member.bytes), "and d stays on the shelf")
        await house.cloud.setDelayed([])
        await house.refresh(["t"], rounds: 2)
        #expect(await house.cloud.arrangements["t"]?.last?.contains(d.member.bytes) == true, "with all of it read, it does")
    }

    @Test func aDeviceTakenOutBeforeItsFirstReadingLearnsThatItIsOut() async throws {
        // A new device that has never seen itself in (it was handed the keys, and its `added` reached
        // the shelves by another way) is taken out before it reads once. It must not go on
        // believing it is still joining, with the key ring in hand.
        let (house, person) = try await house()
        let fresh = try await house.join("t2", host: "p", as: person)
        try await fresh.session.edit { $0.wasIn = false }
        await house.refresh(["p", "a", "c"], rounds: 2)
        try await house.phone("a").session.takeOut(phone: fresh.identity.keys.signing, now: await house.now)
        await house.refresh(["a", "p", "c"], rounds: 3)
        await house.refresh(["t2"], rounds: 2)
        #expect(await fresh.replica.status.isTakenOut)
        await house.advance(days: 2)
        await house.refresh(["t2"])
        #expect(await fresh.replica.ring.keys.isEmpty, "a day on it has forgotten the keys")
    }
}
