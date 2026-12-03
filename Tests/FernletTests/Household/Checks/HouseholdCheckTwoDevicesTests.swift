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
        await house.advance(days: 2)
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
        // The tablet opens with the roster of 20 days ago. It reads first, then arranges.
        await house.refresh(["t"])
        #expect(await house.cloud.arrangements["t"]?.last == wanted, "arranged from what it just read")
        #expect(await house.cloud.readers(of: person.bytes) == wanted, "nobody taken off, nobody put back")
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
}
