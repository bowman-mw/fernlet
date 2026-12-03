import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdCoreSmokeTests {
    @Test func threePhonesShareARecipeAndAGroceryLine() async throws {
        let house = SimHouse()
        try await house.found("a")
        await house.refresh(["a"])
        try await house.join("b", host: "a")
        try await house.join("c", host: "a")
        await house.refreshAll(rounds: 4)

        let recipe = HouseholdItemID.random()
        let now = await house.now
        try await house.phone("b").session.put(.recipe, item: recipe, body: Data("soup".utf8), now: now)
        let grocery = HouseholdItemID.random()
        try await house.phone("c").session.edit { try $0.putJoint(.grocery, item: grocery, body: Data("leeks".utf8), now: now) }
        await house.refreshAll(rounds: 4)

        let a = await house.shown("a")
        let b = await house.shown("b")
        let c = await house.shown("c")
        #expect(a == b && b == c)
        #expect(await house.members("a").count == 3)
        let recipes = await house.phone("a").replica.visibleRows(of: .recipe)
        #expect(recipes.map(\.row.body) == [Data("soup".utf8)])
        let groceries = await house.phone("b").replica.visibleRows(of: .grocery)
        #expect(groceries.map(\.row.body) == [Data("leeks".utf8)])
    }
}
