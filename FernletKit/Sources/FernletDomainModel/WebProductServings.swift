// WebProductServings.swift
// Food-logging faults of 2026-12-03: a remembered web product typed with a count ("2 kind bars from
// costco") logged one label serving whatever the count. Pure value logic over the typed text and the
// product's own name and label; nothing here touches the catalog.

import Foundation

/// The amount a typed count asks for, in label servings, when the text is a web product Fernlet remembers.
///
/// The count is read only when it plainly counts the product. Everything else answers nil, and the
/// caller logs one serving as it does with no count typed:
/// - **No count, or a measured amount.** "200 g trail mix" and "2 cups granola" are amounts the label
///   may not be written in.
/// - **A number that is the product's name.** "3 musketeers", "7 layer dip", "6 piece nuggets" when the
///   product's own name holds that number.
/// - **A label that counts something else.** "6 nuggets" of a label serving of "4 strips".
///
/// A label serving of several counted things is divided out: 6 cookies, where a serving is "2 cookies
/// (30 g)", are 3 servings. "2 servings of …" is two servings whatever the label counts.
///
/// No word list of its own: it reads by the frozen English matching inputs of ``MealAmountText`` and
/// ``SavedRecipeMatch`` and by ``RecipeUnit``'s spellings.
public nonisolated enum WebProductServings {
    /// R2: the most words of a text or a label that are read.
    static let maximumWords = 24

    /// The amount `text` asks for, or nil for one serving (nothing typed, or no count to trust).
    ///
    /// - Parameters:
    ///   - text: The meal as typed.
    ///   - product: The remembered product the text names.
    public static func typed(in text: String, of product: FoodItem) -> LoggedAmount? {
        guard let typed = typedCount(in: text), !isInName(typed.value, of: product) else { return nil }
        guard let perServing = typed.isServings ? 1 : countPerServing(product.servingDescription, typed: typed) else { return nil }
        let servings = typed.value / perServing
        guard servings.isFinite, servings <= SavedRecipeMatch.maximumServings, servings != 1 else { return nil }
        let choice = ChosenAmount(quantity: servings, unit: .servings)
        return choice.isLoggable(for: product.amountSubject) ? LoggedAmount(choice, of: product.amountSubject) : nil
    }

    /// A count read off the front of a typed text: its number, whether a serving word follows it, and
    /// the folded words after it.
    private struct TypedCount {
        let value: Double
        let isServings: Bool
        let words: [String]
    }

    /// The count `text` opens with, or nil when it opens with none, with a measured amount, or with a
    /// number that makes a food's name ("7 layer dip").
    private static func typedCount(in text: String) -> TypedCount? {
        var rest = words(of: text)[...]
        if let first = rest.first, MealAmountText.leadingArticles.contains(first.lowercased()) { rest = rest.dropFirst() }
        guard let value = rest.first.flatMap(number), value > 0 else { return nil }
        let after = foldedWords(rest.dropFirst())
        guard let noun = after.first, !MealAmountText.nameWordsAfterACount.contains(noun), !isMeasured(after) else { return nil }
        return TypedCount(value: value, isServings: SavedRecipeMatch.servingWords.contains(noun), words: after)
    }

    /// Whether the product's own name holds the number ("3 Musketeers", "Chicken Nuggets, 6 Piece").
    private static func isInName(_ value: Double, of product: FoodItem) -> Bool {
        FoodItemSearch.normalized(product.name).split(separator: " ").contains { Double($0) == value }
    }

    /// How many of the typed things one label serving holds: "1 bar (40 g)" holds 1, "2 cookies" 2. A
    /// label with no count or a measured one ("40 g", "2/3 cup") holds 1. Nil when the label counts
    /// something the text does not, or part of one ("1/4 pizza"): nothing can be divided by that.
    private static func countPerServing(_ label: String?, typed: TypedCount) -> Double? {
        let labelWords = words(of: String((label ?? "").prefix { $0 != "(" }))
        guard let index = labelWords.firstIndex(where: { number($0) != nil }),
              let value = number(labelWords[index]) else { return 1 }
        let after = foldedWords(labelWords.dropFirst(index + 1))
        guard let noun = after.first, !isMeasured(after), !SavedRecipeMatch.servingWords.contains(noun), value != 1 else { return 1 }
        guard value > 1, value == value.rounded() else { return nil }
        let nouns = Set(FoodItemSearch.matchVariants(for: noun))
        let isSameThing = RecipeUnit.normalized(noun) != nil
            || typed.words.contains { !nouns.isDisjoint(with: FoodItemSearch.matchVariants(for: $0)) }
        return isSameThing ? value : nil
    }

    /// Whether `words` open with a unit that measures (grams, cups, "fl oz"): not a count of pieces,
    /// slices, items or servings.
    private static func isMeasured(_ words: [String]) -> Bool {
        guard let first = words.first else { return false }
        let pair = words.prefix(2).joined(separator: " ")
        guard let unit = RecipeUnit.normalized(pair) ?? RecipeUnit.normalized(first) else { return false }
        return ![RecipeUnit.piece, .slice, .each, .serving].contains(unit)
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
