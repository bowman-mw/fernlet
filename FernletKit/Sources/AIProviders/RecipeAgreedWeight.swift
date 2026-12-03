// RecipeAgreedWeight.swift
// AIProviders
//
// The seam for weights the owner picks for things no catalog row weighs: a head of garlic, a bunch of
// cilantro, a can of beans, a packet of yeast (2026-12-02). Empty until the owner's list is in: a weight
// is never invented.

import Foundation
import FernletDomainModel

/// One agreed weight.
nonisolated struct RecipeAgreedWeight: Sendable, Equatable {
    /// What the line counts the food by, or nil for a bare count ("1 shallot").
    let noun: RecipeCountNoun?
    /// The food's words, singular; the row's name must say them all. Empty means any food.
    let food: String
    /// What one weighs.
    let grams: Double

    /// The table, specific foods before any. To add a weight, add a line: for example
    /// `RecipeAgreedWeight(noun: .head, food: "garlic", grams: 40)`. FROZEN ENGLISH MATCHING INPUTS.
    static let table: [RecipeAgreedWeight] = []

    /// The line's amount by the first agreed weight for it, or nil. Marked as assumed, so the row is one
    /// to check and shows the weight taken.
    static func amount(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> RecipeWeighedAmount? {
        guard !table.isEmpty, parsed.quantity > 0, parsed.quantity <= RecipeConversionLimits.maxCount else { return nil }
        let noun: RecipeCountNoun?
        switch parsed.unitReading {
        case .countNoun(let said): noun = said
        case .bareCount, .countWord: noun = nil
        case .stated, .bottle, .byEye: return nil
        }
        let stems = Set(FoodItemSearch.normalized(food.name).split(separator: " ").map { FoodWordStem.of(String($0)) })
        guard let agreed = table.first(where: { entry in
            entry.noun == noun && entry.food.split(separator: " ").allSatisfy { stems.contains(FoodWordStem.of(String($0))) }
        }) else { return nil }
        let option = RecipePortionOption(
            source: .typicalSize, label: noun?.rawValue ?? RecipePortionPicker.gramsForOneLabel, gramsPerOne: agreed.grams, dimension: .count)
        return RecipeWeighedAmount(quantity: parsed.quantity, unit: RecipeUnit.each.rawValue, portion: option, isStated: false)
    }
}
