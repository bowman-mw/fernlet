// FernletStore+RecipeParts.swift
// Fernlet
//
// A recipe in several pictures (owner picks 2026-11-30, build spec lane 3a): the LINKED SAVE. A
// reading of several pictures, or of text with part headings, plans one recipe per part that is its
// own recipe and one dish (``AIProviders/RecipeLinkPlan``). The parts flow opens the recipe editor
// once per planned recipe, sub-recipes first and the dish last (owner pick 4A), and this file is
// everything under those editors:
//
// - ``LinkedRecipeSave`` holds one plan and the recipes saved from it so far.
// - ``FernletStore/recipeSeed(for:in:)`` builds the editor's seed for one planned recipe. Its rows
//   are bound to catalog foods as a pasted recipe's are, and each row that uses a sub-recipe ALREADY
//   SAVED from this plan arrives bound to that recipe (recipes as building blocks: the row's food is
//   the recipe's own recipe food, counted in servings). The amount is the line's share of what the
//   saved recipe makes: "90 ml" of a recipe that makes 1 litre in 4 servings is 0.36 servings, read
//   from the SAVED recipe, so a Makes or Servings the person changed in its editor is what counts.
// - A link the nesting rules refuse (three levels, no loops), or whose recipe has no recipe food yet,
//   or whose sub-recipe was not saved, leaves its row an ordinary unmatched line ("Pick a food for
//   …", with "Make a recipe for it").
// - ``FernletStore/removeRecipes(savedIn:)`` takes back what was saved, for "Cancel, remove them".
// - ``LinkedRecipeSave/recordSavedBefore(_:nameAsRead:recipeBook:)`` starts a plan from what an
//   interrupted review of the same share already saved (owner pick 2026-12-03): those recipes are
//   held as saved from the start, so no editor opens on them and later rows are bound to them.
//
// Nothing here saves a recipe: the editor does, on the person's tap, and the flow records the result
// with ``LinkedRecipeSave/recordSaved(_:for:)``.

import Foundation
import AIProviders
import AppServices
import FernletDomainModel

/// One plan of linked recipes being saved, one editor at a time: the plan, where the share came from,
/// and the recipes saved from it so far. A value the parts flow keeps in its state.
struct LinkedRecipeSave {
    /// The recipes to make, sub-recipes first and the dish last.
    let plan: RecipeLinkPlan
    /// Where the share came from; nil for text pasted inside the app. Only the dish keeps its link.
    let source: SharedRecipeSource?
    /// The recipes saved so far, by their planned recipe's id.
    private(set) var saved: [PlannedRecipe.ID: RecipeDefinition] = [:]

    init(plan: RecipeLinkPlan, source: SharedRecipeSource?) {
        self.plan = plan
        self.source = source
    }

    /// The save for a parts seed as the parts screen left it.
    init(parts: SharedRecipePartsSeed) {
        self.init(plan: parts.reading.plan(), source: parts.source)
    }

    /// The next recipe to open the editor on, in plan order; nil when every one is saved.
    var next: PlannedRecipe? {
        plan.recipes.first { saved[$0.id] == nil }
    }

    /// Where ``next`` stands, counted from 1 ("Recipe 2 of 3"); nil when every one is saved.
    var nextPosition: Int? {
        plan.recipes.firstIndex { saved[$0.id] == nil }.map { $0 + 1 }
    }

    /// How many recipes the plan makes.
    var count: Int { plan.recipes.count }

    /// Whether every planned recipe is saved.
    var isFinished: Bool { next == nil }

    /// Notes the recipe the editor just saved for the planned recipe `id` (the editor's `onCreated`).
    /// Ignored for an id the plan does not hold.
    mutating func recordSaved(_ recipe: RecipeDefinition, for id: PlannedRecipe.ID) {
        guard plan.recipe(id) != nil else { return }
        saved[id] = recipe
    }

    /// Holds as saved every planned recipe that an interrupted review of the same share saved before
    /// (owner pick 2026-12-03), so its editor is passed over and the rows that use it are bound to
    /// it exactly as to a recipe saved a moment ago.
    ///
    /// A planned recipe counts when an entry of `noted` has its id (`PlannedRecipe.id`) AND its name
    /// as read (trimmed, case ignored) AND names a recipe that is still in `recipeBook`. The newest
    /// such entry wins. An entry for a recipe deleted since, for another name, or for a planned
    /// recipe the plan no longer makes (the parts were arranged differently) marks nothing: that
    /// recipe is offered as usual.
    ///
    /// - Parameter noted: The share's noted recipes for this dish (``SharedRecipeResume/savedParts``).
    /// - Parameter nameAsRead: Each planned recipe's name as the share was read
    ///   (``RecipePartsReviewModel/nameAsRead(_:)``).
    /// - Parameter recipeBook: The recipes saved now.
    mutating func recordSavedBefore(
        _ noted: [SharedRecipeReviewNote.SavedPart], nameAsRead: (PlannedRecipe.ID) -> String,
        recipeBook: [RecipeDefinition]
    ) {
        guard !noted.isEmpty, !recipeBook.isEmpty else { return }
        let entries = noted.prefix(SharedRecipeInbox.maxNotedRecipes)
        let inBook = Set(recipeBook.map(\.id))
        for planned in plan.recipes.prefix(RecipePartsReader.maxBlocks + 1) where saved[planned.id] == nil {
            let name = SharedRecipeResume.nameKey(nameAsRead(planned.id))
            let entry = entries.last { candidate in
                candidate.plannedID == planned.id && inBook.contains(candidate.recipeID)
                    && SharedRecipeResume.nameKey(candidate.name) == name
            }
            guard let entry, let recipe = recipeBook.first(where: { $0.id == entry.recipeID }) else { continue }
            saved[planned.id] = recipe
        }
    }
}

extension RecipeLinkPlan {
    /// How many planned recipes stand above `id` in the longest chain that uses it: 0 for the dish, 1
    /// for a sub-recipe the dish uses, 2 for one a sub-recipe of the dish uses. One relaxing pass per
    /// planned recipe (R2); the plan is loop-free by construction.
    func levelsAbove(_ id: PlannedRecipe.ID) -> Int {
        var above: [PlannedRecipe.ID: Int] = [:]
        for _ in recipes.prefix(RecipePartsReader.maxBlocks + 1) {
            for recipe in recipes {
                let own = above[recipe.id] ?? 0
                for use in recipe.uses where use.recipeID != recipe.id {
                    above[use.recipeID] = max(above[use.recipeID] ?? 0, own + 1)
                }
            }
        }
        return min(above[id] ?? 0, RecipePartsReader.maxBlocks)
    }
}

extension PastedRecipeSeed {
    /// The editor row for a planned line that could not be bound to its sub-recipe: unbound, the
    /// line's food typed into the search, and its amount and unit kept when it states them, so
    /// "Make a recipe for it" opens with that amount as the new recipe's Makes.
    static func unmatchedInput(
        for line: PastedIngredientLine, keeping id: UUID
    ) -> ManualRecipeIngredientInput {
        let food = line.food.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = food.isEmpty ? line.original : food
        guard let quantity = line.quantity, quantity.isFinite, quantity > 0,
              quantity <= SharedRecipeLimits.maxQuantity, let unit = line.unit else {
            return ManualRecipeIngredientInput(id: id, name: name)
        }
        return ManualRecipeIngredientInput(id: id, name: name, quantity: quantity, unit: unit)
    }

    /// Replaces the row at `index`, keeping its place, with `input` and its note. `input` must carry
    /// the old row's id, which is what the notes are keyed by. Nothing happens out of range.
    mutating func setRow(at index: Int, to input: ManualRecipeIngredientInput, note: RowNote?) {
        guard ingredients.indices.contains(index) else { return }
        rowNotes[ingredients[index].id] = nil
        ingredients[index] = input
        rowNotes[input.id] = note
    }
}

extension FernletStore {
    /// The editor's seed for one planned recipe of `save`'s plan, given what the plan has saved so far.
    ///
    /// Rows bind to catalog foods as a pasted recipe's do. Each row that uses a sub-recipe already
    /// saved from this plan is bound to that recipe instead (see the file header), with a note naming
    /// it ("Linked to your recipe “Herb oil”. The recipe says “90 ml dill oil”."), marked Check when
    /// the link was a guess or the amount could not be measured against what the recipe makes. A row
    /// whose link cannot be bound is left unmatched. A sub-recipe's seed carries its proposed Makes,
    /// marked to check (owner pick 5A). Only the dish's seed keeps the share's link, its page's
    /// nutrition line and its picture; a sub-recipe's notes are its own.
    func recipeSeed(for planned: PlannedRecipe, in save: LinkedRecipeSave) -> PastedRecipeSeed {
        // A sub-recipe of a shared recipe is still "what the recipe says", with no link of its own.
        let source = planned.isDish ? save.source : save.source.map { _ in SharedRecipeSource() }
        var seed = PastedRecipeSeed(
            draft: planned.draft, rows: PastedRecipeReader.rows(for: planned.draft, catalog: foodCatalog),
            shared: source)
        seed.makes = planned.makes?.validated
        seed.makesIsProposed = seed.makes != nil

        let levelsAbove = save.plan.levelsAbove(planned.id)
        var emptyRows: Set<UUID> = []
        for use in planned.uses.prefix(RecipeLimits.maxIngredients) {
            guard seed.ingredients.indices.contains(use.ingredientIndex),
                  planned.draft.ingredients.indices.contains(use.ingredientIndex) else { continue }
            let line = planned.draft.ingredients[use.ingredientIndex]
            let rowID = seed.ingredients[use.ingredientIndex].id
            // The line the note quotes; the whole-batch row the plan adds for a part no line names has none.
            let quoted = use.lineID == nil ? "" : line.shown
            if let sub = liveRecipe(save.saved[use.recipeID]),
               let bound = linkedRow(use, to: sub, levelsAbove: levelsAbove, keeping: rowID) {
                seed.setRow(at: use.ingredientIndex, to: bound.input, note: PastedRecipeSeed.RowNote(
                    match: bound.needsCheck ? .check : .confident, original: quoted,
                    seededFoodItemId: sub.id, isShared: source != nil, linkedRecipeName: sub.name))
                continue
            }
            let unmatched = PastedRecipeSeed.unmatchedInput(for: line, keeping: rowID)
            if unmatched.trimmedName.isEmpty { emptyRows.insert(rowID) }
            seed.setRow(at: use.ingredientIndex, to: unmatched, note: PastedRecipeSeed.RowNote(
                match: .noMatch, original: line.shown, seededFoodItemId: nil, isShared: source != nil))
        }
        // An unnamed part that was never saved leaves a row with nothing to say: dropped.
        seed.ingredients.removeAll { emptyRows.contains($0.id) }
        for id in emptyRows { seed.rowNotes[id] = nil }
        return seed
    }

    /// The row that uses `sub`, a recipe saved from the plan, or nil when it may not or cannot: the
    /// chain would pass `RecipeNestingLimits.maxDepth` levels or loop (checked against the recipes as
    /// they are saved NOW, since the person may have added recipes of their own to `sub` in its
    /// editor), or `sub` has no recipe food (a line of its own does not add up).
    ///
    /// `levelsAbove` is how many planned recipes will stand above the recipe this row is in. The
    /// recipe being seeded is not saved yet, so nothing can loop through it; a loop already inside
    /// `sub` reads as too deep (``FernletDomainModel/RecipeNestingGraph/height(of:)``).
    private func linkedRow(
        _ use: PlannedRecipeUse, to sub: RecipeDefinition, levelsAbove: Int, keeping id: UUID
    ) -> (input: ManualRecipeIngredientInput, needsCheck: Bool)? {
        let graph = RecipeNestingGraph(recipes: allRecipesForNesting)
        guard levelsAbove + 1 + graph.height(of: sub.id) <= RecipeNestingLimits.maxDepth,
              let food = prepareRecipeFood(for: sub) else { return nil }
        let servings = use.servings(ofBatchServings: sub.servings, makes: sub.makes)
        guard servings.isFinite, servings > 0 else { return nil }
        let grams = food.exactMacros
        let input = ManualRecipeIngredientInput(
            id: id, name: sub.name, selectedFoodItemId: sub.id,
            quantity: min(servings, SharedRecipeLimits.maxQuantity), unit: RecipeUnit.serving.rawValue,
            protein: grams.protein, carbs: grams.carbs, fat: grams.fat)
        return (input, !use.isSure || !Self.measures(use.amount, against: sub.makes))
    }

    /// Whether a row's amount can be counted against what its sub-recipe makes: there is no amount
    /// (the whole batch is meant), or both are masses or both volumes. When it cannot, the row falls
    /// back to the whole batch (`AIProviders/PlannedRecipeUse/servings(ofBatchServings:makes:)`),
    /// which the person must check.
    static func measures(_ amount: RecipeYield?, against makes: RecipeYield?) -> Bool {
        guard let amount = amount?.validated else { return true }
        guard let makes = makes?.validated,
              let used = amount.recipeUnit?.dimension, let made = makes.recipeUnit?.dimension else { return false }
        return used == made
    }

    /// `recipe` as the book holds it now, or nil when it is no longer there. The editor hands back
    /// the recipe it added a moment BEFORE it saved its Makes, so the live row is the one to read.
    private func liveRecipe(_ recipe: RecipeDefinition?) -> RecipeDefinition? {
        guard let recipe else { return nil }
        return recipes.first { $0.id == recipe.id }
    }

    /// Removes every recipe `save` has saved so far that is still in the book: "Cancel, remove them".
    /// The dish and any user go first, so no recipe is left holding a frozen copy of one removed after
    /// it. Returns how many were removed.
    @discardableResult
    func removeRecipes(savedIn save: LinkedRecipeSave) -> Int {
        var removed = 0
        for planned in save.plan.recipes.reversed() {
            guard let recipe = liveRecipe(save.saved[planned.id]) else { continue }
            deleteRecipe(recipe)
            removed += 1
        }
        return removed
    }

    /// The editor's seed for `parts` read as ONE flat recipe: every part merged into the dish in
    /// order, nothing linked, nothing its own recipe, under the dish's own name and servings. Nil
    /// when no part is kept. For a caller that has no parts screen to show.
    func flatRecipeSeed(for parts: SharedRecipePartsSeed) -> PastedRecipeSeed? {
        var reading = parts.reading
        // Read before the roles change: with every part in the dish, its first part would name it.
        reading.dishTitle = parts.reading.dishName
        reading.dishServings = parts.reading.servings
        for part in reading.parts.prefix(RecipePartsReader.maxBlocks) {
            reading.setRole(.dish, part: part.id)
        }
        let save = LinkedRecipeSave(plan: reading.plan(), source: parts.source)
        return save.plan.dish.map { recipeSeed(for: $0, in: save) }
    }
}
