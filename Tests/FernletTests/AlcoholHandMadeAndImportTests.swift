// AlcoholHandMadeAndImportTests.swift
// FernletTests
//
// Alcohol counts toward calories (`AlcoholCaloriesTests`, the owner's decision, 2026-11-30). A recipe
// line turned to "Manual" still lost it, and nothing shows it; that is held here.
//
// A. A recipe line turned to "Manual". The row copied protein, carbohydrate and fat and nothing else,
//    so 750 g of wine fell to the calories of its carbohydrate, and a saved recipe reopened its custom
//    foods as three numbers and saved them back that way. `ManualRecipeIngredientInput.alcohol` is an
//    unseen passenger: seeded with the three grams, stored on the food the row mints, carried back
//    when the recipe reopens, and dropped when the row is retyped into another food.

import Foundation
import Testing
import FernletDomainModel
import FoodCatalog
@testable import Fernlet

struct AlcoholHandMadeAndImportTests {
    static let savedAt = Date(timeIntervalSince1970: 1_779_588_000)

    /// A recipe line bound to `food` for `grams` of it, as a suggestion tap leaves it.
    static func boundLine(_ food: FoodItem, grams: Double) -> ManualRecipeIngredientInput {
        ManualRecipeIngredientInput(name: food.name, selectedFoodItemId: food.id, quantity: grams,
                                    unit: RecipeUnit.gram.rawValue)
    }

    /// What the editor's "Manual" does to a bound line (`RecipeIngredientEditor.useManualNutrition`,
    /// a private SwiftUI method, so its steps are repeated here): the amount stays, the row unbinds,
    /// and the grams the locked panel showed for that amount are seeded.
    static func turnedManual(_ bound: ManualRecipeIngredientInput, food: FoodItem) -> ManualRecipeIngredientInput {
        let shown = bound.resolvedPreciseMacros(foodItems: [food])
        var row = bound.droppingPortion()
        row.selectedFoodItemId = nil
        row.pickedForSearch = nil
        row.seedManualGrams(shown ?? PreciseMacros(protein: 0, carbs: 0, fat: 0))
        return row
    }

    /// 750 g of the table wine fixture (3 g carbohydrate and 10 g alcohol per 100 g), turned to Manual.
    static func manualWineLine() -> ManualRecipeIngredientInput {
        let wine = AlcoholCaloriesTests.wine()
        return turnedManual(boundLine(wine, grams: 750), food: wine)
    }

    /// The bottle's whole grams: 22.5 g of carbohydrate rounds to 23, and 75 g of alcohol.
    static let bottle = Macros(protein: 0, carbs: 23, fat: 0, alcohol: 75)

    // MARK: - (A) A recipe line turned to "Manual"

    @Test func aWineLineTurnedManualKeepsItsCalories() {
        let wine = AlcoholCaloriesTests.wine()
        let bound = Self.boundLine(wine, grams: 750)
        #expect(bound.resolvedMacros(foodItems: [wine]) == Self.bottle)
        #expect(bound.alcohol == 0, "a bound line reads its food; it carries none of its own")

        let manual = Self.turnedManual(bound, food: wine)
        #expect(manual.selectedFoodItemId == nil && manual.quantity == 750 && manual.unit == "g")
        #expect(manual.carbs == 23 && manual.alcohol == 75)
        #expect(manual.macros == Self.bottle && manual.macros.calories == 617, "92 kcal before the passenger")
        // The collapsed row's "· N cal" and the recipe's per-serving total both read these two.
        #expect(manual.resolvedMacros(foodItems: []) == Self.bottle)
        #expect(manual.resolvedPreciseMacros(foodItems: [])?.rounded.calories == 617)
        // Retyping the three shown grams leaves the passenger where it is.
        var retyped = manual
        retyped.carbs = 20
        #expect(retyped.macros == Macros(protein: 0, carbs: 20, fat: 0, alcohol: 75))
    }

    /// An amount the food cannot weigh seeds empty grams ("macros for the amount shown"), and no alcohol.
    @Test func anAmountTheFoodCannotWeighSeedsNoAlcohol() {
        // A row with no portions, as the importer's own "1 each ramen" fixture: "each" cannot be weighed.
        var wine = FoodSearchHistoryRankingTests.food("Wine")
        wine.macros = Macros(protein: 0, carbs: 3, fat: 0, alcohol: 10)
        var bound = Self.boundLine(wine, grams: 2)
        bound.unit = RecipeUnit.each.rawValue
        #expect(bound.resolvedPreciseMacros(foodItems: [wine]) == nil, "the fixture has no count portion")
        let manual = Self.turnedManual(bound, food: wine)
        #expect(manual.macros == Macros.zero && manual.alcohol == 0)
        // Seeding over a row that carried some clears it.
        var carried = Self.manualWineLine()
        carried.seedManualGrams(PreciseMacros(protein: 0, carbs: 0, fat: 0))
        #expect(carried.alcohol == 0 && carried.macros == Macros.zero)
    }

    @Test func theFoodTheRowMintsCarriesTheAlcohol() throws {
        var foods: [FoodItem] = []
        let food = CustomIngredientUpsert.resolve(ingredient: Self.manualWineLine(), in: &foods, verifiedAt: Self.savedAt)
        #expect(food.source == .manual && food.servingSize == 750 && food.servingUnit == "g")
        #expect(food.macros == Self.bottle && food.calories == 617)
        #expect(foods.map(\.id) == [food.id])
        #expect(try AlcoholCaloriesTests.sortedJSON(food).contains(#""alcohol":75"#))
        #expect(!food.isCustomIngredientWithoutNutrition)
    }

    /// Saving over the person's food of the same name keeps the alcohol when the row carries it, and
    /// freshly typed numbers under that name (a row that carries none) store none.
    @Test func savingOverAnExistingFoodKeepsTheAlcoholTheRowCarries() {
        var foods: [FoodItem] = []
        let first = CustomIngredientUpsert.resolve(ingredient: Self.manualWineLine(), in: &foods, verifiedAt: Self.savedAt)
        var again = Self.manualWineLine()
        again.carbs = 20
        let second = CustomIngredientUpsert.resolve(ingredient: again, in: &foods, verifiedAt: Self.savedAt)
        #expect(second.id == first.id && foods.count == 1)
        #expect(second.macros == Macros(protein: 0, carbs: 20, fat: 0, alcohol: 75))

        let typed = ManualRecipeIngredientInput(name: first.name, quantity: 750, unit: "g", protein: 0, carbs: 20, fat: 0)
        let third = CustomIngredientUpsert.resolve(ingredient: typed, in: &foods, verifiedAt: Self.savedAt)
        #expect(third.id == first.id && third.macros == Macros(protein: 0, carbs: 20, fat: 0))
    }

    /// The real reopen path (`RecipeEditorInputs.inputs`, the one-part editor's and every part's):
    /// a custom food comes back as a hand-typed row with its alcohol, and a second save keeps it.
    @MainActor @Test func aReopenedRecipeRowKeepsTheAlcoholThroughASecondSave() throws {
        var foods: [FoodItem] = []
        let lines = CustomIngredientUpsert.recipeIngredients(from: [Self.manualWineLine()], in: &foods, verifiedAt: Self.savedAt)
        let reopened = RecipeEditorInputs.inputs(for: lines, foodItems: foods)
        let row = try #require(reopened.first)
        #expect(reopened.count == 1 && row.selectedFoodItemId == nil)
        #expect(row.quantity == 750 && row.unit == "g" && row.alcohol == 75 && row.macros == Self.bottle)

        let again = CustomIngredientUpsert.recipeIngredients(from: reopened, in: &foods, verifiedAt: Self.savedAt)
        #expect(foods.count == 1 && foods.first?.macros == Self.bottle, "\(foods.map(\.macros))")
        #expect(again.map(\.foodItemId) == lines.map(\.foodItemId))
        let recipe = RecipeDefinition(name: "Braise", servings: 4, ingredients: again, source: "manual",
                                      createdAt: Self.savedAt, updatedAt: Self.savedAt)
        #expect(MealBuilder.macroTotals(for: recipe, foodItems: foods) == MacroTotals(protein: 0, carbs: 23, fat: 0, alcohol: 75))
    }

    /// A custom food with fractional grams and alcohol reopens with both, and a catalog drink reopens
    /// bound, carrying none of its own.
    @Test func aReopenedRowCarriesAlcoholOnlyForACustomFood() throws {
        let punch = FoodItem(name: "House punch", servingSize: 100, servingUnit: "g",
                             macros: Macros(protein: 0, carbs: 9, fat: 0, alcohol: 6), micronutrients: Micronutrients(),
                             category: "custom ingredient", source: .manual, tags: ["recipe", "custom"],
                             preciseMacros: PreciseMacros(protein: 0.2, carbs: 9.4, fat: 0))
        let wine = AlcoholCaloriesTests.wine()
        let rows = RecipeEditorInputs.inputs(
            for: [RecipeIngredient(foodItemId: punch.id, quantity: 100, unit: "g"),
                  RecipeIngredient(foodItemId: wine.id, quantity: 750, unit: "g")],
            foodItems: [punch, wine])
        try #require(rows.count == 2)
        #expect(rows[0].selectedFoodItemId == nil && rows[0].protein == 0.2 && rows[0].carbs == 9.4 && rows[0].alcohol == 6)
        var foods = [punch]
        let saved = CustomIngredientUpsert.resolve(ingredient: rows[0], in: &foods, verifiedAt: Self.savedAt)
        #expect(saved.id == punch.id && saved.macros == punch.macros && saved.exactMacros == punch.exactMacros)

        #expect(rows[1].selectedFoodItemId == wine.id && rows[1].alcohol == 0)
        #expect(rows[1].resolvedMacros(foodItems: [wine])?.alcohol == 75, "it reads its food's")
    }

    /// The save the editor runs, through the store: add, reopen, update.
    @MainActor @Test func aSavedRecipeKeepsTheWineThroughTheStore() throws {
        let store = makeTestStore()
        let recipe = store.addRecipe(name: "Braise", servings: 4, ingredients: [Self.manualWineLine()])
        #expect(MealBuilder.macroTotals(for: recipe, foodItems: store.foodItems).alcohol == 75)

        let reopened = RecipeEditorInputs.inputs(for: recipe.ingredients, foodItems: store.foodItems)
        #expect(reopened.map(\.alcohol) == [75])
        store.updateRecipe(recipe, name: "Braise", servings: 4, ingredients: reopened, steps: nil)
        let saved = try #require(store.recipes.first { $0.id == recipe.id })
        let totals = MealBuilder.macroTotals(for: saved, foodItems: store.foodItems)
        #expect(totals == MacroTotals(protein: 0, carbs: 23, fat: 0, alcohol: 75))
        #expect(totals.dividedPerServing(by: 4).calories == 157, "6 g of carbohydrate and 19 g of alcohol a serving")
    }

    /// Nobody can see the passenger, so it does not outlive its name: a row retyped into another food
    /// loses it, and a change of case or punctuation alone does not.
    @Test func aRetypedRowDoesNotKeepTheWinesAlcohol() {
        var row = Self.manualWineLine()
        let original = row.name
        row.name = "alcoholic beverage wine table ALL"
        row.forgetAlcoholIfRenamed(from: original)
        #expect(row.alcohol == 75, "the same food by its normalized name")

        let before = row.name
        row.name = "Chicken stock"
        row.forgetAlcoholIfRenamed(from: before)
        #expect(row.alcohol == 0 && row.carbs == 23, "the shown grams are the person's to correct; the unseen one goes")
        #expect(row.macros.calories == 92)

        // One more letter is another name too.
        var longer = Self.manualWineLine()
        longer.name = original + "s"
        longer.forgetAlcoholIfRenamed(from: original)
        #expect(longer.alcohol == 0)

        // Binding a row seeds the food's three grams and none of its alcohol (the editor's `select`).
        var bound = Self.manualWineLine()
        bound.seedManualGrams(AlcoholCaloriesTests.wine().exactMacros.carrying(alcohol: 0))
        #expect(bound.alcohol == 0 && bound.carbs == 3)
    }

    @Test func aRowWithoutAlcoholStoresAFoodWithNoAlcoholKey() throws {
        var foods: [FoodItem] = []
        let row = ManualRecipeIngredientInput(name: "Chicken stock", quantity: 2, unit: "cup", protein: 6, carbs: 2.5, fat: 1)
        #expect(row.alcohol == 0 && row.preciseMacros == PreciseMacros(protein: 6, carbs: 2.5, fat: 1))
        let food = CustomIngredientUpsert.resolve(ingredient: row, in: &foods, verifiedAt: Self.savedAt)
        #expect(food.macros == Macros(protein: 6, carbs: 3, fat: 1))
        #expect(!(try AlcoholCaloriesTests.sortedJSON(food)).contains("alcohol"))
    }

    /// A spirit turned to Manual is three zeros and its alcohol: its line counts, so it is not one of
    /// the lines "without nutrition" that make a recipe say its totals are low.
    @Test func aSpiritTurnedManualIsNotALineWithoutNutrition() {
        let vodka = FoodItem(name: "Vodka", servingSize: 100, servingUnit: "g",
                             macros: Macros(protein: 0, carbs: 0, fat: 0, alcohol: 33), micronutrients: Micronutrients(),
                             category: "Beverages", source: .usda, tags: [])
        let manual = Self.turnedManual(Self.boundLine(vodka, grams: 42), food: vodka)
        #expect(manual.macros == Macros(protein: 0, carbs: 0, fat: 0, alcohol: 14))
        #expect(RecipeNutritionGaps.rowsWithoutNutrition([manual]) == 0)
        let blank = ManualRecipeIngredientInput(name: "Mystery", quantity: 1, unit: "cup")
        #expect(RecipeNutritionGaps.rowsWithoutNutrition([manual, blank]) == 1, "a row with nothing still counts")
        var foods: [FoodItem] = []
        let food = CustomIngredientUpsert.resolve(ingredient: manual, in: &foods, verifiedAt: Self.savedAt)
        #expect(!food.isCustomIngredientWithoutNutrition && food.calories == 98)
    }
}
