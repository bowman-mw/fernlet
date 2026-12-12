// MealRecipeOfferTests.swift
// FernletTests
//
// Food search review 2026-11-29, F15 re-run on main (2026-11-30): Log meal's "What did you eat?"
// list offers a saved recipe first, "Your recipe: …", when the typed words are its full name. These
// pin the store half the row stands on: the offer is the recipe Save would read from the same words
// (`FernletStore.namedRecipePick(for:)`), and a picked row resolves to that recipe
// (`FernletStore.recipeResolution(for:type:)`), a tie included. Bundled catalog, model off.

import Foundation
import Testing
@testable import FernletDomainModel
import FoodCatalog
@testable import Fernlet

@MainActor
struct MealRecipeOfferTests {
    private struct Kitchen {
        let store: FernletStore
        let chicken: FoodItem
        let waffles: FoodItem

        func recipe(_ name: String, chickenGrams: Double = 150, edited: TimeInterval = 10) -> RecipeDefinition {
            RecipeDefinition(
                name: name, servings: 1,
                ingredients: [
                    RecipeIngredient(foodItemId: chicken.id, quantity: chickenGrams, unit: RecipeUnit.gram.rawValue),
                    RecipeIngredient(foodItemId: waffles.id, quantity: 100, unit: RecipeUnit.gram.rawValue)
                ],
                source: "manual",
                createdAt: Date(timeIntervalSince1970: edited), updatedAt: Date(timeIntervalSince1970: edited)
            )
        }
    }

    private static func kitchen() throws -> Kitchen {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount == FoodSearchCorpusTests.loadedRowCount)
        let store = makeTestStore(foodCatalog: catalog)
        store.settings.aiStatus = .off
        return Kitchen(
            store: store,
            chicken: try #require(catalog.results(for: "chicken", limit: 1, context: .userTyped).first),
            waffles: try #require(catalog.results(for: "waffles", limit: 1, context: .userTyped).first)
        )
    }

    /// The row is offered for the recipe's full name in the words Save reads, and only then: one word
    /// of the name, a measured amount, or an empty field offers nothing.
    @Test func theOfferIsTheRecipeSaveWouldRead() throws {
        let kitchen = try Self.kitchen()
        #expect(kitchen.store.namedRecipePick(for: "chicken noodle soup") == nil, "no recipe saved, nothing offered")
        kitchen.store.setBookForTesting(recipes: [kitchen.recipe("Chicken noodle soup"), kitchen.recipe("Chili")])

        #expect(kitchen.store.namedRecipePick(for: "chicken noodle soup")?.recipe.name == "Chicken noodle soup")
        #expect(kitchen.store.namedRecipePick(for: "Chicken Noodle Soup ")?.recipe.name == "Chicken noodle soup")
        let two = try #require(kitchen.store.namedRecipePick(for: "2 chili"))
        #expect(two.recipe.name == "Chili")
        #expect(two.servings == 2)
        for typed in ["chicken", "noodle soup", "1 cup chili", "", "   "] {
            #expect(kitchen.store.namedRecipePick(for: typed) == nil, "\(typed) offered a recipe")
        }
    }

    /// A picked row resolves to its recipe, at its typed servings, logged as the recipe; the same
    /// meal the typed words resolve to.
    @Test func aPickedRowResolvesToItsRecipe() async throws {
        let kitchen = try Self.kitchen()
        kitchen.store.setBookForTesting(recipes: [kitchen.recipe("Chicken and waffles")])
        let pick = try #require(kitchen.store.namedRecipePick(for: "2 chicken and waffles"))

        let picked = try #require(kitchen.store.recipeResolution(for: pick))
        #expect(picked.needsReview == false)
        #expect(picked.meals.count == 1)
        #expect(picked.meals.first?.name == "Chicken and waffles")
        #expect(picked.meals.first?.mealSource == .recipe)
        #expect(picked.meals.first?.componentSnapshots.first?.quantity == 300)

        let typed = await kitchen.store.resolveMeals(from: "2 chicken and waffles")
        #expect(typed.meals.first?.macros == picked.meals.first?.macros)
    }

    /// Two recipes of one name: the row offers the most recently edited, and picking it still opens
    /// the review naming the recipe, as typing the name does.
    @Test func aTiedPickStillOpensTheReview() throws {
        let kitchen = try Self.kitchen()
        kitchen.store.setBookForTesting(recipes: [
            kitchen.recipe("Chicken and waffles", edited: 10),
            kitchen.recipe("Chicken and waffles", chickenGrams: 200, edited: 20)
        ])
        let pick = try #require(kitchen.store.namedRecipePick(for: "chicken and waffles"))
        #expect(pick.isTied)
        let picked = try #require(kitchen.store.recipeResolution(for: pick))
        #expect(picked.needsReview)
        #expect(picked.tiedRecipeNames == ["Chicken and waffles"])
        #expect(picked.meals.first?.componentSnapshots.first?.quantity == 200)
    }
}
