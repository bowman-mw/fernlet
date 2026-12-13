// RecipeApprovedSecondListTests.swift
// FernletTests
//
// The owner's second list of recipe words and weights (approved 2026-12-03, Ingredient picks page 2): every word of it
// binds its row as "100 g <word>", every weight gives its grams, and its corrections replace the first list's entries.
// Read and bound as the import does it, against the shipped catalog. No model.

import Foundation
import Testing
@testable import AIProviders
@testable import FernletDomainModel
@testable import FoodCatalog

/// The second approved list, against the shipped catalog.
struct RecipeApprovedSecondListTests {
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

    /// Whether `line` is bound to a row at `grams`, as one to check.
    private static func weighs(_ line: String, _ grams: Double, in catalog: FoodCatalog, isSure: Bool = false, sourceLocation: SourceLocation = #_sourceLocation) {
        let bound = bound(line, in: catalog)
        let isRight = bound.grams.map { abs($0 - grams) <= max(0.1, grams * 0.02) } == true
        #expect(isRight, "\(line): \(bound.food?.name ?? "nothing") \(bound.grams ?? -1), not \(grams)", sourceLocation: sourceLocation)
        #expect(isSure || bound.row.match == .check, "\(line) is sure", sourceLocation: sourceLocation)
    }

    private static func row(_ fdc: Int) -> UUID? { RecipeApprovedFood.rowID(fdc: fdc) }

    @Test func everyRowIsInTheShippedCatalog() throws {
        let catalog = try Self.catalog()
        #expect(RecipeApprovedFoods.secondList.count == 166)
        for pick in RecipeApprovedFoods.secondList {
            let id = try #require(pick.rowID, "\(pick.words)")
            #expect(catalog.item(id: id) != nil, "\(pick.words): no row \(id)")
        }
    }

    @Test func everyWordBindsItsRow() throws {
        let catalog = try Self.catalog()
        // The line reader takes "1 cal" for a calorie count.
        let unread: Set<String> = ["1 cal spray"]
        for pick in RecipeApprovedFoods.secondList {
            for word in pick.words.components(separatedBy: ", ") where !unread.contains(word) {
                let food = Self.bound("100 g \(word)", in: catalog).food
                #expect(food?.id == pick.rowID, "\(word) binds \(food?.name ?? "nothing")")
            }
        }
    }

    @Test func whatCountsNothingSinceTheSecondList() throws {
        for food in ["Italian seasoning", "garam masala", "herbes de Provence", "za'atar", "herb and garlic seasoning", "Chinese 5 spice", "Cajun",
                     "sweetener of choice", "brown sugar swerve", "liquid stevia", "granulated sweetener", "golden monk fruit sweetener"] {
            #expect(RecipeFoodWording.countsNothing(food) && RecipeSeasonings.isSeasoning(named: food), "\(food)")
        }
        for food in ["Italian sausage", "cajun chicken", "brown sugar", "chipotle peppers in adobo", "herb and garlic butter", "ranch seasoning", "steak + seasoning"] {
            #expect(!RecipeFoodWording.countsNothing(food), "\(food)")
        }
    }

    // MARK: - Weights

    /// The line that counts one (two of what is counted bare) of `food` by `noun`.
    private static func line(_ noun: String, _ food: String) -> (line: String, count: Double) {
        switch noun {
        case "each": ("2 \(food)", 2)
        case "leaf": ("2 leaves \(food)", 2)
        case "bottle": ("1 bottle of \(food)", 1)
        default: ("1 \(noun) \(food)", 1)
        }
    }

    /// Foods no row of the shipped file is (some are products of the on-demand file), or whose only row is a label by the
    /// millilitre, which has no weight.
    private static let unreached: Set<String> = [
        "media crema", "boursin", "hake", "smoked mackerel", "pizza base", "kodiak", "chili oil", "chilli oil", "chili crisp", "chilli crisp",
        "gochujang", "harissa", "chili garlic sauce", "chilli garlic sauce", "balsamic glaze", "stir fry vegetable", "young jackfruit",
        "labneh", "paneer", "chipotle paste", "furikake", "tamarind paste", "matcha powder", "sambal oelek", "crispy garlic", "crispy fried garlic", "lumpia wrapper"
    ]

    @Test func everyWeightGivesItsGrams() throws {
        let catalog = try Self.catalog()
        for size in RecipeAgreedSize.secondList {
            guard let id = size.cited.flatMap(Self.row) else { continue }
            #expect(catalog.item(id: id) != nil, "\(size.foods): no row \(size.cited ?? 0)")
        }
        for size in RecipeAgreedSize.secondList {
            for noun in size.nouns.split(separator: " ").map(String.init) {
                for food in size.foods.components(separatedBy: ", ") where !Self.unreached.contains(food) {
                    let (line, count) = Self.line(noun, food)
                    // A bottle of beer and a cup of cooked pasta are their rows' own.
                    Self.weighs(line, size.grams * count, in: catalog, isSure: noun == "bottle" || food == "cooked pasta")
                }
            }
        }
    }

    /// What the second list corrects of the first: rows and weights that replace it.
    @Test func correctionsReplaceTheFirstList() throws {
        let catalog = try Self.catalog()
        let rows: [(line: String, fdc: Int)] = [
            ("1 scoop protein powder", 173180), ("1/2 cup whey protein", 173180), ("1 whole chicken", 171447), ("2 lb bone-in chicken thighs", 172385),
            ("1 cup diced tomatoes", 170457), ("1 cup chopped tomatoes", 170457), ("400 g chopped tomatoes", 333281), ("1 can diced tomatoes", 333281),
            ("1 tsp dill weed", 171322), ("2 tbsp tomato puree", 170459), ("1 cup tomato puree", 170460), ("1 tube tomato puree", 170459),
            ("2 green chillies", 170497), ("1 tbsp mustard seeds", 170929)
        ]
        for expected in rows {
            let food = Self.bound(expected.line, in: catalog).food
            #expect(food?.id == Self.row(expected.fdc), "\(expected.line) binds \(food?.name ?? "nothing")")
        }
        let weights: [(line: String, grams: Double)] = [
            ("1/2 cup protein powder", 48.5), ("1 scoop whey protein", 31), ("4 cod fillets", 680), ("2 haddock fillets", 340), ("20 shrimp", 240),
            ("6 large shrimp", 84), ("12 jumbo shrimp", 240), ("10 king prawns", 100), ("8 bone-in, skin-on chicken thighs", 1120), ("4 slices thick cut bacon", 152),
            ("4 rashers streaky bacon", 72), ("6 chipolata sausages", 180), ("1 beefsteak tomato", 182), ("1 cup diced tomatoes", 180), ("2 duck breasts", 360),
            ("1 tsp better than bouillon", 6), ("1 cup orzo", 168), ("1 cup macaroni", 122), ("1 cup fusilli", 96), ("1 tbsp agave", 20),
            ("2 slices sourdough bread", 62), ("1 bunch celery", 400), ("1 burrata", 125), ("1 pizza dough", 454), ("1 pack halloumi", 225),
            ("1 sheet ready rolled puff pastry", 320), ("1 can tuna in oil, drained", 171), ("1 bar dark chocolate", 100), ("1 tbsp mustard seeds", 10.5),
            ("2 black cardamom pods", 2), ("1 (15 oz) can black beans, drained and rinsed", 255), ("2 tins (400 g each) chickpeas, drained", 480),
            ("12 shrimp (21/25 count)", 240), ("zest of 1 lemon", 6)
        ]
        for expected in weights { Self.weighs(expected.line, expected.grams, in: catalog) }
        #expect(Self.bound("6 chicken wings", in: catalog).row.match == .check, "kept, and to check")
        for (line, grams) in [("2 cobs of corn", 204.0), ("2 heads baby bok choy", 200), ("2 chipotle peppers in adobo", 20), ("1 gem lettuce", 100),
                              ("2 corn on the cob", 204), ("2 tbsp pb2 powder", 13), ("10 medium shrimp", 120)] {
            Self.weighs(line, grams, in: catalog)
        }
        let cooked = Self.bound("4 slices bacon, cooked and crumbled", in: catalog)
        #expect((cooked.grams ?? 0) < 60, "a raw slice's weight is not a cooked one's: \(cooked.grams ?? -1)")
        let small = Self.bound("10 small shrimp", in: catalog)
        #expect((small.grams ?? 0) < 60 && small.row.match == .check, "the row's own small ones")
        #expect(Self.bound("1 cup cooked macaroni", in: catalog).grams != 122, "a dry cup is no cooked one")
        // A weight's citation is no row: the avocado and the olives stay what they were.
        #expect(Self.bound("1 avocado", in: catalog).food?.name.contains("all commercial varieties") == true)
        #expect(Self.bound("1 cup kalamata olives", in: catalog).food?.name.localizedCaseInsensitiveContains("kalamata") == true)
        for line in ["2 flank steaks", "2 pork steaks"] {
            #expect(Self.bound(line, in: catalog).grams != 454, "\(line) are no sirloin steaks")
        }
        let cubed = Self.bound("1 lb cube steak", in: catalog)
        #expect(cubed.food?.id != Self.row(2727574) || cubed.row.match == .check, "a cut of its own")
    }

    /// Food bought in its shell or on its bone weighs what is eaten of it, as an estimate.
    @Test func whatIsBoughtOnTheBoneWeighsWhatIsEaten() throws {
        let catalog = try Self.catalog()
        for (line, grams) in [("2 lb mussels", 226.8), ("2 lb clams", 154.2), ("2 lb chicken wings", 489.9), ("2 lb pork ribs", 544.3),
                              ("1 (4 lb) whole chicken", 1103.1), ("1 kg oxtail", 500), ("2 lb bone-in short ribs", 544.3)] {
            Self.weighs(line, grams, in: catalog)
        }
        for (line, grams) in [("1 lb boneless short ribs", 453.6), ("1 lb clam meat", 453.6), ("1 lb boneless chicken wings", 453.6), ("2 lb chicken breast", 907.2)] {
            Self.weighs(line, grams, in: catalog, isSure: true)
        }
    }
}
