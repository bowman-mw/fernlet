// RecipeImportSeventhRoundTests.swift
// FernletTests
//
// What an audit of 1,280 ordinary lines found (2026-12-03): "250 grams flour" read as gram flour, near spellings of real names
// ("smen" as somen), rows in another state or of another kind than the line says, an extra word that loses the weight, sizes in
// inches, and the owner's answers of the day (crispy garlic, crispy onions by the cup, seasonings with no amount). Made-up
// lines against the shipped catalog, no model.

import Foundation
import Testing
import AIContext
@testable import AIProviders
@testable import FernletDomainModel
@testable import FoodCatalog

/// The seventh round of the recipe importer's matching, against the shipped catalog.
struct RecipeImportSeventhRoundTests {
    typealias Bound = (row: PastedIngredientRow, food: FoodItem?, grams: Double?)

    private static func catalog() throws -> FoodCatalog {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        return catalog
    }

    /// `line` read and bound as the import does it.
    private static func bound(_ line: String, in catalog: FoodCatalog) -> Bound {
        let parsed = RecipeWebImporter.parseIngredientLine(line)
        let written = PastedIngredientLine(original: line, quantity: parsed?.quantity, unit: parsed?.unit, food: parsed?.name ?? line)
        let row = PastedRecipeReader.bind(written, readAs: parsed, catalog: catalog)
        let item = row.input.selectedFoodItemId.flatMap { catalog.item(id: $0) }
        return (row, item, item.flatMap { row.input.recipeLine(for: $0).servingConversion(using: $0)?.grams })
    }

    private static func weighs(_ bound: Bound, _ grams: Double) -> Bool {
        bound.grams.map { abs($0 - grams) <= grams * 0.03 } == true
    }

    /// Whether a line counts nothing: no food, sure, and no gap in the totals.
    private static func isNothing(_ line: String, in catalog: FoodCatalog) -> Bool {
        let row = bound(line, in: catalog).row
        return row.input.selectedFoodItemId == nil && row.match == .confident && RecipeNutritionGaps.rowsWithoutNutrition([row.input]) == 0
    }

    /// Every line binds a row whose name says `says`.
    private static func expect(_ lines: [(line: String, says: String)], in catalog: FoodCatalog, sourceLocation: SourceLocation = #_sourceLocation) {
        for (line, says) in lines {
            let name = bound(line, in: catalog).food?.name ?? "nothing"
            #expect(name.localizedCaseInsensitiveContains(says), "\(line) binds \(name)", sourceLocation: sourceLocation)
        }
    }

    /// No line is bound and said to be sure.
    private static func expectDoubt(_ lines: [String], in catalog: FoodCatalog, sourceLocation: SourceLocation = #_sourceLocation) {
        for line in lines {
            let row = bound(line, in: catalog).row
            #expect(row.match != .confident, "\(line) is sure: \(row.input.name)", sourceLocation: sourceLocation)
        }
    }

    // MARK: - Units that are words of a food

    @Test func aUnitBeforeAFoodIsNoPartOfItsName() throws {
        let catalog = try Self.catalog()
        for line in ["250 grams flour", "250 grams of flour", "2 cups (250 grams) flour", "2 cups / 250 grams flour", "2 cups (250 gram) flour", "1 gram flour"] {
            #expect(Self.bound(line, in: catalog).food?.name.hasPrefix("Wheat flour, white, all-purpose") == true, "\(line) binds \(Self.bound(line, in: catalog).food?.name ?? "nothing")")
        }
        for line in ["1 cup gram flour", "100 g gram flour", "200 grams gram flour"] {
            #expect(Self.bound(line, in: catalog).food?.name.contains("besan") == true, "\(line)")
        }
        let units = ["gram", "grams", "cup", "cups", "pint", "quart", "pounds", "ounces", "dash", "drop", "head", "ear", "ball", "sheet", "slice", "tin", "jar"]
        for food in ["flour", "butter", "sugar", "rice", "honey", "milk"] {
            let plain = Self.bound("100 g \(food)", in: catalog).food?.name
            for unit in units where Self.bound("2 \(unit) \(food)", in: catalog).row.match == .confident {
                #expect(Self.bound("2 \(unit) \(food)", in: catalog).food?.name == plain, "2 \(unit) \(food) binds \(Self.bound("2 \(unit) \(food)", in: catalog).food?.name ?? "nothing")")
            }
        }
        Self.expectDoubt(["1 pound cake", "2 pounds cake"], in: catalog)
        #expect(Self.bound("2 pounds cake", in: catalog).food?.name.contains("pound") != true)
    }

    @Test func wholeIsAKindBeforeWheat() throws {
        let catalog = try Self.catalog()
        Self.expect([("1 whole wheat english muffin", "whole-wheat"), ("2 whole wheat bagels", "whole wheat"), ("1 whole wheat pita", "whole-wheat")], in: catalog)
        #expect(Self.weighs(Self.bound("2 whole wheat bagels", in: catalog), 210), "a regular bagel, no Bagel Thin")
    }

    // MARK: - Sure and wrong

    @Test func aStandInIsNeverSure() throws {
        let catalog = try Self.catalog()
        Self.expectDoubt(["1 cup chicken bone broth", "2 cups beef bone broth", "12 rice paper wrappers", "1 breadfruit", "8 (6-inch) flour tortillas", "2 (9-inch) pie crusts"], in: catalog)
        Self.expect([("1/4 cup buffalo sauce", "buffalo"), ("200 g rice flour", "white"), ("500g 5% lean beef mince", "95% lean"), ("6 oz unsweetened baking chocolate", "squares")], in: catalog)
        let squash = Self.bound("3 cups spaghetti squash, cooked", in: catalog)
        #expect(squash.food?.name.hasPrefix("Squash, winter, spaghetti, cooked") == true && Self.weighs(squash, 465))
        #expect(Self.weighs(Self.bound("12 gingersnap cookies", in: catalog), 84), "a cookie, no large one")
        for (line, grams) in [("8 (6-inch) flour tortillas", 240.0), ("8 flour tortillas (6 inch)", 240), ("8 (10-inch) flour tortillas", 576), ("2 (9-inch) pie crusts", 458)] {
            #expect(Self.weighs(Self.bound(line, in: catalog), grams), "\(line) weighs \(Self.bound(line, in: catalog).grams ?? 0)")
        }
        // Rows without their carbohydrate answer nothing.
        Self.expect([("1 lb red beans", "kidney"), ("8 oz prune juice", "canned")], in: catalog)
        for line in ["4 egg whites", "3 green onions", "4 pancakes", "1 swede"] {
            #expect(Self.bound(line, in: catalog).row.match == .confident, "\(line) is as sure as it was")
        }
    }

    // MARK: - Near spellings

    /// Maida, calvados, pisco, smen and arak were here until the owner picked their foods (2026-12-04).
    @Test func aNameTheCatalogLacksIsNoMisspelling() throws {
        let catalog = try Self.catalog()
        for name in ["curacao", "panch", "brik", "cabrales", "pastirma", "lardo", "salam"] {
            let food = Self.bound("100 g \(name)", in: catalog).food?.name
            #expect(food == nil, "\(name) binds \(food ?? "")")
        }
        Self.expect([("2 tbsp buter", "Butter"), ("1 large onoin", "Onions"), ("1 tbsp soy sause", "Soy sauce"), ("1 cup brocolli", "Broccoli"), ("1 bunch broccolini", "Broccoli"),
                     ("2 tbsp parmesean", "parmesan"), ("1 lb groud beef", "ground")], in: catalog)
    }

    // MARK: - The state and kind a line says

    @Test func aRowInAnotherStateIsNoAnswer() throws {
        let catalog = try Self.catalog()
        let perGram = { (line: String) -> Double? in
            let bound = Self.bound(line, in: catalog)
            return bound.food.flatMap { RecipeReferenceRanking.macros(per100: $0) }.map { ($0.protein * 4 + $0.carbs * 4 + $0.fat * 9) / 100 }
        }
        for line in ["200 g cooked polenta", "200 g udon noodles, cooked", "1 cup cooked chickpea pasta", "1 cup cooked lentil pasta", "1 cup cooked sushi rice", "1 cup cooked red lentils"] {
            #expect(perGram(line).map { $0 < 2.1 && $0 > 0.5 } ?? true, "\(line) is \(perGram(line) ?? 0) kcal a gram")
            #expect(Self.bound(line, in: catalog).row.match != .confident, "\(line)")
        }
        #expect(perGram("200 g linguine, cooked al dente").map { $0 > 3 } == true, "cooked by the recipe, weighed dry")
        for line in ["300 g borlotti beans, dried", "100 g dried crayfish", "1 cup dried strawberries"] {
            #expect(perGram(line).map { $0 > 1.5 } ?? true, "\(line) binds \(Self.bound(line, in: catalog).food?.name ?? "nothing")")
        }
        // A dish worked out for a region is ready to eat: no line says it is dried or raw, unless it names the dish whole.
        for line in ["100 g dried bok choy", "100 g dried clams", "200 g dried chicken feet", "100 g dried bean sprouts", "100 g dried water spinach",
                     "500 g raw crayfish", "400 g raw hake", "1 lb raw lamb skewers"] {
            #expect(Self.bound(line, in: catalog).food?.source != .fernletEstimate, "\(line) binds \(Self.bound(line, in: catalog).food?.name ?? "nothing")")
        }
        for line in ["100 g dried duck blood", "100 g raw hawthorn"] {
            #expect(Self.bound(line, in: catalog).food?.source != .taiwanFDA, "\(line) binds \(Self.bound(line, in: catalog).food?.name ?? "nothing")")
        }
        Self.expect([("200 g hot dry noodles, Wuhan", "Hot dry noodles"), ("200 g mapo tofu", "Mapo tofu"), ("200 g dry-fried rice noodles", "chow fun"), ("100 g dried hawthorn", "Hawthorn, dried"),
                     ("200 g raw duck blood", "Duck blood")], in: catalog)
        // Plain hake is the fish, not Spain's battered one, which a line still finds by saying so.
        Self.expect([("200 g hake", "Hake fillets"), ("200 g cooked hake", "Hake fillets"), ("400 g raw hake", "Hake fillets"), ("4 hake fillets", "Hake fillets"), ("600 g hake, cut in pieces", "Hake fillets"),
                     ("200 g battered hake", "Hake, battered"), ("200 g fried hake", "Hake, battered"), ("200 g hake, battered and fried", "Hake, battered")], in: catalog)
        #expect(Self.bound("100 g dried hake", in: catalog).food == nil)
        #expect(Self.bound("3 cups pitted tart cherries", in: catalog).food?.name.contains("dried") != true)
        #expect(Self.bound("300 g yuca, peeled", in: catalog).food?.category != "Canned Vegetables")
        Self.expect([("1 (8 oz) can sliced water chestnuts, drained", "canned"), ("1/4 lb thinly sliced roast beef", "deli"), ("1 whole duck (about 5 lb)", "meat and skin"),
                     ("2 tbsp fat free mayo", "fat free"), ("200 g savoiardi biscuits", "ladyfingers"), ("1 cup sticky rice", "Rice, white"), ("1 daikon radish", "oriental"),
                     ("100 g Ritz crackers", "Ritz")], in: catalog)
        #expect(Self.bound("1/4 cup fat free feta", in: catalog).food?.name != "Cheese, feta")
        #expect(Self.bound("1 cup unsweetened coconut yogurt", in: catalog).food?.name.hasPrefix("Yogurt, plain") != true)
        // The owner's list 3 reads green curry paste as the red one, to check.
        #expect(Self.bound("50 g green curry paste", in: catalog).row.match == .check)
        #expect(Self.bound("1 package round dumpling wrappers", in: catalog).food?.name.hasPrefix("Dumpling") != true)
        #expect(Self.bound("100 g Ritz crackers", in: catalog).food.flatMap { RecipeReferenceRanking.macros(per100: $0)?.carbs } ?? 0 > 40)
        let duck = Self.bound("1 whole duck (about 5 lb)", in: catalog)
        #expect(duck.grams.map { (1_300...1_600).contains($0) } == true && duck.row.isEstimatedAmount, "what USDA says a pound of duck yields")
    }

    // MARK: - Words that lose the weight

    @Test func aRowThatCannotWeighGivesWay() throws {
        let catalog = try Self.catalog()
        // Brioche buns weigh their own label's bun since 2026-12-04 (85 g), no longer the hamburger bun's 52 g.
        for (line, grams) in [("10 soft taco size flour tortillas", 490.0), ("4 burrito-size flour tortillas", 288), ("12 hard taco shells", 159.6), ("4 brioche hamburger buns", 340),
                              ("1 cup frozen peas and carrots", 140), ("2 tbsp ghee", 28.4), ("2 cups baby carrots", 244), ("1 cup Medjool dates, pitted", 160), ("1 jumbo egg", 63),
                              ("3 very ripe large bananas", 408), ("1 celeriac, about 600 g, peeled", 600), ("1 cabbage, about 500 g, shredded", 500)] {
            let bound = Self.bound(line, in: catalog)
            #expect(Self.weighs(bound, grams), "\(line) weighs \(bound.grams ?? 0) of \(bound.food?.name ?? "nothing")")
        }
        Self.expectDoubt(["10 soft taco size flour tortillas", "4 brioche hamburger buns", "2 tbsp ghee", "1 jumbo egg", "3 very ripe large bananas", "1 scoop vegan vanilla protein"], in: catalog)
        #expect(Self.bound("6 Thai eggplants", in: catalog).grams == nil, "no globe eggplants")
        #expect(Self.weighs(Self.bound("1/2 cup freeze-dried strawberries", in: catalog), 12.5), "the owner's 25 g a cup (2026-12-04), no fresh ones")
        #expect(Self.bound("1 scoop vegan vanilla protein", in: catalog).food != nil)
        #expect(Self.weighs(Self.bound("1 pint vanilla ice cream", in: catalog), 264), "the row's own half cup of ice cream, never cream's")
    }

    @Test func aBracketNamesWhatTheNameDoesNot() throws {
        let catalog = try Self.catalog()
        let greens = Self.bound("1 bunch kaibloom (Chinese broccoli)", in: catalog)
        #expect(greens.food?.name == "Broccoli, chinese, raw" && greens.row.match == .check)
        #expect(Self.bound("1 cup kaibloom (see note)", in: catalog).food == nil)
        #expect(Self.bound("1 cup rice (cooked lentils)", in: catalog).food?.name.hasPrefix("Rice") == true, "a name that names a food is not replaced")
    }

    // MARK: - The owner's answers of 2026-12-03

    @Test func crispyGarlicIsTheOwnersBrand() throws {
        let catalog = try Self.catalog()
        // The owner's 5 g a tablespoon of it (2026-12-04).
        let weights = [("2 tbsp crispy garlic", 10.0), ("2 tbsp fried garlic", nil), ("1/4 cup crispy fried garlic", 20)]
        for (line, _) in weights {
            #expect(Self.bound(line, in: catalog).food == nil, "\(line) without the on-demand file binds \(Self.bound(line, in: catalog).food?.name ?? "")")
        }
        for line in ["3 cloves garlic, fried until golden", "3 cloves fried garlic", "2 tbsp garlic, fried"] {
            #expect(Self.bound(line, in: catalog).food?.name == "Garlic, raw", "\(line)")
        }
        let id = try #require(UUID(uuidString: RecipeApprovedFoods.crispyGarlic))
        let crispy = FoodItem(id: id, name: "Crispy Garlic, Crispy", servingSize: 7, servingUnit: "g", macros: Macros(protein: 1, carbs: 3, fat: 2), micronutrients: Micronutrients(),
                              category: "Other Snacks", source: .usda, dataType: .branded, tags: [])
        let other = FoodItem(name: "Fried Garlic", servingSize: 2, servingUnit: "g", macros: Macros(protein: 1, carbs: 1, fat: 1), micronutrients: Micronutrients(),
                             category: "Herbs & Spices", source: .usda, dataType: .branded, tags: [])
        let with = FoodCatalog(source: InMemoryBundledFoodSource([crispy, other])), without = FoodCatalog(source: InMemoryBundledFoodSource([other]))
        for (line, grams) in weights {
            let bound = Self.bound(line, in: with)
            #expect(bound.food?.id == id && bound.row.match == .check, "\(line)")
            #expect(grams.map { Self.weighs(bound, $0) } ?? true, "\(line) weighs \(bound.grams ?? 0)")
            #expect(Self.bound(line, in: without).food == nil, "\(line) is never another brand")
        }
        #expect(Self.weighs(Self.bound("20 g crispy garlic", in: with), 20))
    }

    @Test func crispyOnionsWeigh56GramsACup() throws {
        let catalog = try Self.catalog()
        for (line, grams) in [("1 cup french fried onions", 56.0), ("1/4 cup crispy fried onions", 14), ("1 tbsp crispy fried onions", 3.5), ("1/4 cup crispy shallots", 14),
                              ("2 tbsp fried shallots", 7), ("1 can (6 oz) french fried onions", 170), ("50 g crispy fried onions", 50)] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.grams.map { abs($0 - grams) < grams * 0.03 } == true, "\(line) weighs \(bound.grams ?? 0)")
            #expect(bound.row.match == .check, "\(line)")
        }
        #expect(Self.bound("1 cup french fried onions", in: catalog).row.isEstimatedAmount)
    }

    @Test func aSeasoningWithNoAmountOpensQuietly() throws {
        let catalog = try Self.catalog()
        for line in ["Salt to taste", "salt", "pepper", "Salt and pepper", "fresh basil leaves, for serving", "hing to taste", "sal al gusto", "red pepper flakes"] {
            #expect(Self.isNothing(line, in: catalog), "\(line): \(Self.bound(line, in: catalog).row.match)")
        }
        for line in ["olive oil, for frying", "garlic", "lemon wedges, to serve", "parmesan", "bell pepper", "butter", "sugar to taste", "garam masala chicken"] {
            let row = Self.bound(line, in: catalog).row
            #expect(row.match == .noMatch && row.input.selectedFoodItemId == nil, "\(line) waits for a food and an amount")
        }
    }
}
