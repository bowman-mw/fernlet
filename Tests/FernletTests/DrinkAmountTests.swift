// DrinkAmountTests.swift
// FernletTests
//
// One drink is what its source row states (the owner, 2026-11-30): a bare "beer" is the 12 fl oz can
// the Beer row states, a bare spirit its 1.5 fl oz shot, a wine its glass. Each used to log 100 g,
// which is neither. The reader's rule on made-up portions, the food's side of it, then what Save
// logs on the bundled catalog with the on-device model off.

import Foundation
import Testing
@testable import FernletDomainModel
import FoodCatalog
@testable import Fernlet

@MainActor
struct DrinkAmountTests {
    private static func portion(_ unit: String, _ grams: Double, amount: Double = 1) -> FoodPortion {
        FoodPortion(amount: amount, unit: unit, gramWeight: grams, description: unit)
    }

    private static func drink(_ name: String, alcohol: Int, carbs: Int = 0, portions: [FoodPortion]) -> FoodItem {
        FoodItem(name: name, servingSize: 100, servingUnit: "g", macros: Macros(protein: 0, carbs: carbs, fat: 0, alcohol: alcohol),
                 micronutrients: Micronutrients(), category: "Beverages", source: .usda, dataType: .supplementalReference,
                 tags: [], portions: portions)
    }

    private static let beerPortions = [
        portion("fl oz", 30), portion("can or bottle (12 fl oz)", 360), portion("can or bottle (16 fl oz)", 480),
        portion("bottle (40 fl oz)", 1200)
    ]
    private static let winePortions = [portion("fl oz", 30), portion("glass", 180), portion("bottle", 375, amount: 0.5)]
    private static let spiritPortions = [portion("fl oz (no ice)", 28), portion("shot", 42), portion("jigger", 42), portion("drink", 63)]

    /// The reader takes the portion a source states for one drink, and invents none.
    @Test func theReaderTakesTheSourcesOneDrink() {
        #expect(FoodPortionReader.oneDrinkPortion(in: Self.beerPortions)?.gramWeight == 360, "the 12 fl oz can, not the 16 or the 40")
        #expect(FoodPortionReader.oneDrinkPortion(in: [Self.portion("can", 356), Self.portion("fl oz", 29.7)])?.gramWeight == 356,
                "USDA's only can")
        #expect(FoodPortionReader.oneDrinkPortion(in: Self.winePortions)?.gramWeight == 180, "the glass, never half a bottle")
        #expect(FoodPortionReader.oneDrinkPortion(in: Self.spiritPortions)?.gramWeight == 42, "the shot, ahead of the 63 g drink")
        #expect(FoodPortionReader.oneDrinkPortion(in: [Self.portion("fl oz", 30), Self.portion("drink", 225)])?.gramWeight == 225)
        #expect(FoodPortionReader.oneDrinkPortion(in: [Self.portion("fl oz", 29)]) == nil, "a fluid ounce alone states no drink")
        #expect(FoodPortionReader.oneDrinkPortion(in: [Self.portion("bottle (40 fl oz)", 1200)]) == nil)
        #expect(FoodPortionReader.oneDrinkPortion(in: [Self.portion("can or bottle (16 fl oz)", 480), Self.portion("can (8 fl oz)", 240)]) == nil,
                "two cans and neither the 12 fl oz one: not decided here")
    }

    /// One bottle is the bottle a source states, at its weight per one: half a wine bottle makes a
    /// whole one 750 g, and of several sizes only the 12 fl oz one is "a bottle".
    @Test func theReaderWeighsABottleByWhatTheSourceStates() {
        #expect(FoodPortionReader.bottleGrams(in: Self.winePortions) == 750, "USDA states half a bottle, 375 g")
        #expect(FoodPortionReader.bottleGrams(in: Self.beerPortions) == 360, "the 12 fl oz one of three sizes")
        #expect(FoodPortionReader.bottleGrams(in: [Self.portion("bottle", 355), Self.portion("fl oz", 30.6)]) == 355)
        #expect(FoodPortionReader.bottleGrams(in: [Self.portion("bottle/can (11 fl oz)", 330), Self.portion("glass", 135)]) == 330)
        #expect(FoodPortionReader.bottleGrams(in: [Self.portion("bottle (341ml)", 342.5), Self.portion("can (355 ml)", 356.6)]) == 342.5)
        #expect(FoodPortionReader.bottleGrams(in: Self.spiritPortions) == nil, "no bottle stated, none invented")
        #expect(FoodPortionReader.bottleGrams(in: [Self.portion("can", 356), Self.portion("fl oz", 29.7)]) == nil)
        #expect(FoodPortionReader.bottleGrams(in: [Self.portion("can or bottle (16 fl oz)", 480), Self.portion("bottle (40 fl oz)", 1200)]) == nil,
                "two sizes and neither the 12 fl oz one: not decided here")
        #expect(FoodPortionReader.bottleGrams(in: [FoodPortion(amount: 0, unit: "bottle", gramWeight: 375)]) == nil)
        #expect(FoodPortionReader.bottleGrams(in: []) == nil)
    }

    /// One drink is "1 each" of a food that carries alcohol, weighed by calories alone when guessed;
    /// the recipe editor's tap default does not move, and a food without alcohol has no such reading.
    @Test func oneDrinkIsOneEachOfAnAlcoholicDrink() throws {
        let beer = Self.drink("Beer", alcohol: 4, carbs: 4, portions: Self.beerPortions)
        #expect(beer.oneDrinkPortion?.gramWeight == 360)
        #expect(beer.preferredRecipeUnit == .gram, "wine and beer in a recipe are still measured")
        let two = try #require(RecipeIngredient(foodItemId: beer.id, quantity: 2, unit: RecipeUnit.each.rawValue).servingConversion(using: beer))
        #expect(two.grams == 720)
        #expect(beer.guessedUnitIsOneServing(.each), "a can is 360 g, over a guessed item's 350 g, and still one drink")

        let vodka = Self.drink("Vodka", alcohol: 33, portions: Self.spiritPortions)
        let shot = try #require(RecipeIngredient(foodItemId: vodka.id, quantity: 1, unit: RecipeUnit.each.rawValue).servingConversion(using: vodka))
        #expect(shot.grams == 42)
        #expect((90...100).contains(shot.scaledMacros(for: vodka).calories), "about 14 g of alcohol at 7 kcal")

        let soda = Self.drink("Cola", alcohol: 0, carbs: 10, portions: [Self.portion("fl oz", 31), Self.portion("can (12 fl oz)", 368)])
        #expect(soda.oneDrinkPortion == nil, "only a food that carries alcohol is read this way")
        #expect(RecipeIngredient(foodItemId: soda.id, quantity: 1, unit: RecipeUnit.each.rawValue).servingConversion(using: soda) == nil)

        let sake = Self.drink("Sake", alcohol: 16, portions: [Self.portion("fl oz", 29)])
        #expect(sake.oneDrinkPortion == nil, "no stated drink, so no invented one")
    }

    /// "logged" / "review", then each food as "name × amount unit = kcal".
    private static func answer(_ typed: String) async throws -> String {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount == FoodSearchCorpusTests.loadedRowCount)
        let store = makeTestStore(foodCatalog: catalog)
        store.settings.aiStatus = .off
        let resolution = await store.resolveMeals(from: typed)
        let foods = resolution.meals.flatMap(\.componentSnapshots).map {
            "\($0.name) × \(String(format: "%g", $0.quantity)) \($0.unit) = \($0.macros.calories) kcal"
        }
        return "\(resolution.needsReview ? "review" : "logged"): \(foods.joined(separator: " + "))"
    }

    /// What Save logs for a drink named with no measure, or counted. Photographs: a line changes only
    /// with a reason written beside it.
    @Test(arguments: [
        ("beer", "logged: Beer × 1 each = 154 kcal"),                       // a 12 fl oz can, 360 g; was 100 g, 44 kcal
        ("a beer", "logged: Beer × 1 each = 154 kcal"),
        ("2 beers", "logged: Beer × 2 each = 319 kcal"),                    // was a review on a root-beer candy
        ("vodka", "logged: Vodka × 1 each = 98 kcal"),                      // a 1.5 fl oz shot, 42 g; was 100 g, 231 kcal
        ("a shot of vodka", "logged: Vodka × 1 each = 98 kcal"),            // was a review on a chia shot
        ("2 shots of tequila", "logged: Tequila × 2 each = 196 kcal"),
        ("wine", "logged: Alcoholic beverage, wine, table, all × 1 each = 121 kcal"),   // a 5 fl oz glass; was 100 g, 82 kcal
        ("red wine", "logged: Wine, red × 1 each = 160 kcal"),              // USDA's own 6 fl oz glass
        ("margarita", "logged: Margarita × 1 each = 270 kcal"),             // USDA's "drink", 225 g; was 100 g, 120 kcal
        ("gin and tonic", "logged: Gin and tonic × 1 each = 204 kcal"),
        ("light beer", "logged: Alcoholic beverage, beer, light × 1 each = 105 kcal"),
        ("a beer and a shot of whiskey", "logged: Beer × 1 each = 154 kcal + Whiskey × 1 each = 98 kcal")
    ])
    func aBareDrinkLogsOneDrink(typed: String, logged: String) async throws {
        let actual = try await Self.answer(typed)
        #expect(actual == logged, "\(typed) => \(actual)")
    }

    /// A measure the person typed still wins: grams, fluid ounces and a glass are read as before.
    @Test(arguments: [
        ("glass of wine", "logged: Alcoholic beverage, wine, table, all × 1 glass = 121 kcal"),
        ("glass of red wine", "logged: Wine, red × 1 glass = 160 kcal"),
        ("200 g beer", "logged: Beer × 200 g = 88 kcal"),
        ("16 fl oz beer", "logged: Beer × 16 fl oz = 209 kcal")
    ])
    func aTypedMeasureStillWins(typed: String, logged: String) async throws {
        let actual = try await Self.answer(typed)
        #expect(actual == logged, "\(typed) => \(actual)")
    }
}
