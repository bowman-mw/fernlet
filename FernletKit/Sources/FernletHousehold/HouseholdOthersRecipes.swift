// HouseholdOthersRecipes.swift
// FernletHousehold
//
// What somebody else's recipes come to on this device (household step 2d): each with the recipes it uses put in and its
// numbers worked out, and the foods all of them bring. Their author decides how much there is, so it is worked out where the
// rows are read, off the main actor, and only when one of them changed.

import FernletDomainModel
import Foundation

/// Everybody else's recipes, ready to show.
nonisolated struct HouseholdOthersRecipes: Equatable, Sendable {
    /// The rows this was made of.
    private var rows: [HouseholdRecipeKey: Data] = [:]
    /// Each recipe standing by itself, with today's numbers of those it uses.
    private(set) var content: [HouseholdRecipeKey: HouseholdRecipeContent] = [:]
    /// The food each is when another recipe uses it.
    private(set) var standIns: [HouseholdRecipeKey: FoodItem] = [:]
    /// The foods they bring that are no catalog's, by id. Not those of two people under one id: neither answers for the
    /// other, and each recipe's own page reads its own.
    private(set) var foods: [UUID: FoodItem] = [:]

    /// None.
    init() {}

    /// Works them out of `shelf`; what `previous` holds is taken when none of the rows changed.
    init(of shelf: HouseholdRecipeShelf, previous: HouseholdRecipeShelf?) {
        let shared = shelf.recipes.values.filter { !$0.isMine }.sorted { $0.key < $1.key }
        rows = Dictionary(shared.map { ($0.key, $0.rowDigest) }, uniquingKeysWith: { first, _ in first })
        if let before = previous?.others, before.rows == rows {
            self = before
            return
        }
        var owners: [UUID: HouseholdMemberID] = [:], disputed: Set<UUID> = []
        // R2: bounded by the rows one phone holds.
        for recipe in shared {
            let whole = HouseholdRecipeCopies.standingAlone(recipe, in: shelf).replacing(recipes: [:], foods: [:])
            content[recipe.key] = whole
            standIns[recipe.key] = RecipeFood.make(for: whole.recipe, foodItems: whole.foods)
            for food in whole.foods where !food.source.isBundledReference && !food.isRecipeFood {
                guard let owner = owners[food.id] else {
                    foods[food.id] = food
                    owners[food.id] = recipe.key.author
                    continue
                }
                if owner != recipe.key.author, foods[food.id] != food { disputed.insert(food.id) }
            }
        }
        for id in disputed { foods[id] = nil }
    }
}
