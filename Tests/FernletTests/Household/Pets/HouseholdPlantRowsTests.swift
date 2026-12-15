import Foundation
import Testing
@testable import FernletHousehold

/// The plants' drinks between people (household step 4b): once a day from anyone, growth by days, the one late row once full
/// grown, and a plant taken out of the room taking its drinks with it.
@MainActor
@Suite struct HouseholdPlantRowsTests {
    private typealias Rig = HouseholdPetsRig

    /// Two people water one plant on one day, neither having heard: one row, one drink.
    @Test func onceADayFromAnyone() async throws {
        let rig = try await Rig(["rae", "mike"])
        let basil = try await rig.plant("rae")
        await rig.refresh()
        #expect(rig.shelf("mike").plants.map(\.id) == [basil] && rig.shelf("mike").plants.first?.drinks == 0)
        await rig.water("rae", basil)
        await rig.water("mike", basil)
        let rae = await rig.rows("rae", .plantDrink), mike = await rig.rows("mike", .plantDrink)
        #expect(rae.count == 1 && Set(rae.keys) == Set(mike.keys), "both wrote the same item")
        #expect(rig.shelf("rae").plants.first?.hadDrinkToday == true && rig.shelf("rae").waiting == 1)
        await rig.refresh()
        for label in ["rae", "mike"] {
            let plant = try #require(rig.shelf(label).plants.first)
            #expect(plant.drinks == 1 && plant.hadDrinkToday, "\(label)")
        }
        #expect(await rig.rows("rae", .plantDrink).count == 1)
        // Watered again the same day: refused, nothing written.
        var sent = 0
        rig.desk("rae").onCarriedOut = { sent += 1 }
        await rig.water("rae", basil)
        #expect(sent == 0)
    }

    /// Growth counts the days it had a drink, not the people who gave one; the next day it is thirsty again.
    @Test func growthCountsDays() async throws {
        let rig = try await Rig(["rae", "mike"])
        let daisy = try await rig.plant("rae", .daisy)
        await rig.refresh()
        for day in 0 ..< 3 {
            await rig.water(day.isMultiple(of: 2) ? "rae" : "mike", daisy)
            await rig.water("mike", daisy)
            await rig.refresh()
            await rig.advance(86_400)
            await rig.refresh()
            let plant = try #require(rig.shelf("rae").plants.first)
            #expect(plant.drinks == day + 1 && !plant.hadDrinkToday, "day \(day)")
        }
    }

    /// Fourteen days make it full grown; after that a drink is its one late row, rewritten each day and no new row.
    @Test func fourteenThenTheOneLateRow() async throws {
        let rig = try await Rig(["rae", "mike"])
        let monstera = try await rig.plant("rae", .monstera)
        // R2: bounded by the fourteen days and two after.
        for _ in 0 ..< 16 {
            await rig.water("rae", monstera)
            await rig.advance(86_400)
        }
        await rig.settle("rae")
        let rows = await rig.rows("rae", .plantDrink)
        #expect(rows.count == 15, "14 days and one late row")
        let late = HouseholdPlantDrinkBody.grownItem(plant: monstera)
        let lateRow = try #require(rows.values.first { $0.header.item == late })
        #expect(HouseholdPlantDrinkBody(decoding: lateRow.body)?.reading == .drink(plant: monstera, day: rig.today - 1))
        let plant = try #require(rig.shelf("rae").plants.first)
        #expect(plant.drinks == HouseholdBounds.plantGrownDrinks && plant.isGrown && !plant.hadDrinkToday)
        await rig.water("rae", monstera)
        #expect(rig.shelf("rae").plants.first?.hadDrinkToday == true && rig.shelf("rae").plants.first?.drinks == 14)
        #expect(await rig.rows("rae", .plantDrink).count == 15)
    }

    /// A plant taken out of the room loses its drink rows in the same save; another plant keeps its own.
    @Test func aPlantTakenOutLosesItsDrinks() async throws {
        let rig = try await Rig(["rae", "mike"])
        let basil = try await rig.plant("rae", .basil, col: 1), cactus = try await rig.plant("rae", .cactus, col: 3)
        await rig.water("rae", basil)
        await rig.water("rae", cactus)
        await rig.advance(86_400)
        await rig.water("rae", basil)
        await rig.refresh()
        try await rig.takeOut("mike", basil)
        let rows = await rig.rows("mike", .plantDrink)
        #expect(rows.values.filter { $0.header.state == .live }.count == 1 && rows.values.filter { $0.header.state == .removed }.count == 2)
        await rig.refresh()
        #expect(rig.shelf("rae").plants.map(\.id) == [cactus] && rig.shelf("rae").plants.first?.drinks == 1)
        #expect(await rig.rows("rae", .plantDrink).values.filter { $0.header.state == .live }.count == 1)
    }

    /// A drink for something that isn't a plant standing in the room, or with the house off, writes nothing; a drink row whose item
    /// isn't its plant's and day's counts for nothing.
    @Test func whatIsNoPlantsDrinkWritesNothing() async throws {
        let rig = try await Rig(["rae", "mike"])
        let room = try #require(rig.houses["rae"]).shelf.room, sofa = HouseholdItemID.random()
        rig.houses["rae"]?.apply(from: room, to: try #require(room.adding(.sofa, at: HouseholdHouseSample.spot(2, 2), id: sofa)))
        await rig.houses["rae"]?.settled()
        await rig.water("rae", sofa)
        await rig.water("rae", .random())
        #expect(await rig.rows("rae", .plantDrink).isEmpty)
        let basil = try await rig.plant("rae")
        let forged = #"{"day":\#(rig.today),"plant":"\#(basil.hex)","v":1}"#
        try await rig.house.putJoint("mike", .plantDrink, .random(), forged)
        await rig.refresh()
        #expect(rig.shelf("rae").plants.first?.drinks == 0)
        try await rig.setHouse("rae", on: false)
        await rig.water("rae", basil)
        #expect(await rig.rows("rae", .plantDrink).count == 1 && rig.shelf("rae").plants.isEmpty && !rig.shelf("rae").isOn)
    }

    /// At most 1,000 drink rows are read, by item: one past them is kept and not counted. A newer Fernlet's drink isn't counted.
    @Test func atMostAThousandDrinksAreRead() async throws {
        let rig = try await Rig(["rae", "mike"])
        let basil = try await rig.plant("rae"), sprig = try await rig.plant("rae", .sprig, col: 2)
        let at = rig.now, start = rig.today - 2_000
        // Items sort by their bytes: the basil's are made to come before the sprig's by choosing which days to write.
        var basilDays: [UInt32] = [], sprigDay: UInt32?
        // R2: bounded by 2,000 days.
        for day in start ..< start + 2_000 where basilDays.count < HouseholdBounds.maxPlantDrinksRead || sprigDay == nil {
            if HouseholdPlantDrinkBody.item(plant: basil, day: day).bytes[0] < 0xF0, basilDays.count < HouseholdBounds.maxPlantDrinksRead {
                basilDays.append(day)
            }
            if sprigDay == nil, HouseholdPlantDrinkBody.item(plant: sprig, day: day).bytes[0] >= 0xF0 { sprigDay = day }
        }
        let late = try #require(sprigDay), days = basilDays
        try await rig.house.phone("rae").session.edit { replica in
            for day in days {
                let body = try #require(HouseholdPlantDrinkBody(plant: basil, day: day).encoded())
                try replica.putJoint(.plantDrink, item: HouseholdPlantDrinkBody.item(plant: basil, day: day), body: body, now: at)
            }
            let body = try #require(HouseholdPlantDrinkBody(plant: sprig, day: late).encoded())
            try replica.putJoint(.plantDrink, item: HouseholdPlantDrinkBody.item(plant: sprig, day: late), body: body, now: at)
        }
        await rig.settle("rae")
        #expect(basilDays.count == HouseholdBounds.maxPlantDrinksRead)
        let drinks = Dictionary(uniqueKeysWithValues: rig.shelf("rae").plants.map { ($0.id, $0.drinks) })
        #expect(drinks == [basil: 14, sprig: 0], "the 1,001st row isn't read")
    }
}
