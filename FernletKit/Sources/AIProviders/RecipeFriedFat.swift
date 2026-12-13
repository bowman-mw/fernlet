// RecipeFriedFat.swift
// AIProviders
//
// The oil a fry leaves in the pan (owner's pick, 2026-12-13): "300 ml olive oil (you pour most of it off)" counted all of
// it, 2,465 kcal. Fifteen percent is taken up, where the line says that the rest is poured off or not eaten, or where a cup
// or more is for frying. An estimate, always one to check; the line as written stays with its row.
//
// FROZEN matching inputs: `LocalizationBoundaryTests.frozenRecipeFriedFat` pins them.

import Foundation
import FernletDomainModel

/// How much of a frying fat is eaten.
nonisolated enum RecipeFriedFat {
    /// The share taken up by what is fried (the owner's).
    static let share = 0.15
    /// Least grams of fat "for frying" that are a pan of it: a cup of oil, or a little under.
    static let fewestGrams = 200.0
    /// Last words of a fat's name, singular.
    static let fats: Set<String> = ["oil", "lard", "shortening", "ghee", "tallow", "dripping", "butter", "margarine"]
    /// A line that says most of its fat is not eaten.
    static let left = #"\b(?:pour|drain|tip|strain|throw|discard)(?:ed|ing|s)?\s+(?:off\s+|out\s+|away\s+)?(?:most|nearly\s+all|almost\s+all|the\s+(?:rest|excess))\b|\b(?:most|nearly\s+all|almost\s+all)\s+(?:of\s+(?:it|this|the\s+oil)\s+)?(?:(?:is|gets?|will\s+be)\s+)?(?:poured|drained|discarded|thrown|left\s+behind|left\s+in\s+the\s+pan)\b|\b(?:won['’]?t|don['’]?t|do\s+not|will\s+not)\s+(?:eat|absorb)\s+(?:(?:it\s+)?all|most)\b|\bnot\s+all\s+(?:of\s+it\s+)?(?:(?:is|gets?|will\s+be)\s+)?(?:eaten|absorbed)\b"#
    /// A line that says its fat is to fry in.
    static let frying = #"\b(?:for|to)\s+(?:(?:deep|shallow|pan)[\s-]*)?(?:fat[\s-]+)?fry(?:ing)?\b|\bdeep[\s-]?fry(?:ing)?\b"#

    /// `amount` of a fat, in the share of it that is eaten when the line says the rest stays behind; else as it is.
    static func eaten(_ amount: RecipeWeighedAmount, parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> RecipeWeighedAmount {
        guard let last = RecipeFoodMatcher.contentWords(parsed.name).last.map(FoodWordStem.of), fats.contains(last),
              let grams = RecipeLineWeight.grams(amount, on: food), grams > 0,
              RecipeLineText.has(left, in: line) || (grams >= fewestGrams && RecipeLineText.has(frying, in: line)) else { return amount }
        return RecipeWeighedAmount(quantity: (grams * share * 10).rounded() / 10, unit: RecipeUnit.gram.rawValue, isStated: false, isEstimate: true)
    }
}
