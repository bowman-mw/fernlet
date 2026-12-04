// RecipeLineInches.swift
// AIProviders
//
// How big one of a counted food is (2026-12-03): "8 (6-inch) flour tortillas" are USDA's 6 inch ones, never the 49 g one of
// no size; a row whose only fruit is a small one, or whose small and large ones are far apart, leaves the size open.
//
// FROZEN ENGLISH MATCHING INPUTS, pinned by `LocalizationBoundaryTests`.

import Foundation
import FernletDomainModel

/// Reads how big a line or a row's portion says one of a food is.
nonisolated enum RecipeLineInches {
    /// A size in inches.
    static let pattern = #"(?<![\d/.])(\d{1,2})(?:\s*-\s*(\d{1,2}))?\s*[-–]?\s*(?:inch(?:es)?\b|in\.|")"#
    /// Words of a line whose inches are of how the food is cut.
    static let cuts: Set<String> = [
        "piece", "cube", "chunk", "dice", "slice", "strip", "length", "thick", "thickness", "stick", "stalk", "segment", "long", "wide", "wedge", "round", "section", "matchstick", "knob", "ginger", "pan", "dish", "tin"
    ]
    /// Smallest size that is of a whole food.
    static let leastInches = 3.0
    /// Sizes a portion may say that a line does not.
    static let unsaid: Set<String> = ["small", "large", "jumbo", "giant", "extra", "miniature", "mini", "bite", "thin"]
    /// From how many times a row's large one weighs its small one the size is no small matter.
    static let openSpread = 4.0

    /// The inches a line says one of its food is across, or nil.
    static func stated(in line: String) -> ClosedRange<Double>? {
        let folded = LanguagePack.folded(line)
        guard cuts.isDisjoint(with: FoodWordStem.stems(in: folded)), let found = RecipeLineText.groups(pattern, in: folded),
              let low = found[1].flatMap(Double.init), low >= leastInches else { return nil }
        let high = found[2].flatMap(Double.init) ?? low
        return low <= high ? low...high : low...low
    }

    /// So many of the row's portion of the inches the line says.
    static func sized(_ quantity: Double, line: String, on food: FoodItem) -> RecipeWeighedAmount? {
        guard !RecipeLineWeight.isPackaged(food), quantity <= RecipeConversionLimits.maxCount, let wanted = stated(in: line) else { return nil }
        let portion = food.portions.prefix(FoodPortionReader.maxPortionsRead).first { portion in
            portion.hasValidGramMeasure && !isAPiece(portion) && (inches(of: text(of: portion)).map { $0.overlaps(wanted) } ?? false)
        }
        guard let portion else { return nil }
        let grams = portion.gramWeight / portion.amount
        let option = RecipePortionPicker.usdaOptions(for: food).first { $0.dimension == .count && abs(($0.gramsPerOne ?? -1) - grams) <= tolerance }
        if let option { return RecipeWeighedAmount(quantity: quantity, unit: RecipeUnit.each.rawValue, portion: option, isStated: true) }
        guard quantity * grams <= RecipeConversionLimits.maxGrams else { return nil }
        return RecipeWeighedAmount(quantity: quantity * grams, unit: RecipeUnit.gram.rawValue, isStated: true)
    }

    /// Whether a portion is a piece of something so many inches across: "piece (1/8 of 9\" crust)".
    private static func isAPiece(_ portion: FoodPortion) -> Bool {
        let text = text(of: portion).lowercased()
        return text.contains(" of ") || !FoodWordStem.stems(in: text).isDisjoint(with: ["piece", "slice", "sector", "wedge", "stick", "strip"])
    }

    /// How far two portions' grams may be and be one.
    static let tolerance = 0.05

    /// The inches across that a portion says ("tortilla (approx 7-8\" dia)"), or nil.
    private static func inches(of portion: String) -> ClosedRange<Double>? {
        let text = portion.lowercased()
        guard text.contains("dia") || text.contains("inch") || text.contains("\""),
              let found = RecipeLineText.groups(#"(\d{1,2})(?:\s*-\s*(\d{1,2}))?\s*(?:"|inch)"#, in: text), let low = found[1].flatMap(Double.init) else { return nil }
        let high = found[2].flatMap(Double.init) ?? low
        return low <= high ? low...high : low...low
    }

    /// Whether what one of `food` weighs leaves open which size the line means: it says inches no portion of the row says, the
    /// row counts by a small or thin one that the line does not say, or a survey's small and large ones, told by their inches, are far apart ("Rice paper").
    static func isOpen(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> Bool {
        guard parsed.unitReading != .stated, !RecipeLineWeight.isPackaged(food), RecipeLineWeight.size(in: line) == nil else { return false }
        // Inches no portion of the row says are a size to check.
        if stated(in: line) != nil { return sized(1, line: line, on: food) == nil }
        if let each = FoodPortionReader.eachPortion(in: food.portions), saysUnsaidSize(each, line: line, food: food, among: unsaid.subtracting(["large"])) { return true }
        let sized = food.portions.prefix(FoodPortionReader.maxPortionsRead).filter { inches(of: text(of: $0)) != nil }
        let small = sized.first { isSized(text(of: $0), "small") }, large = sized.first { isSized(text(of: $0), "large") }
        guard let small, let large, small.gramWeight > 0, large.amount > 0, food.dataType == .survey || food.dataType == .supplementalReference else { return false }
        return large.gramWeight / large.amount >= small.gramWeight / max(small.amount, 0.01) * openSpread
    }

    private static func text(of portion: FoodPortion) -> String { portion.unit + " " + (portion.description ?? "") }

    private static func isSized(_ label: String, _ size: String) -> Bool {
        let words = FoodWordStem.words(in: label)
        return words.contains(size) && !words.contains("extra")
    }

    /// Whether a portion is of a size neither the line nor the food's name says ("fruit, small").
    static func saysUnsaidSize(_ portion: FoodPortion, line: String, food: FoodItem, among sizes: Set<String> = unsaid) -> Bool {
        let said = Set(FoodWordStem.words(in: text(of: portion)))
        guard !said.contains(FoodPortionReader.defaultSize) else { return false }
        return !said.intersection(sizes).subtracting(FoodWordStem.words(in: line)).subtracting(FoodWordStem.words(in: food.name)).isEmpty
    }
}
