//
//  RecipePartsDraft.swift
//  Fernlet
//
//  Multipart recipes (owner decision 2026-09-24): the recipe editor's builder logic, with no SwiftUI,
//  so every rule the editor applies to parts is testable on its own (RecipeMultipartBuilderTests).
//  The views live in RecipePartsEditor.swift; the stored shape is built by the domain's
//  `RecipeComponentAssembly` when the editor saves.
//

import Foundation
import FernletDomainModel

/// The recipe editor's multipart state, and every edit the editor can make to it.
///
/// `parts` is EMPTY for a one-part recipe: the editor's flat ingredient and step lists are then in
/// charge, exactly as before parts existed. Splitting a recipe makes it at least two parts, and
/// removing parts down to one collapses it back to the flat lists. Caps are the editor's
/// whole-recipe caps (``RecipeLimits``), counted across every part, plus
/// `RecipeComponentLimits/maxComponents` parts.
struct RecipePartsDraft: Equatable {
    var parts: [RecipeComponentInput] = []

    /// True once the recipe has been split into parts.
    var isMultipart: Bool { !parts.isEmpty }

    /// Every ingredient row across all parts, in making order. The save gate and the per-serving
    /// total read this.
    var allIngredients: [ManualRecipeIngredientInput] { parts.flatMap(\.ingredients) }

    /// Ingredient rows across all parts (blank rows included: each is a row the cap must hold room for).
    var ingredientRowCount: Int { parts.reduce(0) { $0 + $1.ingredients.count } }

    /// Steps across all parts.
    var stepCount: Int { parts.reduce(0) { $0 + $1.steps.count } }

    /// Room for one more part: under the part cap, with room for the blank ingredient row it starts with.
    var canAddPart: Bool {
        parts.count < RecipeComponentLimits.maxComponents && ingredientRowCount < RecipeLimits.maxIngredients
    }

    var canAddIngredient: Bool { ingredientRowCount < RecipeLimits.maxIngredients }

    var canAddStep: Bool { stepCount < RecipeLimits.maxSteps }

    /// Splits a one-part recipe: its current rows become the first part and an empty part follows.
    /// Returns the new part's id, or `nil` when the recipe is already split or no row fits.
    mutating func split(ingredients: [ManualRecipeIngredientInput], steps: [RecipeStep]) -> UUID? {
        guard !isMultipart, ingredients.count < RecipeLimits.maxIngredients else { return nil }
        let first = RecipeComponentInput(ingredients: ingredients.isEmpty ? [ManualRecipeIngredientInput()] : ingredients,
                                         steps: steps)
        let second = RecipeComponentInput()
        parts = [first, second]
        return second.id
    }

    /// Adds an empty part at the end, returning its id; `nil` at a cap or before the recipe is split.
    mutating func addPart() -> UUID? {
        guard isMultipart, canAddPart else { return nil }
        let part = RecipeComponentInput()
        parts.append(part)
        return part.id
    }

    /// Removes a part. When that leaves a single part, the draft collapses back to one-part and returns
    /// the survivor, whose rows the flat editor takes over. Otherwise it returns `nil`.
    mutating func removePart(_ id: UUID) -> RecipeComponentInput? {
        guard let index = parts.firstIndex(where: { $0.id == id }) else { return nil }
        parts.remove(at: index)
        guard parts.count < RecipeComponentLimits.minComponents else { return nil }
        let survivor = parts.first ?? RecipeComponentInput()
        parts = []
        return survivor
    }

    /// Moves a part one place earlier (`offset` −1) or later (+1) in making order.
    mutating func movePart(_ id: UUID, by offset: Int) {
        guard let index = parts.firstIndex(where: { $0.id == id }), parts.indices.contains(index + offset) else { return }
        parts.swapAt(index, index + offset)
    }

    /// Adds a blank ingredient row to a part and returns its id (the editor expands it); `nil` at the cap.
    mutating func addIngredient(to partID: UUID) -> UUID? {
        guard canAddIngredient, let index = parts.firstIndex(where: { $0.id == partID }) else { return nil }
        let row = ManualRecipeIngredientInput()
        parts[index].ingredients.append(row)
        return row.id
    }

    /// Lands a resolved row (a barcode scan) in a part, replacing the part's lone blank row exactly as
    /// the one-part editor does. A scan whose part was removed while the scanner was open lands in the
    /// last part. Past the row cap nothing is added (the Scan button is disabled there).
    mutating func appendIngredient(_ row: ManualRecipeIngredientInput, to partID: UUID?) {
        guard let index = parts.firstIndex(where: { $0.id == partID }) ?? parts.indices.last else { return }
        if parts[index].ingredients.count == 1, parts[index].ingredients[0].trimmedName.isEmpty {
            parts[index].ingredients[0] = row
        } else if canAddIngredient {
            parts[index].ingredients.append(row)
        }
    }

    /// Removes an ingredient row. A part's last row is reset to blank instead, as in the one-part editor.
    mutating func removeIngredient(_ rowID: UUID, from partID: UUID) {
        guard let index = parts.firstIndex(where: { $0.id == partID }) else { return }
        guard parts[index].ingredients.count > 1 else {
            parts[index].ingredients = [ManualRecipeIngredientInput()]
            return
        }
        parts[index].ingredients.removeAll { $0.id == rowID }
    }

    /// Appends a blank step to a part; nothing at the whole-recipe step cap.
    mutating func addStep(to partID: UUID) {
        guard canAddStep, let index = parts.firstIndex(where: { $0.id == partID }) else { return }
        parts[index].steps.append(RecipeStep(text: ""))
    }

    mutating func removeStep(_ stepID: UUID, from partID: UUID) {
        guard let index = parts.firstIndex(where: { $0.id == partID }) else { return }
        parts[index].steps.removeAll { $0.id == stepID }
    }

    /// Moves a step one place within its own part (steps never cross parts by reordering).
    mutating func moveStep(_ stepID: UUID, in partID: UUID, by offset: Int) {
        guard let index = parts.firstIndex(where: { $0.id == partID }),
              let stepIndex = parts[index].steps.firstIndex(where: { $0.id == stepID }),
              parts[index].steps.indices.contains(stepIndex + offset) else { return }
        parts[index].steps.swapAt(stepIndex, stepIndex + offset)
    }

    /// True when a part holds nothing the user typed (every row blank, no step text), so removing it
    /// needs no confirmation.
    func isBlank(_ partID: UUID) -> Bool {
        guard let part = parts.first(where: { $0.id == partID }) else { return true }
        let hasRow = part.ingredients.contains { !$0.trimmedName.isEmpty }
        let hasStep = part.steps.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return !hasRow && !hasStep && part.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// A saved recipe's parts in editor form, empty for a one-part recipe. Each part lists at least
    /// one row (a blank one for a steps-only part), as the one-part editor does.
    static func parts(for recipe: RecipeDefinition, foodItems: [FoodItem]) -> [RecipeComponentInput] {
        guard recipe.isMultipart else { return [] }
        return recipe.resolvedComponents.map { part in
            let rows = RecipeEditorInputs.inputs(for: part.ingredients, foodItems: foodItems)
            return RecipeComponentInput(id: part.id, name: part.name ?? "",
                                        ingredients: rows.isEmpty ? [ManualRecipeIngredientInput()] : rows,
                                        steps: part.steps)
        }
    }
}

/// Turns stored recipe rows back into the editor's rows, shared by the one-part editor and each part
/// of a multipart one.
enum RecipeEditorInputs {
    /// One editor row per ingredient whose food still resolves. A manual (custom) food re-opens as a
    /// hand-typed row with its macros — its EXACT grams (`FoodItem/exactMacros`), so re-saving a
    /// 3.4 g food never rounds it to 3 — and a catalog food re-opens bound to its id. The hand-typed
    /// row also carries the food's alcohol, unseen (`ManualRecipeIngredientInput/alcohol`): the save
    /// rebuilds the food from the row, so a wine line made "Manual" would lose it on every re-save.
    /// A bound row carries none; it reads its food.
    ///
    /// A household choice saved as grams re-opens as the choice (`RecipePortionPicker/reopened(_:foodItem:choices:)`):
    /// "118 g" saved from "1 each" of a banana as "1 each" (F4a), "150 g" saved from "cup, sliced" as
    /// one "cup, sliced (150 g)", a typical size as that size (F4b).
    ///
    /// A line that is a recipe of a household this device can't read stays a row with its name
    /// (`ManualRecipeIngredientInput/keptLine`), and a save writes it back as it was. In a household every line that can't be
    /// resolved does (`keepsAll`): its food may only not have arrived yet, and what is saved here goes to the others.
    ///
    /// `scalesTyped` gives a hand-typed row the numbers of its own amount, where its food is saved for another: one a shared
    /// recipe brought may be (household step 2d).
    static func inputs(for ingredients: [RecipeIngredient], foodItems: [FoodItem], keepsAll: Bool = false,
                       scalesTyped: Bool = false) -> [ManualRecipeIngredientInput] {
        ingredients.compactMap { line -> ManualRecipeIngredientInput? in
            guard let foodItem = foodItems.first(where: { $0.id == line.foodItemId }) else {
                return keepsAll || line.householdRecipeName != nil ? kept(line) : nil
            }
            // The copy of a household's recipe is no row somebody typed: it stays bound, in its own serving.
            return foodItem.source == .manual && !foodItem.isCopyOfAHouseholdRecipe ? typed(line, foodItem, scales: scalesTyped) : bound(line, foodItem)
        }
    }

    /// A row for a line nothing here answers to.
    private static func kept(_ line: RecipeIngredient) -> ManualRecipeIngredientInput {
        var row = ManualRecipeIngredientInput(name: line.householdRecipeName ?? "", quantity: line.quantity, unit: line.unit)
        row.keptLine = line
        return row
    }

    private static func typed(_ line: RecipeIngredient, _ food: FoodItem, scales: Bool) -> ManualRecipeIngredientInput {
        let grams = food.exactMacros, isSameUnit = line.unit == food.servingUnit && food.servingSize > 0
        let factor = scales && isSameUnit ? line.quantity / food.servingSize : 1
        func scaled(_ value: Double) -> Double { factor == 1 ? value : (value * factor * 10).rounded() / 10 }
        return ManualRecipeIngredientInput(
            name: food.name, quantity: line.quantity, unit: line.unit, protein: scaled(grams.protein), carbs: scaled(grams.carbs),
            fat: scaled(grams.fat), scannedMicronutrients: factor == 1 && food.micronutrients.hasAnyValue ? food.micronutrients : nil,
            alcohol: scaled(grams.alcohol), fiber: scaled(grams.fiber))
    }

    private static func bound(_ line: RecipeIngredient, _ food: FoodItem) -> ManualRecipeIngredientInput {
        let amount = RecipePortionPicker.reopened(line, foodItem: food, choices: RecipePortionPicker.choices(for: food))
        let grams = food.exactMacros
        return ManualRecipeIngredientInput(
            name: food.name, selectedFoodItemId: food.id, quantity: amount.quantity, unit: amount.unit,
            protein: grams.protein, carbs: grams.carbs, fat: grams.fat, portion: amount.portion)
    }
}

/// What the one-part editor holds of a recipe, for telling what the person changed from what they left (household step 2d).
struct RecipeEditorValues {
    var name: String
    var servings: Int
    var ingredients: [ManualRecipeIngredientInput]
    var steps: [RecipeStep]
    var makes: RecipeYield?

    /// These values with each one the person left as it was `opened` as it is `now`. The lines are one thing: changed at all,
    /// they are the person's, but a row they did not touch has its food's numbers of now.
    func leaving(_ opened: RecipeEditorValues, as now: RecipeEditorValues) -> RecipeEditorValues {
        var out = self
        if name == opened.name { out.name = now.name }
        if servings == opened.servings { out.servings = now.servings }
        if steps == opened.steps { out.steps = now.steps }
        if makes == opened.makes { out.makes = now.makes }
        if ingredients == opened.ingredients {
            out.ingredients = now.ingredients
        } else {
            let before = Dictionary(opened.ingredients.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            out.ingredients = ingredients.map { row in
                guard before[row.id] == row, let fresh = now.ingredients.first(where: {
                    $0.name == row.name && $0.quantity == row.quantity && $0.unit == row.unit && $0.selectedFoodItemId == row.selectedFoodItemId
                }) else { return row }
                return fresh
            }
        }
        return out
    }
}
