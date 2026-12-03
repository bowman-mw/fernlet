// RecipeSeasoningTests.swift
// FernletTests
//
// Herbs, spices, salt and pepper never leave a recipe's totals low (owner, 2026-12-02).

import Foundation
import Testing
@testable import FernletDomainModel
@testable import Fernlet

@MainActor
struct RecipeSeasoningTests {
    nonisolated private static func food(_ name: String, category: String, portions: [FoodPortion] = []) -> FoodItem {
        FoodItem(name: name, servingSize: 100, servingUnit: "g", macros: Macros(protein: 14, carbs: 54, fat: 13),
                 micronutrients: Micronutrients(), category: category, source: .usda, tags: [], portions: portions)
    }

    @Test func namesThatAreOnlySeasonings() {
        for name in [
            "Salt and pepper", "salt and pepper to taste", "Chives to garnish", "fresh parsley", "Smoked Paprika",
            "Spices, oregano, dried", "Spices, garlic powder", "red pepper flakes", "a pinch of salt", "Parsley, fresh",
            "Coriander (cilantro) leaves, raw", "Chives, freeze-dried", "bay leaves", "Salt, table",
            "sal y pimienta al gusto", "perejil picado", "cilantro fresco", "pimentón dulce", "ajo en polvo", "nuez moscada",
            "Old Bay seasoning", "cajun seasoning", "five spice powder", "tajin", "monk fruit sweetener", "stevia", "sugar substitute",
            "Swerve brown sugar", "Lakanto monkfruit sweetener", "Tony Chachere's"
        ] {
            #expect(RecipeSeasonings.isSeasoning(named: name), "\(name) is a seasoning")
        }
    }

    @Test func foodsThatAreNot() {
        for name in [
            "bell pepper", "red pepper", "sweet pepper", "garlic", "Cheese, gouda", "dill pickles", "mint ice cream",
            "herb butter", "your pasta of choice", "celery", "fennel", "Mystery spice", "to taste", "fresh", "",
            "curry", "salted butter", "pimiento", "ajo", "onion", "protein powder", "baking powder", "sugar", "fruit", "lemon", "cinnamon sugar", "salt and sugar", "brown sugar"
        ] {
            #expect(!RecipeSeasonings.isSeasoning(named: name), "\(name) is not a seasoning")
        }
    }

    /// The catalog files a spice by its aisle, whatever its brand calls it; a breading is not in one.
    @Test func theCatalogsHerbAndSpiceAisles() {
        #expect(RecipeSeasonings.isSeasoning(Self.food("Perfect Blend", category: "Herbs & Spices")))
        #expect(RecipeSeasonings.isSeasoning(Self.food("Spices, poultry seasoning", category: "Spices and Herbs")))
        #expect(!RecipeSeasonings.isSeasoning(Self.food("Crispy Breading", category: "Seasoning Mixes, Salts, Marinades & Tenderizers")))
        #expect(RecipeSeasonings.categories == ["Spices and Herbs", "Herbs & Spices", "Herbs/Spices/Extracts"],
                "frozen: compared with a catalog row's category exactly")
    }

    /// The word lists are frozen matching tokens, folded and never localized.
    @Test func theTokensAreFoldedAndDisjoint() {
        let words = RecipeSeasonings.seasoningWords.union(RecipeSeasonings.companionWords).union(RecipeSeasonings.sweetenerCompanions)
            .union(RecipeSeasonings.seasoningPhrases.flatMap { $0 })
        #expect(words.allSatisfy { $0 == LanguagePack.folded($0) && $0.allSatisfy(\.isLetter) })
        #expect(RecipeSeasonings.seasoningWords.isDisjoint(with: RecipeSeasonings.companionWords))
    }

    @Test func aSeasoningIsNeverALineWithoutNutritionAndStillCountsWhenItWeighs() {
        let paprika = Self.food("Smoked Paprika", category: "Herbs & Spices")
        let weighed = Self.food("Spices, paprika", category: "Spices and Herbs",
                                portions: [FoodPortion(amount: 1, unit: "tbsp", gramWeight: 6.8)])
        func recipe(_ food: FoodItem) -> RecipeDefinition {
            RecipeDefinition(name: "Mac", servings: 1,
                             ingredients: [RecipeIngredient(foodItemId: food.id, quantity: 2, unit: "tbsp")],
                             source: "manual", createdAt: .now, updatedAt: .now)
        }
        #expect(RecipeNutritionGaps.linesWithoutNutrition(in: recipe(paprika), foodItems: [paprika]) == 0)
        #expect(MealBuilder.macroTotals(for: recipe(paprika), foodItems: [paprika]) == MacroTotals())
        #expect(RecipeNutritionGaps.linesWithoutNutrition(in: recipe(weighed), foodItems: [weighed]) == 0)
        #expect(MealBuilder.macroTotals(for: recipe(weighed), foodItems: [weighed]).carbs == 7, "13.6 g of it")

        let rows = [ManualRecipeIngredientInput(name: "Salt and pepper"),
                    ManualRecipeIngredientInput(name: "Smoked Paprika", selectedFoodItemId: paprika.id, quantity: 2, unit: "tbsp"),
                    ManualRecipeIngredientInput(name: "your pasta of choice", quantity: 2, unit: "lb")]
        #expect(RecipeNutritionGaps.rowsWithoutNutrition(rows, foodItems: [paprika]) == 1, "only the pasta")
    }
}
