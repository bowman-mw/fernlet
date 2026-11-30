// AlcoholHandMadeAndImportTests.swift
// FernletTests
//
// Alcohol counts toward calories (`AlcoholCaloriesTests`, the owner's decision, 2026-11-30). Three
// places still lost it, and none of them shows it; each is held here.
//
// A. A recipe line turned to "Manual". The row copied protein, carbohydrate and fat and nothing else,
//    so 750 g of wine fell to the calories of its carbohydrate, and a saved recipe reopened its custom
//    foods as three numbers and saved them back that way. `ManualRecipeIngredientInput.alcohol` is an
//    unseen passenger: seeded with the three grams, stored on the food the row mints, carried back
//    when the recipe reopens, and dropped when the row is retyped into another food.
// B. A recipe read from a web page. The ingredient estimate summed three grams of each line's
//    `Macros`; it sums the fourth too, and a page that states its own nutrition gets the lines'
//    alcohol added under its stated calories as a ceiling.
// E. The person's own data export. A meal states `alcoholGrams` when it has any, so the exported
//    calories add up; a meal with none exports byte for byte as before.

import Foundation
import Testing
import FernletDomainModel
import FoodCatalog
import AppServices
import CloudKitSync
@testable import AIProviders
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

    // MARK: - (B) A recipe read from a web page

    /// A small catalog with one drink: the fixture foods of the importer's own tests (5 g protein,
    /// 10 g carbohydrate and 2 g fat per 100 g) and a wine at 3 g carbohydrate and 10 g alcohol.
    static func catalogWithWine() -> FoodCatalog {
        var wine = FoodSearchHistoryRankingTests.food("Wine")
        wine.macros = Macros(protein: 0, carbs: 3, fat: 0, alcohol: 10)
        return FoodCatalog(source: InMemoryBundledFoodSource([wine, FoodSearchHistoryRankingTests.food("Flour")]))
    }

    static let pageURL = URL(string: "https://example.com/braise")

    /// A schema.org `Recipe` with a bottle's worth of wine over two servings, and `nutrition` when given.
    static func page(nutrition: [String: Any]?) -> [String: Any] {
        var recipe: [String: Any] = ["name": "Braise", "recipeIngredient": ["600 g wine", "100 g flour"], "recipeYield": 2]
        recipe["nutrition"] = nutrition
        return recipe
    }

    @Test func theIngredientEstimateCountsAlcohol() throws {
        let catalog = Self.catalogWithWine()
        let estimate = try #require(RecipeWebImporter.ingredientEstimate(["600 g wine", "100 g flour"], servings: 2, catalog: catalog))
        #expect(estimate == IngredientMacroEstimate(protein: 3, carbs: 14, fat: 1, alcohol: 30, uncountedLines: 0))

        // A list with no drink estimates the three grams it always did, and no alcohol.
        let plain = try #require(RecipeWebImporter.ingredientEstimate(["100 g flour"], servings: 1, catalog: catalog))
        #expect(plain == IngredientMacroEstimate(protein: 5, carbs: 10, fat: 2, uncountedLines: 0) && plain.alcohol == 0)
    }

    /// A page with no nutrition of its own: the estimate's alcohol rides into the saved recipe's
    /// macros, so its calories count it.
    @MainActor @Test func anEstimatedImportCountsTheWineInItsCalories() throws {
        let url = try #require(Self.pageURL)
        let imported = try #require(RecipeWebImporter.importedRecipe(
            from: Self.page(nutrition: nil), sourceURL: url, catalog: Self.catalogWithWine()))
        #expect((imported.protein, imported.carbs, imported.fat, imported.alcohol) == (3, 14, 1, 30))
        let macros = try #require(RecipeDefinition(importedRecipe: imported, now: Self.savedAt).webImport?.macros)
        #expect(macros == Macros(protein: 3, carbs: 14, fat: 1, alcohol: 30))
        #expect(macros.calories == 12 + 56 + 9 + 210)

        var plainPage = Self.page(nutrition: nil)
        plainPage["recipeIngredient"] = ["100 g flour"]
        let plain = try #require(RecipeWebImporter.importedRecipe(from: plainPage, sourceURL: url, catalog: Self.catalogWithWine()))
        #expect(plain.alcohol == 0)
        let stored = try #require(RecipeDefinition(importedRecipe: plain, now: Self.savedAt).webImport)
        #expect(stored.macros == Macros(protein: 3, carbs: 5, fat: 1))
        #expect(!(try AlcoholCaloriesTests.sortedJSON(stored)).contains("alcohol"), "no key for a recipe with none")
    }

    /// A page that states its own nutrition keeps its three grams, and gets the lines' alcohol beside
    /// them, under what its stated calories can hold.
    @MainActor @Test func aPageStatedImportAddsTheLinesAlcoholUnderThePagesCalories() throws {
        let url = try #require(Self.pageURL)
        let catalog = Self.catalogWithWine()
        func imported(calories: Any?) throws -> ImportedRecipe {
            var nutrition: [String: Any] = ["proteinContent": "30 g", "carbohydrateContent": "20 g", "fatContent": "10 g"]
            nutrition["calories"] = calories
            return try #require(RecipeWebImporter.importedRecipe(from: Self.page(nutrition: nutrition), sourceURL: url, catalog: catalog))
        }
        // The three grams are 290 kcal. A page stating 500 leaves 210 and a tenth (50): room for 37 g.
        let roomy = try imported(calories: "500 kcal")
        #expect((roomy.protein, roomy.carbs, roomy.fat, roomy.alcohol) == (30, 20, 10, 30))
        #expect(roomy.uncountedIngredientCount == 0 && roomy.estimatedIngredientCount == 0, "the label's counts are not the estimate's")
        #expect(RecipeDefinition(importedRecipe: roomy, now: Self.savedAt).webImport?.macros.calories == 500)
        // A page stating 300 leaves 10 and a tenth (30): 40 kcal holds 5 g.
        #expect(try imported(calories: "300 calories").alcohol == 5)
        #expect(try imported(calories: 300).alcohol == 5)
        // Kilojoules are another unit, and a page that states no calories gives no ceiling.
        #expect(try imported(calories: "1255 kJ").alcohol == 30)
        #expect(try imported(calories: nil).alcohol == 30)
    }

    @Test func thePagesOwnCaloriesAreTheCeilingForAddedAlcohol() {
        func alcohol(_ estimate: Int, stated: Double?, _ protein: Int = 30, _ carbs: Int = 20, _ fat: Int = 10) -> Int {
            RecipeWebImporter.alcoholWithinStatedCalories(estimate: estimate, statedCalories: stated, protein: protein, carbs: carbs, fat: fat)
        }
        #expect(alcohol(30, stated: 500) == 30, "under the ceiling passes whole")
        #expect(alcohol(37, stated: 500) == 37 && alcohol(38, stated: 500) == 37, "260 kcal holds 37 g")
        #expect(alcohol(30, stated: 300) == 5, "above it is cut")
        #expect(alcohol(30, stated: 290) == 4 && alcohol(30, stated: 100) == 1, "the slack alone: a tenth, or 13 kcal")
        #expect(alcohol(30, stated: 0) == 1)
        #expect(alcohol(30, stated: nil) == 30, "no stated calories: the estimate as it is")
        #expect(alcohol(0, stated: 500) == 0 && alcohol(-4, stated: 500) == 0 && alcohol(-4, stated: nil) == 0)
        // Page-controlled figures of any size never trap.
        #expect(alcohol(30, stated: 1e300) == 30 && alcohol(30, stated: .infinity) == 30 && alcohol(30, stated: .nan) == 30)
        #expect(alcohol(30, stated: -5) == 30, "a figure this code would not read as calories is no ceiling")
        #expect(alcohol(.max, stated: 500, .max, .max, .max) == 7)
    }

    @Test func statedCaloriesReadKilocaloriesAndIgnoreKilojoules() {
        func stated(_ calories: Any?) -> Double? {
            var nutrition: [String: Any] = ["proteinContent": "30 g"]
            nutrition["calories"] = calories
            return RecipeWebImporter.statedCalories(from: ["nutrition": nutrition])
        }
        #expect(stated("270 calories") == 270 && stated("270 kcal") == 270 && stated("270") == 270)
        #expect(stated(270) == 270 && stated(270.4) == 270.4)
        #expect(stated("1130 kJ") == nil && stated("1130kj") == nil && stated("270 kcal (1130 KJ)") == nil)
        #expect(stated("1130 kilojoules") == nil)
        #expect(stated(nil) == nil && stated("about right") == nil && stated(-3) == nil)
        #expect(RecipeWebImporter.statedCalories(from: [:]) == nil)
    }

    /// Against the shipped catalog, measured 2026-11-30: a drink line the importer can count carries its
    /// alcohol, and an everyday list with no drink carries none. Which lines it can count is the
    /// ingredient reader's and the catalog's answer, not this change's: wine counts by the fluid
    /// ounce, the glass and the gram, and a spirit or a beer by the cup too.
    ///
    /// Second row, the wordings a recipe most often writes, counted since the same day: a cup, a
    /// spoon, a millilitre or a litre of wine is weighed by the row's own fluid ounce (its glass is a
    /// vessel and no longer voids the density, `HouseholdPortionConversionTests`), and "dry white
    /// wine" names white wine (`RecipeWebImporter.droppingDryBeforeWine`). Each was left out before.
    ///
    /// Third and fourth rows, the drinks no catalog row is named for, counted since the same day on
    /// the USDA row that covers each (`FoodPlainness.drinkNames`): bourbon on Whiskey, champagne on
    /// sparkling wine, port, sherry, vermouth and marsala on a dessert wine, cognac on Brandy, a
    /// liqueur by its name. Before, each bound a branded food that merely contains the word, or
    /// nothing; "1/4 cup sherry" counted a sherry vinegar. Last, a bottle of wine is the 750 g its
    /// row states.
    @Test(arguments: [
        ("5 fl oz red wine", 17), ("8 fl oz white wine", 24), ("1 glass red wine", 20), ("750 g red wine", 83),
        ("1/4 cup vodka", 18), ("2 tbsp brandy", 9), ("1 cup beer", 10),
        ("1 cup red wine", 26), ("250 ml white wine", 25), ("2 cups dry white wine", 48), ("1 cup dry red wine", 26),
        ("2 tbsp white wine", 3), ("1 cup wine", 24), ("1 cup dry wine", 24), ("1 cup extra dry white wine", 24),
        ("2 tbsp bourbon", 9), ("1/2 cup dry vermouth", 18), ("1 cup dry marsala wine", 35), ("1/4 cup sherry", 9),
        ("1/4 cup dry sherry", 9), ("1/2 cup port", 18), ("1 cup champagne", 24), ("1 cup marsala wine", 36),
        ("2 tbsp cognac", 9), ("2 tbsp triple sec", 6), ("2 tbsp kahlua", 7), ("1/4 cup irish cream", 12),
        ("1 bottle red wine", 83)
    ])
    func aDrinkLineCountsItsAlcoholOnTheShippedCatalog(line: String, alcohol: Int) throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        let estimate = try #require(RecipeWebImporter.ingredientEstimate([line], servings: 1, catalog: catalog), "\(line)")
        #expect(estimate.alcohol == alcohol && estimate.uncountedLines == 0, "\(line): \(estimate)")
    }

    /// The wine lines still NOT counted, which add no alcohol: "extra dry vermouth" names no drink
    /// the catalog knows, "madeira" binds a branded soup that cannot weigh a cup, and USDA's dessert
    /// wine states no bottle. Each is left out and counted as left out, so the recipe says its
    /// estimate is partial. Pinned so the gap is in sight: when the catalog learns one of these, its
    /// line moves to the test above (as "dry vermouth", "dry marsala wine" and "bourbon" did,
    /// 2026-11-30).
    @Test func aWineLineTheImporterCannotCountIsLeftOutAndSaidSo() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        for line in ["1/2 cup extra dry vermouth", "1 cup madeira", "1 bottle port"] {
            let estimate = try #require(RecipeWebImporter.ingredientEstimate([line, "5 fl oz red wine"], servings: 1, catalog: catalog))
            #expect(estimate.alcohol == 17 && estimate.uncountedLines == 1, "\(line): \(estimate)")
        }
        let plain = try #require(RecipeWebImporter.ingredientEstimate(
            ["3 cloves garlic, minced", "2 cups all-purpose flour", "2 large eggs"], servings: 1, catalog: catalog))
        #expect(plain.alcohol == 0 && plain.uncountedLines == 0, "\(plain)")
    }

    /// The saved-recipe store keeps a web recipe's alcohol: its legacy columns hold three grams, and
    /// the row still reads back whole.
    @MainActor @Test func aSavedWebRecipeKeepsItsAlcoholThroughStorage() throws {
        let url = try #require(Self.pageURL)
        let imported = ImportedRecipe(sourceURL: url, name: "Braise", ingredients: ["600 g wine"], summary: "Simmer.",
                                      servings: 2, protein: 30, carbs: 20, fat: 10, alcohol: 30)
        #expect(ImportedRecipe(sourceURL: url, name: "Braise", ingredients: [], summary: "", servings: 1,
                               protein: 1, carbs: 1, fat: 1, alcohol: -3).alcohol == 0)
        let recipe = RecipeDefinition(importedRecipe: imported, now: Self.savedAt)
        let repository = SavedRecipeRepository(
            controller: PersistenceController(inMemory: true),
            legacyRepository: LegacySavedRecipeJSONRepository(
                fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("alcohol-\(UUID().uuidString).json")),
            defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
        #expect(repository.upsert([recipe]))
        let reloaded = try #require(repository.load().first)
        #expect(reloaded.webImport?.macros == Macros(protein: 30, carbs: 20, fat: 10, alcohol: 30))
        #expect(reloaded.webImport?.macros.calories == 500)
    }

    // MARK: - (E) The person's own data export

    /// A meal with alcohol states its grams, so the export's calories add up; a meal with none has no
    /// such key.
    @MainActor @Test func theExportStatesAMealsAlcoholOnlyWhenItHasSome() throws {
        let store = makeTestStore()
        let wine = AlcoholCaloriesTests.wine()
        let toast = FoodItem(name: "Toast", servingSize: 1, servingUnit: "slice", macros: Macros(protein: 3, carbs: 15, fat: 1),
                             micronutrients: Micronutrients(), category: "Test", source: .manual, tags: [])
        store.foodItems = [wine, toast]
        let glass = store.logBarcodeScannedFoodItem(wine, mealType: .dinner, servings: 1.48)
        let slice = store.logBarcodeScannedFoodItem(toast, mealType: .breakfast, servings: 1)
        #expect(glass.macros == Macros(protein: 0, carbs: 4, fat: 0, alcohol: 15))

        let export = store.buildDataExport()
        let meals = try #require(export.days.first { $0.day == store.todayKey }?.meals)
        let exportedGlass = try #require(meals.first { $0.name == glass.name })
        let exportedSlice = try #require(meals.first { $0.name == slice.name })
        #expect(exportedGlass.alcoholGrams == 15 && exportedGlass.calories == 121)
        #expect(exportedGlass.calories == 4 * exportedGlass.proteinGrams + 4 * exportedGlass.carbsGrams
                + 9 * exportedGlass.fatGrams + 7 * (exportedGlass.alcoholGrams ?? 0), "the exported numbers add up")
        #expect(exportedSlice.alcoholGrams == nil)

        let glassJSON = try AlcoholCaloriesTests.sortedJSON(exportedGlass)
        #expect(glassJSON.contains(#""alcoholGrams":15"#))
        #expect(!(try AlcoholCaloriesTests.sortedJSON(exportedSlice)).contains("alcohol"), "no key for a meal with none")
        let decoded = try JSONDecoder().decode(FernletDataExport.MealExport.self, from: Data(glassJSON.utf8))
        #expect(decoded.alcoholGrams == 15)
    }
}
