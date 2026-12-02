// RecipeSaveBlock.swift
// FernletDomainModel
//
// Why the recipe editor's Save is still off (owner, 2026-12-02). Until then one ingredient whose amount
// could not be weighed kept Save off with no reason shown; such a row now saves with no nutrition and
// counts in "Totals are low" (`RecipeNutritionGaps`), and whatever still blocks is named on the sheet.

import Foundation

/// The first thing that keeps a recipe draft from saving, in the order the sheet asks for them.
public nonisolated enum RecipeSaveBlock: Equatable, Sendable {
    /// The recipe has no name.
    case missingName
    /// No ingredient row has a name.
    case missingIngredient
    /// A row bound to a food cannot be saved as it stands (``holdsUsableFood(_:foodItems:)``); its name.
    case row(name: String)

    /// What keeps a draft named `name` with `rows` from saving, or nil when it may. `foodItems` are the
    /// foods the rows are bound to.
    public static func first(
        name: String, rows: [ManualRecipeIngredientInput], foodItems: [FoodItem]
    ) -> RecipeSaveBlock? {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .missingName }
        let named = rows.filter { !$0.trimmedName.isEmpty }
        guard !named.isEmpty else { return .missingIngredient }
        guard let stuck = named.first(where: { !holdsUsableFood($0, foodItems: foodItems) }) else { return nil }
        return .row(name: stuck.trimmedName)
    }

    /// Whether a row saves as the line it shows. A hand-typed row always does. A bound row needs its
    /// food, a positive amount and a unit: without them the save would turn it into another food (its
    /// per-serving grams as the whole line's) or another amount. An amount the food cannot weigh is
    /// kept exactly as it is, so it does not block.
    public static func holdsUsableFood(_ row: ManualRecipeIngredientInput, foodItems: [FoodItem]) -> Bool {
        guard row.selectedFoodItemId != nil else { return true }
        return row.selectedFoodItem(in: foodItems) != nil && row.quantity.isFinite && row.quantity > 0
            && !row.unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
