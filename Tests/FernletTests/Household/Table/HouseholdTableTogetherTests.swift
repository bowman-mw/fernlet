import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Several phones in one kitchen (household step 3b): whatever order they meet in, and whoever says what meanwhile, they end
/// with the same table, and each person is asked about what the others cooked.
@MainActor
@Suite struct HouseholdTableTogetherTests {
    /// What everybody's table has to agree on: which dishes are on it, in which order, and what is cleared.
    private func shared(_ house: SimTable, _ label: String) -> [HouseholdDishKey] { house.keys(house.table(label).dishes) }

    @Test(arguments: [1, 2, 3, 4, 5, 6] as [UInt64])
    func everybodyEndsWithTheSameTable(seed: UInt64) async throws {
        let labels = ["mike", "rae", "rae/pad", "sam"]
        let house = try await SimTable.make(labels, seed: seed)
        var random = HouseholdUnitSeededGenerator(seed: seed), dishes: [HouseholdDishKey] = []
        for step in 0 ..< 40 {
            await house.advance(Double(Int.random(in: 1 ... 900, using: &random)))
            let label = labels[Int.random(in: 0 ..< labels.count, using: &random)]
            let dish = dishes.randomElement(using: &random)
            switch Int.random(in: 0 ..< 8, using: &random) {
            case 0, 1: dishes.append(try await house.cook(label, "Dish \(step)"))
            case 2: if let dish { _ = await house.desk(label).takeOff(dish) }
            case 3: if let dish { _ = await house.desk(label).allEaten(dish) }
            case 4: if let dish { _ = await house.desk(label).putBack(dish) }
            // Somebody's changed app, past the desk.
            case 5: if let dish, let state = HouseholdTodayDishState.allCases.randomElement(using: &random) {
                _ = try? await house.room.desk(label).say(state, owner: dish.owner, item: dish.item, now: house.now)
            }
            default:
                let other = labels[Int.random(in: 0 ..< labels.count, using: &random)]
                if other != label { await house.meet(label, other) }
            }
        }
        await house.meetAll()
        let mine = shared(house, "mike")
        for label in labels {
            #expect(shared(house, label) == mine, "\(label), seed \(seed)")
            for dish in dishes { #expect(house.desk(label).reading.standings[dish] == house.desk("mike").reading.standings[dish]) }
            let owner = await house.room.phone(label).member
            #expect(house.table(label).toAsk.allSatisfy { $0.cook != owner && house.desk(label).reading.standings[$0.key] != .off })
        }
        #expect(!dishes.isEmpty)
        // A table with a word or two less would agree just as well: nothing that was never taken off or cleared is missing.
        for dish in mine { #expect(house.desk("mike").reading.standings[dish] == .on) }
    }

    /// Sam's phone brings Rae what Mike cooked: the two never met.
    @Test func aDishComesThroughSomebodyElsesPhone() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meet("mike", "sam")
        await house.meet("sam", "rae")
        #expect(house.keys(house.table("rae").toAsk) == [dish] && house.table("rae").dishes.first?.cook == dish.owner)
        #expect(await house.desk("rae").allEaten(dish))
        await house.meet("rae", "sam")
        #expect(house.onTable("sam").isEmpty && house.onTable("mike").count == 1)
        await house.meet("sam", "mike")
        #expect(house.onTable("mike").isEmpty)
    }

    /// Mike takes the dish off while Rae, who hasn't heard, says it's all eaten a minute later: off it is, for everyone.
    @Test func offStandsAgainstALaterAllEaten() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        #expect(await house.desk("mike").takeOff(dish))
        await house.advance(60)
        #expect(await house.desk("rae").allEaten(dish))
        await house.meetAll()
        for label in ["mike", "rae", "sam"] { #expect(house.onTable(label).isEmpty && house.cleared(label).isEmpty && house.asked(label).isEmpty, "\(label)") }
        #expect(await house.desk("mike").putBack(dish))
        await house.meetAll()
        for label in ["mike", "rae", "sam"] { #expect(house.onTable(label) == ["Turkey chili"], "\(label)") }
    }

    /// The cook's two devices are one cook: the iPad takes off what the iPhone put on, for the same meal.
    @Test func bothDevicesOfACookMayTakeItOff() async throws {
        let house = try await SimTable.make(["mike", "mike/pad", "rae"]), meal = UUID(), dish = try await house.cook("mike", meal: meal)
        await house.meetAll()
        #expect(house.desk("mike/pad").standing(of: meal) == .on && house.table("mike/pad").dishes.first?.isMine == true && house.asked("mike/pad").isEmpty)
        #expect(await house.desk("mike/pad").takeOff(dish))
        await house.meetAll()
        #expect(house.desk("mike").standing(of: meal) == .off && house.onTable("rae").isEmpty)
    }

    /// A phone that was shut in between comes back with what it wrote down.
    @Test func theTableOutlivesARestart() async throws {
        let house = try await SimTable.make(), dish = try await house.cook("mike")
        await house.meetAll()
        for label in ["mike", "rae", "sam"] { try await house.restart(label) }
        for label in ["mike", "rae", "sam"] { #expect(house.keys(house.table(label).dishes) == [dish], "\(label)") }
        #expect(house.asked("rae") == ["Turkey chili"])
    }

    /// Everybody else went: what is here stays until it is due, and nothing new goes on.
    @Test func whenOnlyOneIsLeftNothingNewGoesOn() async throws {
        let house = try await SimTable.make(["mike", "rae"])
        try await house.cook("mike")
        try await house.room.takeOut("rae", by: "mike")
        await house.look()
        #expect(!house.table("mike").othersAreIn && house.onTable("mike") == ["Turkey chili"])
        await #expect(throws: SimTable.Refused.self) { try await house.cook("mike", "Soup") }
    }

    /// Whoever goes has no table any more.
    @Test func whoeverIsOutHasNoTable() async throws {
        let house = try await SimTable.make()
        try await house.cook("mike")
        await house.meetAll()
        try await house.room.phone("rae").session.leave(now: house.now)
        await house.look()
        #expect(!house.table("rae").isIn && house.table("rae").dishes.isEmpty && house.table("rae").toAsk.isEmpty)
    }
}
