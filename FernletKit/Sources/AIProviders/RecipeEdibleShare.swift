// RecipeEdibleShare.swift
// AIProviders
//
// What is eaten of food bought by weight in its shell or on its bone (owner-approved 2026-12-03, Ingredient picks page
// 2): "2 lb mussels" weighed 907 g of mussel meat. USDA's rows are the edible part, so the written weight is taken in
// the owner's share of it: an estimate, always one to check.

import Foundation
import FernletDomainModel

/// The edible share of a bought weight.
nonisolated enum RecipeEdibleShare {
    /// One kind of food and how much of its bought weight is eaten.
    struct Share: Sendable, Equatable {
        /// The last word of the food, in the singular.
        let food: String
        /// Words of which the line must say one.
        let saying: Set<String>
        /// The share eaten.
        let share: Double

        init(_ food: String, _ share: Double, saying: Set<String> = []) {
            self.food = food
            self.saying = saying
            self.share = share
        }
    }

    /// The owner's shares, first match first. FROZEN ENGLISH MATCHING INPUTS: `LocalizationBoundaryTests` pins them.
    static let shares: [Share] = [
        .init("mussel", 0.25), .init("clam", 0.17), .init("wing", 0.54), .init("oxtail", 0.5),
        .init("rib", 0.6), .init("drumstick", 0.6), .init("chicken", 276.0 / 454, saying: ["whole"])
    ]
    /// Cuts sold off the bone as often as on it, beside the words that say the waste is gone. FROZEN ENGLISH MATCHING INPUTS.
    static let offTheBone: Set<String> = ["country", "jar", "tin", "tinned", "smoked"]

    /// `amount` of `food`, in the share of it that is eaten when the line weighs food as it is bought; else as it is.
    static func eaten(_ amount: RecipeWeighedAmount, parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> RecipeWeighedAmount {
        guard RecipeUnit.normalized(amount.unit)?.dimension == .mass, amount.portion == nil, !amount.isAgreed,
              let grams = RecipeLineWeight.grams(amount, on: food), let share = share(of: parsed, line: line, on: food) else { return amount }
        return RecipeWeighedAmount(
            quantity: (grams * share * 10).rounded() / 10, unit: RecipeUnit.gram.rawValue, isStated: false, isAgreed: true)
    }

    /// Words of an aisle whose products are cooked. FROZEN, compared with the catalog's English categories.
    static let preparedAisles: [String] = ["cooked", "prepared", "entree", "appetizer"]

    private static func isPrepared(_ food: FoodItem) -> Bool {
        let aisle = FoodItemSearch.normalized(food.category)
        return preparedAisles.contains { aisle.contains($0) }
    }

    /// What a row says a pound of the whole bird yields, as a share of it, or nil.
    private static func yield(of food: FoodItem) -> Double? {
        let portion = food.portions.prefix(FoodPortionReader.maxPortionsRead).first { ($0.unit + " " + ($0.description ?? "")).localizedCaseInsensitiveContains("yield from 1 lb ready-to-cook") }
        guard let portion, portion.amount > 0, portion.gramWeight > 0 else { return nil }
        let share = portion.gramWeight / portion.amount / gramsInAPound
        return share < 1 ? share : nil
    }

    private static let gramsInAPound = 453.592

    /// The share of the line's food that is eaten, or nil when it is bought as it is eaten.
    private static func share(of parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> Double? {
        let words = Set(FoodWordStem.letters(of: line))
        guard words.isDisjoint(with: RecipeFoodWords.wasteGone), words.isDisjoint(with: offTheBone),
              let head = RecipeFoodMatcher.contentWords(parsed.name).last.map(FoodWordStem.of) else { return nil }
        let state = RecipeRowState(name: food.name, category: food.category)
        // A whole duck's is USDA's own: what a pound of one yields.
        if words.contains("whole"), let bird = RecipeFoodWords.birds.first(where: { $0 == head }), let yielded = yield(of: food), bird != "chicken" { return yielded }
        guard state.family == .meat || (RecipeLineWeight.isPackaged(food) && !isPrepared(food)), !state.isCanned, !state.isCoated, !state.isCooked || state.isUncooked else { return nil }
        let found = shares.first { $0.food == head && ($0.saying.isEmpty || !$0.saying.isDisjoint(with: words)) }
        // Short ribs are sold off the bone as often as on it.
        if head == "rib", words.contains("short"), !words.contains("bone") { return nil }
        // The owner's share is of a chicken's drumstick (2026-12-04).
        if head == "drumstick", words.contains("turkey") { return nil }
        return found?.share
    }
}
