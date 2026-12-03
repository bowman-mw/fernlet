// RecipeCountsNothing+Amount.swift
// FernletDomainModel
//
// How much of a seasoning counts nothing (the owner's amount guard, 2026-12-03, for every list alike): up to two
// tablespoons or 15 g, a dozen leaves, pods or sprigs, four roots, strips or sheets, or no amount at all. A cup, a packet,
// a jar or a bunch of one is an amount to look at. Sweeteners without calories count nothing at any amount. Read of an
// imported line and of a saved one by the same rule.
//
// FROZEN ENGLISH MATCHING INPUTS, compared folded and never shown: `RecipeSpiceListTests` pins them.

import Foundation

public nonisolated extension RecipeCountsNothing {
    /// How much of a seasoning a line says.
    enum Amount: Sendable, Equatable {
        /// None ("to taste").
        case unstated
        /// So many millilitres, by the spoon.
        case volume(Double)
        /// So many grams.
        case mass(Double)
        /// So many leaves, pods, sprigs or pinches.
        case pieces(Double)
        /// So many roots, strips or sheets.
        case sheets(Double)
        /// What a seasoning is sold in, a cup, or anything else.
        case packed

        /// Whether so little counts nothing.
        public var isLittle: Bool {
            switch self {
            case .unstated: true
            case .volume(let milliliters): milliliters <= RecipeCountsNothing.mostMilliliters
            case .mass(let grams): grams <= RecipeCountsNothing.mostGrams
            case .pieces(let count): count <= RecipeCountsNothing.mostPieces
            case .sheets(let count): count <= RecipeCountsNothing.mostSheets
            case .packed: false
            }
        }
    }

    /// Two tablespoons, of 15 ml.
    static let mostMilliliters = 30.0
    /// The most grams that count nothing.
    static let mostGrams = 15.0
    /// The most leaves, pods, sprigs or pinches that count nothing.
    static let mostPieces = 12.0
    /// The most roots, strips or sheets that count nothing.
    static let mostSheets = 4.0
    /// What a line counts leaf-like things by, beside a bare count.
    static let pieceUnits: Set<String> = [
        "leaf", "pod", "sprig", "stalk", "pinch", "dash", "drop", "petal", "berry", "seed", "stick", "blade", "flower", "bud", "floret", "rib", "spear", "heart"
    ]
    /// What a line counts roots and sheets by.
    static let sheetUnits: Set<String> = ["root", "sheet", "strip", "slice", "knob", "inch"]
    /// Measures by eye, each a teaspoon.
    static let spoonUnits: Set<String> = ["drizzle", "splash", "squeeze", "sprinkle"]
    /// What one measure by eye is, in millilitres.
    static let spoonMilliliters = 5.0

    /// The amount `quantity` of `unit` says of `name`. A unit that is a count word ("packet") is what the line counts by.
    static func amount(_ quantity: Double, unit: String, of name: String) -> Amount {
        guard quantity.isFinite, quantity > 0 else { return .unstated }
        let word = FoodWordStem.of(LanguagePack.folded(unit).trimmingCharacters(in: .whitespaces))
        if spoonUnits.contains(word) { return .volume(quantity * spoonMilliliters) }
        if sheetUnits.contains(word) { return .sheets(quantity) }
        if pieceUnits.contains(word) { return .pieces(quantity) }
        guard let measure = RecipeUnit.normalized(unit) else { return word.isEmpty ? counted(quantity, of: name) : .packed }
        switch measure {
        case .slice: return .sheets(quantity)
        case .piece, .each, .serving: return counted(quantity, of: name)
        case .cup, .glass: return .packed
        default: break
        }
        guard let base = measure.baseAmount(for: quantity) else { return .packed }
        return measure.isVolume ? .volume(base) : .mass(base)
    }

    /// A bare count of `name`: roots, strips and sheets by its last word, else leaf-like things.
    private static func counted(_ quantity: Double, of name: String) -> Amount {
        let last = LanguagePack.folded(name).split { !$0.isLetter }.last.map { FoodWordStem.of(String($0)) } ?? ""
        return sheetUnits.contains(last) ? .sheets(quantity) : .pieces(quantity)
    }
}
