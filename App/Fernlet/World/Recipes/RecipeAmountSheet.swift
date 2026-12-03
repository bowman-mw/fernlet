import FernletDomainModel
import FernletScoring
import FernletUI
import SwiftUI

/// "Other…" was tapped for a recipe or product: the amount sheet to open.
struct AmountRequest: Identifiable {
    /// What the sheet is about.
    enum Item {
        case recipe(RecipeDefinition)
        case product(FoodItem)
    }

    let id = UUID()
    let item: Item
    /// The amount chosen so far.
    let initial: ChosenAmount
    /// The meal it will be filed under unless the sheet's own pick changes it.
    let mealType: MealType
    /// The yield a recipe was just cooked at.
    var cookedServings: Int?
    /// Whether the sheet may ask what the whole dish weighs: not where the pot may hold another yield than
    /// the one it would divide by.
    var asksWeight = true

    /// A recipe's: filed as Auto would file it (slot words in its name first, then the clock).
    static func recipe(
        _ recipe: RecipeDefinition, initial: ChosenAmount, cookedServings: Int? = nil, asksWeight: Bool = true
    ) -> AmountRequest {
        AmountRequest(item: .recipe(recipe), initial: initial, mealType: MealParser.classifyMealType(recipe.name),
                      cookedServings: cookedServings, asksWeight: asksWeight)
    }

    /// A product's.
    static func product(_ product: FoodItem, initial: ChosenAmount) -> AmountRequest {
        AmountRequest(item: .product(product), initial: initial, mealType: MealParser.classifyMealType(product.name))
    }
}

/// The amount sheet for a logged recipe or product: the amount, the meal, and Log. A dish weighed here is
/// kept with its recipe.
struct RecipeAmountSheet: View {
    var store: FernletStore
    let request: AmountRequest
    let onCancel: () -> Void
    let onLog: (LoggedAmount, MealType) -> Void

    var body: some View {
        HowMuchSheet(question: question, onWeighed: keepWeight, onCancel: onCancel) { amount, mealType in
            onLog(amount, mealType ?? request.mealType)
        }
        .fernletSheet()
    }

    private var question: HowMuchQuestion {
        switch request.item {
        case .recipe(let recipe):
            store.howMuchQuestion(for: recipe, initial: request.initial, mealType: request.mealType,
                                  cookedServings: request.cookedServings, asksWeight: request.asksWeight)
        case .product(let product):
            store.howMuchQuestion(for: product, initial: request.initial, mealType: request.mealType)
        }
    }

    private func keepWeight(_ measure: ServingMeasure) {
        guard case .recipe(let recipe) = request.item else { return }
        store.keepServingMeasure(measure, of: recipe)
    }
}
