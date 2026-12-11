// RecipeImportIngredientLineTests.swift
// FernletTests
//
// F10 of Docs/Ingredient-Search-Deep-Research-2026-09-29.md, third instrument: what the web recipe
// importer's USDA fallback does with everyday ingredient lines (report §3.5) — flipped by F11.
//
// Before F11, `RecipeWebImporter.parseIngredient`'s unit alternation listed "l" before
// "large"/"liters" and "g" before "grams"/"glasses", and `\s*` let the unit swallow the first letter
// of the food: "2 large eggs" parsed as 2 "l" of "arge eggs", "1 lemon" as a liter of "emon". The
// mangled names matched nothing, so those lines were silently skipped. A line that did parse could
// void the whole page: "1 cup chocolate chips" bound a chip cookie whose only portion is a 22 g bar,
// "cup" could not convert, and the estimator returned nil for everything.
//
// F11: the alternation is longest first and a unit must END (whitespace, comma, the line's end, or a
// period before one of those); a count or size word ("large", "cloves", "medium") binds "each" only on
// a row with a count portion, and a bare count ("1 lemon") tries "each" and then one serving only
// where that serving is one item (fix round 1: never an SR row's 100 g reference amount); and a line
// that still cannot be counted is skipped AND COUNTED, so the page keeps every other line's nutrition
// and says how many it left out. Against the shipped catalog, cold.
//
// F4b (2026-09-30): a line the bound row's own data cannot weigh is counted by the USDA typical size of
// the ingredient that row IS (`TypicalPortionTable`) — "3 cloves garlic" on the RACC-only raw garlic
// row is 3 × 3 g, "2 cups all-purpose flour" on the RACC-only flour row 2 × 125 g. A row that is not the
// ingredient ("1 cup chocolate chips" still binds a chip cookie) gets no typical size and stays left out.

import Foundation
import Testing
import FernletDomainModel
import FoodCatalog
import AppServices
@testable import AIProviders

/// The web importer's parse, bind and count of everyday recipe lines through its USDA fallback.
struct RecipeImportIngredientLineTests {
    /// One pinned line: what the parser reads, what that name binds in the shipped catalog, and which
    /// unit the estimator counted it in (nil: the line is skipped and counted as left out).
    struct LinePin: Sendable {
        /// The recipe line, a frozen English matching input.
        let line: String
        /// Parsed quantity.
        let quantity: Double
        /// Parsed unit token.
        let unit: String
        /// Parsed (cleaned) food name.
        let name: String
        /// How the parser read the unit.
        let reading: ParsedIngredientLine.UnitReading
        /// The catalog row the importer binds: the owner's recipe default for a line that is exactly its
        /// word (`FoodPlainness.recipeDefaults`, since 2026-12-03), else `results(for:limit: 1, context:
        /// .machineGenerated)`.
        let boundName: String?
        /// The unit token the line was counted in on that row; nil when it was left out.
        let countedUnit: String?
        /// Whether it was counted by the USDA typical size of the ingredient the row IS
        /// (`TypicalPortionTable`, F4b) because the row's own data cannot weigh it.
        var byTypicalSize = false
    }

    static let pins: [LinePin] = [
        LinePin(line: "2 large eggs", quantity: 2, unit: "each", name: "eggs", reading: .countWord,
                boundName: "Eggs, Grade A, Large, egg whole", countedUnit: "each"),
        LinePin(line: "100 grams flour", quantity: 100, unit: "g", name: "flour", reading: .stated,
                // The owner's recipe default for a bare "flour" (2026-12-01; the web estimate reads it since
                // 2026-12-03): all-purpose wheat flour, SR Legacy FDC 168894.
                boundName: "Wheat flour, white, all-purpose, enriched, bleached", countedUnit: "g"),
        // The machine bind was lemongrass (report F5) and the line was left out. F1 (food search
        // review 2026-11-29): the bind is FNDDS's bare "Lemon, raw", which states one lemon, so the
        // line counts.
        LinePin(line: "1 lemon", quantity: 1, unit: "serving", name: "lemon", reading: .bareCount,
                boundName: "Lemon, raw", countedUnit: "each"),
        // Counted as "2 cloves garlic" is (2026-12-03): the count word is written after its food. It was two
        // label servings of a garlic dip.
        LinePin(line: "2 garlic cloves", quantity: 2, unit: "each", name: "garlic", reading: .countWord,
                boundName: "Garlic, raw", countedUnit: "each", byTypicalSize: true),
        // F1 (2026-11-29): FNDDS's bare "Chocolate chips", which states a cup. The bind was a
        // marshmallow cookie that only says the words, and the line was left out.
        LinePin(line: "1 cup chocolate chips", quantity: 1, unit: "cup", name: "chocolate chips", reading: .stated,
                boundName: "Chocolate chips", countedUnit: "cup"),
        // The machine bind lands on the RACC-only "Garlic, raw" twin (the typed list's one-row-per-name
        // collapse is typed-only), which has no clove of its own. F4b counts it by USDA's typical clove
        // (3 g, SR 169230) — 9 g, not a 100 g "serving"; before F4b it was left out and counted.
        LinePin(line: "3 cloves garlic, minced", quantity: 3, unit: "each", name: "garlic", reading: .countWord,
                boundName: "Garlic, raw", countedUnit: "each", byTypicalSize: true),
        // F4b: the RACC-only all-purpose flour row has no cup; USDA's typical cup (125 g, SR 168894)
        // counts it — 250 g.
        LinePin(line: "2 cups all-purpose flour", quantity: 2, unit: "cup", name: "all-purpose flour", reading: .stated,
                boundName: "Flour, wheat, all-purpose, enriched, bleached", countedUnit: "cup", byTypicalSize: true),
        LinePin(line: "1 banana", quantity: 1, unit: "serving", name: "banana", reading: .bareCount,
                boundName: "Bananas, raw", countedUnit: "each"),
        // F4b: the branded chips row states only its label serving; USDA's typical cup of semisweet chips
        // (168 g, SR 167976) counts it.
        LinePin(line: "1 cup semisweet chocolate chips", quantity: 1, unit: "cup", name: "semisweet chocolate chips",
                reading: .stated, boundName: "Akoma Extra Semisweet Chocolate Chips, Akoma Extra Semisweet",
                countedUnit: "cup", byTypicalSize: true),
        // F4b counted the Hass row, which states only its RACC, by USDA's typical avocado. F1
        // (2026-11-29): the bind is FNDDS's bare "Avocado, raw", which states one avocado itself.
        LinePin(line: "1 avocado", quantity: 1, unit: "serving", name: "avocado", reading: .bareCount,
                boundName: "Avocado, raw", countedUnit: "each"),
        // F4b counted the Foundation creamy row, which states no portion, by USDA's tablespoon. F1
        // (2026-11-29): the bind is FNDDS's bare "Peanut butter", which states a tablespoon itself.
        LinePin(line: "2 tbsp peanut butter", quantity: 2, unit: "tbsp", name: "peanut butter", reading: .stated,
                boundName: "Peanut butter", countedUnit: "tbsp"),
        // The machine bind for "milk" was a cereal bar (its identity is "bar", not milk) and the line
        // was left out. F1 (2026-11-29): the bind is FNDDS's bare "Milk, NFS", which states a cup.
        LinePin(line: "1 cup milk", quantity: 1, unit: "cup", name: "milk", reading: .stated,
                // Since 2026-12-03 the owner's recipe default for a bare "milk": whole cow's milk (FDC 171265).
                boundName: "Milk, whole, 3.25% milkfat, with added vitamin D", countedUnit: "cup"),
        LinePin(line: "1 medium onion, diced", quantity: 1, unit: "each", name: "onion", reading: .countWord,
                boundName: "Onions, raw", countedUnit: "each"),
        // F1 (2026-11-29): butter, not an omelet made with it — FNDDS's bare "Butter, NFS".
        LinePin(line: "2 tbsp. butter", quantity: 2, unit: "tbsp", name: "butter", reading: .stated,
                boundName: "Butter, NFS", countedUnit: "tbsp"),
        // F1 (2026-11-29): FNDDS's "Milk, whole", which states a cup. The bind was ricotta cheese and
        // the line was left out.
        LinePin(line: "1 1/2 cups whole milk", quantity: 1.5, unit: "cup", name: "whole milk", reading: .stated,
                boundName: "Milk, whole", countedUnit: "cup"),
    ]

    @Test func everydayLinesParseToTheirPinnedAnswers() throws {
        for pin in Self.pins {
            let parsed = try #require(RecipeWebImporter.parseIngredientLine(pin.line), "\(pin.line) no longer parses")
            #expect(parsed.quantity == pin.quantity, "\(pin.line): quantity is now \(parsed.quantity)")
            #expect(parsed.unit == pin.unit, "\(pin.line): unit is now \(parsed.unit)")
            #expect(parsed.name == pin.name, "\(pin.line): name is now \(parsed.name)")
            #expect(parsed.unitReading == pin.reading, "\(pin.line): read as \(parsed.unitReading)")
            let tuple = try #require(RecipeWebImporter.parseIngredient(pin.line))
            #expect(tuple.unit == parsed.unit && tuple.name == parsed.name, "\(pin.line): the tuple form disagrees")
        }
    }

    @Test func everydayLinesBindAndCountToTheirPinnedAnswers() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount >= FoodSearchCorpusTests.shippedRowCount, "the shipped catalog must be loaded")
        for pin in Self.pins {
            let parsed = try #require(RecipeWebImporter.parseIngredientLine(pin.line))
            let preset = FoodPlainness.recipeDefaultID(for: FoodItemSearch.searchTokens(in: parsed.name))
                .flatMap { catalog.items(ids: [$0]).first }
            let bound = preset ?? catalog.results(for: parsed.name, limit: 1, context: .machineGenerated).first
            #expect(bound?.name == pin.boundName, "\(pin.line) now binds \(bound?.name ?? "nothing")")
            let own = bound.flatMap { row in
                parsed.candidateUnits(on: row).first {
                    RecipeIngredient(foodItemId: row.id, quantity: parsed.quantity, unit: $0).servingConversion(using: row) != nil
                }
            }
            let typical = own == nil ? bound.flatMap { row in
                parsed.candidateUnits(on: row).first { unit in
                    RecipeUnit.normalized(unit).flatMap { TypicalPortionTable.grams(quantity: parsed.quantity, unit: $0, for: row) } != nil
                }
            } : nil
            let counted = own ?? typical
            #expect(counted == pin.countedUnit, "\(pin.line): counted in \(counted ?? "nothing")")
            #expect((typical != nil) == pin.byTypicalSize, "\(pin.line): by typical size \(typical != nil)")
            #expect((RecipeWebImporter.estimatedMacros(for: parsed, catalog: catalog) != nil) == (pin.countedUnit != nil))
        }
        // Together: the page keeps every line that counts and says how many it left out (before F11 the
        // chips cup alone voided the estimate).
        let estimate = try #require(RecipeWebImporter.ingredientEstimate(Self.pins.map(\.line), servings: 4, catalog: catalog))
        #expect(estimate.uncountedLines == Self.pins.filter { $0.countedUnit == nil }.count)
        // …and how many it weighed by a USDA typical size, which the recipe now says too (F4b fix round
        // 1, finding s2-L-F4b-DT-3): those lines used to be left out and noted.
        // The garlic and the flour weigh on the rows the owner picked for them (2026-12-03), which state the
        // clove and the cup; the chips are still weighed by a typical size. So is the cup of FNDDS's chips
        // (2026-12-03): its own cup was 225 g, where USDA's chips are 168 g. An avocado is the owner's 136 g, an estimate.
        let estimated = Set(Self.pins.filter(\.byTypicalSize).map(\.line))
            .subtracting(["2 garlic cloves", "3 cloves garlic, minced", "2 cups all-purpose flour"])
            .union(["1 cup chocolate chips", "1 avocado"])
        #expect(estimate.estimatedLines == estimated.count)
        #expect(estimate.estimatedLines > 0, "the pins include typical-size lines")
    }

    /// The typical-size count rides the import to the saved recipe's note (F4b fix round 1): an
    /// estimate built partly on typical sizes says so; one built on the rows' own data does not.
    @Test func aTypicalSizeLineIsCountedAsEstimated() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        let estimate = try #require(RecipeWebImporter.ingredientEstimate(
            ["1 cup semisweet chocolate chips", "2 shallots", "2 large eggs"], servings: 1, catalog: catalog))
        #expect(estimate.uncountedLines == 0 && estimate.estimatedLines == 2, "a typical size and an agreed weight: \(estimate)")
        let imported = ImportedRecipe(sourceURL: try #require(URL(string: "https://example.com/r")), name: "Bread",
                                      ingredients: ["3 cloves garlic"], summary: "", servings: 1, protein: 1, carbs: 1, fat: 1,
                                      estimatedIngredientCount: estimate.estimatedLines)
        #expect(RecipeDefinition(importedRecipe: imported).webImport?.estimatedIngredientLines == 2)
        let own = try #require(RecipeWebImporter.ingredientEstimate(["2 large eggs"], servings: 1, catalog: catalog))
        #expect(own.estimatedLines == 0)
        let noTypical = ImportedRecipe(sourceURL: try #require(URL(string: "https://example.com/r")), name: "Eggs",
                                       ingredients: ["2 large eggs"], summary: "", servings: 1, protein: 1, carbs: 1, fat: 1)
        #expect(RecipeDefinition(importedRecipe: noTypical).webImport?.estimatedIngredientLines == nil, "no key written")
    }

    /// A unit word must end where it ends: "g" never takes the "g" of "garlic", "l" never the "l" of
    /// "lime", and a unit read whole ("glasses", "liters") still reads.
    @Test func aUnitNeverSwallowsTheFoodsFirstLetter() throws {
        let cases: [(line: String, unit: String, name: String)] = [
            ("1 lime", "serving", "lime"), ("1 leek", "serving", "leek"), ("1 glass milk", "glass", "milk"),
            ("2 liters water", "l", "water"), ("1 l milk", "l", "milk"), ("250g sugar", "g", "sugar"),
            ("2 lbs chicken", "lb", "chicken"), ("1 gallon milk", "cup", "milk"),
            ("2 cups, sifted flour", "cup", "flour"), ("4 oz. cheddar", "oz", "cheddar"),
        ]
        for (line, unit, name) in cases {
            let parsed = try #require(RecipeWebImporter.parseIngredientLine(line), "\(line) no longer parses")
            #expect(parsed.unit == unit, "\(line): unit is now \(parsed.unit)")
            #expect(parsed.name == name, "\(line): name is now \(parsed.name)")
        }
    }

    /// A wine's leading "dry" or "extra dry" is dropped, so "dry white wine" names white wine
    /// (2026-11-30): recipes ask for a dry wine by default, no catalog row says so, and the search
    /// needs every word. Only before a table wine: "dry" is the food itself in dry milk, dry mustard
    /// and dry rice, and a fortified wine keeps it because there it chooses USDA's dry dessert wine
    /// over its sweet one (`FoodPlainness.drinkNames`).
    @Test func dryIsDroppedOnlyBeforeATableWine() throws {
        let cases: [(line: String, name: String)] = [
            ("2 cups dry white wine", "white wine"), ("1 cup dry red wine, such as Cabernet", "red wine"),
            ("1 cup Dry White Wine", "White Wine"), ("1/2 cup dry rosé wine", "rosé wine"),
            ("1 cup dry rose wine", "rose wine"), ("1 cup dry sparkling wine", "sparkling wine"),
            ("1 cup dry wine", "wine"), ("1 cup dry  white wine (optional)", "white wine"),
            ("1 cup dry white wine vinegar", "white wine vinegar"),
            // Not a table wine: the name stays whole.
            ("1 cup dry milk", "dry milk"), ("1 tsp dry mustard", "dry mustard"), ("1 cup dry rice", "dry rice"),
            ("1 cup dry white beans", "dry white beans"), ("1/2 cup dry vermouth", "dry vermouth"),
            ("1 cup dry marsala wine", "dry marsala wine"), ("1/4 cup dry sherry", "dry sherry"),
            ("1 cup dry dessert wine", "dry dessert wine"),
            ("1 cup drywall wine", "drywall wine"), ("1 cup white wine", "white wine"), ("2 tbsp dry", "dry"),
            // "extra dry" goes as "dry" does, and only there.
            ("1 cup extra dry white wine", "white wine"), ("1 cup Extra Dry  White Wine", "White Wine"),
            ("1 cup extra dry wine", "wine"), ("1/2 cup extra dry vermouth", "extra dry vermouth"),
            ("1 cup extra white wine", "extra white wine"), ("2 tbsp extra dry", "extra dry"),
        ]
        for (line, name) in cases {
            let parsed = try #require(RecipeWebImporter.parseIngredientLine(line), "\(line) no longer parses")
            #expect(parsed.name == name, "\(line): name is now \(parsed.name)")
        }
        #expect(RecipeWebImporter.droppingDryBeforeWine("dry") == "dry" && RecipeWebImporter.droppingDryBeforeWine("") == "")
        #expect(RecipeWebImporter.droppingDryBeforeWine("dry white") == "dry white")
        // The pasted-recipe and shared-page readers split a line with the same parser.
        #expect(SharedRecipePageReader.ingredientLine("• 2 cups dry white wine").food == "white wine")
        // On the shipped catalog the name binds the wine and the line's cup converts there.
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount >= FoodSearchCorpusTests.shippedRowCount, "the shipped catalog must be loaded")
        for (line, row) in [("2 cups dry white wine", "Wine, white"), ("1 cup dry red wine", "Wine, red")] {
            let parsed = try #require(RecipeWebImporter.parseIngredientLine(line))
            let bound = try #require(catalog.results(for: parsed.name, limit: 1, context: .machineGenerated).first, "\(line)")
            #expect(bound.name == row, "\(line) binds \(bound.name)")
            #expect(RecipeWebImporter.estimatedMacros(for: parsed, catalog: catalog)?.alcohol ?? 0 > 0, "\(line)")
        }
        // A pasted recipe's line binds a wine and keeps its cups (its own ranking picks USDA's table white).
        let pasted = PastedRecipeReader.bind(
            PastedIngredientLine(original: "2 cups dry white wine", quantity: 2, unit: "cup", food: "dry white wine"), catalog: catalog)
        #expect(pasted.match != .noMatch && pasted.input.quantity == 2 && pasted.input.unit == "cup", "\(pasted.input)")
        #expect(pasted.input.name == "Alcoholic beverage, wine, table, white")
        // A fortified wine's "dry" binds USDA's dry dessert wine, and its cup converts there.
        for line in ["1/4 cup dry sherry", "1/2 cup dry vermouth", "1 cup dry marsala wine"] {
            let parsed = try #require(RecipeWebImporter.parseIngredientLine(line))
            let bound = try #require(catalog.results(for: parsed.name, limit: 1, context: .machineGenerated).first, "\(line)")
            #expect(bound.name == "Alcoholic beverage, wine, dessert, dry", "\(line) binds \(bound.name)")
            #expect(RecipeWebImporter.estimatedMacros(for: parsed, catalog: catalog)?.alcohol ?? 0 > 0, "\(line)")
        }
    }

    /// A bottle is read: by the size the line itself states, else by the bottle the bound row states,
    /// and the line is left out on a row that states none. Before, "bottle" was no unit, the name
    /// searched was "bottle red wine", and the line bound nothing.
    @Test func aBottleIsReadByItsOwnSizeOrTheRowsBottle() throws {
        typealias Reading = ParsedIngredientLine.UnitReading
        let cases: [(line: String, quantity: Double, unit: String, name: String, reading: Reading)] = [
            ("1 bottle red wine", 1, "bottle", "red wine", .bottle),
            ("2 bottles of beer", 2, "bottle", "beer", .bottle),
            ("1/2 Bottle dry white wine", 0.5, "bottle", "white wine", .bottle),
            ("1 bottle (optional) rosé wine", 1, "bottle", "rosé wine", .bottle),
            // The line's own size wins, before or after the word.
            ("1 (750 ml) bottle dry red wine", 750, "ml", "red wine", .stated),
            ("1 (750-ml) bottle dry red wine, such as Merlot", 750, "ml", "red wine", .stated),
            ("2 (12-ounce) bottles beer", 24, "fl oz", "beer", .stated),
            ("2 (12 oz) bottles of lager beer", 24, "fl oz", "lager beer", .stated),
            ("1 bottle (375 ml) dessert wine", 375, "ml", "dessert wine", .stated),
            ("1 (1 liter) bottle sparkling wine", 1, "l", "sparkling wine", .stated),
            // A food named "bottle …" is that food, and a can that states its size is that much (2026-12-03).
            ("1 bottle gourd", 1, "serving", "bottle gourd", .bareCount),
            ("1 (14 oz) can tomatoes", 14, "oz", "tomatoes", .stated),
            ("3 bottlebrush flowers", 3, "serving", "bottlebrush flowers", .bareCount),
        ]
        for (line, quantity, unit, name, reading) in cases {
            let parsed = try #require(RecipeWebImporter.parseIngredientLine(line), "\(line) no longer parses")
            #expect(parsed.quantity == quantity && parsed.unit == unit, "\(line): \(parsed)")
            #expect(parsed.name == name && parsed.unitReading == reading, "\(line): \(parsed)")
        }
        // A line recomposed from its parts reads the same (the pasted reader does this).
        #expect(RecipeWebImporter.parseIngredientLine("1 bottle red wine")
                == RecipeWebImporter.parseIngredientLine("1 \(RecipeWebImporter.bottleUnit) red wine"))
        #expect(SharedRecipePageReader.ingredientLine("• 1 bottle red wine").unit == "bottle")

        // Made-up rows: the row's own bottle weighs the line, and a row with none leaves it out.
        func drink(_ name: String, portions: [FoodPortion]) -> FoodItem {
            FoodItem(name: name, servingSize: 100, servingUnit: "g", macros: Macros(protein: 0, carbs: 4, fat: 0, alcohol: 10),
                     micronutrients: Micronutrients(), category: "Fixtures", source: .usda, tags: [], portions: portions)
        }
        let wine = drink("Wine, red", portions: [
            FoodPortion(amount: 1, unit: "fl oz", gramWeight: 30), FoodPortion(amount: 0.5, unit: "bottle", gramWeight: 375)
        ])
        let juice = drink("Grape juice", portions: [FoodPortion(amount: 1, unit: "fl oz", gramWeight: 31)])
        let fixtures = FoodCatalog(source: InMemoryBundledFoodSource([wine, juice]))
        let bottle = try #require(RecipeWebImporter.ingredientEstimate(["1 bottle red wine"], servings: 1, catalog: fixtures))
        #expect(bottle.alcohol == 75 && bottle.carbs == 30 && bottle.uncountedLines == 0, "750 g of the row: \(bottle)")
        let two = try #require(RecipeWebImporter.ingredientEstimate(["2 bottles red wine"], servings: 1, catalog: fixtures))
        #expect(two.alcohol == 150, "\(two)")
        let none = try #require(RecipeWebImporter.ingredientEstimate(["1 bottle grape juice", "30 g red wine"], servings: 1, catalog: fixtures))
        #expect(none.alcohol == 3 && none.uncountedLines == 1, "a row that states no bottle leaves the line out: \(none)")
        // A pasted line is entered in grams by the row's bottle, to check; with no bottle it keeps its count.
        let pasted = PastedRecipeReader.bind(
            PastedIngredientLine(original: "1 bottle red wine", quantity: 1, unit: "bottle", food: "red wine"), catalog: fixtures)
        #expect(pasted.match == .check && pasted.input.name == "Wine, red", "\(pasted.input)")
        #expect(pasted.input.quantity == 750 && pasted.input.unit == "g", "\(pasted.input)")
        let unweighed = PastedRecipeReader.bind(
            PastedIngredientLine(original: "1 bottle grape juice", quantity: 1, unit: "bottle", food: "grape juice"), catalog: fixtures)
        #expect(unweighed.match == .check && unweighed.input.quantity == 1 && unweighed.input.unit == "each", "\(unweighed.input)")

        // On the shipped catalog: a bottle of wine is the 750 g USDA's wine row states, a sized
        // bottle its own volume, a bottle of beer the row's 12 fl oz.
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount >= FoodSearchCorpusTests.shippedRowCount, "the shipped catalog must be loaded")
        // The alcohol a line counts, or nil when the line is left out.
        func alcohol(_ line: String) -> Int? {
            guard let estimate = RecipeWebImporter.ingredientEstimate([line], servings: 1, catalog: catalog),
                  estimate.uncountedLines == 0 else { return nil }
            return estimate.alcohol
        }
        for (line, same) in [
            ("1 bottle red wine", "750 g red wine"), ("1 bottle dry white wine", "750 g white wine"),
            ("1 (750 ml) bottle dry red wine", "750 ml red wine"), ("2 bottles beer", "720 g beer"),
            ("2 (12-ounce) bottles beer", "24 fl oz beer"), ("1 bottle champagne", "750 g sparkling wine"),
        ] {
            let read = alcohol(line)
            let expected = alcohol(same)
            #expect((read ?? 0) > 0 && read == expected,
                    "\(line) should count as \(same): \(String(describing: read)), not \(String(describing: expected))")
        }
        // A pasted line binds USDA's SR Legacy table wine in the recipe order, which states a 750 ml
        // bottle since 2026-11-30: the line is entered in grams, to check.
        let pastedWine = PastedRecipeReader.bind(
            PastedIngredientLine(original: "1 bottle dry white wine", quantity: 1, unit: "bottle", food: "dry white wine"), catalog: catalog)
        #expect(pastedWine.input.name == "Alcoholic beverage, wine, table, white" && pastedWine.match == .check, "\(pastedWine.input)")
        #expect(pastedWine.input.unit == "g" && abs(pastedWine.input.quantity - 745.6) < 0.06, "\(pastedWine.input)")
        let sherry = try #require(RecipeWebImporter.ingredientEstimate(["1 bottle sherry", "5 fl oz red wine"], servings: 1, catalog: catalog))
        #expect(sherry.alcohol == 17 && sherry.uncountedLines == 1, "USDA's dessert wine states no bottle: \(sherry)")
    }

    /// A size word binds "each" only on a row with a count portion: on one without, the line is left
    /// out — it is never read as a 100 g serving, and it never voids the rest of the page.
    @Test func aSizeWordCountsOnlyWhereTheRowHasACount() {
        let ramen = FoodItem(name: "Ramen", servingSize: 100, servingUnit: "g",
                             macros: Macros(protein: 5, carbs: 10, fat: 2), micronutrients: Micronutrients(),
                             category: "Fixtures", source: .usda, tags: [])
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([ramen]))
        let line = RecipeWebImporter.parseIngredientLine("2 large ramen")
        #expect(line?.candidateUnits(on: ramen) == ["each"])
        #expect(line.flatMap { RecipeWebImporter.estimatedMacros(for: $0, catalog: catalog) } == nil)
        let estimate = RecipeWebImporter.ingredientEstimate(["2 large ramen", "200 g ramen", "salt to taste"],
                                                            servings: 2, catalog: catalog)
        #expect(estimate == IngredientMacroEstimate(protein: 5, carbs: 10, fat: 2, uncountedLines: 1),
                "the size-word line is left out and counted; a line with no amount joins neither side")
    }

    /// A bare count counts one serving only where that serving is one item (fix round 1, u3-L-U3-4):
    /// a label serving or a serving stated as a count, never SR's 100 g reference amount — "1 bay
    /// leaf" used to count 100 g of the spice (404 kcal) and "6 strawberries" 600 g.
    @Test func aBareCountCountsAServingOnlyWhereTheServingIsOneItem() {
        func row(_ name: String, _ size: Double, _ unit: String, _ type: FoodDataType,
                 _ source: FoodItemSource = .usda) -> FoodItem {
            var item = FoodItem(name: name, servingSize: size, servingUnit: unit,
                                macros: Macros(protein: 1, carbs: 20, fat: 4), micronutrients: Micronutrients(),
                                category: "Fixtures", source: source, tags: [])
            item.dataType = type
            return item
        }
        let reference = row("Spices, bay leaf", 100, "g", .srLegacy)
        let label = row("Bagels, branded", 95, "g", .branded)
        let sandwich = row("Sandwich, survey", 1, "sandwich", .survey)
        let dishCup = row("Stew, survey", 1, "cup", .survey)
        let own = row("My granola bar", 40, "g", .srLegacy, .manual)
        #expect(!ParsedIngredientLine.servingIsAnItem(reference))
        #expect(!ParsedIngredientLine.servingIsAnItem(dishCup))
        #expect(ParsedIngredientLine.servingIsAnItem(label))
        #expect(ParsedIngredientLine.servingIsAnItem(sandwich))
        #expect(ParsedIngredientLine.servingIsAnItem(own))
        let line = RecipeWebImporter.parseIngredientLine("1 bay leaf")
        #expect(line?.candidateUnits(on: reference) == ["each"])
        #expect(line?.candidateUnits(on: label) == ["each", "serving"])
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([reference]))
        #expect(RecipeWebImporter.ingredientEstimate(["1 bay leaf"], servings: 1, catalog: catalog)
                == IngredientMacroEstimate(protein: 0, carbs: 0, fat: 0, uncountedLines: 0, estimatedLines: 1),
                "a leaf is the owner's 0.2 g (2026-12-03), never 100 g of bay leaf; left out before")
    }

    /// A Unicode fraction is an amount (fix round 1, u3-L-U3-2): ICU's `\d` never matched "½", so
    /// "½ cup butter" had no leading amount and was dropped without being counted.
    @Test func aUnicodeFractionReadsAsItsAmount() throws {
        let cases: [(line: String, quantity: Double, unit: String, name: String)] = [
            ("½ cup butter", 0.5, "cup", "butter"), ("¾ cup sugar", 0.75, "cup", "sugar"),
            ("1½ cups flour", 1.5, "cup", "flour"), ("1 ½ cups flour", 1.5, "cup", "flour"),
            ("⅓ cup milk", 1.0 / 3.0, "cup", "milk"), ("1⁄2 tsp salt", 0.5, "tsp", "salt"),
            ("2¼ cups oats", 2.25, "cup", "oats"),
        ]
        for (line, quantity, unit, name) in cases {
            let parsed = try #require(RecipeWebImporter.parseIngredientLine(line), "\(line) no longer parses")
            #expect(abs(parsed.quantity - quantity) < 1e-9, "\(line): quantity is now \(parsed.quantity)")
            #expect(parsed.unit == unit, "\(line): unit is now \(parsed.unit)")
            #expect(parsed.name == name, "\(line): name is now \(parsed.name)")
        }
    }

    /// Every unit spelling the pattern matches is one the reader can use (fix round 1, u3-L-U3-3):
    /// "tbsps", "tsps" and a spaced-out "fl  oz" used to fall through to a bare count — two 100 g
    /// servings of oil for "2 tbsps olive oil".
    @Test func everyUnitSpellingThePatternMatchesIsRead() throws {
        let spellings = [
            "fluid ounce", "fluid  ounces", "extra large", "extra  small", "milliliter", "millilitres",
            "tablespoons", "kilogram", "milligrams", "teaspoon", "fl oz", "floz", "fl  oz", "FL OZ", "glass",
            "glasses", "ounces", "pound", "liters", "litre", "gram", "slices", "piece", "cloves", "medium",
            "large", "small", "whole", "tbsp", "tbsps", "Tbsps", "tsp", "tsps", "cup", "cups", "each", "lb",
            "lbs", "mg", "kg", "ml", "oz", "g", "l",
        ]
        for spelling in spellings {
            let parsed = try #require(RecipeWebImporter.parseIngredientLine("2 \(spelling) butter"), "\(spelling) no longer parses")
            #expect(parsed.unitReading != .bareCount, "\(spelling) is read as a bare count")
            #expect(parsed.name == "butter", "\(spelling): the name is now \(parsed.name)")
        }
        #expect(RecipeWebImporter.parseIngredientLine("2 tbsps olive oil")?.unit == "tbsp")
        #expect(RecipeWebImporter.parseIngredientLine("3 tsps baking powder")?.unit == "tsp")
        #expect(RecipeWebImporter.parseIngredientLine("8 fl  oz milk")?.unit == "fl oz")
        #expect(RecipeWebImporter.parseIngredientLine("8 fluid  ounces milk")?.unit == "fl oz")
    }

    /// A line that opens with an amount but cannot be read past it is counted as left out; a line with
    /// no amount still joins neither side (fix round 1, u3-L-U3-2).
    @Test func anAmountTheReaderCannotFinishIsCountedAsLeftOut() {
        let ramen = FoodItem(name: "Ramen", servingSize: 100, servingUnit: "g",
                             macros: Macros(protein: 5, carbs: 10, fat: 2), micronutrients: Micronutrients(),
                             category: "Fixtures", source: .usda, tags: [])
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([ramen]))
        #expect(RecipeWebImporter.parseIngredientLine("10 oz") == nil, "no name to search")
        #expect(RecipeWebImporter.startsWithAmount("  ½ something"))
        #expect(!RecipeWebImporter.startsWithAmount("salt to taste"))
        let estimate = RecipeWebImporter.ingredientEstimate(["200 g ramen", "10 oz", "½ cup ramen", "salt to taste"],
                                                            servings: 1, catalog: catalog)
        #expect(estimate?.uncountedLines == 2, "\"10 oz\" is an amount of nothing; \"½ cup\" of a row with no cup")
        #expect(estimate?.protein == 10)
    }

    /// A line that opens with a list of descriptors ("skinless, boneless trout") names the food after
    /// them: the cut at the first comma used to make the food "skinless" (found 2026-11-30, with the
    /// model off), and what the food is "suitable for" is no part of its name. Every line whose first
    /// comma segment names a food reads as it always did.
    @Test func aLeadingListOfDescriptorsIsNotTheFood() throws {
        let english = InputLanguages([.english])
        let named: [(line: String, name: String)] = [
            ("600g skinless, boneless trout fillet suitable for eating raw", "trout fillet"),
            ("600g skinless, boneless trout fillet", "trout fillet"),
            ("200 g pastry suitable for vegans", "pastry"),
            ("2 tbsp fresh, finely chopped parsley", "parsley"),
            ("1 cup dried, sweetened cranberries", "sweetened cranberries"),
            // Unchanged: the first segment is the food, however it is described afterwards.
            ("2 chicken breasts, boneless skinless", "chicken breasts"),
            ("3 cloves garlic, minced", "garlic"),
            ("1 small shallot, finely diced", "shallot"),
            ("200 g cheese, grated", "cheese"),
            ("1 egg, beaten", "egg"),
            ("1 tsp salt, plus more to taste", "salt"),
            ("400 g chicken, skinless, boneless", "chicken"),
            // Unchanged: descriptors with no food after them keep the first segment.
            ("100 g fresh, chopped", "fresh")
        ]
        for pin in named {
            let parsed = try #require(RecipeWebImporter.parseIngredientLine(pin.line, languages: english), "\(pin.line) no longer parses")
            #expect(parsed.name == pin.name, "\(pin.line): name is now \(parsed.name)")
        }
        let trout = try #require(RecipeWebImporter.parseIngredientLine(named[0].line, languages: english))
        #expect(trout.quantity == 600 && trout.unit == "g")
        #expect(RecipeWebImporter.foodSegment(of: "flour") == "flour")
        #expect(RecipeWebImporter.foodSegment(of: "skinless, boneless, raw") == "skinless")
        #expect(!RecipeWebImporter.holdsOnlyDescriptors(""), "an empty segment is not a descriptor")
        #expect(RecipeWebImporter.droppingLeadingDescriptors("fresh") == "fresh", "the last word is never dropped")
        // Against the shipped catalog the line now binds a trout; it used to bind a skinless frank.
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount >= FoodSearchCorpusTests.shippedRowCount, "the shipped catalog must be loaded")
        let bound = catalog.results(for: trout.name, limit: 1, context: .machineGenerated, ranking: .ingredientIdentity).first
        #expect(bound?.name.lowercased().contains("trout") == true, "the trout line binds \(bound?.name ?? "nothing")")
    }

    /// The control: a clean line still estimates, with nothing left out.
    @Test func aCleanLineStillEstimates() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount >= FoodSearchCorpusTests.shippedRowCount, "the shipped catalog must be loaded")
        let estimate = RecipeWebImporter.ingredientEstimate(["100 g butter"], servings: 1, catalog: catalog)
        #expect(estimate?.uncountedLines == 0)
        #expect((estimate?.fat ?? 0) > 0)
    }
}
