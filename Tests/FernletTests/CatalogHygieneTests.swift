// CatalogHygieneTests.swift
// FernletTests
//
// F6 of Docs/Ingredient-Search-Deep-Research-2026-09-29.md — catalog hygiene done at load time,
// because the committed catalog binary is never regenerated:
//
//   (1) the 26 zero-energy SR Legacy foods the catalog build dropped (salt, baking soda, waters, teas)
//       served beside the file from `FoodCatalogSupplement.json` (`BundledFoodSupplement`), which
//       `Scripts/food-catalog/sr_zero_energy_supplement.py` regenerates by rule from USDA's SR
//       Legacy file;
//   (2) 773 branded products the source filed as SR Legacy retyped `branded` — 763 by category, ten
//       filed under an SR food group by FDC id (`BundledRowCorrection.retypingMisfiledBrandedProducts`;
//       `Scripts/food-catalog/misfiled_branded_audit.py` checks both rules against FDC's `food.csv`);
//   (3) identical-name catalog rows collapsed to one in a TYPED search (`TypeaheadDuplicateCollapse`),
//       never touching a person's own rows;
//   (4) the 30 reference rows whose source gives no carbohydrate figure left out of a TYPED search (the
//       owner's decision of 2026-12-04, `BundledRowCorrection.isMissingCarbohydrate`), and four raw
//       meats' -1 g of carbohydrate read as 0.

import Foundation
import Testing
import FernletDomainModel
@testable import FoodCatalog

/// Pins F6's load-time hygiene fixes and the rows with no carbohydrate figure, on shipped rows and on synthetic catalogs.
struct CatalogHygieneTests {
    /// "Salt, table", FDC 173468 — restored by the supplement.
    static let saltID = UUID(uuidString: "00000000-0000-5000-8000-000000173468")
    /// "Leavening agents, baking soda", FDC 175040 — restored by the supplement.
    static let bakingSodaID = UUID(uuidString: "00000000-0000-5000-8000-000000175040")
    /// "Beverages, water, tap, drinking", FDC 173647 — restored by the supplement.
    static let tapWaterID = UUID(uuidString: "00000000-0000-5000-8000-000000173647")
    /// "Annies Hmgrwn Org Cookie Bites Choc Chip", FDC 349170 — a branded product filed as SR Legacy.
    static let annieCookieBitesID = UUID(uuidString: "00000000-0000-5000-8000-000000349170")
    /// FDC 746761, a beef top round — a REAL generic in the same FDC-id range as the misfiled products.
    static let beefRoundID = UUID(uuidString: "00000000-0000-5000-8000-000000746761")
    /// "Chex Mix Popped! Sweet and Salty Snack Mix", FDC 610514 — a branded product filed as SR Legacy
    /// UNDER an SR food group ("Snacks"), on a 31 g label serving with per-100 g macros.
    static let chexMixID = UUID(uuidString: "00000000-0000-5000-8000-000000610514")
    /// "Ritz Crackers Smoky Bacon", FDC 770436 — filed "Snacks" too, on a 100 g serving.
    static let ritzBaconID = UUID(uuidString: "00000000-0000-5000-8000-000000770436")

    static func shippedCatalog() throws -> FoodCatalog {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount == FoodSearchCorpusTests.loadedRowCount, "the shipped catalog must be loaded")
        return catalog
    }

    /// The shipped row `id` names, required to resolve.
    static func shipped(_ catalog: FoodCatalog, _ id: UUID?) throws -> FoodItem {
        let id = try #require(id)
        return try #require(catalog.item(id: id), "shipped row \(id) must resolve")
    }

    static func food(
        _ name: String, _ size: Double = 100, _ unit: String = "g", _ macros: Macros = Macros(protein: 1, carbs: 1, fat: 1),
        source: FoodItemSource = .usda, type: FoodDataType = .branded
    ) -> FoodItem {
        FoodItem(name: name, servingSize: size, servingUnit: unit, macros: macros, micronutrients: Micronutrients(),
                 category: "Test", source: source, dataType: type, tags: [])
    }

    // MARK: - (1) The supplement

    /// The file carries the 26 zero-energy foods, all decoded as ordinary SR Legacy rows.
    @Test func supplementCarriesTheTwentySixZeroEnergyFoods() {
        let rows = BundledFoodSupplement.items()
        #expect(rows.count == FoodSearchCorpusTests.supplementRowCount)
        #expect(rows.allSatisfy { $0.id.uuidString.hasPrefix(BundledRowCorrection.compactSourceIDPrefix) })
        #expect(rows.allSatisfy { $0.dataType == .srLegacy && $0.macros == Macros(protein: 0, carbs: 0, fat: 0) })
        #expect(rows.allSatisfy { $0.brandSource?.hasPrefix("USDA FDC ") == true }, "provenance like every SR row")
        #expect(!rows.contains { $0.name.localizedCaseInsensitiveContains("distilled") },
                "the spirits are not zero-energy foods: BundledAlcohol restores them with their alcohol")
    }

    /// Salt, baking soda and tap water resolve by id through the shipped catalog, with USDA's own
    /// portions and micronutrients, and are counted in `bundledCount`.
    @Test func restoredStaplesResolveThroughTheCatalog() throws {
        let catalog = try Self.shippedCatalog()
        let salt = try Self.shipped(catalog, Self.saltID)
        #expect(salt.name == "Salt, table" && salt.category == "Spices and Herbs")
        #expect(salt.micronutrients.sodium == 38_800)
        #expect(salt.portions.map(\.unit) == ["cup", "tsp", "tbsp", "dash"])
        #expect(RecipeIngredient(foodItemId: salt.id, quantity: 6, unit: "g").servingConversion(using: salt) != nil)
        let soda = try Self.shipped(catalog, Self.bakingSodaID)
        #expect(soda.name == "Leavening agents, baking soda")
        let water = try Self.shipped(catalog, Self.tapWaterID)
        #expect(water.name == "Beverages, water, tap, drinking")
        let ids = try [Self.saltID, Self.bakingSodaID, Self.tapWaterID].map { try #require($0) }
        #expect(Set(catalog.items(ids: ids).map(\.id)) == Set(ids), "a recipe holding them resolves in one batch")
    }

    /// The report's four GAP queries now reach a plain row in the editor's six.
    @Test func gapQueriesFindTheRestoredStaples() throws {
        let catalog = try Self.shippedCatalog()
        let expectations: [(query: String, name: String)] = [
            ("salt", "Salt, table"),
            ("baking soda", "Leavening agents, baking soda"),
            ("baking s", "Leavening agents, baking soda"),
            ("water", "Water, bottled, generic")
        ]
        for expectation in expectations {
            let visible = catalog.results(for: expectation.query, context: .userTyped).map(\.name)
            #expect(visible.contains(expectation.name), "\(expectation.query): \(visible)")
        }
    }

    /// The supplement does not make a word the catalog has never seen look real: the typed partial
    /// fallback still refuses to drop an unknown token.
    @Test func unknownWordsStillFindNothing() throws {
        let catalog = try Self.shippedCatalog()
        #expect(catalog.results(for: "salt zzznotfood", context: .userTyped).isEmpty)
        #expect(catalog.results(for: "zzznotfood", context: .userTyped).isEmpty)
    }

    /// The composite source on synthetic rows: gate, dedupe against the file, lookups, the bounded form.
    @Test func supplementedSourceMirrorsTheFTSGate() {
        let fileRow = Self.food("Salt, table", type: .srLegacy)
        let salt = fileRow
        let soda = Self.food("Leavening agents, baking soda", type: .srLegacy)
        var water = Self.food("Beverages, water, tap, drinking", type: .srLegacy)
        water.tags = ["beverages"]
        let source = SupplementedBundledFoodSource(
            primary: InMemoryBundledFoodSource([fileRow]), supplement: [salt, soda, water]
        )
        #expect(source.count == 3, "a supplement row the file already serves is dropped")
        #expect(source.candidates(forQuery: "baking soda", stripsStopwords: true).map(\.name).contains(soda.name))
        #expect(source.candidates(forQuery: "leaven", stripsStopwords: true).map(\.id) == [fileRow.id, soda.id])
        #expect(!source.candidates(forQuery: "soda pop", stripsStopwords: true).contains { $0.id == soda.id },
                "every token must match, as FTS's prefix-AND does")
        #expect(source.candidates(forQuery: "beverage", stripsStopwords: true).contains { $0.id == water.id },
                "category and tag words are indexed, as in FTS")
        #expect(source.candidates(forQuery: "sodas", stripsStopwords: true).contains { $0.id == soda.id },
                "a plural reaches the singular through matchVariants")
        #expect(source.candidates(forQuery: "baking soda", stripsStopwords: true, limit: 1).map(\.id) == [soda.id],
                "the bounded form puts supplement rows first")
        #expect(source.item(id: soda.id)?.name == soda.name)
        #expect(Set(source.items(ids: [fileRow.id, soda.id]).map(\.id)) == [fileRow.id, soda.id])
        #expect(source.exactMatch(normalizedName: FoodItemSearch.normalized(water.name))?.id == water.id)
    }

    // MARK: - (2) Misfiled branded products

    /// A packaged product the source filed as SR Legacy is branded now, and its per-100 g nutrients
    /// are rebased like every other compact-source branded row (F2).
    @Test func misfiledBrandedProductsAreRetyped() throws {
        let catalog = try Self.shippedCatalog()
        let bites = try Self.shipped(catalog, Self.annieCookieBitesID)
        #expect(bites.dataType == .branded)
        #expect(bites.servingSize == 100 && bites.portions.map(\.gramWeight) == [30])
        let beef = try Self.shipped(catalog, Self.beefRoundID)
        #expect(beef.dataType == .srLegacy, "a real generic in the same id range keeps its SR Legacy food group")
    }

    /// The ten products filed under an SR food group, which no category rule can see, are retyped by
    /// FDC id — and Chex Mix, on a label serving, is rebased with it: 31 g of it was P7 C77 F11
    /// (about 1,400 kcal per 100 g); it is now 100 g of that, with the 31 g bag as an "each".
    @Test func productsFiledUnderAnSRFoodGroupAreRetypedByID() throws {
        let catalog = try Self.shippedCatalog()
        let chex = try Self.shipped(catalog, Self.chexMixID)
        #expect(chex.category == "Snacks" && BundledRowCorrection.srLegacyFoodGroups.contains(chex.category))
        #expect(chex.dataType == .branded)
        #expect(chex.servingSize == 100 && chex.macros == Macros(protein: 7, carbs: 77, fat: 11, fiber: 3))
        #expect(chex.portions.map(\.gramWeight) == [31] && chex.preferredRecipeUnit == .each)
        let ritz = try Self.shipped(catalog, Self.ritzBaconID)
        #expect(ritz.dataType == .branded && ritz.servingSize == 100 && ritz.portions.isEmpty,
                "a 100 g row is retyped and left on its basis")
        #expect(BundledRowCorrection.brandedFDCIDsInSRFoodGroups.count == 10)
        let ids = try BundledRowCorrection.brandedFDCIDsInSRFoodGroups.sorted().map { fdcID in
            try #require(UUID(uuidString: String(format: "00000000-0000-5000-8000-%012d", fdcID)))
        }
        let rows = catalog.items(ids: ids)
        #expect(rows.count == 10 && rows.allSatisfy { $0.dataType == .branded && $0.category == "Snacks" },
                "every frozen id is a shipped Snacks row, retyped")
    }

    /// The guard: only a compact-source `srLegacy` row outside SR Legacy's food groups, or one of the
    /// ten frozen FDC ids, moves.
    @Test func onlyNonSRCategoriesAreRetyped() throws {
        func row(_ id: String, _ type: FoodDataType, _ category: String) throws -> FoodItem {
            FoodItem(id: try #require(UUID(uuidString: id)), name: "Row", servingSize: 100, servingUnit: "g",
                     macros: Macros(protein: 1, carbs: 1, fat: 1), micronutrients: Micronutrients(),
                     category: category, source: .usda, dataType: type, tags: [])
        }
        let compact = "00000000-0000-5000-8000-000000000002"
        #expect(BundledRowCorrection.corrected(try row(compact, .srLegacy, "Confectionery Products")).dataType == .branded)
        #expect(BundledRowCorrection.corrected(try row(compact, .srLegacy, "Sweets")).dataType == .srLegacy)
        #expect(BundledRowCorrection.corrected(try row(compact, .survey, "Confectionery Products")).dataType == .survey)
        let gtin = "88C4EB4B-4E4E-41FA-91A4-811533FD52C6"
        #expect(BundledRowCorrection.corrected(try row(gtin, .srLegacy, "Confectionery Products")).dataType == .srLegacy)
        #expect(BundledRowCorrection.srLegacyFoodGroups.count == 25)
        // The id rule: a frozen FDC id moves even under an SR food group; the same group under any
        // other id stays; a non-compact id never parses to an FDC id at all.
        let chex = "00000000-0000-5000-8000-000000610514"
        #expect(BundledRowCorrection.corrected(try row(chex, .srLegacy, "Snacks")).dataType == .branded)
        #expect(BundledRowCorrection.corrected(try row(compact, .srLegacy, "Snacks")).dataType == .srLegacy)
        #expect(BundledRowCorrection.corrected(try row(chex, .survey, "Snacks")).dataType == .survey)
        #expect(BundledRowCorrection.compactSourceFDCID(try #require(UUID(uuidString: chex))) == 610_514)
        #expect(BundledRowCorrection.compactSourceFDCID(try #require(UUID(uuidString: gtin))) == nil)
    }

    // MARK: - (3) Identical-name collapse

    /// Three rows share a name: the typed list shows ONE, at the first one's rank, and it is the one
    /// whose nutrition can exist; the machine surfaces still see all three.
    @Test func typedSearchShowsOneRowPerName() throws {
        let broken = Self.food("Chocolate Chips, Chocolate", 15, "g", Macros(protein: 0, carbs: 67, fat: 27))
        let good = Self.food("Chocolate Chips, Chocolate", 15, "g", Macros(protein: 0, carbs: 10, fat: 4))
        let shouty = Self.food("CHOCOLATE CHIPS, CHOCOLATE", 15, "g", Macros(protein: 0, carbs: 60, fat: 30))
        let other = Self.food("Chocolate Chips, Semi-sweet", 15, "g", Macros(protein: 1, carbs: 10, fat: 4))
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([broken, good, shouty, other]))
        let machine = catalog.results(for: "chocolate chips", context: .machineGenerated)
        #expect(Set(machine.map(\.id)) == Set([broken.id, good.id, shouty.id, other.id]), "the machine surface sees every row")
        let groupRank = try #require(machine.firstIndex { $0.id != other.id })
        let otherRank = try #require(machine.firstIndex { $0.id == other.id })
        let typed = catalog.results(for: "chocolate chips", context: .userTyped)
        #expect(typed.map(\.id) == (groupRank < otherRank ? [good.id, other.id] : [other.id, good.id]),
                "one row for the name, at its first member's rank: \(typed.map(\.name))")
    }

    /// A person's own rows are never hidden and never hide: a user item and a logged catalog row
    /// both stay, even when a same-name twin is better.
    @Test func ownRowsAreNeverCollapsed() {
        let broken = Self.food("Chocolate Chips, Chocolate", 15, "g", Macros(protein: 0, carbs: 67, fat: 27))
        let good = Self.food("Chocolate Chips, Chocolate", 15, "g", Macros(protein: 0, carbs: 10, fat: 4))
        let mine = Self.food("Chocolate chips, chocolate", 15, "g", Macros(protein: 1, carbs: 9, fat: 5), source: .manual)
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([broken, good]))
        catalog.setUserItems([mine])
        #expect(Set(catalog.results(for: "chocolate chips", context: .userTyped).map(\.id)) == [mine.id, good.id])
        catalog.setUserItems([])
        catalog.setSearchHistory(FoodSearchHistory(weights: [broken.id: 3_000]))
        let logged = catalog.results(for: "chocolate chips", context: .userTyped).map(\.id)
        #expect(logged.first == broken.id, "the row this person logged keeps its history rank")
        #expect(logged.contains(good.id), "and does not hide its twin either")
    }

    /// The rule that picks the row: plausible nutrition, then a tap default that converts, then more
    /// readable household portions; a tie keeps the higher-ranked row.
    @Test func collapseKeepsTheRowThatWorks() {
        // A 4,000 ml serving is past the converter's bound, so no tap default resolves. (Its first form,
        // a cup and a teaspoon, converts since F1(b) reads agreeing volume portions.)
        let noConvert = Self.food("Garlic, raw", 4_000, "ml")
        var converts = Self.food("Garlic, raw", 100, "g")
        converts.portions = [FoodPortion(amount: 1, unit: "RACC", gramWeight: 85)]
        var richer = Self.food("Garlic, raw", 100, "g")
        richer.portions = [FoodPortion(amount: 1, unit: "tsp", gramWeight: 2.8), FoodPortion(amount: 1, unit: "slice", gramWeight: 3)]
        #expect(TypeaheadDuplicateCollapse.collapsing([noConvert, converts], limit: 6) { _ in false }.map(\.id) == [converts.id])
        #expect(TypeaheadDuplicateCollapse.collapsing([converts, richer], limit: 6) { _ in false }.map(\.id) == [richer.id])
        #expect(TypeaheadDuplicateCollapse.collapsing([converts, converts], limit: 6) { _ in false }.count == 1)
        #expect(TypeaheadDuplicateCollapse.collapsing([converts], limit: 0) { _ in false }.isEmpty)
        // A hand-picked recipe default keeps its group, before or after its richer twin (2026-12-02).
        #expect(TypeaheadDuplicateCollapse.collapsing([converts, richer], limit: 6, preferred: converts.id) { _ in false }
                    .map(\.id) == [converts.id])
        #expect(TypeaheadDuplicateCollapse.collapsing([richer, converts], limit: 6, preferred: converts.id) { _ in false }
                    .map(\.id) == [converts.id])
    }

    /// On the shipped catalog: "extra virgin olive oil" showed one product six times — every one of
    /// the 60 rows the scorer ranks for it is named exactly that — so the typed list is now that one
    /// product, once (followed by the next distinct products since roadmap G1 widened the collapse's
    /// window), while the resolver still sees the run. "chocolate chips" keeps a single
    /// "Chocolate Chips, Chocolate" (the report's three-row tie, §2.5).
    @Test func shippedDuplicateRunsCollapse() throws {
        let catalog = try Self.shippedCatalog()
        let typed = catalog.results(for: "extra virgin olive oil", context: .userTyped)
        // Roadmap G1: the collapse reads 180 ranked rows, so past the 60-row run the list fills with
        // the next distinct products ("… Blend", "…, Basil") instead of stopping at one row.
        #expect(typed.first?.name == "Extra Virgin Olive Oil")
        #expect(typed.filter { $0.name == "Extra Virgin Olive Oil" }.count == 1)
        #expect(Set(typed.map(\.name)).count == typed.count)
        #expect(typed.first.map(TypeaheadDuplicateCollapse.isPlausible) == true)
        let machine = catalog.results(for: "extra virgin olive oil", context: .machineGenerated)
        #expect(machine.count == 6 && machine.allSatisfy { $0.name == "Extra Virgin Olive Oil" },
                "the resolver/import surface is untouched")
        let chips = catalog.results(for: "chocolate chips", limit: 60, context: .userTyped)
        #expect(chips.filter { $0.name == "Chocolate Chips, Chocolate" }.count == 1)
    }

    // MARK: - (4) Rows with no carbohydrate figure, and carbohydrate below 0

    /// FDC ids of the Foundation rows whose source gives no carbohydrate, which the catalog stores as 0:
    /// 17 dry beans at 0 % moisture, ten vegetables and fruits, two juices and seedless watermelon.
    /// (Measured 2026-12-19 against USDA's `food_nutrient.csv`: it also gives none for two sticks of
    /// butter, 789828 and 790508, which have none to speak of and stay.)
    static let missingCarbohydrateFDCIDs = Set(747430...747446).union(2727577...2727587).union([2727589, 2747675])
    /// "Blackberries, raw", FDC 2727581: 8 kcal, beside two USDA rows with their 10 g of carbohydrate.
    static let carblessBlackberriesID = UUID(uuidString: "00000000-0000-5000-8000-000002727581")
    /// "Butter, stick, unsalted", FDC 789828.
    static let stickButterID = UUID(uuidString: "00000000-0000-5000-8000-000000789828")

    /// The rule names exactly those rows, over every reference row that ships.
    @Test func theRuleNamesExactlyTheRowsWithNoCarbohydrateFigure() throws {
        let catalog = try Self.shippedCatalog()
        let ids = catalog.referenceIndex().rows.map(\.reference.id)
        try #require(ids.count > 15_000)
        var named: Set<Int> = []
        // R2: batches over the fixed list of shipped reference rows.
        for start in stride(from: 0, to: ids.count, by: 400) {
            for row in catalog.items(ids: Array(ids[start..<min(start + 400, ids.count)])) {
                #expect(row.macros.carbs >= 0, "\(row.name) takes calories off")
                guard BundledRowCorrection.isMissingCarbohydrate(row) else { continue }
                named.insert(try #require(BundledRowCorrection.compactSourceFDCID(row.id), "\(row.name)"))
            }
        }
        #expect(named == Self.missingCarbohydrateFDCIDs && named.count == 30)
        #expect(!BundledRowCorrection.isMissingCarbohydrate(try Self.shipped(catalog, Self.stickButterID)))
    }

    /// A typed search offers none of them, in either order, and still answers with the food's own row.
    @Test(arguments: [
        ("blackberries raw", "Blackberries, raw"), ("shallots", "Shallots, raw"), ("tomatillos", "Tomatillos, raw"),
        ("rutabaga", "Rutabaga, raw"), ("napa cabbage", "Cabbage, napa, raw"), ("prune juice", "Prune juice, 100%"),
        ("watermelon", "Watermelon, raw"), ("navy beans", nil), ("dry beans", nil)
    ])
    func typedSearchLeavesOutRowsWithNoCarbohydrateFigure(query: String, answer: String?) throws {
        let catalog = try Self.shippedCatalog()
        for ranking in [FoodSearchRanking.standard, .ingredientIdentity] {
            let typed = catalog.results(for: query, limit: 40, context: .userTyped, ranking: ranking)
            #expect(!typed.isEmpty && !typed.contains { BundledRowCorrection.isMissingCarbohydrate($0) }, "\(query)")
            if let answer { #expect(typed.contains { $0.name == answer && $0.macros.carbs > 0 }, "\(query): \(typed.prefix(6).map(\.name))") }
        }
    }

    /// Only a typed search leaves one out, also for a person who logged or picked it before: it still
    /// resolves by id, so a logged meal and a saved recipe keep their food, and a machine-generated
    /// search still finds it. The person's own food is never judged.
    @Test func aRowWithNoCarbohydrateFigureStaysInEveryOtherPlace() throws {
        let catalog = try Self.shippedCatalog()
        let row = try Self.shipped(catalog, Self.carblessBlackberriesID)
        #expect(row.macros == Macros(protein: 2, carbs: 0, fat: 0), "what was logged counts as it did")
        #expect(catalog.items(ids: [row.id]).map(\.id) == [row.id])
        #expect(catalog.results(for: "blackberries raw", limit: 40, context: .machineGenerated).contains { $0.id == row.id })
        #expect(catalog.referenceIndex().rows.contains { $0.reference.id == row.id }, "the recipe reader's list has it")

        catalog.setSearchHistory(FoodSearchHistory(weights: [row.id: 3_000]))
        catalog.setSearchAliases(["blackberries raw": row.id])
        #expect(!catalog.results(for: "blackberries raw", limit: 40, context: .userTyped).contains { $0.id == row.id })
        #expect(catalog.results(for: "blackberries raw", context: .machineGenerated).first?.id == row.id, "their correction, as before")

        var mine = Self.food("Blackberries, raw, mine", source: .manual)
        mine.macros.carbs = 0
        mine.micronutrients.fiber = 5
        catalog.setUserItems([mine])
        #expect(catalog.results(for: "blackberries raw", limit: 40, context: .userTyped).contains { $0.id == mine.id })
    }

    /// The four raw meats USDA's subtraction left just under 0 read 0, and keep everything else.
    @Test(arguments: [(2_727_566, 18, 6), (2_727_568, 18, 11), (2_727_575, 23, 6), (2_727_576, 15, 36)])
    func carbohydrateBelowZeroReadsZero(fdcID: Int, protein: Int, fat: Int) throws {
        let id = UUID(uuidString: "00000000-0000-5000-8000-" + String(format: "%012d", fdcID))
        let row = try Self.shipped(try Self.shippedCatalog(), id)
        #expect(row.macros == Macros(protein: protein, carbs: 0, fat: fat), "\(row.name)")
    }
}
