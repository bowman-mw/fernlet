// HouseholdShownCache.swift
// FernletHousehold
//
// What the person's own shared recipes look like, worked out once (household step 2d). Every save of theirs starts from it and
// every screen reads it, for all of them; each takes the book's foods, two sets of digests and a merge. Kept for a recipe as
// long as nothing it was made of changed. ONLY a recipe that uses no other recipe is kept: what one that does looks like hangs
// on those too.

import FernletDomainModel
import Foundation

/// The book's copy of a recipe, taken apart.
struct HouseholdBookSide {
    /// The recipe with its foods, in one piece.
    let content: HouseholdRecipeContent
    /// Its parts.
    let parts: HouseholdRecipeParts
}

/// The shown contents of the person's own recipes, each with all it was made of.
@MainActor
final class HouseholdShownCache {
    /// Everything a shown content is made of, but the foods, which are looked at together.
    struct Key: Equatable {
        /// The book's recipe.
        let recipe: RecipeDefinition
        /// The household's row and whether it is live.
        let row: Data?, isLive: Bool
        /// The words of the acts that are not there yet, by the names they are kept under, and what the switch was last set to.
        let words: [String], shares: Bool?
        /// The older texts this device knows, and what both sides said last.
        let oldTexts: [String], agreed: HouseholdRecipeParts?
    }

    private var foods: [FoodItem] = []
    private var books: [UUID: (recipe: RecipeDefinition, side: HouseholdBookSide)] = [:]
    private var kept: [UUID: (key: Key, shown: HouseholdMergedRecipe)] = [:]
    /// How many of the book's recipes were taken apart: what a save costs.
    private(set) var worked = 0

    /// Forgets everything once one of the person's foods changed. The same list twice costs nothing to compare.
    func noteFoods(_ now: [FoodItem]) {
        guard now != foods else { return }
        foods = now
        forget()
    }

    /// Forgets everything: the foods of others' recipes changed.
    func forget() {
        books = [:]
        kept = [:]
    }

    /// The book's copy of `recipe`, taken apart now or before.
    func book(_ recipe: RecipeDefinition, make: () -> HouseholdBookSide?) -> HouseholdBookSide? {
        if let held = books[recipe.id], held.recipe == recipe { return held.side }
        guard let made = make() else { return nil }
        worked += 1
        books[recipe.id] = (recipe, made)
        return made
    }

    /// What is shown of `id`, kept under `key` or made now.
    func shown(_ id: UUID, key: Key, make: () -> HouseholdMergedRecipe?) -> HouseholdMergedRecipe? {
        if let held = kept[id], held.key == key { return held.shown }
        guard let made = make() else { return nil }
        kept[id] = (key, made)
        return made
    }
}
