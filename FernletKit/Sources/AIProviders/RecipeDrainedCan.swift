// RecipeDrainedCan.swift
// AIProviders
//
// A can's own size on a row of drained food (2026-12-03): "1 can (15 oz) black beans" weighed 425 g of drained
// beans, the liquid with them. It is the agreed drained weight of a can, in proportion to the size written.

import Foundation
import FernletDomainModel

/// The drained weight of a sized can.
nonisolated enum RecipeDrainedCan {
    /// `amount` of `food`, drained when it is a can's or jar's label weight and the row is of drained food or the line
    /// drains it; as it is when the line states the drained weight itself, or no can of the food has an agreed one.
    static func drained(_ amount: RecipeWeighedAmount, parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> RecipeWeighedAmount {
        guard RecipeUnit.normalized(amount.unit)?.dimension == .mass, amount.portion == nil, !amount.isAgreed,
              leavesLiquidOut(food) || parsed.states.contains(.drained), isSizedCan(line) || RecipeDryPulses.isACan(parsed, line: line, on: food),
              let net = RecipeLineWeight.grams(amount, on: food),
              let can = RecipeAgreedWeight.drained(parsed, line: line, on: food) else { return amount }
        let grams = (net * can.grams / can.net * 10).rounded() / 10
        return RecipeWeighedAmount(quantity: grams, unit: RecipeUnit.gram.rawValue, isStated: false, isAgreed: true)
    }

    /// Whether a row is a can's food without the liquid it is sold in: drained, or the meat alone.
    static func leavesLiquidOut(_ food: FoodItem) -> Bool {
        let state = RecipeRowState(name: food.name, category: food.category)
        return state.isDrained || (state.isCanned && state.family == .meat && !food.name.localizedCaseInsensitiveContains("liquid"))
    }

    /// Whether a line names a can or jar whose written size counts its liquid.
    static func isSizedCan(_ line: String) -> Bool {
        let folded = LanguagePack.folded(line)
        let words = Set(folded.split { !$0.isLetter }.map(String.init))
        guard !RecipeFoodWords.liquidContainers.isDisjoint(with: words) else { return false }
        return folded.range(of: statedDrained, options: .regularExpression) == nil
    }

    /// A drained weight a line states itself ("240 g drained", "drained weight 240 g"). FROZEN ENGLISH.
    static let statedDrained = #"\d\s*(?:g|grams?|oz|ounces?)\s*(?:net\s+)?drained|drained\s+weight"#
}
