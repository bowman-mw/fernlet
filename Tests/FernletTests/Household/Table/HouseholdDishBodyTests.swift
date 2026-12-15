import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// The body of a dish on the table (household step 3b): its frozen bytes and ids, what it carries and never does, the keys of a
/// later Fernlet, and what is made of one that somebody's changed app wrote.
@Suite struct HouseholdDishBodyTests {
    private func text(_ bytes: Data) -> String { String(decoding: bytes, as: UTF8.self) }

    private func theirs(_ bytes: Data) -> HouseholdDishReading? {
        HouseholdDishReading(theirs: bytes, item: DishFixtures.item, hiddenName: "Hidden name")
    }

    // MARK: - Frozen

    @Test func theTwoIdsAreFrozen() {
        let dish = HouseholdDishKey(cook: DishFixtures.cook, meal: DishFixtures.id(9))
        #expect(dish.item.hex == "13d35d4a06036e05f0322bc15dadeeae")
        #expect(HouseholdItemID(answerTo: dish, device: DishFixtures.device).hex == "06fe8801443542f1e881c8b23799b86b")
        // Another cook, another meal, another device: another id each.
        let other = HouseholdMemberID(unchecked: HouseholdUnitBytes.run(0xd0, 16))
        #expect(HouseholdItemID(dishOf: other, meal: DishFixtures.id(9)) != dish.item && HouseholdItemID(dishOf: DishFixtures.cook, meal: DishFixtures.id(8)) != dish.item)
        #expect(HouseholdItemID(answerTo: dish, device: HouseholdUnitBytes.run(0x02, 32)) != HouseholdItemID(answerTo: dish, device: DishFixtures.device))
    }

    @Test func theBytesOfABodyAreFrozen() throws {
        #expect(text(try DishFixtures.body()) == Self.frozen)
        #expect(HouseholdDishBody.maxBytes == HouseholdTodayBounds.maxBodyBytes && HouseholdTableDish.stays == 172_800)
    }

    static let frozen = #"""
        {"cookedAt":1800000000,"foods":[{"category":"meat","dataType":"srLegacy","id":"D15E0000-0000-4000-8000-000000000002","macros":{"carbs":0,"fat":8,"protein":20},"micronutrients":{},"name":"Ground turkey","portions":[],"servingSize":100,"servingUnit":"g","source":"manual","tags":[],"verificationPolicyDays":180}],"recipe":{"createdAt":1800000000,"id":"13D35D4A-0603-6E05-F032-2BC15DADEEAE","ingredients":[{"foodItemId":"D15E0000-0000-4000-8000-000000000002","id":"D15E0000-0000-4000-8000-000000000003","quantity":450,"unit":"g"}],"name":"Turkey chili","notes":"","servings":4,"source":"manual","steps":[{"id":"D15E0000-0000-4000-8000-000000000004","method":"simmer","text":"Simmer."}],"updatedAt":1800000000},"yield":4}
        """#

    @Test func theFrozenBytesStillRead() throws {
        let read = try #require(theirs(Data(Self.frozen.utf8)))
        #expect(read.content.recipe.name == "Turkey chili" && read.content.recipe.id == DishFixtures.item.uuid)
        #expect(read.cookedAt == Date(timeIntervalSince1970: 1_800_000_000) && read.yield == 4)
        #expect(read.content.recipe.ingredients.map(\.quantity) == [450] && read.content.foods.map(\.name) == ["Ground turkey"])
        #expect(try #require(HouseholdDishReading(own: Data(Self.frozen.utf8), item: DishFixtures.item)).content.recipe.steps?.map(\.text) == ["Simmer."])
    }

    // MARK: - What it carries

    /// Also of a recipe that is just the cook's, or came from a page: its notes, what was searched for, its own id and when it was
    /// written stay on the cook's device.
    @Test func thePrivateThingsOfARecipeAreNeverInIt() throws {
        var page = KitchenFixtures.webRecipe("Leek soup")
        page.notes = "for dad, he hates leeks"
        page.parentRecipeID = UUID()
        for content in [DishFixtures.content(), DishFixtures.nested(), HouseholdRecipeContent(recipe: page)] {
            let sent = text(try DishFixtures.body(content))
            for secret in ["salty", "secret", "hates leeks", "soup.jpg", "parentRecipeID", "web-query", "1799000000", content.recipe.id.uuidString, DishFixtures.id(9).uuidString] {
                #expect(!sent.contains(secret), "\(secret)")
            }
        }
        #expect(text(try DishFixtures.body(HouseholdRecipeContent(recipe: page))).contains("https://example.com/soup"))
    }

    @Test func aRecipeInsideTravelsWithItsFoodsAndItsNumbers() throws {
        let content = DishFixtures.nested(), read = try #require(theirs(try DishFixtures.body(content)))
        #expect(read.content.blocks.map(\.name) == ["Sauce"] && read.content.blocks.map(\.notes) == [""])
        let mine = RecipeFood.batchNutrition(of: content.recipe, foodItems: content.foods), here = RecipeFood.batchNutrition(of: read.content.recipe, foodItems: read.content.foods)
        #expect(mine?.macros == here?.macros && mine != nil)
    }

    @Test func aYieldNobodyCanCookIsLeftOut() throws {
        for yield in [nil, 0, -3, SharedRecipeLimits.maxServings + 1] { #expect(try !text(DishFixtures.body(yield: yield)).contains("yield")) }
    }

    // MARK: - Later and hostile

    @Test func whatALaterFernletAddedStays() throws {
        let bytes = try DishFixtures.changed { $0["picture"] = .string("later"); $0["keeps"] = .integer(4) }
        #expect(try HouseholdDishBody(decoding: bytes).encoded() == bytes)
        #expect(theirs(bytes)?.content == theirs(try DishFixtures.body())?.content)
        // One with a picture beside the recipe is larger than any recipe's body, and reads.
        let large = try DishFixtures.changed { $0["picture"] = .string(String(repeating: "p", count: 100 * 1024)) }
        #expect(large.count > HouseholdBounds.maxBodyBytes && theirs(large) != nil && HouseholdDishReading(own: large, item: DishFixtures.item) != nil)
    }

    @Test func whatIsTooLargeIsNeitherWrittenNorRead() throws {
        var content = DishFixtures.content()
        content.recipe.steps = (0 ..< 200).map { _ in RecipeStep(text: String(repeating: "Stir. ", count: 100)) }
        #expect(throws: HouseholdRecipeBodyError.tooLarge) { try DishFixtures.body(content) }
        let bytes = try DishFixtures.changed { $0["picture"] = .string(String(repeating: "p", count: 108 * 1024)) }
        #expect(theirs(bytes) == nil && HouseholdDishReading(own: bytes, item: DishFixtures.item) == nil)
        #expect(throws: HouseholdRecipeBodyError.tooLarge) { try HouseholdDishBody(decoding: bytes) }
    }

    @Test func whatIsNoDishIsNone() throws {
        var bodies = ["", "{}", "[]", "null", "soup", #"{"recipe":3,"cookedAt":1800000000}"#, String(repeating: "[", count: 90_000)].map { Data($0.utf8) }
        bodies.append(try DishFixtures.changed { $0["cookedAt"] = nil })
        for date in [JSONValue.integer(0), .integer(-5), .integer(.max), .string("today"), .number(1.5), .null] { bodies.append(try DishFixtures.changed { $0["cookedAt"] = date }) }
        for bytes in bodies {
            #expect(theirs(bytes) == nil, "\(text(bytes.prefix(60)))")
            #expect(HouseholdDishReading(own: bytes, item: DishFixtures.item) == nil)
        }
        for yield in [JSONValue.integer(.max), .integer(-1), .string("four"), .number(0.5)] {
            let read = theirs(try DishFixtures.changed { $0["yield"] = yield })
            #expect(read != nil && read?.yield == nil)
        }
    }

    @Test func somebodyElsesWordsAreCleanedAndBounded() throws {
        func named(_ name: String) throws -> HouseholdDishReading? {
            theirs(try DishFixtures.changed { body in
                guard case .object(var recipe)? = body["recipe"] else { return }
                recipe["name"] = .string(name)
                recipe["servings"] = .integer(90_000)
                recipe["notes"] = .string("x")
                body["recipe"] = .object(recipe)
            })
        }
        #expect(try named("Chili\u{202E}\n  con carne")?.content.recipe.name.contains("\n") == false)
        #expect(try #require(try named(String(repeating: "a", count: 9_000))).content.recipe.name.count <= SharedRecipeLimits.maxNameCharacters)
        #expect(try named("Chili")?.content.recipe.servings == SharedRecipeLimits.maxServings)
        for none in ["", "  \n", "\u{200B}"] { #expect(try named(none)?.content.recipe.name == "Hidden name") }
        // The cook sees their own words as they wrote them.
        let own = try #require(HouseholdDishReading(own: try DishFixtures.body(), item: DishFixtures.item))
        #expect(own.content.recipe.name == "Turkey chili")
    }
}
