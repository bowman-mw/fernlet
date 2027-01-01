// FibreCaloriesTests.swift
// FernletTests
//
// Fibre counts 2 kcal per gram, not 4, wherever a food row states it (the owner's decision,
// 2026-12-04): cocoa is 364 kcal per 100 g, not 438. `Macros.fiber` is the fibre inside `carbs`, and
// the formula lives in `Macros.kilocalories(protein:carbs:fat:alcohol:fiber:)` alone.
//
// The properties held here:
// 1. the formula, never taking off more than the carbohydrate holds;
// 2. a meal logged before the rule keeps the calories it was logged with, in storage, repeated, scaled
//    and in a day's totals, though its micronutrients state fibre;
// 3. a food row gets its fibre from the micronutrients it states, its stored bytes do not change, and a
//    new meal and a recipe carry it through every derivation;
// 4. a record that may be a European label (Open Food Facts, a web page) counts fibre inside its
//    carbohydrate only when its own calories say so;
// 5. a share carries it, except the hash-covered packet, whose bytes stay what older builds read.

import Foundation
import Testing
import AppServices
import FernletDomainModel
import FernletExchange
import FernletHousehold
import FernletSocial
import LocalPersistence
@testable import AIProviders
@testable import FoodCatalog
@testable import Fernlet

struct FibreCaloriesTests {
    /// SR Legacy "Cocoa, dry powder, unsweetened" (FDC 169593): P20 C58 F14, 37 g of the carbohydrate fibre.
    static let cocoaID = UUID(uuidString: "00000000-0000-5000-8000-000000169593")
    static let savedAt = Date(timeIntervalSince1970: 1_779_588_000)

    /// Cocoa as the catalog serves it, per 100 g, or the same food under another source.
    static func cocoa(source: FoodItemSource = .usda, category: String = "Sweets", insideFiber: Int = 0) -> FoodItem {
        FoodItem(id: RecipeMultipartFixtures.fixedID(0xC0), name: "Cocoa", servingSize: 100, servingUnit: "g",
                 macros: Macros(protein: 20, carbs: 58, fat: 14, fiber: insideFiber), micronutrients: Micronutrients(fiber: 37),
                 category: category, source: source, tags: [])
    }

    private static func json<T: Encodable>(_ value: T) throws -> String { try AlcoholCaloriesTests.sortedJSON(value) }

    // MARK: - (1) The formula

    @Test func fibreCountsTwoPerGram() {
        #expect(Macros(protein: 20, carbs: 58, fat: 14).calories == 438)
        #expect(Macros(protein: 20, carbs: 58, fat: 14, fiber: 37).calories == 364, "the owner's example")
        #expect(MacroTotals(protein: 20, carbs: 58, fat: 14, fiber: 37).calories == 364)
        #expect(PreciseMacros(protein: 20, carbs: 58, fat: 14, fiber: 37).calories == 364)
        #expect(Macros(protein: 0, carbs: 10, fat: 0, alcohol: 10, fiber: 4).calories == 32 + 70)
        #expect(NutritionPlausibility.kcalPerGramFiberOutsideCarbs == Double(Macros.kcalPerGramFiber), "one number")
    }

    /// 1,050 catalog rows state fibre beside 0 g of carbohydrate, which is a figure nobody measured.
    @Test func fibreNeverTakesOffMoreThanTheCarbohydrateHolds() {
        #expect(Macros(protein: 5, carbs: 0, fat: 1, fiber: 12).calories == 29)
        #expect(Macros(protein: 0, carbs: 3, fat: 0, fiber: 9).calories == 6)
        #expect(Macros(protein: 1, carbs: 5, fat: 1, fiber: -4) == Macros(protein: 1, carbs: 5, fat: 1))
        var retyped = Macros(protein: 0, carbs: 20, fat: 0, fiber: 15)
        retyped.carbs = 5
        #expect(retyped.calories == 10, "fewer carbs than fibre, set one at a time")
        #expect(Macros(protein: 0, carbs: .max, fat: 0, fiber: .max).fiber == .max)
    }

    @Test func aValueWithoutFibreIsStoredByteForByteAsBefore() throws {
        #expect(try Self.json(Macros(protein: 31, carbs: 2, fat: 4)) == #"{"carbs":2,"fat":4,"protein":31}"#)
        let cocoa = Macros(protein: 20, carbs: 58, fat: 14, fiber: 37)
        #expect(try Self.json(cocoa) == #"{"carbs":58,"fat":14,"fiber":37,"protein":20}"#)
        #expect(try JSONDecoder().decode(Macros.self, from: JSONEncoder().encode(cocoa)) == cocoa)
        for odd in ["-3", "2.5", "null", #""4""#] {
            let read = try JSONDecoder().decode(Macros.self, from: Data(#"{"protein":1,"carbs":9,"fat":1,"fiber":\#(odd)}"#.utf8))
            #expect(read == Macros(protein: 1, carbs: 9, fat: 1), "fiber \(odd) reads as none")
        }
    }

    // MARK: - (2) A meal logged before the rule

    /// A bowl of bran as a build before the rule stored it: 46 kcal of its 137 come from 23 g of fibre at
    /// 4 instead of 2, and its micronutrients say so. No `fiber` in any of its macros.
    static let loggedBefore = #"""
    {"calorieSnapshot":137,"componentSnapshots":[{"id":"00000000-0000-0000-0000-0000000000C2","macros":{"carbs":26,"fat":1,"protein":6},"micronutrients":{"fiber":23},"name":"Bran","quantity":40,"unit":"g"}],"confidence":"Food match","id":"00000000-0000-0000-0000-0000000000C1","isAIFallback":false,"loggedAt":700000000,"macroSnapshot":{"carbs":26,"fat":1,"protein":6},"macros":{"carbs":26,"fat":1,"protein":6},"mealSource":"manual","mealType":"breakfast","micronutrientSnapshot":{"fiber":23},"name":"Bran","note":"","quality":"good","source":"test"}
    """#

    @MainActor @Test func aMealLoggedBeforeTheRuleKeepsItsCalories() throws {
        let meal = try JSONDecoder().decode(Meal.self, from: Data(Self.loggedBefore.utf8))
        #expect(meal.micronutrientSnapshot.fiber == 23, "the fibre it states is still shown")
        #expect(meal.calories == 137 && meal.calorieSnapshot == 137 && meal.macroSnapshot.calories == 137)
        #expect(meal.componentSnapshots.map(\.macros.calories) == [137])
        #expect(MacroTotals(meals: [meal]).calories == 137, "the day's total")
        #expect(MealBuilder.totals(for: meal.componentSnapshots).macros.calories == 137, "opened in Adjust")
        let written = try Self.json(meal)
        #expect(!written.contains(#""fat":1,"fiber""#), "saving it again adds no key")
        #expect(try JSONDecoder().decode(Meal.self, from: Data(written.utf8)) == meal)
    }

    @Test func anOldMealRepeatedOrScaledKeepsItsCount() throws {
        let meal = try JSONDecoder().decode(Meal.self, from: Data(Self.loggedBefore.utf8))
        #expect(meal.copyForToday().calories == 137)
        #expect(meal.macros.scaled(by: 2).calories == 274)
        #expect(meal.macros.replacingGrams(protein: 6, carbs: 30, fat: 1).calories == 153)
    }

    /// Put in a household's fridge, a meal goes in as it was logged, whichever way its fibre was counted.
    @Test func leftoversOfAMealKeepItsCalories() throws {
        let old = try JSONDecoder().decode(Meal.self, from: Data(Self.loggedBefore.utf8))
        var new = old
        new.macros = Macros(protein: 6, carbs: 26, fat: 1, fiber: 20)
        for (meal, kcal) in [(old, 137), (new, 97)] {
            let tub = try #require(FernletStore.householdOneLineRecipe(of: meal)?.foods.first)
            #expect(tub.calories == kcal && tub.micronutrients.fiber == 23)
            #expect(try JSONDecoder().decode(FoodItem.self, from: JSONEncoder().encode(tub)).calories == kcal)
        }
    }

    // MARK: - (3) Foods, meals and recipes

    @Test func aFoodRowCountsTheFibreItStates() {
        let wholeCarbs: [FoodItemSource] = [.usda, .canadianNutrientFile, .fernletEstimate, .taiwanFDA, .manual]
        for source in wholeCarbs + [.openFoodFacts, .aiResolved, .aesan, .recipe] {
            let item = Self.cocoa(source: source)
            #expect(item.calories == (wholeCarbs.contains(source) ? 364 : 438), "\(source)")
            #expect(item.macros.carbs == 58 && item.micronutrients.fiber == 37, "\(source): the shown figures stay")
        }
    }

    @Test func aFoodsCountFollowsWhatIsAssignedToIt() {
        var item = Self.cocoa()
        item.macros = Macros(protein: 10, carbs: 40, fat: 5)
        #expect(item.macros.fiber == 37 && item.calories == 10 * 4 + 3 * 4 + 37 * 2 + 45)
        item.micronutrients = Micronutrients(fiber: 10)
        #expect(item.macros.fiber == 10)
        item.micronutrients = Micronutrients()
        #expect(item.macros.fiber == 0 && item.calories == 245)
    }

    /// What a food is saved as does not change: its sync row is not rewritten, and the id a household copy
    /// takes from the bytes stays. Read again, it counts by the rule.
    @Test func aSavedFoodKeepsItsBytes() throws {
        let stored = #"{"category":"Sweets","dataType":"srLegacy","id":"00000000-0000-0000-0000-0000000000C0","macros":{"carbs":58,"fat":14,"protein":20},"micronutrients":{"fiber":37},"name":"Cocoa","portions":[],"servingSize":100,"servingUnit":"g","source":"manual","tags":[],"verificationPolicyDays":180}"#
        let item = try JSONDecoder().decode(FoodItem.self, from: Data(stored.utf8))
        #expect(item.calories == 364 && item == Self.cocoa(source: .manual))
        #expect(try Self.json(item) == stored)
        // A label whose fibre was judged when it was read keeps the answer.
        let label = Self.cocoa(source: .openFoodFacts, insideFiber: 37)
        #expect(label.calories == 364)
        #expect(try Self.json(label).contains(#""macros":{"carbs":58,"fat":14,"fiber":37,"protein":20}"#))
        #expect(try JSONDecoder().decode(FoodItem.self, from: JSONEncoder().encode(label)) == label)
        // A source a newer build added is stored, and counted, as it came.
        let later = stored.replacingOccurrences(of: #""source":"manual""#, with: #""source":"aLaterSource""#)
        let parked = try JSONDecoder().decode(FoodItem.self, from: Data(later.utf8))
        #expect(parked.calories == 438)
        #expect(try Self.json(parked).contains(#""macros":{"carbs":58,"fat":14,"protein":20}"#))
    }

    @Test func everyDerivationCarriesIt() {
        let macros = Macros(protein: 20, carbs: 58, fat: 14, fiber: 37)
        #expect(macros.scaled(by: 0.5) == Macros(protein: 10, carbs: 29, fat: 7, fiber: 19))
        #expect(macros.adding(Macros(protein: 1, carbs: 10, fat: 0, fiber: 3)).fiber == 40)
        #expect(macros.dividedPerServing(by: 4).fiber == 9)
        #expect(macros.replacingGrams(protein: 1, carbs: 20, fat: 1).fiber == 20, "no more than the carbs typed")
        #expect(macros.hasSameGrams(as: Macros(protein: 20, carbs: 58, fat: 14)))
        #expect(RecipeScaling.scaledTotals(MacroTotals(macros), baseServings: 2, targetYield: 4).fiber == 74)
        let precise = PreciseMacros(macros)
        #expect(precise.rounded == macros && precise.scaled(by: 0.1).calories.rounded() == 36)
        let fractional = FoodItem(name: "Bar", servingSize: 40, servingUnit: "g", macros: Macros(protein: 4, carbs: 23, fat: 9),
                                  micronutrients: Micronutrients(fiber: 6), category: "c", source: .manual, tags: [],
                                  preciseMacros: PreciseMacros(protein: 4.2, carbs: 23.4, fat: 8.6))
        #expect(fractional.exactMacros.fiber == 6 && fractional.scaledMacros(by: 2).fiber == 12)
    }

    @MainActor @Test func aRecipeAndAMealLoggedNowCountIt() throws {
        let cocoa = Self.cocoa()
        let recipe = RecipeDefinition(
            name: "Cocoa mix", servings: 2, ingredients: [RecipeIngredient(foodItemId: cocoa.id, quantity: 100, unit: "g")],
            source: "manual", createdAt: Self.savedAt, updatedAt: Self.savedAt)
        let totals = MealBuilder.macroTotals(for: recipe, foodItems: [cocoa])
        #expect(totals.calories == 364)
        let food = try #require(RecipeFood.make(for: recipe, foodItems: [cocoa]))
        #expect(food.calories == 182 || food.calories == 364, "a serving, or the batch: \(food.calories)")
        #expect(food.macros.fiber > 0 && RecipeFoodSync.frozen(food).calories == food.calories, "a deleted recipe's food stays as it counted")
        let meal = try #require(MealBuilder.mealFromRecipe(recipe, mealType: .snack, foodItems: [cocoa]))
        #expect(meal.macros == Macros(protein: 10, carbs: 29, fat: 7, fiber: 19) && meal.calories == 181)
        let back = try JSONDecoder().decode(Meal.self, from: JSONEncoder().encode(meal))
        #expect(back.calories == 181 && back.componentSnapshots.map(\.macros.fiber) == [19])
    }

    /// A recipe fixed as a food adds up lines of every kind, so its own count stands: not all the fibre it
    /// states was inside the carbohydrate.
    @Test func aFixedRecipeFoodKeepsTheFibreItsLinesCounted() throws {
        var recipe = Self.cocoa(source: .recipe, category: FoodItem.recipeFoodCategory, insideFiber: 10)
        #expect(recipe.calories == 418)
        recipe = RecipeFoodSync.frozen(recipe)
        #expect(recipe.source == .manual && recipe.calories == 418)
        #expect(try JSONDecoder().decode(FoodItem.self, from: JSONEncoder().encode(recipe)).calories == 418)
    }

    /// A catalog food turned to "Manual" keeps the calories its panel showed, and so does the food saved from it.
    @Test func aRowTurnedManualKeepsItsCalories() {
        var row = ManualRecipeIngredientInput(name: "Cocoa", quantity: 100, unit: "g")
        row.seedManualGrams(Self.cocoa().exactMacros)
        #expect(row.fiber == 37 && row.macros.calories == 364)
        var foods: [FoodItem] = []
        let saved = CustomIngredientUpsert.resolve(ingredient: row, in: &foods, verifiedAt: Self.savedAt)
        #expect(saved.calories == 364 && saved.micronutrients.fiber == nil)
        // A label scanned over it states its own fibre.
        row.scannedMicronutrients = Micronutrients(fiber: 5)
        #expect(row.macros.calories == 438 - 10)
    }

    @Test func theShippedCatalogCountsIt() throws {
        let catalog = try CatalogHygieneTests.shippedCatalog()
        let cocoa = try CatalogHygieneTests.shipped(catalog, Self.cocoaID)
        #expect(cocoa.macros == Macros(protein: 20, carbs: 58, fat: 14, fiber: 37) && cocoa.calories == 364)
        var seen = Set<UUID>(), counted = 0
        for query in ["bran", "beans", "lentils", "bread", "apple", "oats", "almonds", "cocoa", "lechuga"] {
            for row in catalog.results(for: query, limit: 60, context: .userTyped) where seen.insert(row.id).inserted {
                let macros = row.macros
                let stated = row.source.carbsIncludeFiber ? Macros.clampedInt(row.micronutrients.fiber ?? 0) : 0
                let inside = min(stated, macros.carbs)
                #expect(row.calories == macros.protein * 4 + macros.carbs * 4 + macros.fat * 9 + macros.alcohol * 7 - inside * 2, "\(row.name)")
                if inside > 0 { counted += 1 }
            }
        }
        #expect(counted > 100, "the lists must reach rows that state fibre: \(counted)")
    }

    // MARK: - (4) Labels that may be European

    @Test func aRecordsOwnCaloriesSayWhetherItsCarbohydrateIncludesTheFibre() {
        // P10 C50 F5 is 285 by 4/4/9; 12 g of fibre outside the carbohydrate would make it 309.
        let grams = Macros(protein: 10, carbs: 50, fat: 5)
        func inside(_ stated: Double?, _ calories: Double?) -> Int {
            Macros.fiberInsideCarbs(stated: stated, of: grams, statedCalories: calories)
        }
        #expect(inside(12, 285) == 12 && inside(12, 261) == 12, "a US panel, by either of its rules")
        #expect(inside(12, 309) == 0, "a European label")
        #expect(inside(12, 297) == 12 && inside(12, 298) == 0, "halfway between the two")
        #expect(inside(12, nil) == 0 && inside(nil, 285) == 0 && inside(.nan, 285) == 0 && inside(12, .infinity) == 0)
        #expect(inside(90, 285) == 50, "never more than the carbohydrate")
    }

    /// Wheat bran, per 100 g: the same figures on a European label, on one that adds up the US way, with
    /// the total carbohydrate stated, and with no calories.
    @Test func aPackagedFoodCountsItsFibreByItsLabel() throws {
        func calories(_ energy: String, carbs: String = #""carbohydrates_100g":60"#) throws -> Int {
            let json = #"{"status":"success","product":{"brands":"B","product_name":"Bran","nutriments":{\#(energy)\#(carbs),"fat_100g":5,"fiber_100g":20,"proteins_100g":15}}}"#
            let product = try OpenFoodFactsLookupTests.product(json, code: OpenFoodFactsLookupTests.clifCode)
            return try #require(product.foodItem(named: "Bran", verifiedAt: Self.savedAt)).calories
        }
        #expect(try calories(#""energy-kcal_100g":345,"#) == 305, "its 4/4/9 exactly: the 20 g of fibre are inside")
        #expect(try calories(#""energy-kcal_100g":385,"#) == 345, "40 more says they are outside: counted as before")
        #expect(try calories("") == 345, "nothing to tell by: as before")
        #expect(try calories(#""energy-kcal_100g":385,"#, carbs: #""carbohydrates-total_100g":60"#) == 305)
    }

    @MainActor @Test func aProductPageCountsItsFibreByItsOwnCalories() throws {
        let url = try #require(URL(string: "https://example.com/bran"))
        func macros(_ calories: String) -> Macros? {
            let html = """
            <script type="application/ld+json">
              { "@type": "Product", "name": "Bran", "nutrition": { "@type": "NutritionInformation", \(calories)
                "proteinContent": "15 g", "carbohydrateContent": "60 g", "fatContent": "5 g", "fiberContent": "20 g" } }
            </script>
            """
            return FoodProductWebImporter.structuredProduct(from: html, sourceURL: url)?.macros
        }
        #expect(macros(#""calories": "345 kcal","#) == Macros(protein: 15, carbs: 60, fat: 5, fiber: 20))
        #expect(macros(#""calories": "385 kcal","#) == Macros(protein: 15, carbs: 60, fat: 5))
        #expect(macros("") == Macros(protein: 15, carbs: 60, fat: 5))
    }

    /// A recipe page: its own nutrition by its own calories, and an estimate by the rows its lines bind.
    @MainActor @Test func aRecipePageCountsIt() throws {
        let url = try #require(URL(string: "https://example.com/soup"))
        var flour = FoodSearchHistoryRankingTests.food("Flour")
        flour.micronutrients = Micronutrients(fiber: 6)
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([flour]))
        func saved(_ nutrition: [String: Any]?) throws -> Macros? {
            var page: [String: Any] = ["name": "Soup", "recipeIngredient": ["200 g flour"], "recipeYield": 2]
            page["nutrition"] = nutrition
            let imported = try #require(RecipeWebImporter.importedRecipe(from: page, sourceURL: url, catalog: catalog))
            return RecipeDefinition(importedRecipe: imported, now: Self.savedAt).webImport?.macros
        }
        let estimated = try saved(nil)
        #expect(estimated == Macros(protein: 5, carbs: 10, fat: 2, fiber: 6), "\(String(describing: estimated))")
        var stated: [String: Any] = ["proteinContent": "10 g", "carbohydrateContent": "40 g", "fatContent": "5 g", "fiberContent": "12 g"]
        #expect(try saved(stated) == Macros(protein: 10, carbs: 40, fat: 5), "no calories stated: as before")
        stated["calories"] = "245 kcal"
        #expect(try saved(stated) == Macros(protein: 10, carbs: 40, fat: 5, fiber: 12))
        stated["calories"] = "269 kcal"
        #expect(try saved(stated) == Macros(protein: 10, carbs: 40, fat: 5))
    }

    // MARK: - (5) Shares

    static func recipe() -> RecipeDefinition {
        RecipeDefinition(id: RecipeMultipartFixtures.fixedID(0xC3), name: "Cocoa mix", servings: 2,
                         ingredients: [RecipeIngredient(foodItemId: cocoa().id, quantity: 100, unit: "g")],
                         source: "manual", createdAt: savedAt, updatedAt: savedAt)
    }

    @MainActor @Test func aRecipeSentNearbyCountsTheSameForTheFriend() throws {
        let share = RecipeShareCodec.proximityPayload(for: Self.recipe(), foodItems: [Self.cocoa()])
        let received = try JSONDecoder().decode(ProximityRecipeSharePayload.self, from: JSONEncoder().encode(share))
        #expect(received.recipe.local?.ingredients.map(\.fiber) == [37])
        #expect(ProximityRecipeShareReviewSheet.sharedMacroTotals(of: received.recipe)?.calories == 364)
        let store = makeTestStore()
        _ = try store.importProximityRecipeShare(received)
        let copy = try #require(store.recipes.first)
        #expect(store.macroTotals(for: copy).calories == 364)
    }

    @MainActor @Test func aSavedWebRecipeSentNearbyCountsTheSame() throws {
        var recipe = Self.recipe()
        recipe.ingredients = []
        recipe.webImport = RecipeWebImport(sourceURLString: "https://example.com/cocoa", ingredientLines: ["100 g cocoa"],
                                           macros: Macros(protein: 20, carbs: 58, fat: 14, fiber: 37), micronutrients: Micronutrients(fiber: 37))
        let share = RecipeShareCodec.proximityPayload(for: recipe, foodItems: [])
        let received = try JSONDecoder().decode(ProximityRecipeSharePayload.self, from: JSONEncoder().encode(share))
        #expect(received.recipe.saved?.fiber == 37)
        let store = makeTestStore()
        _ = try store.importProximityRecipeShare(received)
        #expect(store.savedRecipes.first?.webImport?.macros.calories == 364)
        recipe.webImport?.macros.fiber = 0
        let plain = try #require(RecipeShareCodec.proximityPayload(for: recipe, foodItems: []).recipe.saved)
        #expect(plain.fiber == nil)
        #expect(try Self.json(plain).contains(#""fat":14,"ingredients""#), "no key for a recipe with none")
    }

    /// The card, the file and the Shortcut are hash-covered: an older build re-hashes the keys it knows, so
    /// the packet of a food that states fibre is the packet of the same food without it.
    @Test func theHashCoveredPacketIsTheOneOlderBuildsRead() throws {
        var plain = Self.cocoa()
        plain.micronutrients = Micronutrients()
        let stating = try RecipeExchangePacket(recipe: Self.recipe(), foodItems: [Self.cocoa()], includesNotes: true)
        let without = try RecipeExchangePacket(recipe: Self.recipe(), foodItems: [plain], includesNotes: true)
        #expect(stating.contentHash == without.contentHash && stating.formatVersion == 1)
        #expect(!(try Self.json(stating)).contains("fiber"))
        let line = SharedRecipeIngredient(name: "Cocoa", quantity: 100, unit: "g", protein: 20, carbs: 58, fat: 14, fiber: 37)
        let nested = SharedRecipePayload(name: "Cake", servings: 1, notes: "", ingredients: [line],
                                         subRecipes: [SharedRecipePayload(name: "Icing", servings: 1, notes: "", ingredients: [line])])
        #expect(!(try Self.json(nested.droppingFiber())).contains("fiber"))
    }

    @Test func fibreOnTheWireIsBoundedLikeTheOtherGrams() throws {
        func line(_ fiber: String) -> String {
            #"{"format":"fernlet.recipe","version":1,"name":"Bran","servings":2,"notes":"","ingredients":[{"name":"Bran","quantity":100,"unit":"g","protein":0,"carbs":40,"fat":0,"fiber":\#(fiber)}]}"#
        }
        #expect(try RecipeShareCodec.decodePayload(from: line("12")).ingredients.map(\.fiber) == [12])
        #expect(try RecipeShareCodec.decodePayload(from: line("0")).ingredients.map(\.fiber) == [nil])
        for hostile in ["-1", "\(SharedRecipeLimits.maxMacroGrams + 1)", "\(Int.max)"] {
            #expect(throws: RecipeImportError.invalidPayload, "fibre \(hostile)") { try RecipeShareCodec.decodePayload(from: line(hostile)) }
        }
    }
}
