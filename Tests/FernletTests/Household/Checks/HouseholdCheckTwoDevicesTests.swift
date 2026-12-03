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
}
