// HouseholdOthersRecipes.swift
// FernletHousehold
//
// What somebody else's recipes come to on this device (household step 2d): each with the recipes it uses put in and its
// numbers worked out, and the foods all of them bring. Their author decides how much there is, so it is worked out where the
// rows are read, off the main actor, and only when one of them changed.

import FernletDomainModel
import Foundation

nonisolated extension HouseholdRecipeContent {
    /// This content with `hiddenName` in place of every name that holds a word Fernlet doesn't show: the recipe's, those of the
    /// recipes inside, and its foods'.
    func hidingNames(_ hiddenName: String) -> HouseholdRecipeContent {
        func shown(_ name: String) -> String { ItemNameModeration.containsBlockedTerm(name) ? hiddenName : name }
        var out = self
        out.recipe.name = shown(recipe.name)
        for index in out.blocks.indices { out.blocks[index].name = shown(out.blocks[index].name) }
        for index in out.foods.indices where !out.foods[index].source.isBundledReference { out.foods[index].name = shown(out.foods[index].name) }
        return out
    }
}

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
    /// Whose recipe brought each of ``foods``, by its id.
    private(set) var owners: [UUID: HouseholdMemberID] = [:]
    /// The ids two people use for different foods.
    private(set) var disputed: Set<UUID> = []

    /// None.
    init() {}

    /// Works them out of `shelf`; what `previous` holds is taken when none of the rows changed.
    /// A name that holds a word Fernlet doesn't show is `hiddenName` in all of it: an ingredient, a section, a copy kept.
    init(of shelf: HouseholdRecipeShelf, previous: HouseholdRecipeShelf?, hiddenName: String) {
        let shared = shelf.recipes.values.filter { !$0.isMine }.sorted { $0.key < $1.key }
        rows = Dictionary(shared.map { ($0.key, $0.rowDigest) }, uniquingKeysWith: { first, _ in first })
        if let before = previous?.others, before.rows == rows {
            self = before
            return
        }
        // R2: bounded by the rows one phone holds.
        for recipe in shared {
            let whole = HouseholdRecipeCopies.standingAlone(recipe, in: shelf).hidingNames(hiddenName).replacing(recipes: [:], foods: [:])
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
        for id in disputed { (foods[id], owners[id]) = (nil, nil) }
    }
}
