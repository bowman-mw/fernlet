// RecipeApprovedFoodsTests.swift
// FernletTests
//
// The owner's recipe words and weights (approved 2026-12-03): every row is in the shipped catalog, a line's
// words bind it before anything is searched, the state and the size a line says still win, and a seasoning
// blend or a sweetener counts nothing. Made-up lines, handed over already read. No model.

import Foundation
import Testing
@testable import AIProviders
@testable import FernletDomainModel
@testable import FoodCatalog

/// The owner-approved words and weights, against the shipped catalog.
struct RecipeApprovedFoodsTests {
    typealias Reading = ParsedIngredientLine.UnitReading
    typealias Bound = (row: PastedIngredientRow, food: FoodItem?, grams: Double?)

    private static func catalog() throws -> FoodCatalog {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        return catalog
    }

    private static func bound(
        _ quantity: Double, _ unit: String, _ food: String, _ reading: Reading = .stated, states: Set<RecipeFoodState> = [],
        alternate: RecipeLineMeasure? = nil, line: String? = nil, in catalog: FoodCatalog
    ) -> Bound {
        var parsed = ParsedIngredientLine(quantity: quantity, unit: unit, name: food, unitReading: reading)
        parsed.states = states
        parsed.alternate = alternate
        let written = PastedIngredientLine(original: line ?? "\(quantity) \(unit) \(food)", quantity: quantity, unit: unit, food: food)
        let row = PastedRecipeReader.bind(written, readAs: parsed, catalog: catalog)
        let item = row.input.selectedFoodItemId.flatMap { catalog.item(id: $0) }
        return (row, item, item.flatMap { row.input.recipeLine(for: $0).servingConversion(using: $0)?.grams })
    }

    private static func weighs(_ bound: Bound, _ grams: Double) -> Bool {
        bound.grams.map { abs($0 - grams) <= grams * 0.02 } == true
    }

    // MARK: - The tables

    @Test func everyRowIsInTheShippedCatalog() throws {
        let catalog = try Self.catalog()
        // 3,035 with the fourth list (Ingredient picks page 4). Before it, since 2026-12-04: "brioche bun" left the hamburger bun's words, a brioche being a dough of its own.
        #expect(RecipeApprovedFoods.all.flatMap { $0.words.components(separatedBy: ", ") }.count == 3070)
        let onDemand: Set<String> = ["farofa", "mct oil", "kodiak cakes mix", "ultra filtered milk", "ultra filtered skim milk", "lumpia wrapper"]
        for pick in RecipeApprovedFoods.all {
            // The crispy garlic and these of the fourth list are the on-demand file's.
            let first = String(pick.words.prefix { $0 != "," })
            guard let id = pick.rowID, RecipeApprovedFoods.onlyRow(of: first) == nil, !onDemand.contains(first) else { continue }
            #expect(catalog.item(id: id) != nil, "\(pick.words): no row \(pick.fdc ?? 0)")
        }
    }

    @Test func everyWordIsLookedUpInEitherNumber() {
        #expect(Set(RecipeFoodWording.entries.map { "\($0.words)|\($0.use)" }).count == RecipeFoodWording.entries.count, "no word is picked twice for one use")
        for entry in RecipeFoodWording.entries {
            #expect(RecipeFoodWording.entries(for: entry.words).contains(entry), "\(entry.words)")
            #expect(RecipeFoodWording.entries(for: entry.words.uppercased()).contains(entry), "\(entry.words)")
            let always = RecipeFoodWording.entries(for: entry.words).filter { $0.use == .always }.map(\.target)
            #expect(always.allSatisfy { $0 == always.first }, "\(entry.words) means one row")
        }
        #expect(RecipeFoodWording.entry(for: "courgettes") == RecipeFoodWording.entry(for: "courgette"))
        #expect(RecipeFoodWording.entry(for: "red chillies") == RecipeFoodWording.entry(for: "red chilli"))
        #expect(RecipeFoodWording.entry(for: "Bay leaves") == RecipeFoodWording.entry(for: "bay leaf"))
        #expect(RecipeFoodWording.entry(for: "chocolate milk") == nil, "the words are in their order")
        for left in ["gochujang", "mirin", "everything bagel seasoning", "low carb tortilla"] {
            #expect(RecipeFoodWording.entry(for: left) == nil && !RecipeFoodWording.countsNothing(left), "\(left) is left out on purpose")
        }
    }

    /// A word the recipe defaults already answer keeps its food.
    @Test func noPickIsAnotherFoodThanADefault() throws {
        let catalog = try Self.catalog()
        for entry in RecipeFoodWording.entries {
            guard case .row(let id) = entry.target,
                  let own = FoodPlainness.recipeDefaultID(for: entry.words.split(separator: " ").map(String.init)), own != id else { continue }
            let pair = (catalog.item(id: own)?.name ?? "", catalog.item(id: id)?.name ?? "")
            Issue.record("\(entry.words): the default is \(pair.0), the pick \(pair.1)")
        }
    }

    // MARK: - Words

    @Test func theWordsBindTheirRow() throws {
        let catalog = try Self.catalog()
        let foods: [(food: String, name: String)] = [
            ("courgettes", "Squash, summer, zucchini, includes skin, raw"), ("aubergine", "Eggplant, raw"), ("rocket", "Arugula, raw"),
            ("plain flour", "Wheat flour, white, all-purpose, enriched, bleached"), ("caster sugar", "Sugars, granulated"),
            ("double cream", "Cream, fluid, heavy whipping"), ("chickpeas", "Chickpeas (garbanzo beans, bengal gram), mature seeds, canned"),
            ("rice", "Rice, white, long-grain, regular, raw, enriched"), ("ground beef", "Beef, ground, 80% lean meat / 20% fat, raw"),
            ("salmon", "Fish, salmon, Atlantic, farmed, raw"), ("greek yogurt", "Yogurt, Greek, whole milk, plain"),
            ("spaghetti", "Pasta, dry, enriched"), ("shredded coconut", "Nuts, coconut meat, dried (desiccated), sweetened"),
            ("prawns", "Crustaceans, shrimp"), ("half and half", "Cream, fluid, half and half"), ("parm", "Cheese, parmesan, grated")
        ]
        for expected in foods {
            let bound = Self.bound(100, "g", expected.food, in: catalog)
            #expect(bound.food?.name.hasPrefix(expected.name) == true, "\(expected.food) binds \(bound.food?.name ?? "nothing")")
            #expect(bound.row.match == (expected.food == "double cream" ? .check : .confident), "\(expected.food)")
        }
        let shortened = Self.bound(100, "g", "baby courgette", in: catalog)
        #expect(shortened.food?.name.contains("zucchini") == true && shortened.row.match == .check)
        let whole = Self.bound(2, "cup", "chicken", line: "2 cups shredded chicken", in: catalog)
        #expect(whole.food?.name.contains("roasted") == true, "the line's own words are looked up first")
    }

    @Test func theStateTheLineSaysWins() throws {
        let catalog = try Self.catalog()
        let foods: [(food: String, state: RecipeFoodState, says: String)] = [
            ("rice", .cooked, "cooked"), ("quinoa", .cooked, "Quinoa, cooked"), ("black beans", .dry, "Beans, black, mature seeds, raw"),
            ("berries", .frozen, "Berries, frozen"), ("tomatoes", .canned, "Tomatoes, canned"), ("chicken", .cooked, "cooked"),
            ("salmon", .canned, "canned")
        ]
        for expected in foods {
            let line = "100 g \(expected.state.rawValue) \(expected.food)"
            let found = Self.bound(100, "g", expected.food, states: [expected.state], line: line, in: catalog).food?.name
            #expect(found?.contains(expected.says) == true, "\(line) binds \(found ?? "nothing")")
        }
        let lean = Self.bound(1, "lb", "ground beef", line: "1 lb ground beef (93/7)", in: catalog)
        #expect(lean.food?.name.contains("93% lean") == true)
        let skin = Self.bound(4, "serving", "chicken thighs", .bareCount, line: "4 bone-in, skin-on chicken thighs", in: catalog)
        #expect(skin.food?.name.contains("skin") == true && Self.weighs(skin, 560), "\(skin.food?.name ?? "") \(skin.grams ?? -1)")
    }

    /// Words that mean one thing by the spoon and another counted.
    @Test func whatASpoonMeans() throws {
        let catalog = try Self.catalog()
        #expect(Self.bound(1, "tsp", "pepper", in: catalog).food?.name == "Spices, pepper, black")
        #expect(Self.bound(1, "serving", "pepper", .bareCount, line: "1 pepper", in: catalog).food?.category != "Spices and Herbs")
        #expect(Self.bound(1, "cup", "red pepper", in: catalog).food?.name == "Peppers, sweet, red, raw")
        #expect(Self.bound(1, "tsp", "red pepper", in: catalog).food?.name.hasPrefix("Spices") == true)
        #expect(Self.bound(1, "cup", "coriander", in: catalog).food?.name == "Coriander (cilantro) leaves, raw")
        #expect(Self.bound(1, "tsp", "coriander", in: catalog).food?.name == "Spices, coriander seed")
    }

    /// A seasoning blend or a sweetener without calories counts nothing: no brand's row, and no gap.
    @Test func whatCountsNothing() throws {
        let catalog = try Self.catalog()
        for food in ["cajun seasoning", "Old Bay", "Old Bay seasoning", "tajin", "five spice powder", "monk fruit", "stevia", "Swerve"] {
            let bound = Self.bound(1, "tbsp", food, in: catalog)
            #expect(bound.food == nil && bound.row.match == .confident, "\(food) binds \(bound.food?.name ?? "nothing") \(bound.row.match)")
            #expect(RecipeSeasonings.isSeasoning(named: food), "\(food) never leaves the totals low")
            #expect(RecipeNutritionGaps.rowsWithoutNutrition([bound.row.input]) == 0)
        }
        let line = ParsedIngredientLine(quantity: 1, unit: "tbsp", name: "cajun seasoning", unitReading: .stated)
        #expect(RecipeWebImporter.estimatedMacros(for: line, catalog: catalog) == .zero, "counted, at nothing")
        #expect(!RecipeSeasonings.isSeasoning(named: "curry") && !RecipeSeasonings.isSeasoning(named: "sugar"))
    }

    // MARK: - Weights

    @Test func anAgreedWeightIsOneToCheck() throws {
        let catalog = try Self.catalog()
        let nouns: [(quantity: Double, noun: RecipeCountNoun, food: String, states: Set<RecipeFoodState>, grams: Double)] = [
            (1, .head, "garlic", [], 36), (1, .bunch, "cilantro", [], 60), (2, .sprig, "thyme", [], 1.6), (1, .can, "chickpeas", [], 254),
            (1, .can, "tomatoes", [], 411), (2, .fillet, "salmon", [], 340), (1, .block, "cream cheese", [], 227), (1, .jar, "marinara", [], 680),
            (1, .box, "spaghetti", [], 454), (1, .scoop, "protein powder", [], 31), (1, .block, "monterey jack", [], 227)
        ]
        for expected in nouns {
            let line = "\(Int(expected.quantity)) \(expected.noun.rawValue) \(expected.food)"
            let bound = Self.bound(expected.quantity, expected.noun.rawValue, expected.food, .countNoun(expected.noun), line: line, in: catalog)
            #expect(Self.weighs(bound, expected.grams), "\(line): \(bound.food?.name ?? "nothing") \(bound.grams ?? -1)")
            #expect(bound.row.match == .check, "\(line)")
        }
        let counts: [(line: String, quantity: Double, food: String, grams: Double)] = [
            ("2 shallots", 2, "shallots", 60), ("8 baby potatoes", 8, "baby potatoes", 360), ("2 bay leaves", 2, "bay leaves", 0.4),
            ("1 whole chicken", 1, "chicken", 920), ("2 chicken breasts", 2, "chicken breasts", 544), ("3 large tortillas", 3, "tortillas", 216),
            ("10 cherry tomatoes", 10, "cherry tomatoes", 170), ("2 red chillies", 2, "red chillies", 30), ("2 cinnamon sticks", 2, "cinnamon sticks", 5.2)
        ]
        for expected in counts {
            let bound = Self.bound(expected.quantity, "serving", expected.food, .bareCount, line: expected.line, in: catalog)
            #expect(Self.weighs(bound, expected.grams), "\(expected.line): \(bound.food?.name ?? "nothing") \(bound.grams ?? -1)")
            #expect(bound.row.match == .check, "\(expected.line)")
        }
        let cup = Self.bound(2, "cup", "black beans", in: catalog)
        #expect(Self.weighs(cup, 344) && cup.row.match == .check)
        let knob = Self.bound(1, "knob", "ginger", .byEye(.knob), line: "a knob of ginger", in: catalog)
        #expect(Self.weighs(knob, 15) && knob.row.isEstimatedAmount)
        let butter = Self.bound(1, "knob", "butter", .byEye(.knob), line: "a knob of butter", in: catalog)
        #expect(Self.weighs(butter, 14.2), "a knob of butter is still a spoon")
    }

    @Test func theLinesSizeAndTheRowsOwnPortionComeFirst() throws {
        let catalog = try Self.catalog()
        let sized = Self.bound(1, "can", "chickpeas", .countNoun(.can), alternate: RecipeLineMeasure(quantity: 400, unit: "g"),
                               line: "1 can chickpeas (400 g)", in: catalog)
        #expect(Self.weighs(sized, 239.1), "a can's size counts its liquid: the owner's drained weight, in proportion")
        let cloves = Self.bound(4, "each", "garlic", .countWord, line: "4 cloves garlic", in: catalog)
        #expect(Self.weighs(cloves, 12) && cloves.row.match == .confident)
        let named = Self.bound(2, "serving", "garlic cloves", .bareCount, line: "2 garlic cloves", in: catalog)
        #expect(Self.weighs(named, 6), "a clove of garlic is not the spice")
        let stalks = Self.bound(2, "stalk", "celery", .countNoun(.stalk), line: "2 stalks celery", in: catalog)
        #expect(Self.weighs(stalks, 80) && stalks.row.match == .confident)
        #expect(RecipeAgreedSize.table.count == 465 && RecipeAgreedSize.table.allSatisfy { $0.grams > 0 && $0.grams < 1_100 })
        #expect(RecipeAgreedSize.table.filter(\.isOwners).count == 301)
    }
}
