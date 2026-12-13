// RecipeImportEighthRoundTests.swift
// FernletTests
//
// What a second independent audit of 1,200 made-up lines found (2026-12-04): matches the old app had and round 7 lost
// (prunes, baking chocolate, brioche buns, cooked whole wheat pasta), brackets and sizes said as sure, a fat-free row for a
// plain dressing, and describing words that hid the food ("sushi-grade", "Dutch-process", "day-old"). The auditors' own lines
// and made-up products, against the shipped catalog; no model.

import Foundation
import Testing
import AIContext
@testable import AIProviders
@testable import FernletDomainModel
@testable import FoodCatalog

/// The eighth round of the recipe importer's matching, against the shipped catalog.
struct RecipeImportEighthRoundTests {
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

    private static func product(_ name: String, grams: Double, _ macros: Macros, category: String) -> FoodItem {
        FoodItem(name: name, servingSize: grams, servingUnit: "g", macros: macros, micronutrients: Micronutrients(), category: category, source: .usda, dataType: .branded, tags: [])
    }

    // MARK: - What the old app had right

    @Test func prunesAreTheDriedFruit() throws {
        let catalog = try Self.catalog()
        for line in ["1 cup pitted prunes", "1 cup prunes", "1 cup raisins"] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.food.map { RecipeRowState(name: $0.name, category: $0.category).isDried || $0.category.contains("Dried") } == true, "\(line) binds \(bound.food?.name ?? "nothing")")
            #expect(bound.grams.map { $0 > 100 && $0 < 200 } == true, "\(line) weighs \(bound.grams ?? 0)")
        }
        #expect(Self.bound("1 cup prune juice", in: catalog).food?.name.localizedCaseInsensitiveContains("juice") == true)
    }

    @Test func lostMatchesComeBack() throws {
        let catalog = try Self.catalog()
        Self.expect([("4 oz semi-sweet baking chocolate", "semisweet"), ("4 oz semisweet baking chocolate", "semisweet"), ("1 bar (4 oz) German sweet chocolate", "sweet chocolate"),
                     ("1 cup toffee bits", "toffee")], in: catalog)
        Self.expectDoubt(["1 bar (4 oz) German sweet chocolate", "1 cup toffee bits"], in: catalog)
        // Smoked fish is never its raw row.
        #expect(Self.bound("1 smoked mackerel fillet", in: catalog).food.map { !$0.name.contains("raw") } ?? true)
        #expect(Self.weighs(Self.bound("4 oz semi-sweet baking chocolate", in: catalog), 113.4))
        let egusi = Self.product("Milled Egusi", grams: 30, Macros(protein: 8, carbs: 3, fat: 15), category: "Herbs & Spices")
        let pasta = Self.product("Protein Pasta", grams: 56, Macros(protein: 13, carbs: 32, fat: 1), category: "Pasta by Shape & Type")
        let biscuits = Self.product("Limoncello Sweet Biscuits, Limoncello", grams: 30, Macros(protein: 2, carbs: 20, fat: 5), category: "Cookies & Biscuits")
        let mackerel = Self.product("Smoked Wild Mackerel Fillet", grams: 57, Macros(protein: 13, carbs: 0, fat: 10), category: "Fish & Seafood")
        let small = FoodCatalog(source: InMemoryBundledFoodSource([egusi, pasta, biscuits, mackerel]))
        let fillet = Self.bound("1 smoked mackerel fillet", in: small)
        // Weighed as the same fish not smoked (USDA's fillet), as round 7 weighs a count of a smoked product.
        #expect(fillet.food?.id == mackerel.id && fillet.grams != nil && fillet.row.match == .check, "a smoked fillet weighs: \(fillet.grams ?? 0) g")
        for (line, id) in [("2 cups egusi seeds, ground", egusi.id), ("2 oz high protein pasta", pasta.id)] {
            let bound = Self.bound(line, in: small)
            #expect(bound.food?.id == id && bound.row.match == .check, "\(line) binds \(bound.food?.name ?? "nothing")")
        }
        // A name repeated after another food is that food's flavour, never the food: limoncello is no biscuit.
        #expect(Self.bound("100 g limoncello", in: small).food == nil)
        #expect(Self.bound("2 sheets cake", in: catalog).food?.name.contains("Yuba") != true, "a shape is no unknown name")
        // A shape beside a short unknown word never makes it a slip of another ("heath bits" is no heat).
        #expect(Self.bound("1 cup heath bits", in: catalog).food?.name.contains("Fish") != true)
        #expect(Self.bound("1 lb ground beef, 80/20, cooked", in: catalog).food?.name.contains("80%") == true, "the line's lean ratio stays")
    }

    @Test func briocheIsADoughOfItsOwn() throws {
        let catalog = try Self.catalog()
        for line in ["4 brioche buns", "1 brioche bun"] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.food?.name.localizedCaseInsensitiveContains("brioche") == true && bound.grams != nil, "\(line) binds \(bound.food?.name ?? "nothing")")
        }
        #expect(Self.bound("4 hamburger buns", in: catalog).food?.name.contains("hamburger") == true)
        // A bread the survey weighs stays the survey's; only a bread no reference row weighs is its label's.
        #expect(Self.bound("4 hoagie rolls", in: catalog).food?.name.hasPrefix("Roll, white, hoagie") == true)
    }

    @Test func aCookedKindKeepsItsKind() throws {
        let catalog = try Self.catalog()
        for line in ["1 cup cooked whole wheat pasta", "1 cup whole wheat pasta, cooked", "1 cup cooked whole grain pasta"] {
            let name = Self.bound(line, in: catalog).food?.name ?? ""
            #expect(name.localizedCaseInsensitiveContains("whole") && name.contains("cooked"), "\(line) binds \(name)")
        }
        #expect(Self.bound("1 cup cooked pasta", in: catalog).food?.name == "Pasta, cooked")
    }

    @Test func aKindOrSizeTheRowDoesNotSayIsToCheck() throws {
        let catalog = try Self.catalog()
        Self.expectDoubt(["2 green peppers (sivri), chopped", "1 lb rice cakes (tteok)", "1 small eggplant", "2 small eggplants"], in: catalog)
        for line in ["2 large onions", "1 large egg", "3 green peppers", "1 lb rice cakes", "1 large eggplant", "1 small butternut squash (about 600g)",
                     "2 large chicken breasts (about 1 lb)", "1 cup mayonnaise (Duke's)", "8 oz pasta (penne)"] {
            #expect(Self.bound(line, in: catalog).row.match == .confident, "\(line) is as sure as it was")
        }
    }

    @Test func aLinkOfSausageIsItsLabelsServing() throws {
        let catalog = try Self.catalog()
        let bound = Self.bound("2 links Chinese sausage (lap cheong), sliced", in: catalog)
        #expect(bound.grams.map { $0 > 40 && $0 < 240 } == true, "two links weigh \(bound.grams ?? 0) g of \(bound.food?.name ?? "nothing")")
    }

    @Test func aLineThatSaysNoFatIsTheRegularOne() throws {
        let catalog = try Self.catalog()
        for line in ["1 cup Italian dressing", "2 tablespoons Italian dressing", "1 (16 oz) can refried beans", "1 blueberry muffin", "2 tbsp french dressing"] {
            let name = Self.bound(line, in: catalog).food?.name.lowercased() ?? ""
            #expect(!name.contains("fat-free") && !name.contains("fat free") && !name.contains("reduced"), "\(line) binds \(name)")
        }
        #expect(Self.bound("1 blueberry muffin", in: catalog).food?.name.contains("mix") == false, "the regular muffin, never its mix")
        #expect(Self.bound("2 tbsp dried skim milk", in: catalog).food?.name.contains("nonfat") == true, "a line that says skim keeps it")
        let lean = Self.bound("1 cup fat free Italian dressing", in: catalog).food?.name.lowercased() ?? ""
        #expect(lean.contains("fat free") || lean.contains("fat-free"), "a line that says fat free keeps it: \(lean)")
    }

    // MARK: - New and wrong

    @Test func whatALineIsKeptInNeverMakesAnotherFood() throws {
        let catalog = try Self.catalog()
        #expect(Self.bound("1 (8 oz) tube refrigerated crescent rolls", in: catalog).food?.name.contains("Crescent") == true)
        #expect(Self.bound("2 tablespoons toasted rice powder", in: catalog).food?.name.contains("Wild rice") != true)
        #expect(Self.bound("1 cup nonfat milk powder", in: catalog).food?.name.contains("Milk, dry") == true, "a milk powder is still the dried milk")
        // The owner's cup of frozen hash browns (85 g, as their bags say; 210 g until 2026-12-04) is held as that cup.
        let hash = Self.bound("4 cups frozen shredded hash browns", in: catalog)
        #expect(hash.row.input.portion?.label == "cup" || hash.row.input.unit == "cup", "the cup stays a cup: \(hash.row.input.quantity) \(hash.row.input.unit)")
    }

    // MARK: - Describing words

    @Test func describingWordsNeverHideTheFood() throws {
        let catalog = try Self.catalog()
        Self.expect([("1/2 lb sushi-grade salmon", "salmon"), ("1/4 cup Dutch-process cocoa powder", "Cocoa"), ("3 cups cubed day-old brioche", "Brioche"),
                     ("4 veal schnitzels", "Veal"), ("300g beef stroganoff steak strips", "Beef")], in: catalog)
        Self.expectDoubt(["1/2 lb sushi-grade salmon", "4 veal schnitzels", "300g beef stroganoff steak strips"], in: catalog)
        // No row is a pork cutlet: never its ground meat.
        #expect(Self.bound("4 pork schnitzels (pounded thin)", in: catalog).food.map { !$0.name.contains("ground") } ?? true)
        for line in ["8 oz sushi grade tuna", "3 cups day old rice", "4 cups day-old rice"] {
            #expect(Self.bound(line, in: catalog).row.match == .confident, "\(line): a grade written apart is read as before")
        }
    }
}
