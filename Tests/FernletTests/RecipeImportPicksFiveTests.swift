// RecipeImportPicksFiveTests.swift
// FernletTests
//
// The owner's nine picks of 2026-12-13: the oil a fry leaves behind, the fat a food is fried in, a head of pak choi, a cup of
// mint leaves, strained yogurt, Fage by its fat, a wineglass, a can of gandules, a glass of milk. Made-up lines against the
// shipped catalog; no model.

import Foundation
import Testing
import AIContext
@testable import AIProviders
@testable import FernletDomainModel
@testable import FoodCatalog

/// The owner's nine picks of 2026-12-13, as the recipe import reads them.
struct RecipeImportPicksFiveTests {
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

    /// Every line binds a row whose name says `says`.
    private static func expect(_ lines: [(line: String, says: String)], in catalog: FoodCatalog, sourceLocation: SourceLocation = #_sourceLocation) {
        for (line, says) in lines {
            let name = bound(line, in: catalog).food?.name ?? "nothing"
            #expect(name.localizedCaseInsensitiveContains(says), "\(line) binds \(name)", sourceLocation: sourceLocation)
        }
    }

    /// Every line weighs `grams`, within 3 %.
    private static func expectGrams(_ lines: [(line: String, grams: Double)], in catalog: FoodCatalog, sourceLocation: SourceLocation = #_sourceLocation) {
        for (line, grams) in lines {
            let weighed = bound(line, in: catalog).grams
            #expect(weighed.map { abs($0 - grams) <= grams * 0.03 } == true, "\(line) weighs \(weighed ?? -1) g, not \(grams)", sourceLocation: sourceLocation)
        }
    }

    @Test func oilThatIsPouredOffCountsTheShareThatIsEaten() throws {
        let catalog = try Self.catalog()
        Self.expectGrams([("300 ml olive oil (you pour most of it off)", 41), ("300 ml olive oil (you won't eat all of it)", 41),
                          ("2 cups vegetable oil, for deep frying", 67), ("1 litre vegetable oil for frying", 142)], in: catalog)
        #expect(Self.bound("300 ml olive oil (you pour most of it off)", in: catalog).row.match == .check)
        #expect(Self.bound("300 ml olive oil (you pour most of it off)", in: catalog).row.isEstimatedAmount)
        // What stays in the food is all counted.
        Self.expectGrams([("3 tbsp olive oil, for frying", 40.5), ("300 ml olive oil", 274), ("1/2 cup butter", 113.5)], in: catalog)
    }

    @Test func theFatAFoodIsFriedInIsAFoodOfItsOwn() throws {
        let read = { (line: String) -> [String] in
            let draft = PastedRecipeReader.readLineByLine("Ingredients:\n500 g beans\n" + line + "\n1 tsp salt", languages: .englishOnly)
            return (draft?.ingredients ?? []).map { "\($0.quantity.map { RecipeLineAmounts.text(of: $0) } ?? "-") \($0.unit ?? "") \($0.food)" }.filter { !$0.contains("beans") && !$0.contains("salt") }
        }
        #expect(read("1 onion, fried in 3 tbsp butter") == ["1 serving onion", "3 tbsp butter"])
        #expect(read("2 onions, fried in butter") == ["2 serving onions", "-  butter"])
        #expect(read("2 eggs, fried in a little olive oil") == ["2 serving eggs", "-  olive oil"])
        #expect(read("2 onions, fried in batches").count == 1)
        #expect(read("1 can tuna in olive oil").count == 1)
    }

    @Test func approvedWeightsWeigh() throws {
        let catalog = try Self.catalog()
        Self.expectGrams([("2 heads pak choi", 400), ("1 head bok choy", 840), ("2 heads baby pak choi", 200), ("2 pak choi", 200),
                          ("1 cup mint leaves", 25), ("1/2 cup fresh mint", 12.5), ("1 cup chopped mint", 91.2), ("2 tbsp mint", 11.4), ("1 bunch mint", 21),
                          ("1 glass milk", 244), ("2 glasses whole milk", 488), ("1 wineglass white wine", 147), ("2 wine glasses red wine", 294),
                          ("1 can gandules", 257), ("2 cans gandules verdes", 514)], in: catalog)
    }

    @Test func aWineglassIsAGlassOfWineAndSure() throws {
        let catalog = try Self.catalog()
        for line in ["1 wineglass white wine", "1 wine glass red wine"] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.row.match == .confident, "\(line)")
            #expect(bound.food?.name.contains("wine, table") ?? false, "\(line) binds \(bound.food?.name ?? "nothing")")
        }
    }

    @Test func strainedYogurtFageAndGandulesReachTheirFood() throws {
        let catalog = try Self.catalog()
        Self.expect([("250 g strained yogurt", "Greek, whole milk"), ("1 cup strained yoghurt", "Greek, whole milk"), ("200 g Fage 0% yogurt", "Greek, nonfat"),
                     ("200 g Fage 2% yogurt", "Greek, low fat"), ("1 cup Fage Total 5%", "Greek, whole milk"), ("200 g Fage 0%", "Greek, nonfat"),
                     ("1 can gandules", "immature seeds, cooked"), ("1 (15 oz) can gandules, drained", "immature seeds, cooked")], in: catalog)
        // Yogurt that is strained no more than any other stays plain.
        Self.expect([("250 g yogurt", "Yogurt, plain"), ("1 cup nonfat Greek yogurt (Fage works best)", "Greek, nonfat")], in: catalog)
    }
}
