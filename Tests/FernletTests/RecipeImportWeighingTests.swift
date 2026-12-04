// RecipeImportWeighingTests.swift
// FernletTests
//
// The owner's picks of 2026-12-02, after a shared Mac and Cheese could not be saved because five of its
// ingredients had no conversion: cups of cheese, slices, varieties with no row of their own, a food left
// to the cook, ranges, and measures stated by eye. Ingredient lines only, worded here: no creator's
// caption. The shipped catalog, no model.

import Foundation
import Testing
import AIContext
@testable import AIProviders
@testable import FernletDomainModel
import FoodCatalog

struct RecipeImportWeighingTests {
    private static func catalog() throws -> FoodCatalog {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        return catalog
    }

    /// One line read under an ingredients heading and bound, with the food it bound.
    private static func bound(_ line: String, _ catalog: FoodCatalog) throws -> (row: PastedIngredientRow, food: FoodItem?) {
        let draft = try #require(PastedRecipeReader.readLineByLine("Dinner\nIngredients:\n\(line)"), "\(line) reads as an ingredient")
        let row = PastedRecipeReader.bind(try #require(draft.ingredients.first), catalog: catalog)
        return (row, row.input.selectedFoodItemId.flatMap { catalog.items(ids: [$0]).first })
    }

    /// The grams a bound row weighs, or nil.
    private static func grams(_ row: PastedIngredientRow, _ food: FoodItem?) -> Double? {
        food.flatMap { row.input.recipeLine(for: $0).servingConversion(using: $0)?.grams }
    }

    // MARK: - The import that could not be saved

    @Test func everyMatchedLineOfAMacAndCheeseWeighs() throws {
        let catalog = try Self.catalog()
        let lines: [(line: String, name: String, grams: Double)] = [
            ("2 tbsp smoked paprika", "Spices, paprika", 13.6),
            ("2 slices American Cheese", "Cheese, American", 42),
            ("2 cups Mild-Medium Cheddar", "Cheese, cheddar", 210),
            ("1 cup Gruyère Cheese", "Cheese, gruyere", 108),
            ("1 cup Gouda", "Cheese, gouda", 113),
            ("2 pounds your pasta of choice", "Pasta, dry, enriched", 907),
            ("3-4 cups whole milk", "Milk, whole, 3.25% milkfat, with added vitamin D", 732)
        ]
        for expected in lines {
            let (row, food) = try Self.bound(expected.line, catalog)
            #expect(food?.name == expected.name, "\(expected.line) binds \(food?.name ?? "nothing")")
            // American cheese and pasta are the plain food for exactly their word; a range, a choice and a
            // variety are rows to check. Smoked paprika is a kind the owner has since matched with no check.
            let isSure = expected.name == "Cheese, American" || expected.name == "Spices, paprika"
            #expect(row.match == .check || isSure, "\(expected.line) is a row to check")
            let grams = Self.grams(row, food)
            #expect(grams.map { abs($0 - expected.grams) <= expected.grams * 0.03 } == true,
                    "\(expected.line) weighs about \(expected.grams) g, not \(grams ?? -1)")
        }
    }

    // MARK: - Cheese, herbs and slices

    @Test func aCupOfCheeseIsShreddedUnlessTheLineSaysHow() throws {
        let catalog = try Self.catalog()
        let lines: [(line: String, grams: Double)] = [
            ("1 cup gruyere", 108), ("1 cup shredded gruyere", 108), ("1 cup diced gruyere", 132), ("1 cup fontina", 108),
            ("2 cups sharp cheddar", 210), ("1 cup extra sharp white cheddar cheese", 105), ("1 cup swiss cheese", 108),
            ("1 cup monterey jack", 113), ("1 cup pepper jack", 113), ("1 cup colby jack", 113), ("1 cup smoked gouda", 113)
        ]
        for expected in lines {
            let (row, food) = try Self.bound(expected.line, catalog)
            let grams = Self.grams(row, food)
            #expect(grams.map { abs($0 - expected.grams) <= expected.grams * 0.02 } == true,
                    "\(expected.line) on \(food?.name ?? "nothing") weighs \(expected.grams) g, not \(grams ?? -1)")
        }
        // Mozzarella states one cup of its own and is unchanged.
        let (row, food) = try Self.bound("2 cups mozzarella", catalog)
        #expect(Self.grams(row, food) == 224 && row.match == .confident)
    }

    @Test func aSpoonOfADriedHerbIsItsLeaves() throws {
        let catalog = try Self.catalog()
        let (leaves, oregano) = try Self.bound("1 tsp oregano", catalog)
        #expect(Self.grams(leaves, oregano) == 1)
        let (ground, sameFood) = try Self.bound("1 tsp ground oregano", catalog)
        #expect(sameFood?.name != oregano?.name || Self.grams(ground, sameFood) == 1.8)
    }

    @Test func sliceAndEachAreOneThing() throws {
        let catalog = try Self.catalog()
        for line in ["2 slices american cheese", "2 american cheese slices"] {
            let (row, food) = try Self.bound(line, catalog)
            #expect(Self.grams(row, food) == 42, "\(line) on \(food?.name ?? "nothing")")
        }
        // A bare count is never servings of 100 g.
        let (eggs, egg) = try Self.bound("2 eggs", catalog)
        #expect(Self.grams(eggs, egg).map { $0 < 130 } == true, "2 eggs weigh \(Self.grams(eggs, egg) ?? -1) g")
        let (swiss, swissFood) = try Self.bound("2 slices swiss cheese", catalog)
        #expect(Self.grams(swiss, swissFood) == 56)
        // A cheese named with its slices is that cheese ("3 swiss slices" bound a cake, 2026-12-03); other
        // foods keep their words.
        for line in ["3 swiss slices", "2 cheddar cheese slices"] {
            let (_, food) = try Self.bound(line, catalog)
            #expect(food?.name.hasPrefix("Cheese") == true, "\(line) binds \(food?.name ?? "nothing")")
        }
        #expect(RecipeFoodWording.plainQuery(for: "apple slices") == nil)
        // A packaged single weighs what its label serves.
        let single = FoodItem(
            name: "American Cheese Singles", servingSize: 19, servingUnit: "g",
            macros: Macros(protein: 4, carbs: 2, fat: 4), micronutrients: Micronutrients(),
            category: "Cheese", source: .usda, dataType: .branded, tags: [])
        for unit in [RecipeUnit.slice, .each, .piece] {
            #expect(RecipeAssumedAmount.reading(quantity: 2, unit: unit, line: "", food: single) == .servings(2))
        }
        let block = FoodItem(
            name: "Cheddar Block", servingSize: 28, servingUnit: "g",
            macros: Macros(protein: 7, carbs: 1, fat: 9), micronutrients: Micronutrients(),
            category: "Cheese", source: .usda, dataType: .branded, tags: [])
        #expect(RecipeAssumedAmount.reading(quantity: 2, unit: .slice, line: "", food: block) == nil)
    }

    // MARK: - Wording

    @Test func aVarietyAndAFoodLeftToTheCookNameThePlainFood() {
        #expect(RecipeFoodWording.plainQuery(for: "Mild-Medium Cheddar") == "cheddar cheese")
        #expect(RecipeFoodWording.plainQuery(for: "smoked paprika") == "paprika")
        #expect(RecipeFoodWording.plainQuery(for: "cheddar crackers") == nil)
        #expect(RecipeFoodWording.plainQuery(for: "smoked salmon") == nil)
        #expect(RecipeFoodWording.openChoice("your pasta of choice") == "pasta")
        #expect(RecipeFoodWording.openChoice("pasta of your choice") == "pasta")
        #expect(RecipeFoodWording.openChoice("any kind of milk") == "milk")
        #expect(RecipeFoodWording.openChoice("pasta que prefieras") == "pasta")
        #expect(RecipeFoodWording.openChoice("penne") == nil)
        #expect(RecipeFoodWording.openChoice("anya potatoes") == nil)
    }

    @Test func aRangeIsItsLowEndAndOnlyARangeIs() {
        let ranges = [
            "3-4 cups milk": "3 cups milk", "~ 3–4 cups milk": "3 cups milk", "3 to 4 cups milk": "3 cups milk",
            "2 or 3 carrots": "2 carrots", "1 1/2-2 cups stock": "1 1/2 cups stock", "1/2 - 1 tsp salt": "1/2 tsp salt",
            "1/2-1 tsp chili flakes": "1/2 tsp chili flakes", "1 - 2 cups pasta water": "1 cups pasta water",
            "12-15 fresh sage leaves": "12 fresh sage leaves", "200-250g flour": "200 g flour", "3 a 4 tazas de leche": "3 tazas de leche"
        ]
        #expect(RecipeWebImporter.parseIngredientLine("½-1 tsp chili flakes")?.quantity == 0.5)
        for (line, low) in ranges { #expect(RecipeAmountRange.lowEnd(of: line) == low, "\(line)") }
        for line in ["3 cups milk", "1-inch piece ginger", "1 - 15 oz can beans", "1 14.5-oz can tomatoes", "4-3 cups", "7-up", "1/2 cup"] {
            #expect(RecipeAmountRange.lowEnd(of: line) == nil, "\(line)")
        }
    }

    // MARK: - Measures by eye

    @Test func aMeasureByEyeNamesItsFood() throws {
        let readings: [(line: String, count: Double, measure: SubjectiveMeasure, food: String)] = [
            ("a drizzle of oil", 1, .drizzle, "oil"), ("drizzle of olive oil", 1, .drizzle, "olive oil"),
            ("A splash of broth", 1, .splash, "broth"), ("2 pinches of salt", 2, .pinch, "salt"),
            ("1 dash Worcestershire sauce", 1, .dash, "Worcestershire sauce"), ("a knob of butter", 1, .knob, "butter"),
            ("squeeze of lime", 1, .squeeze, "lime"),
            ("a generous glug of olive oil", 1, .glug, "olive oil"), ("a few sprigs of thyme", 3, .sprig, "thyme"),
            ("handful spinach", 1, .handful, "spinach"), ("1/2 bunch parsley", 0.5, .bunch, "parsley"),
            ("una pizca de sal", 1, .pinch, "sal"), ("un chorrito de aceite de oliva", 1, .drizzle, "aceite de oliva"),
            ("un buen puñado de espinacas", 1, .handful, "espinacas")
        ]
        for expected in readings {
            let reading = try #require(SubjectiveMeasure.reading(of: expected.line), "\(expected.line)")
            #expect(reading.count == expected.count && reading.measure == expected.measure && reading.food == expected.food,
                    "\(expected.line): \(reading)")
        }
        for line in ["Drizzle olive oil over the top", "Drizzle the oil over the rice", "Pat the chicken dry", "dash", "a pinch",
                     "olive oil", "2 cups broth", "a patty", "Splash the pan with wine"] {
            #expect(SubjectiveMeasure.reading(of: line) == nil, "\(line)")
        }
    }

    @Test func aMeasureByEyeBindsItsFoodWithAMarkedEstimate() throws {
        let catalog = try Self.catalog()
        let lines: [(line: String, says: String, grams: ClosedRange<Double>)] = [
            ("a drizzle of olive oil", "oil", 4...5), ("a glug of olive oil", "oil", 13...14), ("a knob of butter", "butter", 14...15),
            ("a pat of butter", "butter", 5...5), ("a dollop of sour cream", "cream", 10...16), ("2 pinches of salt", "salt", 0.5...1),
            ("a handful of spinach", "spinach", 20...35), ("a drizzle of oil", "canola", 4...5),
            ("squeeze of lime", "juice", 4...6)
        ]
        for expected in lines {
            let (row, food) = try Self.bound(expected.line, catalog)
            #expect(food?.name.lowercased().contains(expected.says) == true, "\(expected.line) binds \(food?.name ?? "nothing")")
            #expect(row.match == .check && row.isEstimatedAmount, "\(expected.line) is an estimate to check")
            #expect(row.original == expected.line, "the row keeps the recipe's words")
            let grams = Self.grams(row, food)
            #expect(grams.map(expected.grams.contains) == true, "\(expected.line) weighs \(grams ?? -1) g (\(row.input.quantity) \(row.input.unit)) on \(food?.name ?? "nothing")")
        }
    }

    @Test func anAmountlessLineKeepsNoAmountAndAnInstructionIsAStep() throws {
        let catalog = try Self.catalog()
        for (line, name) in [("some olive oil", "olive oil"), ("un poco de mantequilla", "mantequilla"),
                             ("a handful of walnuts", "walnuts"), ("oil for frying", "oil"), ("sherry vinegar, to taste", "sherry vinegar")] {
            let (row, food) = try Self.bound(line, catalog)
            #expect(food == nil && row.match == .noMatch && row.input.name == name, "\(line): \(row.input.name)")
            #expect(row.input.quantity == 1 && row.input.unit == "serving" && !row.isEstimatedAmount)
        }
        let (chives, none) = try Self.bound("chives to garnish", catalog)
        #expect(none == nil && chives.match == .confident && chives.input.name == "chives", "a herb with no amount counts nothing and needs no look")
        let draft = try #require(PastedRecipeReader.readLineByLine(
            "Bowl\nIngredients:\n1 cup rice\n~\nDrizzle the oil over the rice\ndrizzle of sesame oil\nroast beef"))
        #expect(draft.steps == ["Drizzle the oil over the rice"])
        #expect(draft.ingredients.map(\.original) == ["1 cup rice", "drizzle of sesame oil", "roast beef"])
    }

    /// The line parser keeps a measure by eye apart from a unit, rather than binding "2 pinches of
    /// salt" to a cookie (1,012 kcal on 2026-12-02).
    @Test func theLineParserReadsAMeasureByEyeAsNoUnit() throws {
        let line = try #require(RecipeWebImporter.parseIngredientLine("2 pinches of salt"))
        #expect(line.quantity == 2 && line.name == "salt" && line.unitReading == .byEye(.pinch))
        let salt = FoodItem(name: "Salt, table", servingSize: 100, servingUnit: "g", macros: .zero, micronutrients: Micronutrients(),
                            category: "Spices and Herbs", source: .usda, tags: [])
        #expect(line.candidateUnits(on: salt).isEmpty)
    }

    // MARK: - Every import path

    /// A quota store with nothing recorded, for a gate whose AI is off anyway.
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    @MainActor private static func offGate() -> FernletAIGate {
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(
            AIDeviceCapability(onDeviceFoundationModels: false)))
        return FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off)
    }

    /// The lines each path below carries, and the food and grams each must reach.
    private static let pathLines: [(line: String, name: String, grams: Double)] = [
        ("2 tbsp smoked paprika", "Spices, paprika", 13.6), ("1 cup gruyere", "Cheese, gruyere", 108),
        ("2 slices american cheese", "Cheese, American", 42), ("2 pounds your pasta of choice", "Pasta, dry, enriched", 907),
        ("3-4 cups whole milk", "Milk, whole, 3.25% milkfat, with added vitamin D", 732),
        ("a drizzle of olive oil", "Oil, olive, salad or cooking", 4.5)
    ]

    private static func expectAllBound(_ lines: [PastedIngredientLine], from path: String, _ catalog: FoodCatalog) {
        #expect(lines.count == pathLines.count, "\(path) reads every line: \(lines.map(\.original))")
        for (line, expected) in zip(lines, pathLines) {
            let row = PastedRecipeReader.bind(line, catalog: catalog)
            let food = row.input.selectedFoodItemId.flatMap { catalog.items(ids: [$0]).first }
            #expect(food?.name == expected.name, "\(path): \(line.original) binds \(food?.name ?? "nothing")")
            let weighed = grams(row, food) ?? -1
            #expect(abs(weighed - expected.grams) <= expected.grams * 0.03, "\(path): \(line.original) weighs \(weighed) g")
        }
    }

    /// Pasted text, an Instagram or TikTok caption, and a photo's or screenshot's words all reach the
    /// line-by-line reader; here as a bulleted caption.
    @Test func aCaptionOrPhotoTextReadsThemAll() throws {
        let caption = "Dinner\nIngredients:\n" + Self.pathLines.map { "- \($0.line)" }.joined(separator: "\n")
        let draft = try #require(PastedRecipeReader.readLineByLine(caption))
        Self.expectAllBound(draft.ingredients, from: "caption", try Self.catalog())
    }

    /// A web page and a Safari share carry the page's own ingredient list.
    @Test func aPagesIngredientListReadsThemAll() throws {
        Self.expectAllBound(Self.pathLines.map { SharedRecipePageReader.ingredientLine($0.line) }, from: "page", try Self.catalog())
    }

    /// The on-device model answers words: a text, an amount, a unit and a food.
    @Test func theModelsWordsReadThemAll() throws {
        let parts: [(String, String, String)] = [
            ("2", "tbsp", "smoked paprika"), ("1", "cup", "gruyere"), ("2", "slices", "american cheese"),
            ("2", "pounds", "your pasta of choice"), ("3-4", "cups", "whole milk"), ("", "", "olive oil")
        ]
        let lines = zip(Self.pathLines, parts).compactMap { expected, part in
            PastedRecipeReader.modelLine(
                .init(text: expected.line, amount: part.0, unit: part.1, food: part.2), languages: .englishOnly)
        }
        Self.expectAllBound(lines, from: "model", try Self.catalog())
    }

    /// A caption or post with part headings, and several pictures, go through the parts reader.
    @Test @MainActor func aRecipeInPartsReadsThemAll() async throws {
        let reading = await RecipePartsReader.read(
            blocks: [
                RecipeTextBlock(lines: Self.pathLines.map(\.line) + ["Stir everything together and bake until golden."],
                                pictureIndex: 0, heading: "Mac and cheese"),
                RecipeTextBlock(lines: ["1 cup breadcrumbs", "Toast the crumbs in a dry pan."], pictureIndex: 0, heading: "Crumbs")
            ], aiEnabled: false, gate: Self.offGate(), languages: .englishOnly)
        let part = try #require(reading.parts.first)
        Self.expectAllBound(part.lines.map(\.line), from: "parts", try Self.catalog())
    }

    /// The plain web-link import only estimates totals; it reads what the reviewed paths read and counts
    /// the same food and grams for the owner's matches (owner, 2026-12-03).
    @Test func theWebLinkEstimateCountsWhatTheReviewWould() throws {
        let catalog = try Self.catalog()
        let more = ["1 cup gouda", "2 cups mild-medium cheddar", "2 american cheese slices", "1 cup diced swiss", "3 swiss slices",
                    "12 oz pasta", "2 pinches of sugar", "a handful of spinach"]
        for line in Self.pathLines.map(\.line) + more {
            let estimate = try #require(RecipeWebImporter.ingredientEstimate([line], servings: 1, catalog: catalog), "\(line) is counted")
            let (row, food) = try Self.bound(line, catalog)
            let bound = try #require(food, "\(line) binds")
            let grams = try #require(Self.grams(row, bound), "\(line) weighs")
            let macros = try #require(RecipeIngredient(foodItemId: bound.id, quantity: grams, unit: "g")
                .servingConversion(using: bound)?.scaledMacros(for: bound))
            #expect(estimate.uncountedLines == 0, "\(line)")
            #expect(abs(estimate.protein - macros.protein) <= 1 && abs(estimate.carbs - macros.carbs) <= 1
                    && abs(estimate.fat - macros.fat) <= 1, "\(line): \(estimate), the review \(macros)")
        }
        for line in ["a glug of olive oil", "a knob of butter", "a pat of butter", "un chorrito de aceite de oliva", "squeeze of lime"] {
            let estimate = RecipeWebImporter.ingredientEstimate([line], servings: 1, catalog: catalog)
            #expect(estimate?.uncountedLines == 0 && estimate?.estimatedLines == 1, "\(line) is counted as an estimate")
        }
    }

    /// A measure by eye with no agreed amount is left out and says so; a seasoning never does, and a line
    /// with no amount joins neither side.
    @Test func theWebLinkEstimateLeavesOutOnlyWhatMatters() throws {
        let catalog = try Self.catalog()
        func uncounted(_ line: String) -> Int? {
            RecipeWebImporter.ingredientEstimate([line, "100 g butter"], servings: 1, catalog: catalog)?.uncountedLines
        }
        #expect(uncounted("a handful of walnuts") == 1)
        #expect(uncounted("3 bay leaves") == 0)
        #expect(uncounted("salt to taste") == 0)
        #expect(uncounted("Drizzle the oil over the rice") == 0, "a step")
    }
}
