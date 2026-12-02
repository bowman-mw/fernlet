// RecipeUnweighedSaveTests.swift
// FernletTests
//
// The owner's TikTok Mac and Cheese (2026-12-02): one ingredient whose amount its food cannot weigh
// ("1 cup gouda" on a row with no cup) kept Save and Log & save off with no reason shown. It now saves,
// adds nothing to the totals, and is counted and named wherever the totals go.

import Foundation
import Testing
import FoodCatalog
@testable import FernletDomainModel
@testable import FernletExchange
@testable import Fernlet

@MainActor
struct RecipeUnweighedSaveTests {
    nonisolated private static func food(_ name: String, protein: Int, fat: Int, portions: [FoodPortion] = []) -> FoodItem {
        FoodItem(name: name, servingSize: 100, servingUnit: "g", macros: Macros(protein: protein, carbs: 0, fat: fat),
                 micronutrients: Micronutrients(), category: "Dairy and Egg Products", source: .usda, tags: [], portions: portions)
    }

    /// A cheese with no cup, and one that weighs.
    private static let gouda = food("Test gouda wheel", protein: 25, fat: 27)
    private static let mozzarella = food("Test mozzarella", protein: 22, fat: 22)

    private static let goudaRow = ManualRecipeIngredientInput(
        name: gouda.name, selectedFoodItemId: gouda.id, quantity: 1, unit: "cup", protein: 25, carbs: 0, fat: 27)
    private static let mozzarellaRow = ManualRecipeIngredientInput(
        name: mozzarella.name, selectedFoodItemId: mozzarella.id, quantity: 200, unit: "g", protein: 22, carbs: 0, fat: 22)

    private static func store() -> FernletStore { makeTestStore(bundledFoodItems: [gouda, mozzarella]) }

    private static func savedMac(in store: FernletStore) -> RecipeDefinition {
        store.addRecipe(name: "Mac", servings: 2, ingredients: [goudaRow, mozzarellaRow], steps: [])
    }

    // MARK: - What still blocks Save

    @Test func anAmountThatCannotBeWeighedDoesNotBlockSave() {
        let rows = [Self.goudaRow, Self.mozzarellaRow]
        #expect(!Self.goudaRow.hasResolvedMacros(foodItems: [Self.gouda]), "the row must still be unweighable")
        #expect(RecipeSaveBlock.first(name: "Mac", rows: rows, foodItems: [Self.gouda, Self.mozzarella]) == nil)
        #expect(RecipeNutritionGaps.rowsWithoutNutrition(rows, foodItems: [Self.gouda, Self.mozzarella]) == 1)
    }

    @Test func whatStillBlocksIsNamedNameFirst() {
        let foods = [Self.gouda]
        #expect(RecipeSaveBlock.first(name: "  ", rows: [], foodItems: []) == .missingName)
        #expect(RecipeSaveBlock.first(name: "Mac", rows: [ManualRecipeIngredientInput()], foodItems: []) == .missingIngredient)
        #expect(RecipeSaveBlock.first(name: "Mac", rows: [Self.goudaRow], foodItems: []) == .row(name: Self.gouda.name),
                "its food is gone: saving would mint another food from its per-serving grams")
        for (quantity, unit) in [(0.0, "cup"), (-1, "cup"), (Double.nan, "cup"), (1, " ")] {
            var row = Self.goudaRow
            row.quantity = quantity
            row.unit = unit
            #expect(RecipeSaveBlock.first(name: "Mac", rows: [row], foodItems: foods) == .row(name: Self.gouda.name), "\(quantity) \(unit)")
        }
        #expect(RecipeSaveBlock.first(name: "Mac", rows: [ManualRecipeIngredientInput(name: "Salt", quantity: 0)], foodItems: []) == nil,
                "a hand-typed row saves as before")
    }

    // MARK: - Saved, totalled, logged

    @Test func theLineSavesAsItIsAddsNothingAndIsCounted() throws {
        let store = Self.store()
        let recipe = Self.savedMac(in: store)
        let line = try #require(recipe.ingredients.first)
        #expect(line.foodItemId == Self.gouda.id && line.quantity == 1 && line.unit == "cup")
        #expect(store.macroTotals(for: recipe) == MacroTotals(protein: 44, carbs: 0, fat: 44), "the mozzarella alone, not zero")
        #expect(store.linesWithoutNutrition(in: recipe) == 1)
        #expect(!store.foodItems.contains { $0.name == Self.gouda.name }, "no zero food of the person's own is minted")
    }

    @Test func logAndSaveLogsTheLinesThatWeighAndNamesTheOther() throws {
        let store = Self.store()
        let meal = try #require(store.logRecipe(Self.savedMac(in: store)))
        #expect(meal.macros == Macros(protein: 22, carbs: 0, fat: 22), "one of two servings")
        #expect(meal.componentSnapshots.map(\.name) == [Self.mozzarella.name])
        #expect(meal.note == "Logged from saved recipe. Not counted: 1 cup \(Self.gouda.name)")
        #expect(StoredFoodNote.displayedUncountedLines(in: meal.note) == "1 cup \(Self.gouda.name)")
        #expect(StoredFoodNote.displayedUncountedLines(in: "Logged from saved recipe.") == nil)
        #expect(StoredFoodNote.displayedMealNote(meal.note).contains(Self.gouda.name))
    }

    @Test func aRecipeWhoseLinesAllWeighKeepsThePlainNote() throws {
        let store = Self.store()
        let recipe = store.addRecipe(name: "Plain", servings: 1, ingredients: [Self.mozzarellaRow], steps: [])
        #expect(try #require(store.logRecipe(recipe)).note == "Logged from saved recipe.")
        #expect(store.linesWithoutNutrition(in: recipe) == 0)
    }

    @Test func aLineWhoseFoodIsGoneIsNamedInTheFrozenWords() throws {
        let gone = RecipeIngredient(foodItemId: UUID(), quantity: 40, unit: "g")
        let recipe = RecipeDefinition(name: "Chili", servings: 1,
                                      ingredients: [RecipeIngredient(foodItemId: Self.mozzarella.id, quantity: 100, unit: "g"), gone],
                                      source: "manual", createdAt: .now, updatedAt: .now)
        let meal = try #require(MealBuilder.mealFromRecipe(recipe, mealType: .dinner, foodItems: [Self.mozzarella]))
        #expect(meal.note == "Logged from saved recipe. Not counted: 40 g a food that is no longer saved")
        #expect(RecipeNutritionGaps.linesWithoutNutrition(in: recipe, foodItems: [Self.mozzarella]) == 1)
    }

    // MARK: - Edited again

    @Test func reopeningKeepsTheRowBoundAndItSavesAgain() throws {
        let store = Self.store()
        let recipe = Self.savedMac(in: store)
        let rows = RecipeEditorInputs.inputs(for: recipe.ingredients, foodItems: store.foodCatalog.items(forRecipe: recipe))
        #expect(rows.map(\.selectedFoodItemId) == [Self.gouda.id, Self.mozzarella.id])
        #expect(rows.first?.quantity == 1 && rows.first?.unit == "cup")
        #expect(RecipeSaveBlock.first(name: "Mac 2", rows: rows, foodItems: store.recipeEditorFoods(for: rows)) == nil)
        store.updateRecipe(recipe, name: "Mac 2", servings: 2, ingredients: rows, steps: [])
        let saved = try #require(store.recipes.first { $0.id == recipe.id })
        #expect(saved.name == "Mac 2" && saved.ingredients.first?.unit == "cup")
    }

    // MARK: - Used in another recipe

    @Test func aRecipeUsedInAnotherAddsWhatWeighsAndItsLineIsCounted() throws {
        let store = Self.store()
        let sauce = Self.savedMac(in: store)
        #expect(store.recipeFoodGap(for: sauce) == nil)
        let food = try #require(store.prepareRecipeFood(for: sauce))
        #expect(food.macros == Macros(protein: 44, carbs: 0, fat: 44))
        let pasta = store.addRecipe(name: "Baked pasta", servings: 1, ingredients: [
            ManualRecipeIngredientInput(name: sauce.name, selectedFoodItemId: sauce.id, quantity: 2, unit: "serving")
        ], steps: [])
        #expect(store.macroTotals(for: pasta).protein == 44)
        #expect(store.linesWithoutNutrition(in: pasta) == 1, "the sauce's gouda, a catalog food")
        let missing = RecipeDefinition(name: "Ghost", servings: 1,
                                       ingredients: [RecipeIngredient(foodItemId: UUID(), quantity: 1, unit: "g")],
                                       source: "manual", createdAt: .now, updatedAt: .now)
        #expect(RecipeFood.make(for: missing, foodItems: []) == nil, "a missing food still makes no recipe food")
    }

    @Test func aPartWithSuchALineStillBecomesARecipeTheParentCanUse() throws {
        let goudaLine = RecipeIngredient(foodItemId: Self.gouda.id, quantity: 1, unit: "cup")
        let cheeseLine = RecipeIngredient(foodItemId: Self.mozzarella.id, quantity: 100, unit: "g")
        let bowlLine = RecipeIngredient(foodItemId: Self.mozzarella.id, quantity: 50, unit: "g")
        let whole = RecipeDefinition(
            name: "Bake", servings: 1, ingredients: [goudaLine, cheeseLine, bowlLine], source: "manual",
            createdAt: .now, updatedAt: .now,
            components: [RecipeComponent(name: "Sauce", ingredientIDs: [goudaLine.id, cheeseLine.id], stepIDs: []),
                         RecipeComponent(name: "Bake", ingredientIDs: [bowlLine.id], stepIDs: [])])
        let split = RecipePartsMigration.migrated([whole]).recipes
        let foods = RecipeFoodSync.synced(foodItems: [], recipes: split, referenceFoods: [Self.gouda, Self.mozzarella])
        let parent = try #require(split.first { $0.id == whole.id })
        #expect(MealBuilder.macroTotals(for: parent, foodItems: foods + [Self.mozzarella]).protein == 33)
    }

    // MARK: - Shared

    @Test func sharingSendsTheLineAndTheFriendsCopyCountsIt() throws {
        let sender = Self.store()
        let recipe = Self.savedMac(in: sender)
        let foods = sender.foodCatalog.items(forRecipe: recipe)
        let payload = ExchangeRecipePayloadBuilder.payload(for: recipe, foodItems: foods)
        #expect(payload.ingredients.map(\.name) == [Self.gouda.name, Self.mozzarella.name])
        #expect(payload.ingredients.first?.protein == 0 && payload.ingredients.first?.unit == "cup")
        try ExchangeRecipePayloadValidator.validate(payload)
        let packet = try RecipeExchangePacket(recipe: recipe, foodItems: foods, includesNotes: true)
        #expect(try RecipeExchangePacket.decode(packet.encodedData()) == packet)

        let receiver = makeTestStore()
        let imported = try receiver.importRecipe(from: String(decoding: try JSONEncoder().encode(payload), as: UTF8.self))
        #expect(imported.ingredients.count == 2)
        #expect(receiver.macroTotals(for: imported) == sender.macroTotals(for: recipe))
        #expect(receiver.linesWithoutNutrition(in: imported) == 1)
    }

    @Test func anAmountNoReceiverAcceptsIsLeftOutOfTheShare() {
        let huge = RecipeIngredient(foodItemId: Self.gouda.id, quantity: 9_000, unit: "cup")
        let recipe = RecipeDefinition(name: "Vat", servings: 1, ingredients: [huge], source: "manual", createdAt: .now, updatedAt: .now)
        #expect(ExchangeRecipePayloadBuilder.payload(for: recipe, foodItems: [Self.gouda]).ingredients.isEmpty)
    }

    @Test func theSharedTextSaysTheTotalsAreLow() {
        let store = Self.store()
        let recipe = Self.savedMac(in: store)
        let text = RecipeShareText.text(for: recipe, foodItems: store.foodCatalog.items(forRecipe: recipe), showCalories: false,
                                        includesNotes: false, locale: Locale(identifier: "en_US"))
        #expect(text.contains("Totals are low: no nutrition yet for 1 ingredient."))
        #expect(text.contains(Self.gouda.name))
    }

    // MARK: - A typed name

    @Test func thePlanTierOpensTheReviewNamingTheLine() throws {
        let recipe = RecipeDefinition(
            name: "Mac", servings: 1,
            ingredients: [RecipeIngredient(foodItemId: Self.gouda.id, quantity: 1, unit: "cup"),
                          RecipeIngredient(foodItemId: Self.mozzarella.id, quantity: 100, unit: "g")],
            source: "manual", createdAt: .now, updatedAt: .now)
        let built = try #require(MealBuilder.weighedMealFromRecipe(recipe, mealType: .lunch, foodItems: [Self.gouda, Self.mozzarella]))
        #expect(built.unweighedLines == ["Mac: 1 cup \(Self.gouda.name)"])
        let resolution = MealResolutionService.planResolution(
            MealBuilder.PlanResult(meals: [built.meal], offeredRecipes: [], unweighedRecipeLines: built.unweighedLines),
            confidence: .high, unmatchedItems: [])
        #expect(resolution.needsReview && resolution.unweighedRecipeLines == built.unweighedLines)
    }
}
