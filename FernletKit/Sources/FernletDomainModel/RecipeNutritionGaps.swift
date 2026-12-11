// RecipeNutritionGaps.swift
// FernletDomainModel
//
// Recipe lines saved with no nutrition (owner decision 2026-11-15, AI recipe paste-and-parse): a
// pasted line nothing matched ("salt and pepper to taste", "1 cup dragonfruit sauce") saves as a
// custom ingredient with zero macros, and the recipe's totals say they are low until every such line
// has a food or its own macros. Counted from what is already stored — no new field travels.
//
// Since 2026-12-02 (owner) a line bound to a food that cannot weigh its amount ("1 cup gouda" on a row
// with no cup) saves too, adds nothing to the totals and counts here, as does a line whose food is gone.
// Herbs, spices, salt and pepper never count (`RecipeSeasonings`).

import Foundation

extension FoodItem {
    /// The categories a recipe's own lines are saved under: an editor custom ingredient
    /// (``CustomIngredientUpsert``) and a line of a recipe shared in (paste text, nearby, Messages).
    static let recipeLineCategories: Set<String> = ["custom ingredient", "recipe ingredient"]

    /// A recipe's own line saved with no protein, carbs or fat (its typed tenths of a gram, so a
    /// 0.4 g line is not "none"). A line that carries alcohol counts its calories, so it is not
    /// "none" either: a spirit turned to manual nutrition is three zeros and its alcohol.
    public var isCustomIngredientWithoutNutrition: Bool {
        guard source == .manual, FoodItem.recipeLineCategories.contains(category) else { return false }
        let grams = exactMacros
        return grams.protein <= 0 && grams.carbs <= 0 && grams.fat <= 0 && grams.alcohol <= 0
    }
}

extension RecipeIngredient {
    /// Whether `foodItem` can weigh this line's amount, so the line adds its nutrition to the recipe.
    public func isWeighed(by foodItem: FoodItem) -> Bool {
        servingConversion(using: foodItem) != nil
    }
}

/// Counts a recipe's lines that carry no nutrition yet, so its totals can say they are low: stored
/// lines whose food is a zero-macro custom or shared-in ingredient, is gone, or cannot weigh the amount,
/// and editor rows that would save that way. Seasonings never count (``RecipeSeasonings``). Pure
/// counting over what is already stored; nothing new is persisted or sent.
public nonisolated enum RecipeNutritionGaps {
    /// The lines of `recipe` that add no nutrition to its totals, in their stored order. `foodItems` is
    /// the recipe's own foods (`FoodCatalog.items(forRecipe:)`); a line whose food is not among them
    /// counts, because nothing is added for it. Empty for a web import, whose numbers are its page's.
    public static func uncountedLines(in recipe: RecipeDefinition, foodItems: [FoodItem]) -> [RecipeIngredient] {
        guard recipe.webImport == nil else { return [] }
        let byID = Dictionary(foodItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return recipe.ingredients.filter { line in
            guard let food = byID[line.foodItemId] else { return true }
            return leavesTotalsLow(food, isWeighed: line.isWeighed(by: food), quantity: line.quantity, unit: line.unit)
        }
    }

    /// How many lines of `recipe` add no nutrition (``uncountedLines(in:foodItems:)``).
    public static func linesWithoutNutrition(in recipe: RecipeDefinition, foodItems: [FoodItem]) -> Int {
        uncountedLines(in: recipe, foodItems: foodItems).count
    }

    /// Recipe-editor rows that would save without nutrition. A named row bound to no food counts when no
    /// macros are typed and no alcohol is carried (``ManualRecipeIngredientInput/alcohol``); a row bound
    /// to one of `foodItems` counts as its saved line will. A row bound to a food that is not among them
    /// is not counted: it cannot be saved (``RecipeSaveBlock``).
    public static func rowsWithoutNutrition(_ rows: [ManualRecipeIngredientInput], foodItems: [FoodItem] = []) -> Int {
        rows.reduce(0) { count, row in count + (isWithoutNutrition(row, foodItems: foodItems) ? 1 : 0) }
    }

    /// Whether one editor row would save without nutrition (``rowsWithoutNutrition(_:foodItems:)``).
    private static func isWithoutNutrition(_ row: ManualRecipeIngredientInput, foodItems: [FoodItem]) -> Bool {
        guard !row.trimmedName.isEmpty else { return false }
        if row.selectedFoodItemId != nil {
            guard let food = row.selectedFoodItem(in: foodItems) else { return false }
            let line = row.recipeLine(for: food)
            return leavesTotalsLow(food, isWeighed: line.isWeighed(by: food), quantity: line.quantity, unit: line.unit)
        }
        let grams = row.preciseMacros
        return grams.protein <= 0 && grams.carbs <= 0 && grams.fat <= 0 && grams.alcohol <= 0
            && !RecipeSeasonings.isSeasoning(named: row.trimmedName, amount: RecipeCountsNothing.amount(row.quantity, unit: row.unit, of: row.trimmedName))
    }

    /// Whether a line of `food` leaves the totals low: it is not weighed, or its food has no nutrition
    /// to add, and it is not a seasoning in so much of it.
    private static func leavesTotalsLow(_ food: FoodItem, isWeighed: Bool, quantity: Double, unit: String) -> Bool {
        guard !isWeighed || food.isCustomIngredientWithoutNutrition else { return false }
        return !RecipeSeasonings.isSeasoning(food, amount: RecipeCountsNothing.amount(quantity, unit: unit, of: food.name))
    }
}
