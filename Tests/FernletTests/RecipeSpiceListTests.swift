// RecipeSpiceListTests.swift
// FernletTests
//
// The owner's Spice picks (approved 2026-12-03): every word's answer by the teaspoon or by the piece, the amount guard that
// holds for every list, and the one rule an import, the editor and a saved recipe share. Made-up lines, read and bound as the
// import does it, against the shipped catalog. No model.

import Foundation
import Testing
@testable import AIProviders
@testable import FernletDomainModel
@testable import FoodCatalog

/// The spice list and its amount guard, against the shipped catalog.
struct RecipeSpiceListTests {
    typealias Bound = (row: PastedIngredientRow, food: FoodItem?)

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
        return (row, row.input.selectedFoodItemId.flatMap { catalog.item(id: $0) })
    }

    /// Whether a line counts nothing: no food, sure, and no gap in the totals.
    private static func isNothing(_ line: String, in catalog: FoodCatalog) -> Bool {
        let row = bound(line, in: catalog).row
        return row.input.selectedFoodItemId == nil && row.match == .confident && RecipeNutritionGaps.rowsWithoutNutrition([row.input]) == 0
    }

    // MARK: - The lists

    /// FROZEN: the list is pinned whole by a digest because it is long. A word that changes is the owner's call.
    @Test func theListsArePinned() {
        let digest = RecipeCountsNothing.spices.joined(separator: "\n").utf8.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        #expect(RecipeCountsNothing.spices.count == 1463 && digest == 8958898638138349317)
        #expect(RecipeCountsNothing.spices.allSatisfy { $0 == $0.lowercased() && $0.allSatisfy(\.isASCII) && !$0.isEmpty }, "matched, folded")
        #expect(Set(RecipeCountsNothing.spices).count == RecipeCountsNothing.spices.count, "no word twice")
        #expect(RecipeCountsNothing.pieceUnits.sorted() == [
            "berry", "blade", "bud", "dash", "drop", "floret", "flower", "heart", "leaf", "petal", "pinch", "pod", "rib", "seed", "spear", "sprig", "stalk", "stick"
        ])
        #expect(RecipeCountsNothing.sheetUnits.sorted() == ["inch", "knob", "root", "sheet", "slice", "strip"])
        #expect(RecipeCountsNothing.pieceNames.sorted() == ["anise", "clove", "husk", "juniper", "peppercorn", "thread"])
        #expect(RecipeCountsNothing.spanishPieces.sorted() == ["flor", "flores", "hebra", "hebras", "hoja", "hojas", "ramita", "ramitas"])
        #expect(RecipeCountsNothing.packNames.sorted() == [
            "bag", "bottle", "box", "bunch", "bundle", "can", "carton", "container", "cube", "envelope", "jar", "pack", "package", "packet", "sachet", "tin", "tub"
        ])
        #expect(RecipeCountsNothing.spoonUnits.sorted() == ["drizzle", "splash", "sprinkle", "squeeze"])
        #expect(RecipeApprovedFoods.spiceList.flatMap { $0.words.components(separatedBy: ", ") }.count == 1241)
    }

    /// No word of a food an earlier list names a row or a weight of.
    @Test func noWordIsAFoodOfTheEarlierLists() {
        let foods = Set((RecipeApprovedFoods.vegetables + RecipeApprovedFoods.herbsAndSpices + RecipeApprovedFoods.meatFishAndEggs + RecipeApprovedFoods.dairy
            + RecipeApprovedFoods.grainsAndBaking + RecipeApprovedFoods.oilsSaucesAndCans + RecipeApprovedFoods.fruitDrinksAndFitness + RecipeApprovedFoods.secondList)
            .filter { $0.rowID != nil }.flatMap { $0.words.components(separatedBy: ", ") } + RecipeAgreedSize.table.flatMap { $0.foods.components(separatedBy: ", ") })
        #expect(foods.isDisjoint(with: RecipeCountsNothing.spices))
        for left in ["matcha", "matcha powder", "xanthan gum", "vanilla bean"] {
            #expect(!RecipeCountsNothing.isNothing(named: left), "\(left) is a food the first lists weigh")
        }
    }

    @Test func everySpiceWithNoRowCountsNothingByTheTeaspoon() throws {
        let catalog = try Self.catalog()
        for word in RecipeCountsNothing.spices {
            #expect(RecipeCountsNothing.isNothing(named: word, amount: .volume(5)), "\(word)")
        }
        for word in RecipeCountsNothing.spices where !Self.unread.contains(word) {
            #expect(Self.isNothing("1 tsp \(word)", in: catalog) || Self.isNothing("1 \(word)", in: catalog), "\(word)")
        }
    }

    @Test func everyOtherWordBindsItsRow() throws {
        let catalog = try Self.catalog()
        for pick in RecipeApprovedFoods.spiceList {
            for word in pick.words.components(separatedBy: ", ") where !Self.unread.contains(word) {
                let line = pick.use == .notBySpoon ? "2 \(word)" : "1 tsp \(word)"
                let food = Self.bound(line, in: catalog).food
                #expect(food?.id == pick.rowID, "\(line) binds \(food?.name ?? "nothing")")
            }
        }
    }

    /// Words the line reader takes apart before they are looked up (listed in the round's report).
    private static let unread: Set<String> = ["chinese 13 spice"]

    // MARK: - The amount guard

    /// The owner's rule: two tablespoons, 15 g or a few pieces count nothing; more, or what it is sold in, does not.
    @Test func soLittleOfItCountsNothing() throws {
        let catalog = try Self.catalog()
        for line in ["2 tbsp garam masala", "6 tsp ajwain", "15 g amchur", "0.5 oz asafoetida", "10 curry leaves", "12 makrut lime leaves", "1 sprig of culantro",
                     "1 pinch of hing", "2 dashes angostura bitters", "4 kombu sheets", "nigella seeds to taste", "1 tbsp gochugaru", "30 ml rose water",
                     "2 star anise", "1 tsp herb and garlic seasoning", "1 tbsp Dan-O's seasoning"] {
            #expect(Self.isNothing(line, in: catalog), "\(line)")
        }
        for line in ["3 tbsp garam masala", "50 g amchur", "16 g amchur", "1 cup curry leaves", "1 packet biryani masala", "1 sachet tikka masala powder",
                     "1 jar peri peri seasoning", "1 bunch culantro", "13 curry leaves", "5 kombu sheets", "1 packet taco spice", "1/4 cup cajun seasoning",
                     "1 bag banana leaves", "100 g gochugaru"] {
            let row = Self.bound(line, in: catalog).row
            #expect(row.match != .confident, "\(line) is sure: \(row.input.name)")
            #expect(!Self.isNothing(line, in: catalog), "\(line)")
        }
        #expect(Self.bound("1 packet taco seasoning", in: catalog).food?.name.contains("taco") == true)
        for line in ["1 cup curry leaves", "1 bag banana leaves", "1 cup dried celery", "1 bunch culantro"] {
            #expect(Self.bound(line, in: catalog).food == nil, "\(line): nothing is the food")
        }
    }

    @Test func aSweetenerCountsNothingAtAnyAmount() throws {
        let catalog = try Self.catalog()
        for line in ["1 cup erythritol", "200 g allulose", "3 packets stevia", "1/2 cup swerve", "1/4 cup lakanto monkfruit sweetener", "1 bag monk fruit"] {
            #expect(Self.isNothing(line, in: catalog), "\(line)")
        }
    }

    /// Exact words: no ending is added, and no word is cut to one.
    @Test func onlyTheWordsOfTheListCountNothing() {
        for name in ["perilla", "perilla powder", "bitter", "bitters", "dan o", "kewra syrup", "wasabi", "sage butter", "rub beef", "matcha latte", "rose water syrup",
                     "steak + spice rub", "horseradish", "spice cake", "curry", "banana", "cherry"] {
            #expect(!RecipeCountsNothing.isNothing(named: name), "\(name)")
        }
        #expect(RecipeFoodWording.seasoning(named: "celery", in: "1 tsp dried celery leaf") == "dried celery leaf")
        #expect(RecipeFoodWording.seasoning(named: "celery", in: "2 stalks celery") == nil)
        for name in ["Angostura Bitters", "Grains of Paradise", "makrut lime leaves", "Za\u{2019}atar spice mix", "Garlic & herb seasoning", "ajwain and hing"] {
            #expect(RecipeCountsNothing.isNothing(named: name), "\(name)")
        }
    }

    // MARK: - A saved recipe

    /// The totals' warning reads the same rule, with the line's own amount.
    @Test func aSavedRecipeAgrees() throws {
        func gaps(_ name: String, _ quantity: Double, _ unit: String) -> Int {
            RecipeNutritionGaps.rowsWithoutNutrition([ManualRecipeIngredientInput(name: name, quantity: quantity, unit: unit)])
        }
        #expect(gaps("garam masala", 2, "tbsp") == 0 && gaps("garam masala", 1, "cup") == 1 && gaps("garam masala", 1, "packet") == 1)
        #expect(gaps("ajwain", 15, "g") == 0 && gaps("ajwain", 50, "g") == 1 && gaps("curry leaf", 10, "leaf") == 0)
        #expect(gaps("erythritol", 2, "cup") == 0 && gaps("salt", 1, "cup") == 0, "a sweetener, and salt, at any amount")
        let food = FoodItem(name: "garam masala", servingSize: 1, servingUnit: "cup", macros: .zero, micronutrients: Micronutrients(),
                            category: "custom ingredient", source: .manual, tags: [])
        func saved(_ quantity: Double, _ unit: String) -> Int {
            let line = RecipeIngredient(foodItemId: food.id, quantity: quantity, unit: unit)
            let recipe = RecipeDefinition(name: "Curry", servings: 2, ingredients: [line], source: "manual",
                                          createdAt: Date(timeIntervalSince1970: 10), updatedAt: Date(timeIntervalSince1970: 10))
            return RecipeNutritionGaps.linesWithoutNutrition(in: recipe, foodItems: [food])
        }
        #expect(saved(1, "tbsp") == 0 && saved(1, "cup") == 1)
    }

    // MARK: - Kinds of a spice, and what a spoon means

    @Test func kindsOfASpiceMatchWithNoCheck() throws {
        let catalog = try Self.catalog()
        for (line, name) in [("1 tsp smoked paprika", "Spices, paprika"), ("1 tsp hot paprika", "Spices, paprika"), ("1 tsp dried oregano", "Spices, oregano, dried"),
                             ("1 tsp thyme", "Spices, thyme, dried"), ("1 tsp ground ginger", "Spices, ginger, ground"), ("1 tbsp ancho chilli", "Spices, chili powder")] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.food?.name == name && bound.row.match == .confident, "\(line): \(bound.food?.name ?? "nothing")")
        }
        for line in ["4 sprigs thyme", "1 cup basil", "2 tbsp chopped fresh rosemary", "1/4 cup chopped thyme"] {
            #expect(Self.bound(line, in: catalog).food?.name.contains("dried") != true, "\(line)")
        }
    }
}
