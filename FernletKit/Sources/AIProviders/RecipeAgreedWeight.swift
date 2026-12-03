// RecipeAgreedWeight.swift
// AIProviders
//
// A weight agreed for something a recipe counts (2026-12-03): "1 head garlic" is 36 g, "1 can chickpeas" 254 g
// drained. The figures are the owner's table (`RecipeAgreedWeights.swift`); a weight is never invented.

import Foundation
import FernletDomainModel

/// One agreed weight.
nonisolated struct RecipeAgreedWeight: Sendable, Equatable {
    /// What the line counts the food by, separated by spaces: a `RecipeCountNoun` or `RecipeUnit` token, a
    /// measure by eye's, or "each" for a bare count.
    let nouns: String
    /// The foods it is of, separated by commas, each in the singular.
    let foods: String
    /// What one weighs.
    let grams: Double
    /// The owner's own figure, picked knowing what USDA's row states; else a figure of USDA's or Health Canada's.
    let isOwners: Bool

    init(_ nouns: String, _ foods: String, _ grams: Double, isOwners: Bool = false) {
        self.nouns = nouns
        self.foods = foods
        self.grams = grams
        self.isOwners = isOwners
    }

    /// One food of one weight.
    private struct Food {
        let stems: Set<String>
        let head: String
        let name: String
        let grams: Double
        let isOwners: Bool
    }

    /// The foods each noun weighs, the one of most words first.
    private static let byNoun: [String: [Food]] = {
        var all: [String: [Food]] = [:]
        for weight in table {
            let foods = weight.foods.components(separatedBy: ", ").compactMap { name -> Food? in
                let stems = name.split(separator: " ").map { FoodWordStem.of(String($0)) }
                return stems.last.map { Food(stems: Set(stems), head: $0, name: name, grams: weight.grams, isOwners: weight.isOwners) }
            }
            for noun in weight.nouns.split(separator: " ") { all[String(noun), default: []] += foods }
        }
        return all.mapValues { $0.sorted { $0.stems.count > $1.stems.count } }
    }()

    /// A line's agreed amount.
    struct Amount {
        /// The amount, marked as assumed so the row is one to check.
        let amount: RecipeWeighedAmount
        /// It comes before the row's own count: the owner's figure, or of a kind the row is not named for
        /// ("8 baby potatoes" on USDA's potato).
        let isBeforeOwn: Bool
    }

    /// The line's amount by the agreed weight of the food its words name, else of the food's own name; nil
    /// when none is agreed.
    static func amount(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> Amount? {
        guard parsed.quantity > 0, parsed.quantity <= RecipeConversionLimits.maxCount else { return nil }
        for (noun, scale) in nouns(of: parsed) {
            guard let agreed = agreed(noun: noun, parsed: parsed, line: line, on: food) else { continue }
            let rowStems = stems(in: food.name)
            let amount: RecipeWeighedAmount
            if scale == nil {
                let label = noun == RecipeUnit.each.rawValue ? RecipePortionPicker.gramsForOneLabel : noun
                let option = RecipePortionOption(source: .typicalSize, label: label, gramsPerOne: agreed.grams, dimension: .count)
                amount = RecipeWeighedAmount(
                    quantity: parsed.quantity, unit: RecipeUnit.each.rawValue, portion: option, isStated: false, isAgreed: true)
            } else {
                let grams = parsed.quantity * agreed.grams * (scale ?? 1)
                guard grams.isFinite, grams <= RecipeConversionLimits.maxGrams else { continue }
                amount = RecipeWeighedAmount(quantity: grams, unit: RecipeUnit.gram.rawValue, isStated: false, isAgreed: true)
            }
            return Amount(amount: amount, isBeforeOwn: agreed.isOwners || !agreed.stems.isSubset(of: rowStems))
        }
        return nil
    }

    /// What `measure`, stated by eye, weighs of `food` ("a knob of ginger", "2 sprigs of thyme"), in grams, or nil.
    static func grams(of measure: SubjectiveMeasure, name: String, on food: FoodItem) -> Double? {
        let parsed = ParsedIngredientLine(quantity: 1, unit: measure.rawValue, name: name, unitReading: .byEye(measure))
        return agreed(noun: measure.rawValue, parsed: parsed, line: measure.rawValue + " " + name, on: food)?.grams
    }

    /// The nouns a line counts by, each with how many of it one of the line's unit is; nil for a count.
    private static func nouns(of parsed: ParsedIngredientLine) -> [(noun: String, scale: Double?)] {
        switch parsed.unitReading {
        case .countNoun(let noun): return [(noun.rawValue, nil)]
        case .bareCount, .countWord: return [(RecipeUnit.each.rawValue, nil)]
        case .bottle, .byEye: return []
        case .stated: break
        }
        guard let unit = RecipeUnit.normalized(parsed.unit) else { return [] }
        if unit.isCount { return [(unit == .piece ? RecipeUnit.each.rawValue : unit.rawValue, nil)] }
        guard unit.isVolume, let wanted = unit.baseAmount(for: 1) else { return [] }
        return [RecipeUnit.cup, .tablespoon, .teaspoon].compactMap { spoon in
            spoon.baseAmount(for: 1).map { (spoon.rawValue, wanted / $0) }
        }
    }

    private static func agreed(noun: String, parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> Food? {
        guard let foods = byNoun[noun] else { return nil }
        let name = RecipeFoodMatcher.contentWords(FoodQueryTranslation.english(for: parsed.name)).map(FoodWordStem.of)
        guard let head = name.last(where: { !Self.openHeads.contains($0) }) ?? name.last, let last = name.last else { return nil }
        let lead = line.prefix { $0 != "(" && $0 != "," }
        let said = stems(in: String(lead)).union(name).union(parsed.states.map(\.rawValue))
        let row = stems(in: food.name)
        if let named = foods.first(where: { $0.stems.isSubset(of: said) && ($0.stems.contains(head) || $0.stems.contains(last)) && isOf($0, food: food, row: row) }) { return named }
        guard noun != RecipeUnit.each.rawValue, RecipeUnit.normalized(noun)?.isVolume != true else { return nil }
        // "1 block monterey jack" is a block of cheese: the row's own name says it.
        let rowHeads = food.name.split(separator: ",").prefix(2).compactMap { segment in
            FoodItemSearch.normalized(String(segment)).split(separator: " ").last.map { FoodWordStem.of(String($0)) }
        }
        return foods.first { $0.stems.isSubset(of: row) && rowHeads.contains($0.head) }
    }

    /// Last words a food's name may carry and be weighed as the word before them ("mascarpone cheese").
    /// FROZEN ENGLISH MATCHING INPUTS.
    static let openHeads: Set<String> = ["cheese", "nut"]

    /// Whether a weight's food is the bound row's: the row says one of its words, or is the owner's row for them.
    private static func isOf(_ weighed: Food, food: FoodItem, row: Set<String>) -> Bool {
        if !weighed.stems.isDisjoint(with: row) { return true }
        if !weighed.stems.isDisjoint(with: RecipeFoodWords.broths), !row.isDisjoint(with: RecipeFoodWords.broths) { return true }
        guard case .row(let id)? = RecipeFoodWording.entry(for: weighed.name)?.target else { return false }
        return id == food.id
    }

    private static func stems(in text: String) -> Set<String> {
        Set(FoodItemSearch.normalized(text).split(separator: " ").map { FoodWordStem.of(String($0)) })
    }
}
