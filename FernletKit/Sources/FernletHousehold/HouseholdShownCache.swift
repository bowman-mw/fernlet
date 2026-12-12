// HouseholdShownCache.swift
// FernletHousehold
//
// What the person's own shared recipes look like, worked out once (household step 2d). Every save of theirs starts from it and
// every screen reads it, for all of them; each takes the book's foods, two digests and a merge. Kept for a recipe as long as
// nothing it was made of changed. ONLY a recipe that uses no other recipe is kept: what one that does looks like hangs on
// those too.

import FernletDomainModel
import Foundation

/// The shown contents of the person's own recipes, each with all it was made of.
@MainActor
final class HouseholdShownCache {
    /// Everything a shown content is made of, but the foods, which are looked at together.
    struct Key: Equatable {
        /// The book's recipe.
        let recipe: RecipeDefinition
        /// The household's row and whether it is live.
        let row: Data?, isLive: Bool
        /// The waiting act's words, by the name they are kept under, and what the switch was last set to.
        let words: String?, shares: Bool?
        /// How many older texts this device knows.
        let oldTexts: Int
    }

    private var foods: [FoodItem] = []
    private var kept: [UUID: (key: Key, content: HouseholdRecipeContent)] = [:]
    /// The recipes whose book was found to hold what is shown, by what they were made of then.
    private var asShown: [UUID: Key] = [:]
    /// How many contents were worked out: what a save costs.
    private(set) var worked = 0

    /// Forgets everything once one of the person's foods changed. The same list twice costs nothing to compare.
    func noteFoods(_ now: [FoodItem]) {
        guard now != foods else { return }
        foods = now
        forget()
    }

    /// Forgets everything: the foods of others' recipes changed.
    func forget() {
        kept = [:]
        asShown = [:]
    }

    /// The content of `id`, kept under `key` or made now.
    func content(_ id: UUID, key: Key, make: () -> HouseholdRecipeContent?) -> HouseholdRecipeContent? {
        if let held = kept[id], held.key == key { return held.content }
        guard let made = make() else { return nil }
        worked += 1
        kept[id] = (key, made)
        return made
    }

    /// Whether the book was found to hold what is shown of `id`, with nothing changed since.
    func bookIsAsShown(_ id: UUID, key: Key) -> Bool { asShown[id] == key }

    /// Notes that the book holds what is shown of `id`.
    func noteBookIsAsShown(_ id: UUID, key: Key) { asShown[id] = key }
}
