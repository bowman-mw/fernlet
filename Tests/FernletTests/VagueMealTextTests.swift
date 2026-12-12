import Foundation
import Testing
import AIContext
import FernletDomainModel
import FoodCatalog
@testable import Fernlet

/// Text that names no food ("leftovers"): from iOS 27 on the model answers it with no component
/// (2026-12-12), and the rungs below it never log a guess by themselves.
@MainActor
struct VagueMealTextTests {
    nonisolated static let vague = [
        "leftovers", "dinner out", "takeaway", "a quick bite", "something quick after work", "a healthy bowl",
        "lunch", "lunch at the office", "dinner", "food"
    ]

    /// With no model, every one of them stops at the review sheet.
    @Test(arguments: vague) func aVagueTextWaitsForReview(_ text: String) async throws {
        let store = makeTestStore(foodCatalog: FoodCatalog.probeBundled())
        try #require(store.settings.aiStatus == AIStatus.off)
        let resolution = await store.resolveMeals(from: text)
        #expect(resolution.needsReview, "\(text) logged \(resolution.meals.map(\.name)), \(resolution.meals.flatMap(\.componentSnapshots).map(\.name))")
    }

    #if canImport(FoundationModels)
    /// An answer with no component is no meal. On the iOS 27 wording, which asks for one, it says that no food
    /// was named, and the model that must pick from a list is not asked next.
    @Test func noComponentsMeansNoFoodNamed() {
        let empty = FoundationDishDecomposition27(name: "Leftovers", mealType: "Auto", components: [], overallConfidence: "high").decomposition
        let resolved = MealDecompositionResolver.resolve(
            from: empty, payload: .init(mealDescription: "leftovers", fallbackMealType: nil), catalog: FoodCatalog.bundled())
        #expect(resolved == nil)
        #expect(Self.kind(.init(empty, resolved: nil, wording: .namedFoods)) == "noFoodNamed")
        #expect(Self.kind(.init(empty, resolved: nil, wording: .mainFoods)) == "nothing")
        var junk = empty
        junk.components = [.init(ingredient: "zzqx", preparation: "none", grams: 10, confidence: "low", explicitlyStated: false)]
        #expect(Self.kind(.init(junk, resolved: nil, wording: .namedFoods)) == "nothing", "a food nothing bound goes on to the next rung")
    }

    private static func kind(_ answer: FoundationDishDecompositionModel.Answer) -> String {
        switch answer {
        case .meal: "meal"
        case .noFoodNamed: "noFoodNamed"
        case .nothing: "nothing"
        }
    }
    #endif
}
