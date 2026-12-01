// CookedAlcoholTests.swift
//
// Cooked alcohol follows the recipe's steps (owner 2026-11-30, "Yes, as designed"; design in the shared
// notes `cooked-alcohol-steps-design-2026-11-30.md`). Pins:
// 1. the USDA rows (Release 6, alcohol 5002-5008) and the straight line between them, the 10 % floor;
// 2. what the steps say: the step that names the drink, the heat after it, off the heat, flamed,
//    sealed, a drink no step names, a person's own time, the least-cooked of two mentions;
// 3. every recipe sum: a logged recipe, its totals, a recipe food, a web page's estimate;
// 4. what does not change: a drink logged on its own, a recipe with no steps, a sub-recipe line;
// 5. the friend: scheme 3 carries the step tags so the copy cooks the same; schemes 1 and 2 never do.

import Foundation
import Testing
import FernletDomainModel
@testable import FoodCatalog
@testable import AIProviders
@testable import Fernlet
@testable import FernletExchange

@MainActor
struct CookedAlcoholTests {

    // MARK: - Fixtures

    static let savedAt = Date(timeIntervalSince1970: 1_779_588_000)

    /// Table wine as the catalog serves it per 100 g: 3 g of carbohydrate and 10 g of alcohol. One value,
    /// so a recipe's line and the foods handed to a sum share its id.
    static let wineFood = AlcoholCaloriesTests.wine()

    /// ``wineFood``.
    static func wine() -> FoodItem { wineFood }

    /// A recipe of 400 g of wine for four (40 g of alcohol in all), made by `steps` read as every
    /// route reads them.
    static func braise(_ steps: [String]) -> RecipeDefinition {
        RecipeDefinition(
            name: "Braise", servings: 4,
            ingredients: [RecipeIngredient(foodItemId: wine().id, quantity: 400, unit: "g")],
            source: "manual", createdAt: savedAt, updatedAt: savedAt,
            steps: steps.isEmpty ? nil : RecipeStepReader.filled(steps.map { RecipeStep(text: $0) }))
    }

    /// The share of the wine's alcohol `steps` leave.
    static func share(_ steps: [String]) -> Double {
        CookedAlcohol.share(forFood: wine(), steps: braise(steps).steps)
    }

    // MARK: - (1) USDA's rows

    @Test func theSharesAreUSDAsRowsAndTheLineBetweenThem() {
        let rows: [(minutes: Int, share: Double)] = [(0, 0.85), (15, 0.40), (30, 0.35), (60, 0.25), (90, 0.20), (120, 0.10)]
        for row in rows {
            #expect(abs(CookedAlcohol.share(afterHeatedSeconds: row.minutes * 60) - row.share) < 0.0001, "\(row.minutes) min")
        }
        #expect(abs(CookedAlcohol.share(afterHeatedSeconds: 45 * 60) - 0.30) < 0.0001)
        #expect(abs(CookedAlcohol.share(afterHeatedSeconds: 13 * 60) - 0.46) < 0.0001)
        #expect(CookedAlcohol.share(afterHeatedSeconds: 3 * 60 * 60) == CookedAlcohol.floor)
        #expect(CookedAlcohol.share(afterHeatedSeconds: -5) == 0.85, "no time is the hot-liquid row, never more")
    }

    // MARK: - (2) What the steps say

    @Test func aLongBraiseLeavesTheFloor() {
        #expect(Self.share(["Pour in the wine and bring to a boil.", "Cover and bake in the oven for 2 hours."]) == 0.10)
    }

    @Test func aSimmerCountsFromTheStepThatNamesTheWine() {
        #expect(abs(Self.share(["Brown the onions for 10 minutes.", "Add the wine and simmer for 30 minutes."]) - 0.35) < 0.0001)
        #expect(abs(Self.share(["Añade el vino y cocina a fuego lento durante 1 hora."]) - 0.25) < 0.0001)
    }

    @Test func heatWithNoStatedTimeIsTheHotLiquidRow() {
        #expect(Self.share(["Add the wine and let it bubble until it has evaporated."]) == 0.85)
    }

    @Test func offTheHeatFlamedAndSealed() {
        #expect(Self.share(["Remove the pan from the heat and stir in the wine."]) == 0.85)
        #expect(Self.share(["Add the wine and carefully ignite it."]) == 0.75)
        #expect(Self.share(["Add the wine, seal the pressure cooker and cook at high pressure for 25 minutes."]) == 0.85)
    }

    @Test func aDrinkThatIsNotCookedCountsInFull() {
        #expect(Self.share(["Stir the wine into the mascarpone.", "Chill for 4 hours."]) == 1)
        #expect(Self.share(["Mix the wine with the fruit and refrigerate overnight."]) == 1)
    }

    @Test func aDrinkNoStepNamesCountsInFull() {
        #expect(Self.share(["Brown the beef.", "Simmer for 2 hours."]) == 1)
        #expect(Self.share([]) == 1)
    }

    /// Named twice (into the sauce and again off the heat): the step leaving the most counts.
    @Test func theLeastCookedMentionCounts() {
        #expect(Self.share(["Add half the wine and simmer for 1 hour.", "Remove from the heat and stir in the rest of the wine."]) == 0.85)
    }

    /// A person who sets the step's time to an hour has the hour counted, not the words' 30 minutes.
    @Test func aTimeThePersonSetStandsForTheWholeStep() {
        var steps = RecipeStepReader.filled([RecipeStep(text: "Add the wine and simmer for 30 minutes.")])
        steps[0].durationSeconds = 3600
        #expect(abs(CookedAlcohol.share(forFood: Self.wine(), steps: steps) - 0.25) < 0.0001)
    }

    @Test func theWordsForADrinkInEnglishAndSpanish() {
        #expect(CookedAlcohol.stepWords(forFoodNamed: "Alcoholic beverage, wine, table, red").isSuperset(of: ["wine", "vino"]))
        #expect(CookedAlcohol.stepWords(forFoodNamed: "Beer, regular").isSuperset(of: ["beer", "cerveza"]))
        #expect(CookedAlcohol.stepWords(forFoodNamed: "Brandy").isSuperset(of: ["brandy", "cognac", "conac"]))
        #expect(CookedAlcohol.stepWords(forFoodNamed: "Chicken thigh").isEmpty)
    }

    // MARK: - (3) Every recipe sum

    @Test func aCookedRecipeCountsOnlyWhatIsLeftEverywhereItIsAddedUp() throws {
        let recipe = Self.braise(["Pour in the wine and bring to a boil.", "Cover and bake in the oven for 2 hours."])
        let totals = MealBuilder.macroTotals(for: recipe, foodItems: [Self.wine()])
        #expect(totals == MacroTotals(protein: 0, carbs: 12, fat: 0, alcohol: 4), "40 g at the 10 % floor")
        let batch = try #require(RecipeFood.batchNutrition(of: recipe, foodItems: [Self.wine()]))
        #expect(batch.macros == Macros(protein: 0, carbs: 12, fat: 0, alcohol: 4))
        let serving = try #require(MealBuilder.mealFromRecipe(recipe, mealType: .dinner, foodItems: [Self.wine()]))
        #expect(serving.macros == Macros(protein: 0, carbs: 3, fat: 0, alcohol: 1))
        #expect(serving.componentSnapshots.map(\.name) == [Self.wine().name], "the wine is still the line it was")
    }

    @Test func aWebPagesEstimateCountsWhatItsStepsLeave() throws {
        let catalog = AlcoholHandMadeAndImportTests.catalogWithWine()
        let lines = ["600 g wine", "100 g flour"]
        let steps = RecipeStepReader.filled([RecipeStep(text: "Add the wine and simmer for 30 minutes.")])
        let cooked = try #require(RecipeWebImporter.ingredientEstimate(lines, servings: 2, catalog: catalog, steps: steps))
        #expect(cooked.alcohol == 11, "60 g × 35 % over two servings = 10.5")
        let raw = try #require(RecipeWebImporter.ingredientEstimate(lines, servings: 2, catalog: catalog))
        #expect(raw.alcohol == 30 && cooked.carbs == raw.carbs && cooked.protein == raw.protein)

        var page = AlcoholHandMadeAndImportTests.page(nutrition: nil)
        page["recipeInstructions"] = ["Add the wine and simmer for 30 minutes."]
        let url = try #require(AlcoholHandMadeAndImportTests.pageURL)
        let imported = try #require(RecipeWebImporter.importedRecipe(from: page, sourceURL: url, catalog: catalog))
        #expect(imported.alcohol == 11)
        #expect(imported.steps?.first?.method == .simmer && imported.steps?.first?.durationSeconds == 1800)
    }

    // MARK: - (4) What does not change

    @Test func aDrinkLoggedOnItsOwnIsNeverCooked() throws {
        let pour = FoodSelectionIngredient(candidateId: 1, foodName: Self.wine().name, quantity: 148, unit: "g")
        let meal = try #require(MealBuilder.mealFromIngredients(
            itemName: "glass of wine", resolvedIngredients: [(pour, Self.wine())], mealType: .dinner))
        #expect(meal.macros.alcohol == 15)
    }

    @Test func aRecipeWithNoStepsCountsTheWholeBottleAsBefore() {
        #expect(MealBuilder.macroTotals(for: Self.braise([]), foodItems: [Self.wine()]).alcohol == 40)
    }

    /// A sub-recipe's line keeps the figure its own steps gave it: the parent's steps never cook it again.
    @Test func aRecipeFoodLineIsNotCookedAgain() {
        var sauce = Self.wine()
        sauce.source = .recipe
        sauce.name = "Red wine sauce"
        #expect(CookedAlcohol.share(forFood: sauce, steps: Self.braise(["Add the wine sauce and simmer for 2 hours."]).steps) == 1)
    }

    // MARK: - (5) The friend

    /// A recipe with alcohol goes out under scheme 3 with its step tags, so the friend's copy reads the
    /// same heat and counts the same alcohol; one without alcohol goes out with none.
    @Test func schemeThreeCarriesTheStepTagsAndTheCopyCooksTheSame() throws {
        let sent = AlcoholSharedRecipeTests.coqAuVin()
        var recipe = sent.recipe
        recipe.steps = RecipeStepReader.filled([RecipeStep(text: "Simmer the chicken in the wine for 40 minutes.")])
        recipe.steps?[0].heat = RecipeStepHeat(hob: .mediumLow)
        let packet = try RecipeExchangePacket(recipe: recipe, foodItems: sent.foodItems, includesNotes: true)
        #expect(packet.formatVersion == RecipeExchangePacket.alcoholFormatVersion)
        let decoded = try RecipeExchangePacket.decode(try packet.encodedData())
        #expect(decoded.recipe.steps?.first?.method == .simmer)
        #expect(decoded.recipe.steps?.first?.heat == RecipeStepHeat(hob: .mediumLow), "a person's own tag travels")

        var dry = AlcoholSharedRecipeTests.coqAuVin(wineAlcohol: 0).recipe
        dry.steps = recipe.steps
        let plain = try RecipeExchangePacket(recipe: dry, foodItems: AlcoholSharedRecipeTests.coqAuVin(wineAlcohol: 0).foodItems,
                                             includesNotes: true)
        #expect(plain.formatVersion == RecipeExchangePacket.formatVersion)
        #expect(plain.recipe.steps?.first?.hasTags == false)
    }

    /// An overnight step (8 hours) travels under scheme 3 and is accepted by a build that reads tags.
    @Test func schemeThreeCarriesATimerLongerThanFourHours() throws {
        let sent = AlcoholSharedRecipeTests.coqAuVin()
        var recipe = sent.recipe
        recipe.steps = [RecipeStep(text: "Leave the chicken in the wine overnight.", durationSeconds: 8 * 60 * 60, method: .soak)]
        let packet = try RecipeExchangePacket(recipe: recipe, foodItems: sent.foodItems, includesNotes: true)
        let decoded = try RecipeExchangePacket.decode(try packet.encodedData())
        #expect(decoded.recipe.steps?.first?.durationSeconds == 8 * 60 * 60)
    }
}
