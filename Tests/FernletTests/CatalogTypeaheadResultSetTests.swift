import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// Regression coverage for item 10's query binding and custom-food save gate.
struct CatalogTypeaheadResultSetTests {
    @Test func recipeIngredientCannotSelectOrSaveAStaleAppleRow() {
        let apple = Self.apple
        var results = settledAppleResults(apple)
        #expect(results.visibleMatches(for: "apple").first?.id == apple.id)

        let editedQuery = "apple zzznotfood"
        var savedFoodID: UUID?
        if let stalePick = results.selectable(apple, for: editedQuery) {
            savedFoodID = stalePick.id
        }
        #expect(results.visibleMatches(for: editedQuery).isEmpty)
        #expect(savedFoodID == nil)
        results.clear()
        #expect(results.visibleMatches(for: editedQuery).isEmpty)
    }

    @Test func aSpellingIsOfferedOnlyForTheSettledMissItAnswers() {
        var results = CatalogTypeaheadResultSet()
        results.bind([], to: "chobanni yogurt", suggestion: "chobani yogurt")
        #expect(results.visibleSuggestion(for: "chobanni yogurt") == "chobani yogurt")
        #expect(results.visibleSuggestion(for: "chobanni yogurts") == nil, "an edited field offers nothing stale")
        results.bind([Self.apple], to: "apple", suggestion: "apples")
        #expect(results.visibleSuggestion(for: "apple") == nil, "rows were found, so nothing is offered")
        results.bind([], to: "chobanni yogurt", suggestion: "chobani yogurt")
        results.clear()
        #expect(results.visibleSuggestion(for: "chobanni yogurt") == nil)
    }

    @Test func mealComposerCannotStageAStaleAppleRow() {
        let apple = Self.apple
        let results = settledAppleResults(apple)
        #expect(results.selectable(apple, for: "apple")?.id == apple.id)

        let editedQuery = "apple zzznotfood"
        let stagedFood = results.selectable(apple, for: editedQuery)
        #expect(results.visibleMatches(for: editedQuery).isEmpty)
        #expect(stagedFood == nil)
    }

    @Test func mealCorrectionCannotPoisonMemoryWithAStaleAppleRow() {
        let apple = Self.apple
        let results = settledAppleResults(apple)
        var correctionDraft = FoodSearchCorrectionDraft()

        let editedQuery = "apple zzznotfood"
        if let stalePick = results.selectable(apple, for: editedQuery) {
            correctionDraft.record(
                searchText: editedQuery,
                prefilledWith: "Wrong match",
                foodItemID: stalePick.id
            )
        }
        #expect(results.visibleMatches(for: editedQuery).isEmpty)
        #expect(correctionDraft.corrections.isEmpty)
    }

    @Test func absurdCustomFoodRoutesToReviewBeforeSaveAnyway() {
        let input = customInput(protein: 300, carbs: 500, fat: 300)
        #expect(input.macros.calories == 5_900)

        guard case .review(let report) = CatalogCustomFoodSaveGate.decision(for: input) else {
            Issue.record("a 5,900 kcal macro tuple bypassed the existing plausibility review")
            return
        }
        #expect(report.needsReview)
        #expect(report.advisories.count == 3)
    }

    @Test func ordinaryCustomFoodIsCleanAndSavesThroughExistingUpsert() {
        let input = customInput(protein: 18, carbs: 24, fat: 9)
        #expect(CatalogCustomFoodSaveGate.decision(for: input) == .save)

        var foodItems: [FoodItem] = []
        let saved = CustomIngredientUpsert.resolve(
            ingredient: input,
            in: &foodItems,
            verifiedAt: Date(timeIntervalSince1970: 1_779_664_800)
        )
        #expect(foodItems == [saved])
        #expect(saved.macros == input.macros)
    }

    /// Log meal after a pick: editing the field sets the picked row aside and lets the rows for the new
    /// words show, read from the text alone, with no write to clear the pick or the old rows (writing
    /// them from `onChange` dropped the last keystroke's search on the simulator).
    @Test func aPickedMealRowStepsAsideForNewWordsWithNoWrite() {
        let apple = Self.apple
        var results = settledAppleResults(apple)
        let pick = MealFieldPick(text: apple.name, value: apple)
        #expect(pick.current(for: apple.name)?.id == apple.id)

        // Select all, delete, retype: nothing clears the pick or the rows, and neither shows.
        #expect(pick.current(for: "").map(\.id) == nil)
        #expect(pick.current(for: "pear").map(\.id) == nil)
        #expect(results.visibleMatches(for: "pear").isEmpty)
        #expect(!results.isSettled(for: "pear"))

        // The search for the new words binds and shows; the pick stays aside.
        let pear = FoodItem(
            name: "Pear, raw", brandSource: nil, servingSize: 1, servingUnit: RecipeUnit.serving.rawValue,
            macros: Macros(protein: 1, carbs: 27, fat: 0), micronutrients: Micronutrients(), category: "fruit",
            source: .usda, lastVerified: nil, tags: ["pear"]
        )
        results.bind([pear], to: "pear")
        #expect(results.visibleMatches(for: "pear").map(\.id) == [pear.id])
        #expect(pick.current(for: "pear").map(\.id) == nil)
        #expect(pick.current(for: "Apple, raw ").map(\.id) == nil, "only the exact text it was picked for")
    }

    private func settledAppleResults(_ apple: FoodItem) -> CatalogTypeaheadResultSet {
        var results = CatalogTypeaheadResultSet()
        results.bind([apple], to: "  APPLE ")
        return results
    }

    private func customInput(protein: Double, carbs: Double, fat: Double) -> ManualRecipeIngredientInput {
        ManualRecipeIngredientInput(
            name: "House test food",
            quantity: 1,
            unit: RecipeUnit.serving.rawValue,
            protein: protein,
            carbs: carbs,
            fat: fat
        )
    }

    private static let apple = FoodItem(
        name: "Apple, raw",
        brandSource: nil,
        servingSize: 1,
        servingUnit: RecipeUnit.serving.rawValue,
        macros: Macros(protein: 0, carbs: 25, fat: 0),
        micronutrients: Micronutrients(),
        category: "fruit",
        source: .usda,
        lastVerified: nil,
        tags: ["apple"]
    )
}
