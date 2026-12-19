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

/// What a typed or scanned row is being saved as: it decides whether the row may mean a copy of a household food that a recipe
/// took (`FoodItem.isHouseholdCopy`, household step 2e). Without such a copy among the foods it changes nothing.
public nonisolated enum CustomIngredientPurpose: Equatable, Sendable {
    /// A food of the person's own: added by hand, its label scanned, or made for a meal. It never is, changes or turns into a
    /// copy a recipe took: that recipe keeps the numbers it had, and what was saved is there to be found.
    case ownFood
    /// A line of a recipe that uses these foods now. Typed under the name of a copy among them, it goes on being that copy.
    case recipeLine(using: Set<UUID>)

    /// Whether a row with `barcode` may mean the saved food `saved`.
    func mayMean(_ saved: FoodItem, barcode: String?) -> Bool {
        guard saved.isHouseholdCopy else { return true }
        // A row that carries a barcode was scanned here: a food of the person's own, whatever it is for.
        guard case .recipeLine(let used) = self, barcode == nil else { return false }
        return used.contains(saved.id)
    }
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
    /// Deliberately NOT wired into ``resolve(ingredient:in:verifiedAt:keepingApart:as:)``: the gate warns and routes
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

    /// Saves one row as a food: over the food of its name, or as a new one, and answers with it as it is saved.
    ///
    /// - Parameters:
    ///   - ingredient: The editor row to save.
    ///   - foodItems: The person's foods; the food of the row's name is rewritten in place, or a new one is added.
    ///   - verifiedAt: When the person confirmed the row's numbers.
    ///   - sharedFoods: See ``recipeIngredients(from:selectionCatalog:in:verifiedAt:keepingApart:recipeUses:)``.
    ///   - purpose: What the row is saved as.
    public static func resolve(
        ingredient: ManualRecipeIngredientInput,
        in foodItems: inout [FoodItem],
        verifiedAt: Date,
        keepingApart sharedFoods: HouseholdSharedFoods = .none,
        as purpose: CustomIngredientPurpose = .ownFood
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
            foodItems[index].source == .manual && purpose.mayMean(foodItems[index], barcode: foodItem.barcode)
                && FoodItemSearch.normalized(foodItems[index].name) == normalizedName
        }
        if let same = keptWhole(foodItem, scanned: ingredient.scannedMicronutrients, among: named, in: &foodItems, sharedFoods, purpose) { return same }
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
            // A household food's copy stays one: typing its name in the recipe that took it is no saving of it.
            updatedFoodItem = updatedFoodItem.keepingHouseholdCopyMark(of: foodItems[existingIndex])
            foodItems[existingIndex] = updatedFoodItem
            return updatedFoodItem
        }
        foodItems.append(foodItem)
        return foodItem
    }

    /// The saved food a row means without rewriting it: one a shared recipe uses, or one that is shared, with the same numbers.
    /// What a label scanned for it says and the food does not know yet is put on it (``takingLabel(_:_:scanned:_:)``), so the
    /// next scan finds it. One with another barcode is another product: not it. `nil` without a household.
    private static func keptWhole(_ typed: FoodItem, scanned: Micronutrients?, among named: [Int], in foodItems: inout [FoodItem],
                                  _ shared: HouseholdSharedFoods, _ purpose: CustomIngredientPurpose) -> FoodItem? {
        // Scanned again, it is the one that has that barcode, and no other takes it on.
        let scannedAgain = typed.barcode.flatMap { code in named.first { FoodBarcode.normalized(foodItems[$0].barcode) == code } }
        let found = (scannedAgain.map { [$0] } ?? named).first { index in
            let saved = foodItems[index]
            return shared.all.contains(saved.id) && hasSameNumbers(saved, typed) && !hasOtherBarcode(saved, typed)
        }
        guard let index = found else { return nil }
        let saved = foodItems[index]
        guard shared.keptApart.contains(saved.id) else {
            // Only the recipe being saved uses it: what is new of it is a correction of the food, whole.
            let saysNothingNew = (scanned == nil || scanned == saved.micronutrients) && (typed.barcode == nil || typed.barcode == saved.barcode)
            return saysNothingNew ? saved : nil
        }
        foodItems[index] = takingLabel(saved, typed, scanned: scanned, purpose)
        return foodItems[index]
    }

    /// `saved` with what the label scanned for a food of the same numbers says and it does not: its barcode, the serving line
    /// and, where the food itself was saved and not a recipe's line (whose row may hold older ones), the vitamins. The same
    /// food where there is nothing.
    private static func takingLabel(_ saved: FoodItem, _ typed: FoodItem, scanned: Micronutrients?, _ purpose: CustomIngredientPurpose) -> FoodItem {
        var out = saved
        if saved.barcode == nil { out.barcode = typed.barcode }
        if saved.servingSize == typed.servingSize, saved.servingUnit == typed.servingUnit {
            if typed.barcode != nil, saved.servingDescription == nil { out.servingDescription = typed.servingDescription }
            if purpose == .ownFood, let scanned { out.micronutrients = scanned }
        }
        if out != saved { out.lastVerified = typed.lastVerified }
        return out
    }

    /// Whether both have a barcode, and not the same one.
    private static func hasOtherBarcode(_ saved: FoodItem, _ typed: FoodItem) -> Bool {
        guard let held = FoodBarcode.normalized(saved.barcode), let scanned = typed.barcode else { return false }
        return held != scanned
    }

    /// Which saved food of its name a row rewrites. Without a household, the first. With one: the one of the same barcode,
    /// since that label was scanned again; else one that other shared recipes don't use, and whose barcode is not another.
    /// In a recipe that took a copy of somebody's food, that copy before another of its name.
    private static func replaced(by typed: FoodItem, among named: [Int], in foodItems: [FoodItem], _ shared: HouseholdSharedFoods) -> Int? {
        guard !shared.all.isEmpty || named.contains(where: { foodItems[$0].isHouseholdCopy }) else { return named.first }
        if let barcode = typed.barcode, let scannedAgain = named.first(where: { foodItems[$0].barcode == barcode }) { return scannedAgain }
        let free = named.filter { !shared.keptApart.contains(foodItems[$0].id) && !hasOtherBarcode(foodItems[$0], typed) }
        return free.first { hasSameNumbers(foodItems[$0], typed) } ?? free.first { foodItems[$0].isHouseholdCopy } ?? free.first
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

    /// - Parameter inputs: The editor's ingredient rows, in order; a row with no name and no kept line is passed over.
    /// - Parameter selectionCatalog: The foods a picked row's id is looked up in; nil looks in `foodItems`.
    /// - Parameter foodItems: The person's foods, to which typed rows are saved.
    /// - Parameter verifiedAt: When the person confirmed the rows' numbers.
    /// - Parameter sharedFoods: Foods that recipes shared with a household use (household step 2d, owner 2026-12-11:
    ///   "Other numbers under a shared food's name make a food of your own"). Typed under the name of one with other
    ///   numbers, a row becomes a food beside it and the shared one stays as it is; typed with the same numbers, it is
    ///   that food. Empty without a household: the row rewrites the food of its name, as always.
    ///   One only the recipe being saved uses is corrected by other numbers, and stays as it is with the same: opening a
    ///   recipe and saving it corrects nothing.
    /// - Parameter uses: The foods the recipe being saved uses now, empty for a new one: only of those may a typed row mean the
    ///   copy of somebody else's food that a recipe took (``CustomIngredientPurpose``).
    public static func recipeIngredients(
        from inputs: [ManualRecipeIngredientInput],
        selectionCatalog: [FoodItem]? = nil,
        in foodItems: inout [FoodItem],
        verifiedAt: Date,
        keepingApart sharedFoods: HouseholdSharedFoods = .none,
        recipeUses uses: Set<UUID> = []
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
                keepingApart: sharedFoods,
                as: .recipeLine(using: uses)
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
