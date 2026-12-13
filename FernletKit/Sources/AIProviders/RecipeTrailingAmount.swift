// RecipeTrailingAmount.swift
// AIProviders
//
// An amount written after its food (2026-12-02), the way Italian sites, Indian creators and fitness posts
// list ingredients: "Spaghetti 320 g", "Flour - 2 cups", "Garlic – 4 cloves", "Eggs: 3", "Eggs x2",
// "Chicken breast, 2 lbs", "Pepper, a pinch", "Rapeseed Oil, ¾ tsp (for frying)". Rewritten amount first, so
// the one line parser reads it. Asked only of lines known to be ingredients.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeTrailingAmount` pins them.

import Foundation
import FernletDomainModel

/// Puts an amount written after its food in front of it. See the file header.
nonisolated enum RecipeTrailingAmount {
    /// Words that open a line whose last number is no amount of a food.
    static let notFoods: Set<String> = [
        "step", "steps", "part", "day", "days", "week", "weeks", "vol", "volume", "episode", "ep", "oven", "temp", "temperature", "prep", "total", "time", "phase", "level", "no", "number", "chapter", "version",
        "recipe", "page", "bake", "cook", "cooking", "ready", "preheat", "air", "until", "for", "in", "at", "about", "only", "just", "under", "top", "makes", "teil", "parte", "optional", "opcional"
    ]
    /// Words no food ends on before a bare count: what follows is a time or a heat.
    static let notLast: Set<String> = ["last", "final", "more", "another", "rest", "about", "around", "extra", "on", "off", "at", "for", "gas", "mark", "oven", "max", "until", "till", "til", "low", "high"]
    /// What may stand between a food and its amount.
    static let separator = #"(\s*[-–—:=,]\s*|\s+[x×]\s*|\s+)"#
    /// Most words in a food with a bare count and nothing between them ("Eggs 3").
    static let maxBareWords = 3

    /// Most of a thing counted with no unit: "Circa 2012" counts nothing.
    static let maxBareCount = 60.0

    /// A time, or a range of it, inside a line ("Look in every 5-10min"): no amount of a food. FROZEN.
    static let timed = #"\d\s*(?:(?:-|–|to)\s*\d{1,3}\s*)?(?:mins?|minutes?|minutos?|hours?|hrs?|horas?|seconds?|secs?|segundos?|days?|dias?)\b|\d\s*[°º˚]\s*[cf]?(?![\p{L}\d])"#

    /// `line` with its amount first, or nil when it states none after its food.
    static func first(_ line: String, languages: InputLanguages) -> String? {
        let text = RecipeWebImporter.foldingVulgarFractions(line).trimmingCharacters(in: .whitespaces)
        guard mayBeFood(text), !RecipeLineNoise.isMacros(text), !RecipeLineNoise.isTime(text) else { return nil }
        if let held = behindNumber(text, languages: languages) { return held }
        guard !RecipeLineText.has(timed, in: text) else { return nil }
        return measured(text, languages: languages) ?? byEye(text, languages: languages)
    }

    /// A figure that is part of a food: how warm or how fat it is, its type, its count, a bracket ("Water (30°C)", "T55
    /// flour", "Chocolate 70%", "Prawns 16/20", "Tipo 00 flour"). FROZEN.
    static let heldNumber = #"\([^()]*\)|\d+(?:[.,]\d+)?\s?%|\d+\s?°\s?[CF]?|\b\p{L}{1,2}\d{2,3}\b|(?<![\d/])\b0{1,3}\b(?![\d/.,])|\b\d{2,3}/\d{1,3}\b"#
    /// A food that holds such a figure, and the measured amount that ends its line. FROZEN.
    static let behindHeld = #"^([@\p{L}].{1,60}?)(?:\s*[-–—:=,]\s*|\s+)((?:\d+\s+\d+/\d+|\d{1,2}/\d{1,2}|\d+(?:[.,]\d+)?))\s*(\p{L}{1,12})\.?$"#

    /// "Water (30°C) 350 g": a measured amount behind a food with a figure of its own.
    private static func behindNumber(_ text: String, languages: InputLanguages) -> String? {
        guard let found = RecipeLineText.groups(behindHeld, in: text), let food = found[1], let amount = found[2], let unit = found[3] else { return nil }
        let bare = RecipeLineText.replacing(heldNumber, in: food, with: " ")
        guard food.contains(where: \.isNumber), !bare.contains(where: \.isNumber), bare.contains(where: \.isLetter), PastedRecipeReader.wordCount(bare) <= PastedRecipeReader.maxFoodWords,
              RecipeLineAmounts.isUnit(unit, languages: languages), RecipeUnit.normalized(unit) != nil, !RecipeLineText.has(timed, in: amount + " " + unit) else { return nil }
        let reordered = amount + " " + unit + " " + food
        guard let parsed = RecipeWebImporter.parseIngredientLine(reordered, languages: languages), parsed.name.contains(where: \.isLetter) else { return nil }
        return reordered
    }

    /// Whether a line opens on a word that may be a food: no servings, no step's verb, no card's label.
    static func mayBeFood(_ text: String) -> Bool {
        guard let opener = LanguagePack.folded(text).split(whereSeparator: { !$0.isLetter }).first.map(String.init) else { return false }
        return !PastedRecipeReader.servingWords.contains(opener) && !PastedRecipeReader.nutritionWords.contains(opener)
            && (!RecipeLineKind.opensStep(opener) || RecipeLineKind.foodVerbs.contains(opener)) && !notFoods.contains(opener) && !RecipeLineKind.neverFoods.contains(opener)
    }

    /// "Flour - 2 cups", "Eggs x2", "Onion – 1 medium, chopped".
    private static func measured(_ text: String, languages: InputLanguages) -> String? {
        let pattern = #"^([@\p{L}][^\d]{0,60}?)"# + separator + #"((?:about\s+|approx\.?\s+|~\s*)?(?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:[.,]\d+)?)(?:\s*(?:-|–|to)\s*(?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?))?)\s*([\p{L}#]+(?:\s+(?:oz|cloves?|heads?|bunch(?:es)?))?)?\.?\s*((?:[,(].*|[-–—]\s*\d.*|\s+(?:chopped|diced|minced|sliced|grated|each|total))?)$"#
        guard let found = RecipeLineText.groups(pattern, in: text), let food = found[1]?.trimmingCharacters(in: .whitespaces),
              let between = found[2], let amount = found[3] else { return nil }
        let unit = found[4] ?? "", tail = found[5] ?? ""
        if let both = countAndMeasure(food, amount: amount, unit: unit, tail: tail, languages: languages) { return both }
        // "Third of the nuts, 3 sheets, third of the nuts, 3 sheets": one amount among several is no food's.
        guard !tail.hasPrefix(",") || !RecipeLineText.replacing(#"\([^()]*\)"#, in: tail, with: "").contains(where: \.isNumber) else { return nil }
        // "ball x2, fridge 24h": what is done with it.
        guard !RecipeLineText.has(#",.*\b(?:fridge|freezer|overnight|\d+\s?(?:h|hrs?|hours?|mins?|minutes?))\b"#, in: tail) else { return nil }
        let words = PastedRecipeReader.wordCount(food)
        // "Farina 00" is a kind of flour.
        guard words >= 1, words <= PastedRecipeReader.maxFoodWords, !food.hasSuffix("."),
              !RecipeLineText.has(#"^0\d"#, in: amount) else { return nil }
        if unit.isEmpty {
            // A bare count needs a mark between, or a short name: "Eggs 3", never "We met in 2019" or "olives last 10".
            guard !food.contains("+"), !notLast.contains(LanguagePack.folded(food).split(separator: " ").last.map(String.init) ?? "") else { return nil }
            let isMarked = between.contains { "-–—:=x×X".contains($0) }
            guard isMarked || words <= maxBareWords, !between.contains(",") || words <= maxBareWords,
                  (RecipeLineAmounts.value(amount) ?? 0) <= maxBareCount else { return nil }
        } else {
            let first = unit.split(separator: " ").first.map(String.init) ?? unit
            // "Onion 1 big": a size, as "1 large" is.
            guard first.lowercased() == "big" || RecipeLineAmounts.isUnit(first, languages: languages) || RecipeWebImporter.bottleWords.contains(first.lowercased()) else { return nil }
        }
        let noted = tail.isEmpty || tail.hasPrefix(",") ? tail : " " + tail.trimmingCharacters(in: .whitespaces)
        // "Olive oil - more than you think, about 6 tbsp": what is said of the food goes in a bracket.
        let named = RecipeLineText.replacing(#"^(\p{L}[^-–—]*?)\s+[-–—]\s+(\p{L}.*)$"#, in: food, with: "$1 ($2)")
        let reordered = [amount, unit, named].filter { !$0.isEmpty }.joined(separator: " ") + noted
        guard let parsed = RecipeWebImporter.parseIngredientLine(reordered, languages: languages), parsed.name.contains(where: \.isLetter) else { return nil }
        return reordered
    }

    /// A count's tail that is its measure too ("3 medium, 1 lb", "1/4 head, about 3 cups shredded"). FROZEN.
    static let measureBehind = #"^,\s*((?:(?:about|around|approx\.?)\s+|~\s*)?\d[\d\s./]*\s?\p{L}+\.?)(?:\s+(\p{L}+))?$"#

    /// "Beets - 3 medium, 1 lb": a count and the measure it comes to, the measure in a bracket; nil for any other.
    private static func countAndMeasure(_ food: String, amount: String, unit: String, tail: String, languages: InputLanguages) -> String? {
        guard !unit.isEmpty, unit.lowercased() == "medium" || RecipeLineAmounts.isUnit(unit, languages: languages), ![.mass, .volume].contains(RecipeUnit.normalized(unit)?.dimension),
              PastedRecipeReader.wordCount(food) <= PastedRecipeReader.maxFoodWords, let found = RecipeLineText.groups(measureBehind, in: tail), let second = found[1],
              RecipeLineText.has(#"\p{L}"#, in: second), RecipeTwoAmounts.isAmountAlone([RecipeLineAmounts.withoutHedge(second)], languages: languages), !RecipeLineText.has(timed, in: second) else { return nil }
        guard let done = found[2] else { return [amount, unit, food, "(" + second + ")"].joined(separator: " ") }
        return RecipeLineFoods.preparation.contains(LanguagePack.folded(done)) ? [amount, unit, food, "(" + second + "),", done].joined(separator: " ") : nil
    }

    /// "Pepper, a pinch", "Lime Juice, a dash", "Cilantro - a handful".
    private static func byEye(_ text: String, languages: InputLanguages) -> String? {
        let words = SubjectiveMeasure.words.keys.sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }.joined(separator: "|")
        let pattern = #"^(\p{L}[^\d,:–-]{1,40}?)\s*[,:–-]\s*((?:(?:an?|one|two|a few|few|un|una)\s+)?(?:good\s+|small\s+|big\s+|generous\s+)?(?:"# + words + #"))\b\.?\s*((?:[,(].*)?)$"#
        guard let found = RecipeLineText.groups(pattern, in: LanguagePack.folded(text).count == text.count ? text : LanguagePack.folded(text)),
              let food = found[1], let measure = found[2] else { return nil }
        let reordered = measure + " of " + food + (found[3].map { $0.isEmpty ? "" : " " + $0 } ?? "")
        return SubjectiveMeasure.reading(of: reordered) == nil ? nil : reordered
    }
}
