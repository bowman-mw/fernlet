//
//  GroceryListComposer.swift
//  Fernlet
//
//  F3 — grocery list (decision §11.3). The app-target glue between the recipe stores and the pure,
//  below-the-wall `GroceryAggregation` engine: it does the catalog resolution the engine deliberately
//  refuses to do (§4.2), applies the F4 "cook for N" scaling, and routes web-imports through the
//  shipped both-shapes unifier `DataExportBuilder.recipeIngredientLines`. No persistence lives here —
//  the generated list is one-shot share text (check-off happens in Notes/Reminders). The only
//  persisted state is the weekly PLAN, which rides `FernletDay.plannedRecipeIDs` (Phase B).
//

import Foundation
import FernletDomainModel
import FernletHousehold
import FoodCatalog

extension FernletStore {
    /// One recipe the user picked for a shopping list, with an optional "cook for N" yield override
    /// fed through the F4 scaling engine. `yieldOverride == nil` uses the recipe's stored servings.
    struct GrocerySelection: Equatable {
        var recipe: RecipeDefinition
        var yieldOverride: Int?
        /// The recipe's own foods, for one the household supplies (step 2d): they are not in the catalog.
        var foods: [FoodItem]?

        init(recipe: RecipeDefinition, yieldOverride: Int? = nil, foods: [FoodItem]? = nil) {
            self.recipe = recipe
            self.yieldOverride = yieldOverride
            self.foods = foods
        }
    }

    /// Aggregates the selected recipes into a consolidated + per-recipe list (pure engine).
    func groceryList(for selections: [GrocerySelection]) -> GroceryAggregation.GroceryList {
        GroceryAggregation.build(from: selections.map { groceryRecipeSource(for: $0) })
    }

    /// The share-sheet text for a set of selected recipes (Notes is the primary target — the share
    /// sheet IS the push-to-Notes mechanism; there is no public Notes-write API, §11.3). The heading
    /// defaults to "Shopping list" in the person's language: the list is shared text for people, and
    /// nothing parses it back.
    func groceryListText(for selections: [GrocerySelection], title: String? = nil) -> String {
        let heading = title ?? String(localized: "grocery.shareText.title", defaultValue: "Shopping list",
                                      comment: "First line of the shopping list Fernlet shares to Notes or another app")
        // Merged by the frozen English names; only the lines a person reads are drawn (``FoodNames``).
        var list = groceryList(for: selections)
        list.consolidated = list.consolidated.map { line in
            GroceryAggregation.Line(name: FoodNames.shown(line.name), quantity: line.quantity, unit: line.unit)
        }
        return GroceryAggregation.plainText(list, title: heading)
    }

    /// Resolves the recipe ids planned across a set of day rows into `GrocerySelection`s, unioning both
    /// recipe stores exactly as the recipe-book UI does, then the household's recipes (step 2d). A DANGLING id
    /// (recipe since deleted) resolves to nothing and is dropped silently (§4.3); one of a household recipe this
    /// device can't read is counted by ``missingDinnerCount(on:)``, so the list can say so. De-duplicates ids so a recipe planned
    /// on two days is aggregated once — the planner's job is the shopping list, not portion counting.
    func grocerySelections(forPlannedRecipeIDs ids: [UUID]) -> [GrocerySelection] {
        let byID = Dictionary(
            (recipes + savedRecipes).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<UUID>()
        return ids.compactMap { id in
            guard seen.insert(id).inserted else { return nil }
            if let recipe = byID[id] { return GrocerySelection(recipe: recipe) }
            guard householdRecipes != nil, let shown = recipeShown(id) else { return nil }
            return GrocerySelection(recipe: shown.recipe, foods: shown.content.foods)
        }
    }

    private func groceryRecipeSource(for selection: GrocerySelection) -> GroceryAggregation.RecipeSource {
        let recipe = selection.recipe
        let yieldOverride = selection.yieldOverride
        // Take the free-text path ONLY when the web import actually carries free-text lines — NOT merely
        // when `isWebImport` is true. A web import whose `ingredientLines` is empty but which carries
        // structured `ingredients` (the STEP 0 backfill state, or a hand-repaired import) must fall through
        // to structured resolution below; routing it here would call `recipeIngredientLines` with an empty
        // `nameByFoodID` and emit nameless, measure-only lines that never merge. Free-text lines can't be
        // proportionally scaled, so they pass through the shipped unifier unchanged under a per-recipe head.
        if recipe.webImport?.ingredientLines.isEmpty == false {
            let lines = Self.recipeIngredientLines(recipe) ?? []
            return GroceryAggregation.RecipeSource(recipeName: recipe.name, freeTextLines: lines)
        }
        // Resolve foods once from the base recipe: scaling changes quantities, never `foodItemId`s.
        let foods = selection.foods ?? foodCatalog.items(forRecipe: recipe)
        let nameByID = Dictionary(foods.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let ingredients: [RecipeIngredient]
        if let yieldOverride, RecipeScaling.isScalable(recipe) {
            ingredients = RecipeScaling.scaledIngredients(recipe, forYield: yieldOverride)
        } else {
            ingredients = recipe.ingredients
        }
        let structured = ingredients.map { ing in
            GroceryAggregation.StructuredItem(
                foodItemId: ing.foodItemId,
                name: nameByID[ing.foodItemId] ?? "",
                quantity: ing.quantity,
                unit: ing.unit)
        }
        return GroceryAggregation.RecipeSource(recipeName: recipe.name, structured: structured)
    }
}
