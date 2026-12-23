// HouseholdRecipeKeys.swift
// FernletHousehold
//
// Which fields of a recipe this build knows, and which of them an older Fernlet is known to drop (household step
// 2d; plan section 18's rule 4, "a frozen list in 2d").
//
// WHY A LIST. A put starts from the row's own JSON: a key that is not listed here belongs to a later Fernlet and
// is carried, a key that is listed is this build's to write or to clear. So a field added to `RecipeDefinition`,
// `RecipeWebImport` or `FoodItem` has to be added here too, or clearing it would never reach the household:
// `HouseholdRecipeBodyTests` encodes a filled-in recipe and fails on a key that is in no list.
//
// A FIELD INSIDE A LINE OR A STEP is another matter: a line gets a new id at each save, so an unknown key there
// can't be matched back and would be lost by an older device's edit. Adding one means raising
// `HouseholdFormat.body`, so that an older build refuses the edit ("Update Fernlet to change this") instead.

import FernletDomainModel
import Foundation

/// The JSON keys this build writes, by what they are in.
nonisolated enum HouseholdRecipeKeys {
    /// `RecipeDefinition`.
    static let recipe: Set<String> = [
        "id", "name", "servings", "ingredients", "notes", "source", "createdAt", "updatedAt", "webImport",
        "parentRecipeID", "steps", "components", "makes"
    ]
    /// `RecipeWebImport`.
    static let webImport: Set<String> = [
        "sourceURLString", "ingredientLines", "macros", "micronutrients", "imageURLString", "webImageSuppressed",
        "sourceIsPeerSupplied", "uncountedIngredientLines", "estimatedIngredientLines"
    ]
    /// `FoodItem`.
    static let food: Set<String> = [
        "id", "name", "brandSource", "servingSize", "servingUnit", "macros", "micronutrients", "category", "source",
        "unknownSourceToken", "dataType", "unknownDataTypeToken", "sourceURL", "servingDescription",
        "verificationPolicyDays", "lastVerified", "tags", "portions", "barcode", "preciseMacros"
    ]
    /// `RecipeIngredient`: a new one raises the body's format (see the head of this file).
    static let line: Set<String> = ["id", "foodItemId", "quantity", "unit", "householdMeasure", "householdRecipeName"]
    /// `RecipeStep`: the same.
    static let step: Set<String> = ["id", "text", "durationSeconds", "durationUpToSeconds", "method", "heat"]

    /// `new` written over `old`: every known key is the new one's, or gone; every other key stays. The web page's
    /// part is merged the same way inside.
    static func merged(_ new: [String: JSONValue], over old: [String: JSONValue]) -> [String: JSONValue] {
        var out = old.filter { !recipe.contains($0.key) }.merging(new) { _, new in new }
        if case .object(let page)? = new["webImport"], case .object(let before)? = old["webImport"] {
            out["webImport"] = .object(before.filter { !webImport.contains($0.key) }.merging(page) { _, new in new })
        }
        return out
    }
}

/// What an older Fernlet drops when it writes the person's book back, and how it is put back when the person
/// shares a copy that arrived from such a device (rule 4). FROZEN as a list: the text digest leaves out exactly
/// these, so that a copy that only lost them is not taken for a change.
public nonisolated enum HouseholdRecipeOlderBuilds {
    /// The fields, by name. `components` is not among them: the app's own parts migration takes it away without
    /// an act, and puts derived recipes in its place.
    public static let droppedFields: [String] = [
        "recipe.steps", "recipe.makes", "recipe.parentRecipeID",
        "line.householdMeasure",
        "step.durationUpToSeconds", "step.method", "step.heat",
        "webImport.imageURLString", "webImport.webImageSuppressed", "webImport.sourceIsPeerSupplied",
        "webImport.uncountedIngredientLines", "webImport.estimatedIngredientLines",
        "macros.alcohol", "macros.fiber", "food.preciseMacros", "food.barcode", "food.portions", "food.servingDescription"
    ]

    /// Whether nothing of what an older Fernlet drops is in `recipe`: it may have been dropped. One thing left says that
    /// whoever wrote this copy knows those fields, and that what is missing was taken out on purpose.
    static func isBare(_ recipe: RecipeDefinition) -> Bool {
        (recipe.steps ?? []).allSatisfy { !$0.hasTags } && recipe.makes == nil && recipe.ingredients.allSatisfy { $0.householdMeasure == nil }
            && recipe.webImport?.uncountedIngredientLines == nil && recipe.webImport?.estimatedIngredientLines == nil
            && (recipe.webImport?.macros.alcohol ?? 0) == 0 && (recipe.webImport?.macros.fiber ?? 0) == 0
    }

    /// The same for a food. Its `macros.fiber` says nothing here: it is worked out from the fibre it states.
    static func isBare(_ food: FoodItem) -> Bool {
        food.macros.alcohol == 0 && food.preciseMacros == nil && food.barcode == nil && food.portions.isEmpty && food.servingDescription == nil
    }

    /// `arrived`, with each of those fields it lacks taken from `row`, where the copy has none of them (`isBare`): one
    /// that has some was written by a Fernlet that knows them, and what it lacks was taken out. Step tags come back only where the step's id and words are unchanged. Steps that were
    /// cleared on such a device therefore stay in the household.
    public static func restored(_ arrived: HouseholdRecipeContent, from row: HouseholdRecipeContent) -> HouseholdRecipeContent {
        var out = arrived
        let before = Dictionary(row.foods.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        out.foods = arrived.foods.map { food in isBare(food) ? before[food.id].map { restored(food, from: $0) } ?? food : food }
        guard isBare(arrived.recipe) else { return out }
        out.recipe.makes = row.recipe.makes
        out.recipe.steps = steps(arrived.recipe.steps, from: row.recipe.steps)
        out.recipe.ingredients = lines(arrived.recipe.ingredients, from: row.recipe.ingredients)
        if var page = arrived.recipe.webImport, let before = row.recipe.webImport {
            page.uncountedIngredientLines = page.uncountedIngredientLines ?? before.uncountedIngredientLines
            page.estimatedIngredientLines = page.estimatedIngredientLines ?? before.estimatedIngredientLines
            page.macros = macros(page.macros, from: before.macros)
            out.recipe.webImport = page
        }
        return out
    }

    private static func steps(_ arrived: [RecipeStep]?, from row: [RecipeStep]?) -> [RecipeStep]? {
        guard let arrived, !arrived.isEmpty else { return row }
        let before = Dictionary((row ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return arrived.map { step in
            guard let held = before[step.id], held.text == step.text, !step.hasTags else { return step }
            return RecipeStep(id: step.id, text: step.text, durationSeconds: step.durationSeconds ?? held.durationSeconds,
                              durationUpToSeconds: held.durationUpToSeconds, method: held.method, heat: held.heat)
        }
    }

    private static func lines(_ arrived: [RecipeIngredient], from row: [RecipeIngredient]) -> [RecipeIngredient] {
        arrived.map { line in
            guard line.householdMeasure == nil else { return line }
            let same = row.first { $0.foodItemId == line.foodItemId && $0.quantity == line.quantity && $0.unit == line.unit }
            var restored = line
            restored.householdMeasure = same?.householdMeasure
            return restored
        }
    }

    private static func macros(_ arrived: Macros, from row: Macros) -> Macros {
        guard arrived.alcohol == 0, arrived.hasSameGrams(as: row) else { return arrived }
        return row
    }

    /// The same for one food; whether it may have lost any is for the caller to ask.
    static func restored(_ food: FoodItem, from row: FoodItem) -> FoodItem {
        let macros = macros(food.macros, from: row.macros)
        let precise = food.preciseMacros ?? (food.macros.hasSameGrams(as: row.macros) ? row.preciseMacros : nil)
        return FoodItem(
            id: food.id, name: food.name, brandSource: food.brandSource, servingSize: food.servingSize,
            servingUnit: food.servingUnit, macros: macros, micronutrients: food.micronutrients, category: food.category,
            source: food.source, dataType: food.dataType, sourceURL: food.sourceURL,
            servingDescription: food.servingDescription ?? row.servingDescription,
            verificationPolicyDays: food.verificationPolicyDays, lastVerified: food.lastVerified, tags: food.tags,
            portions: food.portions.isEmpty ? row.portions : food.portions, barcode: food.barcode ?? row.barcode,
            preciseMacros: precise)
    }
}
