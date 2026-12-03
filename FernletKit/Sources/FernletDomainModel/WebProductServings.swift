// WebProductServings.swift
// Food-logging faults of 2026-12-03: a remembered web product typed with an amount ("2 kind bars from
// costco", "200 g trail mix from costco") logged one label serving whatever the amount. Pure value logic
// over the typed text and the product's own name and label; nothing here touches the catalog.

import Foundation

/// The amount a typed text asks for when it is a web product Fernlet remembers, or has just saved.
///
/// The amount is read only when it plainly measures or counts the product. Everything else answers nil,
/// and the caller logs one serving as it does with no amount typed:
/// - **No amount.**
/// - **A weight or volume the label does not say.** "200 g trail mix" of a serving of "1 bag", "2 cups
///   granola" of one of "40 g", and "2 glasses", which is no stated size.
/// - **A number that is the product's name.** "3 musketeers", "7 layer dip", "6 piece nuggets" when the
///   product's own name holds that number.
/// - **What is in the food, not how much of it.** "20 g protein bar", "10 calorie jello".
/// - **A label that counts something else.** "6 nuggets" of a label serving of "4 strips".
/// - **More than twenty servings.** "a 2 lb bag of …" names the package.
///
/// A weight is kept in grams, the unit a product's amount offers (``FoodItem/amountSubject``); a volume
/// is divided by the label's own ("2 cups granola" of "2/3 cup (60 g)" is 3 servings). A label serving of
/// several counted things is divided out: 6 cookies, where a serving is "2 cookies (30 g)", are 3
/// servings. "2 servings of …" is two servings whatever the label counts.
///
/// Beside its two short lists it reads by the frozen English matching inputs of ``MealAmountText`` and
/// ``SavedRecipeMatch`` and by ``RecipeUnit``'s spellings.
public nonisolated enum WebProductServings {
    /// R2: the most words of a text or a label that are read.
    static let maximumWords = 24

    /// Words after a weight that say what a food holds: "20 g protein bar", "5 g sugar cookies". FROZEN
    /// English matching input (`LocalizationBoundaryTests.frozenWebProductWords`).
    static let nutrientWords: Set<String> = [
        "protein", "fiber", "fibre", "carb", "carbs", "net", "sugar", "sugars", "fat", "collagen", "caffeine"
    ]
    /// Words that make the number before them an energy, not a count: "10 calorie jello". FROZEN English
    /// matching input, like ``nutrientWords``.
    static let calorieWords: Set<String> = ["calorie", "calories", "cal", "cals", "kcal"]
    /// How far a worked-out volume may sit from a stop of the amount row and still be that stop: "1/3 cup"
    /// is read as 0.33.
    private static let volumeTolerance = 0.015

    /// The amount `text` asks for, or nil for one serving (nothing typed, or no amount to trust).
    ///
    /// - Parameters:
    ///   - text: The meal as typed.
    ///   - product: The remembered product the text names.
    public static func typed(in text: String, of product: FoodItem) -> LoggedAmount? {
        guard let typed = typedAmount(in: text), !isInName(typed.value, of: product) else { return nil }
        let subject = product.amountSubject
        guard let choice = chosenAmount(for: typed, of: product, subject: subject), choice.isLoggable(for: subject),
              choice.servings(of: subject) <= SavedRecipeMatch.maximumServings, choice != .oneServing else { return nil }
        return LoggedAmount(choice, of: subject)
    }

    /// `typed` in a unit the product's amount offers, or nil when the label cannot say what it is.
    private static func chosenAmount(for typed: TypedAmount, of product: FoodItem, subject: AmountSubject) -> ChosenAmount? {
        guard let measure = typed.measure else {
            guard let perServing = typed.isServings ? 1 : countPerServing(product.servingDescription, typed: typed) else { return nil }
            return ChosenAmount(quantity: typed.value / perServing, unit: .servings)
        }
        guard measure != .glass, measure != .milligram, let amount = measure.baseAmount(for: typed.value) else { return nil }
        if measure.isVolume {
            guard let perServing = labelMilliliters(product.servingDescription) else { return nil }
            let servings = amount / perServing
            let stop = (AmountLadder.servings + AmountLadder.quick).first { abs($0 - servings) <= $0 * volumeTolerance }
            return ChosenAmount(quantity: stop ?? servings, unit: .servings)
        }
        return ChosenAmount(quantity: RecipeUnit.gram.tidyAmount(amount), unit: .measure(.gram))
    }

    /// An amount read off the front of a typed text: its number, the weight or volume it is in (nil for a
    /// count), whether a serving word follows it, and the folded words after it.
    private struct TypedAmount {
        let value: Double
        let measure: RecipeUnit?
        let isServings: Bool
        let words: [String]
    }

    /// The amount `text` opens with, or nil when it opens with none, or with a number that makes a food's
    /// name ("7 layer dip").
    private static func typedAmount(in text: String) -> TypedAmount? {
        var rest = words(of: text)[...]
        if let first = rest.first, MealAmountText.leadingArticles.contains(first.lowercased()) { rest = rest.dropFirst() }
        guard let value = rest.first.flatMap(number), value > 0 else { return nil }
        let after = foldedWords(rest.dropFirst())
        guard let noun = after.first, !MealAmountText.nameWordsAfterACount.contains(noun),
              !calorieWords.contains(noun) else { return nil }
        let measure = measuringUnit(opening: after)
        // A measure with nothing after it names no food, as a bare number does not.
        if measure != nil, after.count < 2 || nutrientWords.contains(after[1]) { return nil }
        return TypedAmount(value: value, measure: measure,
                           isServings: measure == nil && SavedRecipeMatch.servingWords.contains(noun), words: after)
    }

    /// Whether the product's own name holds the number ("3 Musketeers", "Chicken Nuggets, 6 Piece").
    private static func isInName(_ value: Double, of product: FoodItem) -> Bool {
        FoodItemSearch.normalized(product.name).split(separator: " ").contains { Double($0) == value }
    }

    /// How many of the typed things one label serving holds: "1 bar (40 g)" holds 1, "2 cookies" 2. A
    /// label with no count or a measured one ("40 g", "2/3 cup") holds 1. Nil when the label counts
    /// something the text does not, or part of one ("1/4 pizza"): nothing can be divided by that.
    private static func countPerServing(_ label: String?, typed: TypedAmount) -> Double? {
        let labelWords = words(of: String((label ?? "").prefix { $0 != "(" }))
        guard let index = labelWords.firstIndex(where: { number($0) != nil }),
              let value = number(labelWords[index]) else { return 1 }
        let after = foldedWords(labelWords.dropFirst(index + 1))
        guard let noun = after.first, measuringUnit(opening: after) == nil,
              !SavedRecipeMatch.servingWords.contains(noun), value != 1 else { return 1 }
        guard value > 1, value == value.rounded() else { return nil }
        let nouns = Set(FoodItemSearch.matchVariants(for: noun))
        let isSameThing = RecipeUnit.normalized(noun) != nil
            || typed.words.contains { !nouns.isDisjoint(with: FoodItemSearch.matchVariants(for: $0)) }
        return isSameThing ? value : nil
    }

    /// The unit `words` open with when it measures (grams, cups, "fl oz"); nil for a count of pieces,
    /// slices, items or servings, and for any other word.
    private static func measuringUnit(opening words: [String]) -> RecipeUnit? {
        guard let first = words.first else { return nil }
        let pair = words.prefix(2).joined(separator: " ")
        guard let unit = RecipeUnit.normalized(pair) ?? RecipeUnit.normalized(first) else { return nil }
        return unit.dimension == .mass || unit.dimension == .volume ? unit : nil
    }

    /// The first volume a label states, in milliliters ("2/3 cup (60 g)", "1 bottle (355 ml)"); nil when it
    /// states none. Its fractions are read whole, not rounded to two decimals as a typed text's are.
    private static func labelMilliliters(_ label: String?) -> Double? {
        let edges = CharacterSet(charactersIn: ",;:()")
        let labelWords = MealAmountText.separatingGluedUnits(in: label ?? "")
            .split(whereSeparator: \.isWhitespace).prefix(maximumWords).map { $0.trimmingCharacters(in: edges) }
        let english = Locale(identifier: "en_US_POSIX")
        for (index, word) in labelWords.enumerated() {
            guard let part = AmountNumber.parse(word, locale: english), part > 0,
                  let unit = measuringUnit(opening: foldedWords(labelWords[(index + 1)...])), unit.isVolume else { continue }
            // "1 1/2 cups": the whole number is the word before.
            let before = index > 0 && word.contains("/") ? Double(labelWords[index - 1]) : nil
            return unit.baseAmount(for: part + (before ?? 0))
        }
        return nil
    }

    /// `text`'s words with its amounts in digits, at most ``maximumWords``.
    private static func words(of text: String) -> [String] {
        MealAmountText.canonicalized(text).split(whereSeparator: \.isWhitespace).prefix(maximumWords).map(String.init)
    }

    /// The words folded as food names are, the ones that fold to nothing dropped.
    private static func foldedWords(_ words: ArraySlice<String>) -> [String] {
        words.map { FoodItemSearch.normalized($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The number a word states, or nil.
    private static func number(_ word: String) -> Double? {
        Double(word.trimmingCharacters(in: CharacterSet(charactersIn: ",;:()"))).flatMap { $0.isFinite ? $0 : nil }
    }
}
