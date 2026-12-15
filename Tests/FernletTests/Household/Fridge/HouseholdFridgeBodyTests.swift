import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// What a tub's rows carry (household step 4d): the frozen `fromMeal` key of a dish's body, and the body of a Mine tub.
@Suite struct HouseholdFridgeBodyTests {
    private func text(_ bytes: Data) -> String { String(decoding: bytes, as: UTF8.self) }

    /// The key is frozen from now: true where the dish was made from a meal, and left out otherwise, so a dish of the table is the
    /// same bytes as before.
    @Test func fromMealIsFrozen() throws {
        let body = try HouseholdDishBody(DishFixtures.content(), item: DishFixtures.item, cookedAt: DishFixtures.cookedAt, yield: 4, fromMeal: true)
        let frozen = HouseholdDishBodyTests.frozen.replacingOccurrences(of: #"}],"recipe":"#, with: #"}],"fromMeal":true,"recipe":"#)
        #expect(frozen != HouseholdDishBodyTests.frozen)
        #expect(text(try body.encoded()) == frozen)
        #expect(text(try DishFixtures.body()) == HouseholdDishBodyTests.frozen)
        let plain = try HouseholdDishBody(decoding: DishFixtures.body())
        #expect(body.fromMeal && !plain.fromMeal)
    }

    @Test func fromMealIsReadOnEveryDevice() throws {
        let bytes = try HouseholdDishBody(DishFixtures.content(), item: DishFixtures.item, cookedAt: DishFixtures.cookedAt, yield: nil, fromMeal: true).encoded()
        #expect(HouseholdDishReading(theirs: bytes, item: DishFixtures.item, hiddenName: "")?.fromMeal == true)
        #expect(HouseholdDishReading(own: bytes, item: DishFixtures.item)?.fromMeal == true)
        #expect(HouseholdDishReading(theirs: try DishFixtures.body(), item: DishFixtures.item, hiddenName: "")?.fromMeal == false)
        // Anything but true is no meal.
        let odd = try DishFixtures.changed { $0["fromMeal"] = .string("true") }
        #expect(HouseholdDishReading(theirs: odd, item: DishFixtures.item, hiddenName: "")?.fromMeal == false)
    }

    @Test func aMineTubKeepsTheDishAsItWasRead() throws {
        let dish = try DishFixtures.changed { $0["later"] = .string("kept") }
        let body = try #require(HouseholdMineTubBody(owner: DishFixtures.cook, dish: dish))
        let bytes = try #require(body.encoded())
        #expect(text(bytes).hasPrefix(#"{"dish":{"cookedAt":1800000000,"#) && text(bytes).hasSuffix(#""owner":"a0a1a2a3a4a5a6a7a8a9aaabacadaeaf"}"#))
        let read = try #require(HouseholdMineTubBody(decoding: bytes))
        #expect(read.owner == DishFixtures.cook && read == body)
        let inner = try #require(read.dish)
        #expect(text(inner).contains(#""later":"kept""#) && HouseholdDishReading(own: inner, item: DishFixtures.item)?.content.recipe.name == "Turkey chili")
        var object = try JSONDecoder().decode([String: JSONValue].self, from: bytes)
        object["new"] = .bool(true)
        let newer = try HouseholdRecipeCoding.encoder().encode(object)
        #expect(try #require(HouseholdMineTubBody(decoding: newer)?.encoded()) == newer, "a key this build doesn't know stays")
    }

    @Test func whatIsNoMineTubIsNone() throws {
        #expect(HouseholdMineTubBody(owner: DishFixtures.cook, dish: Data("soup".utf8)) == nil)
        #expect(HouseholdMineTubBody(decoding: Data("soup".utf8)) == nil)
        #expect(HouseholdMineTubBody(decoding: Data(#"{"owner":"a0","dish":[]}"#.utf8)) == nil)
        #expect(HouseholdMineTubBody(decoding: Data(#"{"owner":"zz","dish":{}}"#.utf8))?.owner == nil)
        #expect(HouseholdMineTubBody(decoding: Data(count: HouseholdBounds.maxBodyBytes + 1)) == nil)
    }
}
