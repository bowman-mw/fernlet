// RecipeAssumedAmount.swift
// AIProviders
//
// An amount the bound food's own data states in several ways that disagree, read the way a recipe means
// it (the owner's picks of 2026-12-02):
//
// - A CUP OF CHEESE that does not say how is shredded. USDA's own survey does the same: on all 29
//   cheeses stating both, its unspecified "cup, NFS" weighs exactly its "cup, shredded". A line that
//   says diced, cubed or melted takes that cup.
// - A SPOON OF A DRIED HERB stated both as leaves and ground is the leaves, unless the line says ground.
// - SLICE, PIECE, SINGLE AND EACH are one thing on a food with one such portion, and on a packaged
//   cheese sold as slices or singles one is the label's serving (19-21 g).
//
// Never the converter's answer: `RecipeServingConversion` still refuses these, so a typed meal's amount
// stays grounded in one stated portion. A row weighed here is a row to check, showing the portion taken.

import Foundation
import FernletDomainModel

/// What a recipe line's amount counts as on a food whose own portions disagree.
nonisolated enum RecipeAssumedAmount: Equatable {
    /// So many of one of the food's own portions.
    case portion(RecipePortionOption, quantity: Double)
    /// So many grams.
    case grams(Double)
    /// So many of another count unit, the one the food's own data states exactly.
    case unit(RecipeUnit, quantity: Double)
    /// So many of the label's own serving.
    case servings(Double)

    /// The catalog categories of a cheese. FROZEN, compared exactly.
    static let cheeseCategories: Set<String> = ["Cheese", "Dairy and Egg Products", "Survey (FNDDS) - Cheese"]
    /// The catalog categories of a dried herb or spice. FROZEN, compared exactly.
    static let spiceCategories: Set<String> = ["Herbs & Spices", "Herbs/Spices/Extracts", "Spices and Herbs"]
    /// How a line words a cup of cheese that is not shredded, and the cup it means.
    static let cheeseCups: [(word: String, portion: String)] = [
        ("diced", "diced"), ("cubed", "diced"), ("cubes", "diced"), ("melted", "melted")
    ]
    /// The words that count one slice, piece or single of a food.
    static let oneOfThem: Set<String> = ["slice", "piece", "single", "each", "item"]
    /// The words a packaged cheese is sold as slices by.
    static let slicedWords: Set<String> = ["slice", "slices", "sliced", "single", "singles"]
    /// Whether a line with no unit counts slices ("2 american cheese slices").
    static func countsSlices(_ line: String) -> Bool {
        !countedSliceWords.isDisjoint(with: LanguagePack.folded(line).split { !$0.isLetter }.map(String.init))
    }
    /// The words that count slices of a food named before them.
    static let countedSliceWords: Set<String> = ["slice", "slices", "single", "singles"]
    /// The label servings that are one slice of packaged cheese, in grams.
    static let sliceGrams: ClosedRange<Double> = 10...35

    /// The amount `quantity` `unit` of `food` counts as, for the line worded `line`; nil when nothing
    /// here reads it.
    static func reading(quantity: Double, unit: RecipeUnit, line: String, food: FoodItem) -> RecipeAssumedAmount? {
        guard quantity.isFinite, quantity > 0 else { return nil }
        let words = Set(LanguagePack.folded(line).split { !$0.isLetter }.map(String.init))
        if unit.isVolume { return volume(quantity: quantity, unit: unit, words: words, food: food) }
        return unit.isCount ? count(quantity: quantity, food: food) : nil
    }

    /// The grams one reading weighs, for the web estimate; nil for a serving (its grams are the label's).
    func grams(on food: FoodItem) -> Double? {
        switch self {
        case .portion(let option, let quantity): option.gramsPerOne.map { $0 * quantity }
        case .grams(let grams): grams
        case .unit(let unit, let quantity):
            RecipeIngredient(foodItemId: food.id, quantity: quantity, unit: unit.rawValue).servingConversion(using: food)?.grams
        case .servings(let count): RecipeUnit.normalized(food.servingUnit) == .gram ? food.servingSize * count : nil
        }
    }

    private static func volume(quantity: Double, unit: RecipeUnit, words: Set<String>, food: FoodItem) -> RecipeAssumedAmount? {
        let volumes = RecipePortionPicker.usdaOptions(for: food).filter { $0.dimension == .volume }
        let wanted: String
        if cheeseCategories.contains(food.category), volumes.contains(where: { qualifier(of: $0) == "shredded" }) {
            wanted = cheeseCups.first { words.contains($0.word) }?.portion ?? "shredded"
        } else if spiceCategories.contains(food.category), volumes.contains(where: { qualifier(of: $0) == "leaves" }) {
            wanted = words.contains("ground") ? "ground" : "leaves"
        } else {
            return nil
        }
        let stated = volumes.filter { qualifier(of: $0) == wanted }
        if let own = stated.first(where: { TypicalPortionTable.volumeUnit(ofLabel: $0.label) == unit }) {
            return .portion(own, quantity: quantity)
        }
        guard let basis = stated.first, let perOne = basis.gramsPerOne,
              let basisUnit = TypicalPortionTable.volumeUnit(ofLabel: basis.label),
              let basisMilliliters = basisUnit.baseAmount(for: 1), let milliliters = unit.baseAmount(for: quantity) else { return nil }
        let grams = (milliliters / basisMilliliters * perOne * 10).rounded() / 10
        return grams > 0 && grams <= RecipeConversionLimits.maxGrams ? .grams(grams) : nil
    }

    private static func count(quantity: Double, food: FoodItem) -> RecipeAssumedAmount? {
        guard quantity <= RecipeConversionLimits.maxCount else { return nil }
        // One of slice, piece and each stated exactly, and no other: that is what one of the food is.
        let stated = Set(food.portions.compactMap(\.exactRecipeUnit).filter(\.isCount))
        if stated.count == 1, let unit = stated.first,
           RecipeIngredient(foodItemId: food.id, quantity: quantity, unit: unit.rawValue).servingConversion(using: food) != nil {
            return .unit(unit, quantity: quantity)
        }
        let counts = RecipePortionPicker.usdaOptions(for: food).filter { $0.dimension == .count }
        let ones = counts.filter { oneOfThem.contains(FoodItemSearch.normalized($0.label)) }
        if ones.count == 1 { return .portion(ones[0], quantity: quantity) }
        guard ones.isEmpty, counts.isEmpty, food.dataType == .branded, cheeseCategories.contains(food.category),
              RecipeUnit.normalized(food.servingUnit) == .gram, sliceGrams.contains(food.servingSize),
              !slicedWords.isDisjoint(with: FoodItemSearch.normalized(food.name).split(separator: " ").map(String.init))
        else { return nil }
        return .servings(quantity)
    }

    /// What a volume label says after its unit ("cup, shredded" is "shredded").
    private static func qualifier(of option: RecipePortionOption) -> String {
        guard let comma = option.label.firstIndex(of: ",") else { return "" }
        return FoodItemSearch.normalized(String(option.label[option.label.index(after: comma)...]))
    }
}
