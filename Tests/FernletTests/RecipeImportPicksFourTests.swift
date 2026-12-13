// RecipeImportPicksFourTests.swift
// FernletTests
//
// The owner's Ingredient picks page 4 (approved 2026-12-04): other names for foods, brand names in ingredient lines,
// weights no row had, and four earlier answers revisited (vanilla bean paste, yellow split peas, vermicelli noodles, green
// and yellow curry paste), plus short slips of everyday foods. Made-up lines against the shipped catalog; no model.

import Foundation
import Testing
import AIContext
@testable import AIProviders
@testable import FernletDomainModel
@testable import FoodCatalog

/// The owner's fourth picks, as the recipe import reads them.
struct RecipeImportPicksFourTests {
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

    @Test func theFourEarlierAnswersAreToCheck() throws {
        let catalog = try Self.catalog()
        Self.expect([("1 tbsp vanilla bean paste", "Vanilla extract"), ("1 cup yellow split peas", "Peas, split, mature seeds, dry"),
                     ("150 g vermicelli noodles", "Rice noodles"), ("2 tbsp green curry paste", "Green Curry Paste"),
                     ("2 tbsp yellow curry paste", "Yellow Curry Paste"), ("2 tbsp panang curry paste", "Red Curry Paste")], in: catalog)
        for line in ["1 tbsp vanilla bean paste", "1 cup yellow split peas", "150 g vermicelli noodles", "2 tbsp green curry paste"] {
            #expect(Self.bound(line, in: catalog).row.match != .confident, "\(line) should be to check")
        }
        // The words the owner approved as sure stay sure.
        #expect(Self.bound("1 tsp pure vanilla extract", in: catalog).row.match == .confident)
        #expect(Self.bound("100 g rice vermicelli", in: catalog).row.match == .confident)
    }

    @Test func otherNamesReachTheirFood() throws {
        let catalog = try Self.catalog()
        Self.expect([("1/2 cup urad dal", "Mungo beans"), ("200 g glass noodles", "cellophane"), ("2 cups sticky rice", "glutinous"),
                     ("1 cup mochiko", "Flour, rice, glutinous"), ("2 tbsp doenjang", "Miso"), ("2 cups maida", "Wheat flour"),
                     ("2 oz pisco", "Brandy"), ("2 oz cachaca", "Rum"), ("1 cup coconut yogurt", "Yogurt, coconut milk"),
                     ("1 bunch water spinach", "Water convolvulus"), ("2 tbsp smen", "ghee"), ("3 tbsp niter kibbeh", "ghee"),
                     ("1/2 cup marshmallow creme", "marshmallow cream"), ("1 cup crushed vanilla wafers", "vanilla wafers"),
                     ("5 candlenuts", "macadamia")], in: catalog)
    }

    @Test func brandNamesInLinesReachTheirFood() throws {
        let catalog = try Self.catalog()
        Self.expect([("2 tbsp Miracle Whip", "mayonnaise type"), ("1 Snickers bar", "SNICKERS Bar"), ("2 Mars bars", "MILKY WAY"),
                     ("24 Hershey's Kisses", "milk chocolate"), ("1/2 cup Crisco", "Shortening"), ("2 tbsp Jif peanut butter", "Peanut butter"),
                     ("1 sleeve saltines", "Crackers, saltine"), ("1 cup Fage", "Greek, whole milk"), ("1 cup Chobani yogurt", "Greek, nonfat"),
                     ("1/4 cup Karo syrup", "corn, light"), ("2 tbsp dark Karo syrup", "corn, dark"), ("2 tbsp Frank's RedHot", "pepper or hot"),
                     ("2 tbsp Frank's Red Hot", "pepper or hot"), ("2 tbsp Biscoff spread", "Cookie Spread"), ("1 cup Fritos", "Fritos"),
                     ("1 cup M&M's", "M&M's Milk Chocolate"), ("1/2 cup M&Ms", "M&M's Milk Chocolate"),
                     ("1 cup Lay's chips, crushed", "Potato chips"), ("1/4 cup Hershey's syrup", "Beverages, chocolate syrup")], in: catalog)
    }

    /// A brand in a bracket is no other food: the line's own fat level stands.
    @Test func aBrandInABracketKeepsTheLinesFatLevel() throws {
        let catalog = try Self.catalog()
        Self.expect([("1 cup nonfat Greek yogurt (Fage is best)", "Greek, nonfat"), ("1 cup low fat Greek yogurt (Fage)", "Greek, low fat")], in: catalog)
    }

    @Test func approvedWeightsWeigh() throws {
        let catalog = try Self.catalog()
        Self.expectGrams([("4 cups frozen shredded hash browns", 340), ("8 chicken drumsticks", 640), ("1 can Rotel tomatoes", 283),
                          ("1 packet au jus gravy mix", 28), ("6 jumbo sea scallops", 180), ("1 jar maraschino cherries, drained", 140),
                          ("2 cups zucchini noodles", 226), ("1 tub vanilla frosting", 462), ("24 Hershey's Kisses", 110.4),
                          ("1/2 cup vital wheat gluten", 60), ("1 sleeve saltines", 115), ("1 cup M&M's", 208), ("2 pieces injera", 254),
                          ("2 injera", 254), ("1 Mars bar", 58), ("2 bagel thins", 100), ("1 can gandules", 257),
                          ("2 thick slices sourdough", 86), ("2 slices sourdough", 62), ("1 dessertspoon honey", 14),
                          ("2 dessertspoons olive oil", 18), ("1 handful of almonds", 30), ("2 handfuls blueberries", 160),
                          ("1 handful of walnuts, chopped", 30)], in: catalog)
    }

    /// A drumstick bought by weight is its bone too: the owner's share of it is eaten. A turkey's is not the owner's.
    @Test func drumsticksByWeightAreTheirMeat() throws {
        let catalog = try Self.catalog()
        Self.expectGrams([("2 lb chicken drumsticks", 544), ("1 kg drumsticks", 600)], in: catalog)
        let turkey = try #require(Self.bound("1 kg turkey drumsticks", in: catalog).grams)
        #expect(abs(turkey - 1_000) < 1, "weighs \(turkey) g")
    }

    /// The owner left cheese out: no source says what a handful of it weighs.
    @Test func aHandfulOfWhatNoFigureWasAgreedForStaysUnweighed() throws {
        let catalog = try Self.catalog()
        for line in ["a handful of shredded cheddar", "a handful of freeze dried strawberries", "a handful of almond flour"] {
            let grams = Self.bound(line, in: catalog).grams
            #expect(grams == nil || grams == 0, "\(line) weighs \(grams ?? -1) g")
        }
    }

    @Test func aShortSlipOfAnEverydayFoodIsThatFoodToCheck() throws {
        let catalog = try Self.catalog()
        Self.expect([("2 egss", "Egg"), ("3 cloves galic", "Garlic"), ("1 lb shrip", "shrimp"), ("1 union, diced", "Onion"),
                     ("2 tbsp fresh basel", "Basil")], in: catalog)
        for line in ["2 egss", "3 cloves galic", "1 lb shrip"] {
            #expect(Self.bound(line, in: catalog).row.match != .confident, "\(line) should be to check")
        }
        // Real names a letter from an everyday food stay themselves.
        for line in ["1 shot arak", "2 tbsp smen"] {
            let name = Self.bound(line, in: catalog).food?.name ?? "nothing"
            #expect(!name.localizedCaseInsensitiveContains("ginger") && !name.localizedCaseInsensitiveContains("somen"), "\(line) binds \(name)")
        }
    }
}
