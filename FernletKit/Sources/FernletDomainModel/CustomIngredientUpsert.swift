import Foundation
/// The foods of the person's own that their recipes in a household use, as the save of a recipe has to know them (household
/// step 2d). Empty without a household: every row then rewrites the food of its name, as always.
public nonisolated struct HouseholdSharedFoods: Equatable, Sendable {
    /// Those a recipe other than the one being saved uses: other numbers under the name of one make a food of their own.
    public var keptApart: Set<UUID>
    /// All of them: saved again with the same numbers, one stays exactly as it is.
    public var all: Set<UUID>

    /// Makes the two.
    public init(keptApart: Set<UUID> = [], all: Set<UUID> = []) {
        self.keptApart = keptApart
        self.all = all.union(keptApart)
    }

    /// None.
    public static let none = HouseholdSharedFoods()
}

/// Upsert logic turning manual recipe-ingredient inputs into catalog ``FoodItem``s and bound
/// ``RecipeIngredient``s.
///
/// `resolve` de-duplicates by normalized name against existing manual foods — preserving the stable
/// food id, previously scanned micronutrients, and a remembered barcode when the new save carries
/// none — while `recipeIngredients(from:...)` maps a whole editor form into bound ingredients,
/// creating any missing custom foods along the way. Pure value logic; the caller owns persistence.
public nonisolated struct CustomIngredientUpsert {

    /// The plausibility + completeness report for one editor row, before it is saved (fix 1.14).
    ///
    /// Deliberately NOT wired into ``resolve(ingredient:in:verifiedAt:)``: the gate warns and routes
    /// to review, it never blocks or rewrites a save, so it is the presenting surface — not the
    /// upsert — that decides what to do with a finding. Call this, show what it found, and let the
    /// user save anyway if they want to.
    ///
    /// - Important: only the ARITHMETIC half of the gate runs here, and that is deliberate.
    ///   ``ManualRecipeIngredientInput`` stores protein/carbs/fat as non-optional grams, so by the
    ///   time a value arrives the absent-versus-zero distinction is already gone and all three
    ///   always read as *reported*; calories are never collected by this form at all; and
    ///   `quantity` is the RECIPE amount (defaulting to 1), not a nutrition-panel serving size.
    ///   Running the completeness half over that would report "calories missing" on every single
    ///   row — the same answer for every record, which is noise wearing a finding's clothes. So the
    ///   scope is ``NutritionCompletenessScope/notApplicable`` and an untouched row surfaces through
    ///   the all-zero rule instead. Any caller that still holds the optional-typed source of the
    ///   numbers (an OCR scan, a product record) should report from THAT — see
    ///   `NutritionLabelResult.plausibilityReport(foodName:)`, which keeps nil as nil and does run
    ///   completeness — and use this overload only for hand-typed rows.
    ///
    /// - Parameters:
    ///   - ingredient: the editor row about to be saved.
    ///   - declaredCalories: an independently declared energy value, when one exists (a scanned
    ///     panel, a product record). Pass nil for a hand-typed row: ``Macros/calories`` is derived
    ///     via 4/4/9, so feeding it back in would compare the identity with itself and always pass.
    public static func plausibility(
        of ingredient: ManualRecipeIngredientInput,
        declaredCalories: Double? = nil
    ) -> NutritionPlausibilityReport {
        // The typed grams, not their rounding: a 0.4 g-fat-only entry is not "all zero".
        let facts = NutritionFacts(
            preciseMacros: ingredient.preciseMacros,
            micronutrients: ingredient.scannedMicronutrients ?? Micronutrients(),
            declaredCalories: declaredCalories,
            hasServingSize: false
        )
        return NutritionPlausibility.report(
            for: facts,
            exemption: NutritionPlausibility.exemption(forFoodNamed: ingredient.trimmedName),
            completeness: .notApplicable
        )
    }

    public static func resolve(
        ingredient: ManualRecipeIngredientInput,
        in foodItems: inout [FoodItem],
        verifiedAt: Date,
        keepingApart sharedFoods: HouseholdSharedFoods = .none
    ) -> FoodItem {
        let servingUnit = ingredient.unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? RecipeUnit.serving.rawValue : ingredient.unit
        let foodItem = FoodItem(
            name: ingredient.trimmedName,
            brandSource: "Custom ingredient",
            servingSize: max(ingredient.quantity, 0.01),
            servingUnit: servingUnit,
            macros: ingredient.macros,
            micronutrients: ingredient.scannedMicronutrients ?? Micronutrients(),
            category: "custom ingredient",
            source: .manual,
            servingDescription: ingredient.servingDescription,
            lastVerified: verifiedAt,
            tags: ["recipe", "custom"],
            barcode: FoodBarcode.normalized(ingredient.barcode),
            // Kept only when fractional, so re-saving whole grams under the same name clears it.
            preciseMacros: ingredient.preciseMacros
        )
        let normalizedName = FoodItemSearch.normalized(foodItem.name)
        let named = foodItems.indices.filter { index in
            foodItems[index].source == .manual && FoodItemSearch.normalized(foodItems[index].name) == normalizedName
        }
        if let same = unchanged(foodItem, scanned: ingredient.scannedMicronutrients, among: named.map { foodItems[$0] }, sharedFoods) { return same }
        if let existingIndex = replaced(by: foodItem, among: named, in: foodItems, sharedFoods) {
            var updatedFoodItem = foodItem
            updatedFoodItem.id = foodItems[existingIndex].id
            // Preserve existing micronutrients when no fresh label scan was provided.
            if ingredient.scannedMicronutrients == nil {
                updatedFoodItem.micronutrients = foodItems[existingIndex].micronutrients
            }
            // Preserve a previously-remembered barcode when this save didn't come from a scan.
            if updatedFoodItem.barcode == nil {
                updatedFoodItem.barcode = foodItems[existingIndex].barcode
            }
            // And the label's serving line, while the food is still that one serving.
            if updatedFoodItem.servingDescription == nil, updatedFoodItem.servingSize == foodItems[existingIndex].servingSize,
               updatedFoodItem.servingUnit == foodItems[existingIndex].servingUnit {
                updatedFoodItem.servingDescription = foodItems[existingIndex].servingDescription
            }
            // A household food's copy stays one, unless its label was scanned here: typing its name is no saving of it.
            if FoodBarcode.normalized(ingredient.barcode) == nil {
                updatedFoodItem = updatedFoodItem.keepingHouseholdCopyMark(of: foodItems[existingIndex])
            }
            foodItems[existingIndex] = updatedFoodItem
            return updatedFoodItem
        }
        foodItems.append(foodItem)
        return foodItem
    }

    /// The saved food a row means without changing anything of it: one a shared recipe uses, with the same numbers, and
    /// nothing new from a label. `nil` without a household.
    private static func unchanged(_ typed: FoodItem, scanned: Micronutrients?, among named: [FoodItem], _ shared: HouseholdSharedFoods) -> FoodItem? {
        named.first { saved in
            guard shared.all.contains(saved.id), hasSameNumbers(saved, typed) else { return false }
            return shared.keptApart.contains(saved.id) || ((scanned == nil || scanned == saved.micronutrients) && (typed.barcode == nil || typed.barcode == saved.barcode))
        }
    }

    /// Which saved food of its name a row rewrites. Without a household, the first. With one: the one of the same barcode,
    /// since that label was scanned again; else one that other shared recipes don't use.
    private static func replaced(by typed: FoodItem, among named: [Int], in foodItems: [FoodItem], _ shared: HouseholdSharedFoods) -> Int? {
        guard !shared.all.isEmpty else { return named.first }
        if let barcode = typed.barcode, let scannedAgain = named.first(where: { foodItems[$0].barcode == barcode }) { return scannedAgain }
        let free = named.filter { !shared.keptApart.contains(foodItems[$0].id) }
        return free.first { hasSameNumbers(foodItems[$0], typed) } ?? free.first
    }

    /// Whether two foods carry the same numbers for the same amount: typed again for 300 g what was saved for 200 g,
    /// it is the same food, to the whole gram either was rounded to, and never to more than one: a number corrected on a large
    /// row is a correction. For the same amount any other number is another number.
    static func hasSameNumbers(_ saved: FoodItem, _ typed: FoodItem) -> Bool {
        guard (RecipeUnit.normalized(saved.servingUnit)?.rawValue ?? saved.servingUnit)
                == (RecipeUnit.normalized(typed.servingUnit)?.rawValue ?? typed.servingUnit),
              saved.servingSize > 0, typed.servingSize > 0 else { return false }
        let scale = typed.servingSize / saved.servingSize
        let slack = scale == 1 ? 0.05 : min(0.5 * (scale + 1), 1), held = saved.exactMacros, now = typed.exactMacros
        return zip([held.protein, held.carbs, held.fat, held.alcohol], [now.protein, now.carbs, now.fat, now.alcohol])
            .allSatisfy { abs($0 * scale - $1) <= slack }
    }

    /// - Parameter sharedFoods: Foods that recipes shared with a household use (household step 2d, owner 2026-12-11:
    ///   "Other numbers under a shared food's name make a food of your own"). Typed under the name of one with other
    ///   numbers, a row becomes a food beside it and the shared one stays as it is; typed with the same numbers, it is
    ///   that food. Empty without a household: the row rewrites the food of its name, as always.
    ///   One only the recipe being saved uses is corrected by other numbers, and stays as it is with the same: opening a
    ///   recipe and saving it corrects nothing.
    public static func recipeIngredients(
        from inputs: [ManualRecipeIngredientInput],
        selectionCatalog: [FoodItem]? = nil,
        in foodItems: inout [FoodItem],
        verifiedAt: Date,
        keepingApart sharedFoods: HouseholdSharedFoods = .none
    ) -> [RecipeIngredient] {
        // R5: this is USER input (an editor form whose rows may all be blank), not a programmer
        // invariant, so it gets a guard with an explicit recovery rather than a debug-only assert:
        // an all-blank form yields no ingredients and mints no food items. The caller already
        // refuses to save an empty recipe.
        let validIngredients = inputs.filter { !$0.trimmedName.isEmpty || $0.keptLineToSave != nil }
        guard !validIngredients.isEmpty else { return [] }
        let selectableFoodItems = selectionCatalog ?? foodItems
        var recipeIngredients: [RecipeIngredient] = []
        for ingredient in validIngredients {
            // A line this device can't resolve is saved as it was: no food is made up in its place.
            if let kept = ingredient.keptLineToSave {
                recipeIngredients.append(kept)
                continue
            }
            let bound = ingredient.selectedFoodItem(in: selectableFoodItems)
            // A row whose bound food is gone is saved as its own custom food, which reads no portion: a
            // named portion's count becomes its grams first, or "2 fruit (272 g)" would mint a 2 g
            // serving (F4b fix round 1, `ManualRecipeIngredientInput.droppingPortion()`).
            let row = bound == nil ? ingredient.droppingPortion() : ingredient
            let foodItem = bound ?? resolve(
                ingredient: row,
                in: &foodItems,
                verifiedAt: verifiedAt,
                keepingApart: sharedFoods
            )
            // A household choice ("1 each" of a banana) is saved as the grams it converts to, with the
            // choice kept as display metadata, so every build totals it (F4a; see RecipeHouseholdMeasure).
            // A named portion from the picker ("medium (118 g)", a typical size) is its grams already
            // (F4b, `recipeLine(for:)`); only a bound row reads it.
            var typed = row
            typed.quantity = max(row.quantity, 0.01)
            typed.unit = row.unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "serving" : row.unit
            recipeIngredients.append(typed.recipeLine(for: foodItem).savingHouseholdAsGrams(using: foodItem))
        }
        return recipeIngredients
    }
}
