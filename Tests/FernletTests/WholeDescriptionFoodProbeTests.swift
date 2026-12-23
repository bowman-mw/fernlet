import Foundation
import Testing
import AIProviders
import FernletDomainModel
import FoodCatalog
@testable import Fernlet

/// End-to-end and population gates for research §26 item 1.12's pre-decomposition probe.
///
/// The measurement population is the owning 57-query search corpus plus its 32-query resolver bank.
/// Search/candidate APIs keep their existing pins; this suite separately pins every query on which
/// the new resolver-only branch fires, so a new short-circuit cannot be silently rebaselined.
@MainActor
struct WholeDescriptionFoodProbeTests {
    private struct Pin: Equatable {
        let query: String
        let name: String
        let score: Int
        let grams: Double
        let unmatched: [String]
    }

    /// Fix round F2 (food search review 2026-11-29, built 2026-11-30): the probe takes the row a search
    /// for the food LEADS with, or nothing. It used to walk down the list to the first row that stated
    /// the typed unit at the floor, which is how "two slices of pizza" logged a frozen thin-crust pizza
    /// and "a slice of pizza" a chain's pan pizza. The leading row is accepted at the 368 floor, or
    /// beneath it when it is the plain food for the words (`FoodPlainness.isPlainAnswer`): the
    /// hand-picked cheese pizza scores 114 for "cheese pizza" and white toast 116 for "toast". A typed
    /// slice reads USDA's "piece, NFS" (119 g) on a food that states pieces.
    private static let populationPins = [
        Pin(query: "cheese pizza slice", name: "Pizza, cheese, from restaurant or fast food, NS as to type of crust",
            score: 114, grams: 119, unmatched: []),
        Pin(query: "costco cheese pizza slice", name: "Pizza, cheese, from restaurant or fast food, NS as to type of crust",
            score: 114, grams: 119, unmatched: ["costco"]),
        Pin(query: "cup of coffee", name: "Coffee, NS as to type", score: 809, grams: 240, unmatched: []),
        Pin(query: "piece of chicken", name: "Chicken breast, roasted",
            score: 809, grams: 174, unmatched: []),
        Pin(query: "slice of toast", name: "Bread, white, commercially prepared, toasted", score: 116, grams: 22, unmatched: []),
        Pin(query: "two slices of pizza", name: "Pizza, cheese, from restaurant or fast food, NS as to type of crust",
            score: 803, grams: 238, unmatched: [])
    ]

    @Test func measuredHighFloorAndCompleteFiredPopulationArePinned() throws {
        #expect(FoodItemSearch.confidentBindScore == 368, "the shared calibrated floor matches the probe boundary")
        #expect(WholeDescriptionFoodProbe.acceptanceScore == 368, "narrow probe floor")
        #expect(FoodSearchCorpusTests.corpus.count == 57)
        #expect(FoodSearchCorpusTests.resolverBank.count == 32)
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount == FoodSearchCorpusTests.loadedRowCount)

        var queries = FoodSearchCorpusTests.corpus.map(\.query)
        queries.append(contentsOf: FoodSearchCorpusTests.resolverBank.map(\.query))
        let uniqueQueries = Array(Set(queries)).sorted()
        let fired = uniqueQueries.compactMap { query -> Pin? in
            guard let match = WholeDescriptionFoodProbe.match(description: query, catalog: catalog) else {
                return nil
            }
            return Pin(query: query, name: match.item.name, score: match.score,
                       grams: match.grams, unmatched: match.unmatchedItems)
        }
        #expect(fired == Self.populationPins)
    }

    /// The leading row or nothing (fix round F2, 2026-11-30). This test used to measure which wrong
    /// rows a 250 floor would let the probe WALK to ("slice of toast" reached frozen French toast at
    /// 309, "cup of coffee" a breakfast blend at 306). The walk is gone, so the same three queries now
    /// answer with the row a search leads with, and the floor only guards a leader that is not the
    /// plain food.
    @Test func theProbeTakesTheLeadingRowOrNothing() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount == FoodSearchCorpusTests.loadedRowCount)
        let toast = try #require(WholeDescriptionFoodProbe.match(description: "slice of toast", catalog: catalog))
        #expect(toast.item.name == "Bread, white, commercially prepared, toasted")
        #expect(toast.score == 116 && toast.grams == 22, "the plain answer stands beneath the 368 floor")
        let coffee = try #require(WholeDescriptionFoodProbe.match(description: "cup of coffee", catalog: catalog))
        #expect(coffee.item.name == "Coffee, NS as to type")
        #expect(coffee.score == 809 && coffee.grams == 240)
        let chicken = try #require(WholeDescriptionFoodProbe.match(description: "piece of chicken", catalog: catalog))
        #expect(chicken.item.name == "Chicken breast, roasted")
        #expect(chicken.score == 809)
        #expect(chicken.grams == 174)
        #expect(WholeDescriptionFoodProbe.match(description: "cheese pizza", catalog: catalog) == nil,
                "a typed compatible unit is mandatory")
        #expect(WholeDescriptionFoodProbe.match(description: "101 slices of pizza", catalog: catalog) == nil,
                "quantity growth is bounded")
        let pizza = try measuredMatch(
            "cheese pizza slice", floor: WholeDescriptionFoodProbe.acceptanceScore, catalog: catalog
        )
        #expect(pizza.score == 114, "under the floor, and accepted as the hand-picked cheese pizza")
        #expect(pizza.item.name == "Pizza, cheese, from restaurant or fast food, NS as to type of crust")
        #expect(pizza.portion.unit == "piece, NFS", "a typed slice reads USDA's default piece")
    }

    @Test func realSliceAndPieceServingBasesNeverTreatGramsAsServings() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount == FoodSearchCorpusTests.loadedRowCount)
        let toast = try #require(WholeDescriptionFoodProbe.match(
            description: "french toast slice", catalog: catalog
        ))
        let pizza = try #require(WholeDescriptionFoodProbe.match(
            description: "breakfast pizza piece", catalog: catalog
        ))
        // F1 (2026-11-29): the bare row, "French toast, NFS" (a 65 g slice), leads "French toast, frozen".
        #expect(toast.item.name == "French toast, NFS")
        #expect(toast.grams == 65)
        #expect(toast.ingredientQuantity == 1)
        #expect(toast.ingredientUnit == "slice")
        #expect(pizza.item.name == "Breakfast pizza with egg")
        #expect(pizza.grams == 151)
        #expect(pizza.ingredientQuantity == 1)
        #expect(pizza.ingredientUnit == "piece")
        let toastMeal = try probeMeal(toast, description: "french toast slice")
        let pizzaMeal = try probeMeal(pizza, description: "breakfast pizza piece")

        try assertExactBasisMeal(toastMeal, item: toast.item, quantity: 1, unit: "slice")
        try assertExactBasisMeal(pizzaMeal, item: pizza.item, quantity: 1, unit: "piece")
        #expect(toastMeal.componentSnapshots.first?.quantity != 65, "the 65 g mapping is not 65 servings")
        #expect(pizzaMeal.componentSnapshots.first?.quantity != 151, "the 151 g mapping is not 151 servings")
        #expect(toastMeal.calories == toast.item.calories)
        #expect(pizzaMeal.calories == pizza.item.calories)
    }

    @Test func unsafeDirectRetailerCandidateCannotFallBackToSafeStrippedRow() throws {
        let unsafe = syntheticFood(
            name: "Costco Safe Toast", servingSize: 1, servingUnit: "tray",
            macros: Macros(protein: 4, carbs: 18, fat: 2),
            micros: Micronutrients(fiber: 2),
            portion: FoodPortion(amount: 1, unit: "slice", gramWeight: 60)
        )
        let safe = syntheticFood(
            name: "Safe Toast", servingSize: 100, servingUnit: "g",
            macros: Macros(protein: 7, carbs: 30, fat: 3),
            micros: Micronutrients(fiber: 3),
            portion: FoodPortion(amount: 1, unit: "slice", gramWeight: 60)
        )
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([unsafe, safe]))
        let directRows = catalog.scoredResults(for: "costco safe toast", limit: 2)
        let strippedRows = catalog.scoredResults(for: "safe toast", limit: 2)
        #expect(directRows.first?.item.id == unsafe.id)
        #expect((directRows.first?.score ?? 0) >= WholeDescriptionFoodProbe.acceptanceScore)
        #expect(strippedRows.first?.item.id == safe.id)
        #expect(DishTemplateLexicon.unaccountedBrandChips(
            itemName: "costco safe toast slice", matchedKey: ""
        ) == ["costco"])
        let generic = try #require(WholeDescriptionFoodProbe.match(
            description: "safe toast slice", catalog: catalog
        ))
        #expect(generic.item.id == safe.id, "the stripped query has a safe answer in isolation")
        #expect(generic.ingredientQuantity == 1)
        #expect(generic.ingredientUnit == RecipeUnit.slice.rawValue)
        #expect(WholeDescriptionFoodProbe.match(
            description: "costco safe toast slice", catalog: catalog
        ) == nil, "unsafe direct row must abort instead of masking through retailer stripping")
    }

    @Test func nonUnitPortionAmountsAndFractionalCountsScaleInTrueBasis() throws {
        let slice = syntheticFood(
            name: "Test toast", servingSize: 2, servingUnit: "slices",
            macros: Macros(protein: 8, carbs: 40, fat: 12),
            micros: Micronutrients(fiber: 4, sodium: 200),
            portion: FoodPortion(amount: 2, unit: "slice", gramWeight: 120)
        )
        let piece = syntheticFood(
            name: "Test breakfast pizza", servingSize: 1, servingUnit: "piece",
            macros: Macros(protein: 20, carbs: 10, fat: 8),
            micros: Micronutrients(iron: 2, sodium: 300),
            portion: FoodPortion(amount: 1, unit: "pieces", gramWeight: 151)
        )
        let sliceMeal = try basisMeal(item: slice, unit: "slice", quantity: 1.5, type: .breakfast)
        let pieceMeal = try basisMeal(item: piece, unit: "piece", quantity: 0.5, type: .breakfast)

        #expect(sliceMeal.componentSnapshots.first?.quantity == 1.5)
        #expect(sliceMeal.componentSnapshots.first?.unit == "slices")
        #expect(sliceMeal.macros == Macros(protein: 6, carbs: 30, fat: 9, fiber: 3))
        #expect(sliceMeal.micronutrientSnapshot.fiber == 3)
        #expect(sliceMeal.micronutrientSnapshot.sodium == 150)
        #expect(sliceMeal.calories == 219, "225 before its 3 g of fibre counted 2 kcal a gram, not 4")
        #expect(pieceMeal.componentSnapshots.first?.quantity == 0.5)
        #expect(pieceMeal.componentSnapshots.first?.unit == "piece")
        #expect(pieceMeal.macros == Macros(protein: 10, carbs: 5, fat: 4))
        #expect(pieceMeal.micronutrientSnapshot.iron == 1)
        #expect(pieceMeal.micronutrientSnapshot.sodium == 150)
        #expect(pieceMeal.calories == 96)
    }

    @Test func servingBasisRejectsInvalidNonfiniteUnsupportedAndOverflowInputs() {
        let item = syntheticFood(
            name: "Safe toast", servingSize: 1, servingUnit: "slice",
            macros: Macros(protein: 4, carbs: 18, fat: 2),
            micros: Micronutrients(fiber: 2),
            portion: FoodPortion(amount: 1, unit: "slice", gramWeight: 60)
        )
        let portion = item.portions[0]
        let invalidQuantities: [Double] = [0, -1, .nan, .infinity, -.infinity]
        for quantity in invalidQuantities {
            #expect(WholeDescriptionFoodProbe.servingBasis(
                item: item, portion: portion, quantity: quantity
            ) == nil)
        }
        for invalid in invalidPortions() {
            #expect(WholeDescriptionFoodProbe.servingBasis(
                item: item, portion: invalid, quantity: 1
            ) == nil)
        }
        var invalidItem = item
        invalidItem.servingSize = .greatestFiniteMagnitude
        #expect(WholeDescriptionFoodProbe.servingBasis(
            item: invalidItem, portion: portion, quantity: 1
        ) == nil)
        invalidItem = item
        invalidItem.servingUnit = "tray"
        #expect(WholeDescriptionFoodProbe.servingBasis(
            item: invalidItem, portion: portion, quantity: 1
        ) == nil, "an unsupported non-matching basis fails closed")
        let unsupportedCatalog = FoodCatalog(
            source: InMemoryBundledFoodSource([invalidItem])
        )
        #expect(WholeDescriptionFoodProbe.match(
            description: "safe toast slice", catalog: unsupportedCatalog
        ) == nil, "the whole-description probe must fail closed before later tiers")
        let overflow = FoodPortion(amount: 1, unit: "slice", gramWeight: .greatestFiniteMagnitude)
        #expect(WholeDescriptionFoodProbe.servingBasis(
            item: item, portion: overflow, quantity: 2
        ) == nil)
    }

    @Test func retailerFallbackSurfacesVerbatimChipAndScalesTypedCount() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount == FoodSearchCorpusTests.loadedRowCount)
        let branded = try #require(WholeDescriptionFoodProbe.match(
            description: "CostCo cheese pizza slice", catalog: catalog
        ))
        // Fix round F2 (2026-11-30): the generic restaurant cheese pizza, one 119 g piece. It was
        // PIZZA HUT's pan pizza (a 100 g slice), the first slice-stating row the old walk reached.
        #expect(branded.item.name == "Pizza, cheese, from restaurant or fast food, NS as to type of crust")
        #expect(branded.portion.unit == "piece, NFS")
        #expect(branded.grams == 119)
        #expect(branded.unmatchedItems == ["CostCo"], "surface the user's bytes, not lexicon casing")

        let counted = try #require(WholeDescriptionFoodProbe.match(
            description: "two slices of pizza", catalog: catalog
        ))
        #expect(counted.grams == 238, "two 119 g pieces of the restaurant cheese pizza (fix round F2)")
        #expect(counted.unmatchedItems.isEmpty)

        let fractional = try #require(WholeDescriptionFoodProbe.match(
            description: "1.5 slices of pizza", catalog: catalog
        ))
        #expect(fractional.grams == 178.5)
        #expect(fractional.ingredientQuantity == 1.5)
        #expect(fractional.ingredientUnit == RecipeUnit.piece.rawValue, "the food's own basis is a piece")
    }

    @Test func realQuickLogPathShortCircuitsToOnePortionBeforeDecomposition() async throws {
        let store = makeTestStore(foodCatalog: FoodCatalog.bundled())
        try #require(store.settings.aiStatus == AIStatus.off)
        try #require(store.foodCatalog.bundledCount == FoodSearchCorpusTests.loadedRowCount)
        let match = try #require(WholeDescriptionFoodProbe.match(
            description: "costco cheese pizza slice", catalog: store.foodCatalog
        ))

        let resolution = await store.resolveMeals(from: "costco cheese pizza slice", type: .dinner)
        #expect(resolution.meals.count == 1)
        #expect(resolution.createdRecipes.isEmpty)
        #expect(resolution.suggestedRecipe == nil)
        #expect(!resolution.isFallback)
        #expect(resolution.confidence == .low)
        #expect(resolution.unmatchedItems == ["costco"])
        #expect(resolution.needsReview)
        let meal = try #require(resolution.meals.first)
        #expect(meal.name == "Costco Cheese Pizza Slice")
        #expect(meal.mealType == .dinner)
        #expect(meal.mealSource == .manual)
        #expect(meal.source == MealLogSource.manual)
        #expect(meal.quality == .ok)
        #expect(meal.confidence == MealConfidence.roughEstimate.token)
        // Fix round F2 (2026-11-30): one 119 g piece of the restaurant cheese pizza, 316 kcal (it was
        // PIZZA HUT's 100 g pan slice, 285). 312 since 2026-12-19: its 2 g of fibre count 2 kcal each, not 4. The row's nutrients are per 100 g, so the meal's are scaled.
        #expect(meal.note == "Matched locally from food selection: 1 piece Pizza, cheese, from restaurant or fast food, NS as to type of crust.")
        #expect(meal.macros == Macros(protein: 13, carbs: 39, fat: 12, fiber: 2))
        #expect(meal.macroSnapshot == meal.macros)
        #expect(meal.calorieSnapshot == 312)
        #expect(meal.calories == 312)
        #expect(abs((meal.micronutrientSnapshot.fiber ?? 0) - (match.item.micronutrients.fiber ?? 0) * 1.19) < 0.01)
        try #require(meal.componentSnapshots.count == 1)
        let component = try #require(meal.componentSnapshots.first)
        #expect(component.foodItemId == match.item.id)
        #expect(component.name == "Pizza, cheese, from restaurant or fast food, NS as to type of crust")
        #expect(component.quantity == 1)
        #expect(component.unit == RecipeUnit.piece.rawValue)
        #expect(component.macros == meal.macros)
        #expect(component.micronutrients == meal.micronutrientSnapshot)

        let unbranded = await store.resolveMeals(from: "cheese pizza slice", type: .lunch)
        #expect(unbranded.confidence == .high)
        #expect(unbranded.unmatchedItems.isEmpty)
        #expect(!unbranded.needsReview)
        #expect(unbranded.meals.first?.componentSnapshots.count == 1)
        #expect(unbranded.meals.first?.confidence == MealConfidence.foodMatch.token)
        #expect(unbranded.meals.first?.source == MealLogSource.manual)
        #expect(unbranded.meals.first?.mealType == .lunch)
    }

    private func measuredMatch(
        _ description: String,
        floor: Int,
        catalog: FoodCatalog
    ) throws -> WholeDescriptionFoodProbe.Match {
        try #require(WholeDescriptionFoodProbe.compatibleMatch(
            description: description, catalog: catalog, minimumScore: floor
        ))
    }

    private func basisMeal(
        item: FoodItem,
        unit: String,
        quantity: Double,
        type: MealType
    ) throws -> Meal {
        let portion = try #require(item.portions.first(where: {
            FoodItemSearch.normalized($0.unit).contains(unit)
        }))
        let match = try #require(WholeDescriptionFoodProbe.safeMatch(
            item: item, score: 800, portion: portion, quantity: quantity
        ))
        let resolution = try #require(MealResolutionService.probeResolution(
            match, description: item.name, type: type
        ))
        return try #require(resolution.meals.first)
    }

    private func probeMeal(
        _ match: WholeDescriptionFoodProbe.Match,
        description: String
    ) throws -> Meal {
        let resolution = try #require(MealResolutionService.probeResolution(
            match, description: description, type: .breakfast
        ))
        return try #require(resolution.meals.first)
    }

    private func assertExactBasisMeal(
        _ meal: Meal,
        item: FoodItem,
        quantity: Double,
        unit: String
    ) throws {
        let component = try #require(meal.componentSnapshots.first)
        #expect(component.quantity == quantity)
        #expect(component.unit == unit)
        #expect(component.macros == item.macros.scaled(by: quantity / item.servingSize))
        #expect(component.micronutrients == item.micronutrients.scaled(by: quantity / item.servingSize))
        #expect(meal.macros == component.macros)
        #expect(meal.macroSnapshot == component.macros)
        #expect(meal.micronutrientSnapshot == component.micronutrients)
        #expect(meal.source == MealLogSource.manual)
        #expect(meal.mealSource == .manual)
    }

    private func syntheticFood(
        name: String,
        servingSize: Double,
        servingUnit: String,
        macros: Macros,
        micros: Micronutrients,
        portion: FoodPortion
    ) -> FoodItem {
        FoodItem(
            name: name,
            servingSize: servingSize,
            servingUnit: servingUnit,
            macros: macros,
            micronutrients: micros,
            category: "Test food",
            source: .usda,
            tags: ["test"],
            portions: [portion]
        )
    }

    private func invalidPortions() -> [FoodPortion] {
        [
            FoodPortion(amount: 0, unit: "slice", gramWeight: 60),
            FoodPortion(amount: -1, unit: "slice", gramWeight: 60),
            FoodPortion(amount: .nan, unit: "slice", gramWeight: 60),
            FoodPortion(amount: .infinity, unit: "slice", gramWeight: 60),
            FoodPortion(amount: 1, unit: "slice", gramWeight: 0),
            FoodPortion(amount: 1, unit: "slice", gramWeight: .nan),
            FoodPortion(amount: 1, unit: "slice", gramWeight: .infinity)
        ]
    }
}
