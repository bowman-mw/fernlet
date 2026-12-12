// RecipeUnweighedLineTests.swift
// FernletTests
//
// Food search review 2026-11-29, F15 re-run on main (2026-11-30): a saved recipe with a line Fernlet
// cannot weigh ("150 g Waffle, NFS": a survey row with no gram weight, or a food that was deleted)
// used to be dropped whole when its name was typed, and the catalog's reading of the name logged at
// high confidence with no word about the recipe. Now the recipe logs from the lines that weigh, and
// the review opens naming the line that does not. Bundled catalog, model off.

import Foundation
import Testing
@testable import FernletDomainModel
import FoodCatalog
@testable import Fernlet

@MainActor
struct RecipeUnweighedLineTests {
    private struct Kitchen {
        let store: FernletStore
        let catalog: FoodCatalog
        let chicken: FoodItem
    }

    private static func kitchen() throws -> Kitchen {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount == FoodSearchCorpusTests.loadedRowCount)
        let store = makeTestStore(foodCatalog: catalog)
        store.settings.aiStatus = .off
        return Kitchen(
            store: store, catalog: catalog,
            chicken: try #require(catalog.results(for: "chicken", limit: 1, context: .userTyped).first)
        )
    }

    private static func recipe(_ name: String, _ lines: [RecipeIngredient]) -> RecipeDefinition {
        RecipeDefinition(
            name: name, servings: 2, ingredients: lines, source: "manual",
            createdAt: Date(timeIntervalSince1970: 10), updatedAt: Date(timeIntervalSince1970: 10)
        )
    }

    private static func grams(_ food: FoodItem, _ amount: Double) -> RecipeIngredient {
        RecipeIngredient(foodItemId: food.id, quantity: amount, unit: RecipeUnit.gram.rawValue)
    }

    /// The probe's case: a grams line on "Waffle, NFS", which no conversion weighs. The name logs the
    /// recipe from its chicken line, and the review opens naming the waffle line.
    @Test func aLineThatCannotBeWeighedOpensTheReviewNamingIt() async throws {
        let kitchen = try Self.kitchen()
        let waffle = try #require(
            kitchen.catalog.results(for: "waffle nfs", limit: 10, context: .userTyped).first { $0.name == "Waffle, NFS" }
        )
        try #require(Self.grams(waffle, 150).servingConversion(using: waffle) == nil, "the row must still be unweighable in grams")
        kitchen.store.setBookForTesting(recipes: [Self.recipe("Chicken and waffles", [Self.grams(kitchen.chicken, 300), Self.grams(waffle, 150)])])

        let resolution = await kitchen.store.resolveMeals(from: "chicken and waffles")
        #expect(resolution.needsReview)
        #expect(resolution.unweighedRecipeLines == ["Chicken and waffles: 150 g Waffle, NFS"])
        let meal = try #require(resolution.meals.first)
        #expect(resolution.meals.count == 1)
        #expect(meal.name == "Chicken and waffles")
        #expect(meal.mealSource == .recipe)
        #expect(meal.componentSnapshots.map(\.name) == [kitchen.chicken.name])
        #expect(meal.componentSnapshots.first?.quantity == 150, "one of the recipe's two servings")
    }

    /// A line whose food is gone is named too, and a recipe whose every line weighs logs exactly as
    /// before, with nothing to review.
    @Test func aMissingFoodIsNamedAndAWholeRecipeIsUnchanged() async throws {
        let kitchen = try Self.kitchen()
        let gone = RecipeIngredient(foodItemId: UUID(), quantity: 40, unit: RecipeUnit.gram.rawValue)
        kitchen.store.setBookForTesting(recipes: [Self.recipe("Chili", [Self.grams(kitchen.chicken, 200), gone])])
        let short = await kitchen.store.resolveMeals(from: "chili")
        #expect(short.needsReview)
        #expect(short.unweighedRecipeLines == ["Chili: 40 g a food that is no longer saved"])
        #expect(short.meals.first?.mealSource == .recipe)

        let whole = Self.recipe("Chili", [Self.grams(kitchen.chicken, 200)])
        kitchen.store.setBookForTesting(recipes: [whole])
        let logged = await kitchen.store.resolveMeals(from: "chili")
        #expect(logged.needsReview == false)
        #expect(logged.unweighedRecipeLines.isEmpty)
        let foods = kitchen.catalog.items(forRecipes: [whole])
        let built = try #require(MealBuilder.weighedMealFromRecipe(whole, mealType: .lunch, foodItems: foods))
        let plain = try #require(MealBuilder.mealFromRecipe(whole, mealType: .lunch, foodItems: foods))
        #expect(built.unweighedLines.isEmpty)
        #expect(built.meal.macros == plain.macros)
        #expect(built.meal.componentSnapshots.map(\.quantity) == plain.componentSnapshots.map(\.quantity))
    }

    /// The unweighed lines ride through the merge with the rest of the text, so a recipe beside
    /// another food still opens the review naming them.
    @Test func theLinesSurviveTheMergeWithAnotherFood() async throws {
        let kitchen = try Self.kitchen()
        let gone = RecipeIngredient(foodItemId: UUID(), quantity: 40, unit: RecipeUnit.gram.rawValue)
        kitchen.store.setBookForTesting(recipes: [Self.recipe("Chili", [Self.grams(kitchen.chicken, 200), gone])])
        let both = await kitchen.store.resolveMeals(from: "chili and 1 cup rice")
        #expect(both.needsReview)
        #expect(both.unweighedRecipeLines == ["Chili: 40 g a food that is no longer saved"])
        #expect(both.meals.count == 1)
        #expect(both.meals.first?.componentSnapshots.count == 2, "the chili's chicken line and the rice")
    }
}
