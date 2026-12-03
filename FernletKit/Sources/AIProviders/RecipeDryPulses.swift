// RecipeDryPulses.swift
// AIProviders
//
// Beans and peas by the pound (the owner's decision of 2026-12-03): "1 lb black beans" with no word of a can, or of
// being cooked or dried, is a bag of dry ones, so the line reads as dried: one to check. By the cup, in a can, drained,
// or below half a pound they stay what the owner picked for the words, which is the drained can.

import Foundation
import FernletDomainModel

/// Whether a line weighs beans or peas as they are sold dry.
nonisolated enum RecipeDryPulses {
    /// Half a pound, in grams, a little under for rounding.
    static let leastGrams = 226.7
    /// What the foods are called, the last word of the name, in the singular. FROZEN ENGLISH MATCHING INPUTS.
    static let heads: Set<String> = ["bean", "pea", "chickpea", "garbanzo"]
    /// Words of a line whose beans are in a can, cooked, or said to be dry already. FROZEN ENGLISH MATCHING INPUTS.
    static let otherwise: Set<String> = [
        "can", "cans", "canned", "tin", "tins", "tinned", "jar", "jars", "jarred", "cooked", "boiled", "steamed", "drained", "rinsed", "dried", "dry",
        "frozen", "fresh", "sprouted", "leftover", "baked", "refried", "roasted"
    ]

    /// `parsed` read as dried, when the line weighs half a pound or more of beans or peas bound to a row that is not dry;
    /// else nil.
    static func dried(_ parsed: ParsedIngredientLine, line: String, on match: RecipeFoodMatch) -> ParsedIngredientLine? {
        guard match.kind != .own, let unit = RecipeUnit.normalized(parsed.unit), unit.dimension == .mass,
              let grams = unit.baseAmount(for: parsed.quantity), grams >= leastGrams,
              let head = RecipeFoodMatcher.contentWords(parsed.name).last, heads.contains(FoodWordStem.of(head)),
              otherwise.isDisjoint(with: FoodWordStem.letters(of: line)), isPulse(match.item), !isDry(match.item) else { return nil }
        var read = parsed
        read.states.insert(.dried)
        return read
    }

    /// Whether a row is a dry bean or pea.
    static func isDry(_ food: FoodItem) -> Bool {
        let state = RecipeRowState(name: food.name, category: food.category)
        return state.family == .legume && state.isUncooked && !state.isCooked && !state.isCanned
    }

    private static func isPulse(_ food: FoodItem) -> Bool {
        RecipeRowState(name: food.name, category: food.category).family == .legume && !RecipeLineWeight.isPackaged(food)
    }
}
