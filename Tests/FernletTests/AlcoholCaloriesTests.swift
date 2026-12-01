// AlcoholCaloriesTests.swift
// FernletTests
//
// Alcohol counts toward calories (the owner's decision, 2026-11-30). Calories came from protein,
// carbohydrate and fat alone, so table wine showed 12 kcal per 100 g where USDA publishes 83, and a
// typed "vodka" landed on a row that showed 0. `Macros.alcohol` rides beside the three grams and
// counts at 7 kcal per gram; the bundled drinks get their grams from `BundledAlcohol`.
//
// The properties held here:
// 1. the formula, and storage that leaves every value without alcohol byte for byte as it was;
// 2. every way one `Macros` is made from another carries the alcohol across (scaling, summing, a
//    per-serving share, a retype of the three shown fields, the fractional-grams side channel);
// 3. a logged drink, a day's total and a recipe made with wine all count it;
// 4. the shipped catalog: the table's rows resolve and carry their grams, and the spirits the
//    catalog builds left out are back, found by their plain names.

import Foundation
import Testing
import FernletDomainModel
@testable import FoodCatalog
@testable import Fernlet

struct AlcoholCaloriesTests {
    /// SR Legacy "Alcoholic beverage, wine, table, all" (FDC 173185): the row a typed "wine" logs.
    static let tableWineID = UUID(uuidString: "00000000-0000-5000-8000-000000173185")
    /// FNDDS "Beer" (FDC 2710616), a row of the survey layer.
    static let beerID = UUID(uuidString: "00000000-0000-5000-8000-000002710616")
    /// FNDDS "Vodka" (FDC 2710704): left out of the survey layer by its build, restored here.
    static let vodkaID = UUID(uuidString: "00000000-0000-5000-8000-000002710704")
    /// The plain spirits of FNDDS, each a restored row that leads when a person types its name: six by
    /// the ordinary order, "Gin" by a hand-picked default (``typedGinLeadsWithGinAndGingerWaitsForOneMoreLetter()``).
    static let restoredSpiritNames = ["Brandy", "Gin", "Rum", "Scotch", "Tequila", "Vodka", "Whiskey"]

    /// Table wine as the catalog serves it: 3 g of carbohydrate and 10 g of alcohol per 100 g.
    static func wine(alcohol: Int = 10) -> FoodItem {
        FoodItem(name: "Alcoholic beverage, wine, table, all", servingSize: 100, servingUnit: "g",
                 macros: Macros(protein: 0, carbs: 3, fat: 0, alcohol: alcohol), micronutrients: Micronutrients(),
                 category: "Beverages", source: .usda, dataType: .srLegacy, tags: ["beverages"],
                 portions: [FoodPortion(amount: 1, unit: "serving (5 fl oz)", gramWeight: 148)])
    }

    static func sortedJSON<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    // MARK: - (1) The formula and its storage

    @Test func caloriesCountAlcoholAtSevenPerGram() {
        #expect(Macros(protein: 0, carbs: 3, fat: 0).calories == 12, "the three grams count as they always did")
        #expect(Macros(protein: 0, carbs: 3, fat: 0, alcohol: 10).calories == 82)
        #expect(Macros(protein: 0, carbs: 0, fat: 0, alcohol: 33).calories == 231, "vodka, per 100 g")
        #expect(Macros(protein: 1, carbs: 2, fat: 3, alcohol: -5).alcohol == 0, "never negative")
        #expect(MacroTotals(protein: 10, carbs: 20, fat: 5, alcohol: 14).calories == 40 + 80 + 45 + 98)
    }

    @Test func aValueWithoutAlcoholIsStoredByteForByteAsBefore() throws {
        #expect(try Self.sortedJSON(Macros(protein: 31, carbs: 0, fat: 4)) == #"{"carbs":0,"fat":4,"protein":31}"#)
        #expect(try Self.sortedJSON(Macros(protein: 0, carbs: 3, fat: 0, alcohol: 10))
                == #"{"alcohol":10,"carbs":3,"fat":0,"protein":0}"#)
    }

    @Test func storedAlcoholReadsBackAndAnOlderValueReadsAsNone() throws {
        let decoder = JSONDecoder()
        let older = try decoder.decode(Macros.self, from: Data(#"{"protein":31,"carbs":0,"fat":4}"#.utf8))
        #expect(older == Macros(protein: 31, carbs: 0, fat: 4) && older.alcohol == 0)
        let wine = Macros(protein: 0, carbs: 3, fat: 0, alcohol: 10)
        #expect(try decoder.decode(Macros.self, from: JSONEncoder().encode(wine)) == wine)
        let foreign = try decoder.decode(Macros.self, from: Data(#"{"protein":1,"carbs":1,"fat":1,"alcohol":-40}"#.utf8))
        #expect(foreign.alcohol == 0, "foreign bytes can never subtract calories")
        // A figure this build cannot read as whole grams loads as none; the meal is not lost with it.
        let later = try decoder.decode(Macros.self, from: Data(#"{"protein":0,"carbs":3,"fat":0,"alcohol":9.5}"#.utf8))
        #expect(later == Macros(protein: 0, carbs: 3, fat: 0))
        #expect(Macros(protein: 0, carbs: 0, fat: 0, alcohol: .max).calories > 0, "no figure can trap the sum")
    }

    @Test func aMealKeepsItsAlcoholThroughStorage() throws {
        let macros = Macros(protein: 0, carbs: 4, fat: 0, alcohol: 15)
        let meal = Meal(name: "Glass of wine", mealType: .dinner, macros: macros, quality: .ok,
                        confidence: MealConfidence.foodMatch.token, note: "", source: "test")
        #expect(meal.calories == 121 && meal.calorieSnapshot == 121)
        let back = try JSONDecoder().decode(Meal.self, from: JSONEncoder().encode(meal))
        #expect(back.macros == macros && back.macroSnapshot == macros && back.calories == 121)
        let plain = Meal(name: "Toast", mealType: .breakfast, macros: Macros(protein: 3, carbs: 15, fat: 1), quality: .ok,
                         confidence: MealConfidence.foodMatch.token, note: "", source: "test")
        #expect(!(try Self.sortedJSON(plain)).contains("alcohol"), "a meal with none writes no key")
    }

    // MARK: - (2) Every derivation carries it

    @Test func scalingSummingAndSharingCarryAlcohol() {
        let wine = Macros(protein: 0, carbs: 3, fat: 0, alcohol: 10)
        #expect(wine.scaled(by: 1.48) == Macros(protein: 0, carbs: 4, fat: 0, alcohol: 15))
        #expect(wine.scaled(by: 0) == Macros.zero && wine.scaled(by: .nan) == wine)
        let cheese = Macros(protein: 7, carbs: 1, fat: 9)
        #expect(wine.adding(cheese) == Macros(protein: 7, carbs: 4, fat: 9, alcohol: 10))
        let batch = Macros(protein: 40, carbs: 30, fat: 20, alcohol: 21)
        #expect(batch.dividedPerServing(by: 4) == Macros(protein: 10, carbs: 8, fat: 5, alcohol: 5))
        #expect(batch.dividedPerServing(by: 0) == batch, "fewer than one serving counts as one")
        #expect(wine.replacingGrams(protein: 1, carbs: 2, fat: 0) == Macros(protein: 1, carbs: 2, fat: 0, alcohol: 10))
        #expect(wine.hasSameGrams(as: Macros(protein: 0, carbs: 3, fat: 0)) && wine != Macros(protein: 0, carbs: 3, fat: 0))
    }

    /// The per-serving share is a true division, as every per-serving figure was computed before it
    /// moved here: no total over any yield lands on the other side of a half.
    @Test func thePerServingShareRoundsAsThePagesAlwaysDid() {
        for total in stride(from: 0, through: 400, by: 7) {
            for servings in 1...24 {
                let legacy = Int((Double(total) / Double(servings)).rounded())
                let share = MacroTotals(protein: total, carbs: total, fat: total, alcohol: total)
                    .dividedPerServing(by: Double(servings))
                #expect(share == MacroTotals(protein: legacy, carbs: legacy, fat: legacy, alcohol: legacy),
                        "\(total) over \(servings)")
            }
        }
    }

    @Test func totalsAddAlcoholAndConvertBothWays() {
        var totals = MacroTotals()
        totals.add(Macros(protein: 0, carbs: 4, fat: 0, alcohol: 15))
        totals.add(Macros(protein: 30, carbs: 40, fat: 12))
        #expect(totals == MacroTotals(protein: 30, carbs: 44, fat: 12, alcohol: 15))
        #expect(totals.macros == Macros(protein: 30, carbs: 44, fat: 12, alcohol: 15))
        #expect(MacroTotals(totals.macros) == totals && totals.calories == totals.macros.calories)
    }

    /// The fractional-grams side channel carries alcohol as a passenger, so a drink scaled through it
    /// rounds to what `Macros.scaled(by:)` gives, and nothing about alcohol reaches its stored bytes.
    @Test func fractionalGramsCarryAlcoholAndNeverStoreIt() throws {
        let drinks = [Macros(protein: 0, carbs: 3, fat: 0, alcohol: 10), Macros(protein: 0, carbs: 0, fat: 0, alcohol: 33),
                      Macros(protein: 1, carbs: 4, fat: 0, alcohol: 4)]
        let scales: [Double] = [0, 1, 0.5, 1.48, 3.55, 0.42, 1.0 / 3.0, 1_000, -1, .nan, .infinity]
        for drink in drinks {
            for scale in scales {
                #expect(PreciseMacros(drink).scaled(by: scale).rounded == drink.scaled(by: scale), "\(drink) × \(scale)")
            }
        }
        #expect(try Self.sortedJSON(PreciseMacros(drinks[0])) == #"{"carbs":3,"fat":0,"protein":0}"#)
        let decoded = try JSONDecoder().decode(PreciseMacros.self, from: Data(#"{"protein":3.4,"carbs":0,"fat":0.5}"#.utf8))
        #expect(decoded.alcohol == 0 && decoded == PreciseMacros(protein: 3.4, carbs: 0, fat: 0.5))
    }

    @Test func aFoodScalesItsAlcoholWithOrWithoutFractionalGrams() {
        let wine = Self.wine()
        #expect(wine.calories == 82)
        #expect(wine.scaledMacros(by: 1.48) == Macros(protein: 0, carbs: 4, fat: 0, alcohol: 15))
        #expect(wine.exactMacros.rounded == wine.macros)
        // A typed food with fractional grams keeps the alcohol it was given, and its side channel agrees.
        let typed = FoodItem(name: "House punch", servingSize: 100, servingUnit: "g",
                             macros: Macros(protein: 0, carbs: 9, fat: 0, alcohol: 6), micronutrients: Micronutrients(),
                             category: "Test", source: .manual, tags: [],
                             preciseMacros: PreciseMacros(protein: 0.2, carbs: 9.4, fat: 0))
        #expect(typed.macros == Macros(protein: 0, carbs: 9, fat: 0, alcohol: 6))
        #expect(typed.hasFractionalMacros, "alcohol does not make the typed grams disagree")
        #expect(typed.scaledMacros(by: 2) == Macros(protein: 0, carbs: 19, fat: 0, alcohol: 12))
    }

    // MARK: - (3) A logged drink, a day and a recipe

    @MainActor @Test func aLoggedGlassOfWineCountsItsAlcohol() throws {
        let wine = Self.wine()
        let pour = FoodSelectionIngredient(candidateId: 1, foodName: wine.name, quantity: 148, unit: "g")
        let meal = try #require(MealBuilder.mealFromIngredients(
            itemName: "glass of wine", resolvedIngredients: [(pour, wine)], mealType: .dinner))
        #expect(meal.macros == Macros(protein: 0, carbs: 4, fat: 0, alcohol: 15))
        #expect(meal.calories == 121, "5 fl oz of table wine: USDA publishes 123")
        #expect(meal.macroSnapshot == meal.macros && meal.calorieSnapshot == 121)
        #expect(meal.componentSnapshots.map(\.macros.alcohol) == [15])
        #expect(MealBuilder.totals(for: meal.componentSnapshots).macros.calories == 121)
    }

    @MainActor @Test func aRecipeMadeWithWineCountsItInItsTotals() throws {
        let wine = Self.wine()
        let recipe = RecipeDefinition(
            name: "Braise", servings: 4,
            ingredients: [RecipeIngredient(foodItemId: wine.id, quantity: 400, unit: "g")],
            source: "manual", createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0))
        let totals = MealBuilder.macroTotals(for: recipe, foodItems: [wine])
        #expect(totals == MacroTotals(protein: 0, carbs: 12, fat: 0, alcohol: 40))
        #expect(totals.dividedPerServing(by: 4).calories == 82)
        let batch = try #require(RecipeFood.batchNutrition(of: recipe, foodItems: [wine]))
        #expect(batch.macros == Macros(protein: 0, carbs: 12, fat: 0, alcohol: 40))
        let serving = try #require(MealBuilder.mealFromRecipe(recipe, mealType: .dinner, foodItems: [wine]))
        #expect(serving.macros == Macros(protein: 0, carbs: 3, fat: 0, alcohol: 10))
        #expect(RecipeScaling.scaledTotals(totals, baseServings: 4, targetYield: 8).alcohol == 80)
    }

    /// A recipe sent to a friend carries protein, carbs and fat only (the packet is hash-covered and
    /// alcohol is not in it yet). A line whose food has both fractional grams and alcohol must still
    /// pass the packet's own agreement check, which speaks for the three grams.
    @Test func aSharedLineWithFractionalGramsAndAlcoholStillAgrees() {
        let precise = PreciseMacros(protein: 0.2, carbs: 9.4, fat: 0, alcohol: 6)
        let line = SharedRecipeIngredient(name: "House punch", quantity: 100, unit: "g", protein: 0, carbs: 9, fat: 0,
                                          preciseMacros: precise)
        #expect(line.preciseMacrosAgreeWithWholeGrams)
    }

    /// What Save logs for a typed drink, end to end on the bundled catalog with the model off
    /// (`FernletStore.resolveMeals`), with the calories the diary shows. Photographs, measured
    /// 2026-11-30: the food and the amount are the food search round's answers and are not this
    /// change's to move; the calories are what this change makes of them. A bare drink logs 100 g, so
    /// a line here changes with a reason beside it when that default does. A glass of a table wine
    /// that states no glass is five fluid ounces (the owner's decision, 2026-11-30;
    /// `BundledRowCorrection`); a glass the source states stays. A cup or a millilitre of wine is
    /// weighed by the row's fluid ounce (the glass is a vessel, `aCupOfWineIsWeighedByItsFluidOunceBesideAStatedGlass`).
    @MainActor @Test(arguments: [
        // A drink named with no measure is ONE drink since the drink amounts change (2026-11-30): the
        // can, shot, glass or "drink" its source row states. Each of these logged 100 g before.
        ("wine", "logged: Alcoholic beverage, wine, table, all × 1 each = 121 kcal"),           // a 5 fl oz glass
        ("glass of wine", "logged: Alcoholic beverage, wine, table, all × 1 glass = 121 kcal"),  // 5 fl oz; was 44 for 12
        ("glass of red wine", "logged: Wine, red × 1 glass = 160 kcal"),                         // FNDDS's own 6 fl oz glass
        ("cup of red wine", "logged: Wine, red × 1 cup = 210 kcal"),                             // was a review at 100 g: a cup refused
        ("250 ml white wine", "logged: Wine, white × 250 ml = 207 kcal"),                        // the same
        ("beer", "logged: Beer × 1 each = 154 kcal"),                                            // a 12 fl oz can
        ("vodka", "logged: Vodka × 1 each = 98 kcal"),                                           // a 1.5 fl oz shot
        ("whiskey", "logged: Whiskey × 1 each = 98 kcal"),
        ("margarita", "logged: Margarita × 1 each = 270 kcal"),                                  // USDA's 225 g drink
        ("gin and tonic", "logged: Gin and tonic × 1 each = 204 kcal"),
        ("gin", "logged: Gin × 1 each = 98 kcal")
    ])
    func aTypedDrinkLogsWithItsAlcoholCounted(typed: String, logged: String) async throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount == FoodSearchCorpusTests.loadedRowCount)
        let store = makeTestStore(foodCatalog: catalog)
        store.settings.aiStatus = .off
        let resolution = await store.resolveMeals(from: typed)
        let foods = resolution.meals.flatMap(\.componentSnapshots).map {
            "\($0.name) × \(String(format: "%g", $0.quantity)) \($0.unit) = \($0.macros.calories) kcal"
        }
        let outcome = resolution.isFallback ? "fallback" : resolution.needsReview ? "review" : "logged"
        #expect("\(outcome): \(foods.joined(separator: " + "))" == logged)
        #expect(resolution.meals.map(\.calories) == resolution.meals.map { $0.componentSnapshots.reduce(0) { $0 + $1.macros.calories } },
                "the meal's own figure is its components'")
    }

    /// A glass of an SR Legacy table wine, which states none, is five of the row's own fluid ounces,
    /// and a bottle 750 ml of them; a glass or a bottle the source states is left alone, and the
    /// row's tap default does not move.
    @Test func aGlassOfTableWineIsFiveFluidOuncesWhereTheSourceStatesNone() throws {
        let catalog = try CatalogHygieneTests.shippedCatalog()
        var seen = Set<UUID>()
        var wines: [FoodItem] = []
        for query in ["alcoholic beverage wine table", "wine table red", "wine table white", "wine rose", "wine light"] {
            for row in catalog.results(for: query, limit: 60, context: .userTyped) where seen.insert(row.id).inserted {
                if BundledRowCorrection.isTableWine(row) { wines.append(row) }
            }
        }
        #expect(wines.count >= 20, "the typed lists must reach the table wines: \(wines.count)")
        for wine in wines {
            let glasses = wine.portions.filter { $0.exactRecipeUnit == .glass }
            let ounce = try #require(wine.portions.first { $0.exactRecipeUnit == .fluidOunce }, "\(wine.name)")
            #expect(glasses.count == 1 && abs((glasses.first?.gramWeight ?? 0) - 5 * ounce.gramWeight) < 0.06, "\(wine.name): \(glasses)")
            let conversion = try #require(RecipeIngredient(foodItemId: wine.id, quantity: 1, unit: "glass").servingConversion(using: wine))
            let kcal = conversion.scaledMacros(for: wine).calories
            // From a light wine (USDA 49 kcal per 100 g, 73 a glass) to a late-harvest white (112 per
            // 100 g, 178 a glass in whole grams).
            #expect((60...180).contains(kcal), "\(wine.name): a glass is \(kcal) kcal")
            #expect(wine.preferredRecipeUnit == .gram, "\(wine.name): the recipe editor's tap default stays grams")
            // The added glass is a vessel: a cup is still eight of the row's own fluid ounces. With the
            // glass pooled as a 12 fl oz measure a cup refused on every one of these rows.
            let cup = RecipeIngredient(foodItemId: wine.id, quantity: 1, unit: "cup").servingConversion(using: wine)
            #expect(abs((cup?.grams ?? 0) - 8 * ounce.gramWeight) < 0.01, "\(wine.name): a cup is \(String(describing: cup?.grams)) g")
            // The added bottle is 750 ml of the row's own fluid ounce (2026-11-30), and it is no
            // one-drink portion: a bare wine is still its glass.
            let bottle = try #require(FoodPortionReader.bottleGrams(in: wine.portions), "\(wine.name) states no bottle")
            #expect(abs(bottle - ounce.gramWeight * 750 / 29.5735) < 0.06, "\(wine.name): a bottle is \(bottle) g")
            #expect(wine.portions.filter { $0.unit == FoodPortionReader.bottleWord }.count == 1, "\(wine.name)")
            #expect(FoodPortionReader.oneDrinkPortion(in: wine.portions)?.exactRecipeUnit == .glass, "\(wine.name)")
        }
        let table = try CatalogHygieneTests.shipped(catalog, Self.tableWineID)
        #expect(table.portions.first { $0.exactRecipeUnit == .glass }?.gramWeight == 147.5)
        #expect(table.portions.contains { $0.gramWeight == 148 }, "USDA's own 5 fl oz serving is still stated")
        // A glass the source states stays: FNDDS's 6 fl oz, USDA's 3.5 fl oz dessert glass, a sangria.
        let red = try #require(catalog.results(for: "wine red", limit: 12, context: .userTyped).first { $0.name == "Wine, red" })
        #expect(!BundledRowCorrection.isTableWine(red) && red.portions.filter { $0.exactRecipeUnit == .glass }.map(\.gramWeight) == [180])
        // A bottle the source states stays too (half of one, 375 g), and applying the rule twice adds nothing.
        #expect(red.portions.filter { $0.unit == FoodPortionReader.bottleWord }.map(\.gramWeight) == [375])
        #expect(BundledRowCorrection.bottlingTableWine(table) == table && BundledRowCorrection.bottlingTableWine(red) == red)
        let dessert = try #require(catalog.results(for: "wine dessert sweet", limit: 12, context: .userTyped)
            .first { $0.name == "Alcoholic beverage, wine, dessert, sweet" })
        #expect(!BundledRowCorrection.isTableWine(dessert) && dessert.portions.contains { $0.gramWeight == 103 })
        // Any other drink's glass is still the 12 fl oz default.
        let beer = try CatalogHygieneTests.shipped(catalog, Self.beerID)
        let beerGlass = try #require(RecipeIngredient(foodItemId: beer.id, quantity: 1, unit: "glass").servingConversion(using: beer))
        #expect(abs((beerGlass.grams ?? 0) - 360) < 1, "a glass of beer is 12 fl oz: \(String(describing: beerGlass.grams))")
    }

    /// The twelve FNDDS drinks that state a fluid ounce (30 g) and their own glass, by FDC id.
    static let surveyDrinksStatingAGlass: [(fdc: Int, name: String, glass: Double)] = [
        (2_710_609, "Wine, nonalcoholic", 180), (2_710_687, "Wine, sparkling", 180), (2_710_688, "Wine, red", 180),
        (2_710_689, "Wine, white", 180), (2_710_690, "Wine, rose", 180), (2_710_692, "Wine, dessert, sweet", 105),
        (2_710_693, "Wine, light", 180), (2_710_694, "Wine cooler", 135), (2_710_695, "Sangria, red", 228),
        (2_710_696, "Sangria, white", 228), (2_710_697, "Wine spritzer", 180), (2_710_698, "Glug", 150)
    ]

    /// A cup, a spoon, a millilitre or a litre of wine is weighed by the row's own fluid ounce
    /// (2026-11-30). Each of these rows states a glass of its own size beside the ounce; read as the
    /// app's 12 fl oz glass it stated half the ounce's density, the two disagreed, and every other
    /// volume unit refused, so "1 cup red wine" could be neither logged nor counted in a recipe. The
    /// glass still answers a glass.
    @Test func aCupOfWineIsWeighedByItsFluidOunceBesideAStatedGlass() throws {
        let catalog = try CatalogHygieneTests.shippedCatalog()
        func grams(_ row: FoodItem, _ quantity: Double, _ unit: String) -> Double? {
            RecipeIngredient(foodItemId: row.id, quantity: quantity, unit: unit).servingConversion(using: row)?.grams
        }
        for drink in Self.surveyDrinksStatingAGlass {
            let id = UUID(uuidString: String(format: "00000000-0000-5000-8000-%012d", drink.fdc))
            let row = try CatalogHygieneTests.shipped(catalog, id)
            #expect(row.name == drink.name)
            #expect(grams(row, 1, "glass") == drink.glass, "\(drink.name): its own glass")
            #expect(abs((grams(row, 1, "cup") ?? 0) - 240) < 0.01, "\(drink.name): a cup is \(String(describing: grams(row, 1, "cup"))) g")
            #expect(abs((grams(row, 250, "ml") ?? 0) - 253.6) < 0.05, "\(drink.name)")
            #expect(abs((grams(row, 1, "tbsp") ?? 0) - 15) < 0.01 && abs((grams(row, 1, "tsp") ?? 0) - 5) < 0.01, "\(drink.name)")
            #expect(abs((grams(row, 1, "l") ?? 0) - 1_014.4) < 0.05, "\(drink.name)")
        }
        let red = try CatalogHygieneTests.shipped(catalog, UUID(uuidString: "00000000-0000-5000-8000-000002710688"))
        let cup = try #require(RecipeIngredient(foodItemId: red.id, quantity: 1, unit: "cup").servingConversion(using: red))
        #expect(cup.scaledMacros(for: red).alcohol == 26 && cup.scaledMacros(for: red).calories == 210)
        // USDA's dessert wines state "glass (3.5 fl oz)", which never joined the exact pool: unchanged.
        let dessert = try #require(catalog.results(for: "wine dessert sweet", limit: 12, context: .userTyped)
            .first { $0.name == "Alcoholic beverage, wine, dessert, sweet" })
        #expect(grams(dessert, 1, "glass") == 103 && abs((grams(dessert, 1, "cup") ?? 0) - 236) < 0.01)
    }

    // MARK: - (4) The shipped catalog

    @Test func theFileCarriesTheMeasuredCounts() {
        let contents = BundledAlcohol.contents(bundle: nil)
        #expect(contents.gramsByID.count == 154, "65 base rows, 79 survey rows, 10 Canadian rows")
        #expect(contents.restored.count == 19, "6 SR Legacy, 11 FNDDS and 2 Canadian drinks")
        #expect(contents.restored.allSatisfy { $0.macros.hasSameGrams(as: Macros.zero) && $0.macros.alcohol > 0 })
        #expect(BundledAlcohol.restoredBaseItems().count == 6)
        #expect(BundledAlcohol.restoredLayerItems(source: .usda).count == 11)
        #expect(BundledAlcohol.restoredLayerItems(source: .canadianNutrientFile).count == 2)
    }

    @Test func aMalformedOrOversizedFileLeavesTheCatalogAsItWas() {
        #expect(BundledAlcohol.contents(from: Data("not json".utf8)).gramsByID.isEmpty)
        let entries = (0..<(BundledAlcohol.maximumEntries + 1))
            .map { #""00000000-0000-5000-8000-\#(String(format: "%012d", $0))":5"# }.joined(separator: ",")
        let oversized = BundledAlcohol.contents(from: Data(#"{"alcoholGrams":{\#(entries)},"restored":[]}"#.utf8))
        #expect(oversized.gramsByID.isEmpty && oversized.restored.isEmpty, "refused whole, never truncated")
        let odd = BundledAlcohol.contents(from: Data(
            #"{"alcoholGrams":{"not-an-id":5,"00000000-0000-5000-8000-000000000001":0,"00000000-0000-5000-8000-000000000002":400},"restored":[]}"#.utf8))
        #expect(odd.gramsByID.isEmpty, "an id that is none, a zero and more alcohol than the serving weighs are skipped")
    }

    @Test func everyTableRowResolvesAndCarriesItsGrams() throws {
        let catalog = try CatalogHygieneTests.shippedCatalog()
        let contents = BundledAlcohol.contents(bundle: nil)
        let rows = catalog.items(ids: Array(contents.gramsByID.keys))
        #expect(rows.count == contents.gramsByID.count, "an entry no shipped row answers is not data")
        for row in rows {
            #expect(row.macros.alcohol == contents.gramsByID[row.id], "\(row.name)")
            #expect(row.servingSize == 100 && row.servingUnit == "g", "\(row.name): the figures are per 100 g")
        }
        let wine = try CatalogHygieneTests.shipped(catalog, Self.tableWineID)
        #expect(wine.macros == Macros(protein: 0, carbs: 3, fat: 0, alcohol: 10) && wine.calories == 82,
                "USDA publishes 83 kcal; the app showed 12")
        let beer = try CatalogHygieneTests.shipped(catalog, Self.beerID)
        #expect(beer.macros.alcohol == 4 && beer.calories == 44, "USDA publishes 43 kcal; the app showed 16")
    }

    @Test func theSpiritsTheBuildsLeftOutAreBack() throws {
        let catalog = try CatalogHygieneTests.shippedCatalog()
        let vodka = try CatalogHygieneTests.shipped(catalog, Self.vodkaID)
        #expect(vodka.name == "Vodka" && vodka.dataType == .supplementalReference && vodka.source == .usda)
        #expect(vodka.calories == 231, "USDA publishes 231 kcal per 100 g")
        #expect(vodka.portions.contains { $0.unit == "shot" && $0.gramWeight == 42 })
        for row in BundledAlcohol.contents(bundle: nil).restored {
            #expect(catalog.item(id: row.id)?.macros == row.macros, "\(row.name) resolves by id")
        }
    }

    /// A typed spirit leads with its plain row, on the typed list and for a quick log alike.
    @Test(arguments: restoredSpiritNames)
    func aTypedSpiritLeadsWithItsPlainRow(_ name: String) throws {
        let catalog = try CatalogHygieneTests.shippedCatalog()
        let visible = catalog.results(for: name.lowercased(), context: .userTyped)
        #expect(visible.first?.name == name, "\(name): \(visible.map(\.name))")
        #expect(visible.first?.calories == 231 && visible.first?.macros.alcohol == 33, "\(name)")
        let bound = catalog.results(for: name.lowercased(), limit: 1, context: .machineGenerated)
        #expect(bound.map(\.name) == [name], "a quick log of \(name.lowercased()) binds the plain row")
    }

    /// "gin" leads with plain Gin by a hand-picked default (the owner, 2026-11-30). The ordinary order
    /// could not do it: "gin" is also how "ginger" starts on 989 base rows, so the word read as
    /// unfinished and the list stayed ginger first, with the plain row 17th. The cost the owner
    /// accepted is pinned too: ginger is not among the six at "gin", and is from "ging".
    @Test func typedGinLeadsWithGinAndGingerWaitsForOneMoreLetter() throws {
        let catalog = try CatalogHygieneTests.shippedCatalog()
        let visible = catalog.results(for: "gin", context: .userTyped)
        #expect(visible.first?.name == "Gin" && visible.first?.calories == 231, "\(visible.map(\.name))")
        #expect(!visible.contains { $0.name.lowercased().contains("ginger") }, "\(visible.map(\.name))")
        #expect(catalog.results(for: "gin", limit: 1, context: .machineGenerated).map(\.name) == ["Gin"],
                "a quick log of gin binds the plain row")
        let ginger = catalog.results(for: "ging", context: .userTyped)
        #expect(ginger.first?.name == "Ginger root, raw", "\(ginger.map(\.name))")
        #expect(catalog.results(for: "ginger", context: .userTyped).first?.name == "Ginger root, raw")
        #expect(catalog.results(for: "gin and tonic", context: .userTyped).first?.name == "Gin and tonic")
    }

    /// No drink of the bundled generic catalogs is left at the old figure: every SR Legacy
    /// "Alcoholic beverage" row and every row of FNDDS's three drink categories carries alcohol.
    @Test func noBundledDrinkIsLeftWithoutItsAlcohol() throws {
        let catalog = try CatalogHygieneTests.shippedCatalog()
        let queries = ["alcoholic beverage", "wine", "beer", "liqueur", "whiskey", "vodka", "rum", "gin", "cocktail", "sake"]
        var seen = Set<UUID>()
        var drinks = 0
        for query in queries {
            for row in catalog.results(for: query, context: .userTyped) where seen.insert(row.id).inserted {
                let isDrink = (row.dataType == .srLegacy && row.name.lowercased().hasPrefix("alcoholic beverage"))
                    || ["Survey (FNDDS) - Beer", "Survey (FNDDS) - Wine", "Survey (FNDDS) - Liquor and cocktails"].contains(row.category)
                guard isDrink else { continue }
                drinks += 1
                #expect(row.macros.alcohol > 0, "\(row.name) shows \(row.calories) kcal with no alcohol counted")
            }
        }
        #expect(drinks >= 10, "the typed lists must reach the drinks, or this passes on nothing")
    }
}
