// RecipeRowFoodPick.swift
// FernletDomainModel
//
// What a recipe editor row becomes when a food is picked for it (2026-12-18). Every pick used to put the
// food's own default amount in the row, so a line imported as "400 g" became "1 cup" when the person
// picked its food. The amount a line states is the recipe's, not the food's: it stays, and only a row
// that states none takes the default. Kept out of the view so the rule is tested without it.

import Foundation

nonisolated extension ManualRecipeIngredientInput {
    /// The amount a pick put in a row: the food's own default, not one the recipe or the person wrote.
    public struct DefaultAmount: Equatable, Sendable {
        let quantity: Double
        let unit: String
    }

    /// Whether the row states an amount of its own: a usable one that is neither the blank row's
    /// "1 serving" nor the default the last pick left untouched.
    private var statesAmount: Bool {
        guard quantity.isFinite, quantity > 0 else { return false }
        if portion != nil { return true }
        if let pickedDefault, pickedDefault == DefaultAmount(quantity: quantity, unit: unit) { return false }
        return !(quantity == 1 && RecipeUnit.normalized(unit) == .serving)
    }

    /// Binds the row to `food`, picked by the person, and forgets any earlier pick's search words.
    ///
    /// - A row that states an amount keeps it, whatever import it came from, also when the food cannot
    ///   weigh it: the editor then says so and asks, where a default would quietly count another amount.
    ///   Two amounts are read for the new food instead of copied: a named portion of the old one becomes
    ///   its grams (``droppingPortion()``), and a count follows `countedAmount(for:)`.
    /// - A row that states none gets the food's default (``FoodItem/preferredRecipeUnit``).
    /// - A saved recipe is always used by the serving: a stated amount is the share it is of what the
    ///   recipe Makes, and one serving where that does not say.
    ///
    /// - Parameter food: The food the person picked for the row.
    /// - Parameter recipe: The saved recipe behind `food`, when it is a recipe food.
    /// - Returns: The unit a saved recipe's amount is shown in; servings for any other food.
    @discardableResult
    public mutating func pick(_ food: FoodItem, recipe: RecipeDefinition? = nil) -> RecipeAmountUnit {
        let stated = statesAmount ? droppingPortion() : nil
        name = food.name
        selectedFoodItemId = food.id
        pickedForSearch = nil
        portion = nil
        pickedDefault = nil
        // A bound row counts its food's own alcohol; the row's unseen passenger is for an unbound row.
        seedManualGrams(food.exactMacros.carrying(alcohol: 0, fiber: 0))
        if food.isRecipeFood { return takeServings(of: recipe, stated: stated) }
        guard let stated else {
            let unit = food.preferredRecipeUnit
            takeDefault(food.defaultRecipeQuantity(for: unit), unit)
            return .servings
        }
        (quantity, unit, portion) = stated.countedAmount(for: food)
        return .servings
    }

    private mutating func takeDefault(_ amount: Double, _ amountUnit: RecipeUnit) {
        quantity = amount
        unit = amountUnit.rawValue
        pickedDefault = DefaultAmount(quantity: amount, unit: amountUnit.rawValue)
    }

    /// The stated amount as `food` is counted.
    ///
    /// "6 strawberries" reaches the row as 6 servings, and a serving of a reference food is 100 g: such a
    /// count is "6 each", as the importer leaves a count it cannot weigh. A food with a serving of its own
    /// (a package, a custom food) keeps it. A count word that is no unit ("2 stalks") is weighed by the
    /// food's portion of that name when it states one, or as servings of a food served in that word (a
    /// custom food saved from the row).
    private func countedAmount(for food: FoodItem) -> (Double, String, RecipePortionOption?) {
        guard let held = RecipeUnit.normalized(unit) else {
            let word = FoodItemSearch.normalized(unit)
            if word == FoodItemSearch.normalized(food.servingUnit), food.servingSize > 0 {
                return (quantity / food.servingSize, RecipeUnit.serving.rawValue, nil)
            }
            let words: Set<String> = [word, word + "s"]
            guard !word.isEmpty, quantity <= RecipeConversionLimits.maxCount,
                  let one = FoodPortionReader.one(of: words, size: nil, in: food.portions) else {
                return (quantity, unit, nil)
            }
            return (quantity, RecipeUnit.gram.rawValue, one.option)
        }
        let hasOwnServing = !food.source.isBundledReference || food.dataType == .branded
            || RecipeUnit.normalized(food.servingUnit) == .serving
        guard held == .serving, !hasOwnServing else { return (quantity, unit, nil) }
        return (quantity, RecipeUnit.each.rawValue, nil)
    }

    /// Puts the row on servings of `recipe`, and returns the unit to show them in.
    private mutating func takeServings(of recipe: RecipeDefinition?, stated: ManualRecipeIngredientInput?) -> RecipeAmountUnit {
        takeDefault(1, .serving)
        guard let stated, let held = RecipeUnit.normalized(stated.unit) else { return .servings }
        if held == .serving {
            quantity = min(stated.quantity, SharedRecipeLimits.maxQuantity)
            return .servings
        }
        guard let recipe, let makes = recipe.makes?.validated, let made = makes.recipeUnit, held.dimension == made.dimension,
              let used = held.baseAmount(for: stated.quantity), let one = made.baseAmount(for: 1), one > 0 else { return .servings }
        let shown = RecipeAmountUnit.makes(makes)
        let servings = used / one * shown.servingsPerUnit(of: recipe)
        guard servings.isFinite, servings > 0, servings <= SharedRecipeLimits.maxQuantity else { return .servings }
        quantity = servings
        return shown
    }
}
