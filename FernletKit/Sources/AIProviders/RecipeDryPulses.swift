// RecipeDryPulses.swift
// AIProviders
//
// Beans and peas by the pound (the owner's decision of 2026-12-03): "1 lb black beans" with no word of a can, or of
// being cooked or dried, is a bag of dry ones, so the line reads as dried: one to check. A can's own size with no can said
// ("15 oz black beans", "400 g chickpeas") is the drained can, to check too (the owner's answer of the same day). By the
// cup, in a can, drained, or below half a pound they stay what the owner picked for the words, which is the drained can;
// soaked ones ("chickpeas, soaked overnight") are dry at any amount.

import Foundation
import FernletDomainModel
import FoodCatalog

/// Whether a line weighs beans or peas as they are sold dry.
nonisolated enum RecipeDryPulses {
    /// Half a pound, in grams, a little under for rounding.
    static let leastGrams = 226.7
    /// What the foods are called, the last word of the name, in the singular. FROZEN ENGLISH MATCHING INPUTS.
    static let heads: Set<String> = ["bean", "pea", "chickpea", "garbanzo"]
    /// Words of a line whose beans are in a can, cooked, or kept another way. FROZEN ENGLISH MATCHING INPUTS.
    static let otherwise: Set<String> = [
        "can", "cans", "canned", "tin", "tins", "tinned", "jar", "jars", "jarred", "cooked", "boiled", "steamed",
        "frozen", "fresh", "sprouted", "leftover", "baked", "refried", "roasted"
    ]
    /// Words of a line whose beans came out of a can, unless they were soaked. FROZEN ENGLISH MATCHING INPUTS.
    static let drained: Set<String> = ["drained", "rinsed"]
    /// Words that say the beans are dry. FROZEN ENGLISH MATCHING INPUTS.
    static let dry: Set<String> = ["dried", "dry"]
    /// What a can's label weighs, in grams: 14 to 15.5 oz, 400 g and 425 g; or two of them.
    static let cans: [ClosedRange<Double>] = [396...440, 793...880]

    /// `parsed` read as dried, when the line soaks its beans or peas, says they are dry, or weighs half a pound or more of
    /// them and no can's size, and the row bound is not dry; else nil.
    static func dried(_ parsed: ParsedIngredientLine, line: String, on match: RecipeFoodMatch) -> ParsedIngredientLine? {
        let said = Set(FoodWordStem.letters(of: line))
        guard match.kind != .own, isNamed(parsed), otherwise.isDisjoint(with: said), !isDry(match.item) else { return nil }
        let isSaidDry = !dry.isDisjoint(with: said) || !RecipeLineRereading.soaked.isDisjoint(with: said)
        guard isSaidDry ? family(of: match.item) == .legume || RecipeLineWeight.isPackaged(match.item) : isByThePound(parsed, said: said, match: match) else { return nil }
        var read = parsed.naming(parsed.name.split(separator: " ").map(String.init).filter { !dry.contains(LanguagePack.folded($0)) })
        read.states.insert(.dried)
        return read
    }

    /// Whether a line weighs its beans as a bag of dry ones is sold.
    private static func isByThePound(_ parsed: ParsedIngredientLine, said: Set<String>, match: RecipeFoodMatch) -> Bool {
        guard let grams = grams(of: parsed), grams >= leastGrams, drained.isDisjoint(with: said), !cans.contains(where: { $0.contains(grams) }) else { return false }
        return isPulse(match.item) || (RecipeLineWeight.isPackaged(match.item) && !FoodWordStem.stems(in: match.item.category).isDisjoint(with: aisles))
    }

    /// Words of the aisles packaged beans are filed in. FROZEN ENGLISH MATCHING INPUTS.
    static let aisles: Set<String> = ["bean", "lentil"]

    /// Whether a line weighs its beans or peas by a can's own size and says no can: the drained can of them.
    static func isACan(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> Bool {
        let said = Set(FoodWordStem.letters(of: line))
        guard let grams = grams(of: parsed), cans.contains(where: { $0.contains(grams) }), isNamed(parsed), isPulse(food), !isDry(food) else { return false }
        return otherwise.union(dry).union(RecipeLineRereading.soaked).isDisjoint(with: said)
    }

    /// The dry row that says all of a line's words, the plainest; nil when none does.
    static func row(named parsed: ParsedIngredientLine, catalog: FoodCatalog) -> FoodItem? {
        let stems = RecipeFoodMatcher.contentWords(parsed.name).map(FoodWordStem.of)
        let rows = catalog.referenceIndex().rows(sayingAll: stems).filter { row in
            let state = RecipeRowState(name: row.reference.name, category: row.reference.category)
            return row.reference.source == .usda && row.reference.dataType != .branded && state.family == .legume && state.isUncooked && !state.isCooked && !state.isCanned
        }
        return rows.min { ($0.words.count, $0.reference.name) < ($1.words.count, $1.reference.name) }.flatMap { catalog.item(id: $0.reference.id) }
    }

    private static func grams(of parsed: ParsedIngredientLine) -> Double? {
        guard let unit = RecipeUnit.normalized(parsed.unit), unit.dimension == .mass else { return nil }
        return unit.baseAmount(for: parsed.quantity)
    }

    private static func isNamed(_ parsed: ParsedIngredientLine) -> Bool {
        RecipeFoodMatcher.contentWords(parsed.name).last.map { heads.contains(FoodWordStem.of($0)) } ?? false
    }

    /// Whether a row is a dry bean or pea.
    static func isDry(_ food: FoodItem) -> Bool {
        let state = RecipeRowState(name: food.name, category: food.category)
        return state.family == .legume && state.isUncooked && !state.isCooked && !state.isCanned
    }

    private static func isPulse(_ food: FoodItem) -> Bool { family(of: food) == .legume && !RecipeLineWeight.isPackaged(food) }

    private static func family(of food: FoodItem) -> RecipeRowState.Family { RecipeRowState(name: food.name, category: food.category).family }
}
