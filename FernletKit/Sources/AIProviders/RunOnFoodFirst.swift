// RunOnFoodFirst.swift
// AIProviders
//
// A run-on list written food first (2026-12-03): "Chicken breast 500g Garlic - 4 cloves Soy sauce: 3 tbsp",
// "ripe bananas - 3 melted butter - 1/3 cup sugar - 3/4 cup". Cut before its amounts, as any other run-on
// list is, every amount goes to the next food, and nothing on the page shows it. So which way a stretch is
// written is settled over the whole of it, before it is cut: it opens on a food, every amount but the last
// has a food behind it, and what stands behind the last one is no food (the method, or the end). That the last amount has
// none is no proof by itself (a caption may end on a heat, a year or a macro, or be cut off): the marks must say so too,
// between foods and their amounts or behind the amounts, and none before an amount. Anything else is read amount first.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeCaptionBreaks` pins them.

import Foundation
import FernletDomainModel

/// Reads a stretch of a run-on caption written food first. See the file header.
nonisolated struct RunOnFoodFirst {
    /// One food and its amount.
    private struct Item {
        /// The tokens of the food.
        var food: Range<Int>
        /// The tokens of the amount and what is said of it.
        var amount: Range<Int>
    }

    /// Fewest amounts for a stretch to show which way it is written.
    private static let fewestAmounts = 3
    /// Most words in a food (R2), and in one that opens a stretch behind other words.
    private static let maxFoodWords = 5
    /// How the words before the first amount are joined to it.
    private static let separators: Set<String> = ["-", "–", "—", ":", "="]
    /// Words before a number that make it a count of something else ("idea no. 12", "day 3").
    static let counters: Set<String> = ["no", "nr", "part", "day", "episode", "ep", "number", "vol", "week", "recipe", "idea", "top"]
    /// Words an amount goes on with.
    static let amountWords: Set<String> = ["medium", "large", "small", "big", "heaped", "level", "whole", "x"]
    /// Words that say the verb before them is an instruction.
    static let methodOpeners: Set<String> = ["the", "all", "everything", "in", "together", "until", "your", "it", "with", "a", "into", "up"]

    private let tokens: [String]
    private let units: Set<String>
    private let languages: InputLanguages

    /// A stretch's words.
    init(_ stretch: String, units: Set<String>, languages: InputLanguages) {
        tokens = stretch.split(separator: " ", omittingEmptySubsequences: true).prefix(RecipePostCaption.maxTokens).map(String.init)
        self.units = units
        self.languages = languages
    }

    // MARK: - The stretch

    /// The stretch as lines, each item its amount first, with what stands before and behind the list apart;
    /// nil when it is not written food first. `isHeaded` says an ingredients heading stands over it.
    func lines(isHeaded: Bool) -> [String]? {
        let items = items(isHeaded: isHeaded)
        guard let first = items.first, let last = items.last, items.count >= Self.fewestAmounts, isWrittenSo(items, isHeaded: isHeaded) else { return nil }
        let read = items.map { amountFirst($0) }
        guard !read.contains(nil) else { return nil }
        var lines: [String] = []
        let before = tokens[..<first.food.lowerBound].joined(separator: " ")
        if !before.isEmpty { lines.append(before) }
        if !isHeaded { lines.append(RecipePartsReader.ingredientsHeadingLine) }
        lines += read.compactMap { $0 }
        let rest = tokens[last.amount.upperBound...].joined(separator: " ")
        guard !rest.isEmpty else { return lines }
        if opensMethod(at: last.amount.upperBound) { lines.append(RecipePartsReader.stepsHeadingLine) }
        return lines + [rest]
    }

    /// The items up to the amount with no food behind it; none when the stretch is written another way.
    private func items(isHeaded: Bool) -> [Item] {
        var items: [Item] = []
        var cursor = 0
        // R2: at most one item to an amount.
        for start in starts() {
            guard start >= cursor else { continue }
            let food = trimmedFood(cursor..<start, isFirst: items.isEmpty, isHeaded: isHeaded)
            guard !food.isEmpty, isFood(food) else { return [] }
            let amount = start..<amountEnd(start)
            items.append(Item(food: food, amount: amount))
            cursor = amount.upperBound
            if isLast(cursor) { return items }
        }
        return []
    }

    /// Whether the marks of a stretch say that its foods stand before their amounts.
    private func isWrittenSo(_ items: [Item], isHeaded: Bool) -> Bool {
        let later = items.dropFirst()
        // "200 g feta, 400 g tomatoes", "1 cup rice and 2 tbsp butter": the mark before an amount closes the food before it.
        let closedBefore = later.filter { item in
            let before = tokens[item.amount.lowerBound - 1]
            return ",;".contains(before.last ?? " ") || Self.joiners.contains(before.lowercased())
        }.count
        guard closedBefore == 0 else { return false }
        // "Lemon dressing: 3 tbsp oil": the first mark is a title's unless the others have one too.
        let marked = later.filter { item in
            let before = tokens[item.amount.lowerBound - 1]
            return Self.separators.contains(before) || ":=".contains(before.last ?? " ") || ["x", "×"].contains(String(tokens[item.amount.lowerBound].prefix(1)).lowercased())
        }.count
        if marked * 2 >= later.count { return true }
        guard !tokens[items[0].amount.lowerBound - 1].hasSuffix(":") else { return false }
        let closedAfter = items.dropLast().filter { ",;".contains(tokens[$0.amount.upperBound - 1].last ?? " ") }.count
        if closedAfter * 2 >= items.count - 1, closedAfter > 0 { return true }
        let capitals = later.filter { tokens[$0.food.lowerBound].first?.isUppercase ?? false }.count
        // Under a heading the list opens on a food, and no title stands there.
        return isHeaded || (capitals == later.count && items.allSatisfy { isMeasured($0) })
    }

    /// Whether an item's amount has a unit of its own.
    private func isMeasured(_ item: Item) -> Bool { RecipePostCaption.isMeasured(tokens, at: item.amount.lowerBound, units: units) }

    /// Words that join an amount to what stands before it.
    static let joiners: Set<String> = ["and", "&", "+", "y", "with", "plus", "con", "or", "o"]
    /// Words before a number that make it none of a food: a heat, a time, a year, what is made.
    static let notAmountOpeners: Set<String> = ["at", "in", "for", "since", "rated", "makes", "serves", "feeds", "yields", "to", "until", "by", "protein", "carbs", "fat", "calories", "kcal", "cal", "cals"]

    /// Where the amounts begin: a number that is no time, heat or count of something else, "x2", and a measure
    /// by eye behind a mark ("salt - pinch").
    private func starts() -> [Int] {
        let numbers = RecipePostCaption.amountStarts(tokens)
        return tokens.indices.filter { index in
            let before = index > 0 ? tokens[index - 1] : ""
            let next = tokens.indices.contains(index + 1) ? tokens[index + 1] : "end"
            if tokens[index].lowercased() == "x" || RecipeLineText.has(#"^[x×]\d+$"#, in: tokens[index]) {
                return index > 0 && (tokens[index].count > 1 || RecipePostCaption.opensWithNumber(next))
            }
            if Self.notAmountOpeners.contains(RecipePostCaption.bare(before)) || Self.counters.contains(RecipePostCaption.bare(before)) || !next.contains(where: { $0.isLetter || $0.isNumber || "-–—:/(".contains($0) }) { return false }
            if numbers.contains(index) { return true }
            return SubjectiveMeasure.words[RecipePostCaption.bare(tokens[index])] != nil && (Self.separators.contains(before) || before.hasSuffix(":"))
        }
    }

    /// Where the amount that begins at `start` ends: its numbers, unit, bracket and what is done to the food.
    private func amountEnd(_ start: Int) -> Int {
        var end = start + 1
        // R2: an amount is a few words.
        for _ in 0..<6 where tokens.indices.contains(end) {
            let word = RecipePostCaption.bare(tokens[end])
            let isNumber = RecipePostCaption.isBareNumber(tokens[end]) || ["to", "-", "–"].contains(tokens[end]) && tokens.indices.contains(end + 1) && RecipePostCaption.opensWithNumber(tokens[end + 1])
            let isDone = RecipeLineFoods.preparation.contains(word) || RecipeLineFoods.adverbs.contains(word)
            guard isNumber || units.contains(word) || Self.amountWords.contains(word) || tokens[end].hasPrefix("(") || (isDone && (tokens[end - 1].hasSuffix(",") || !continuesFood(end))) else { break }
            end += 1
            // R2: a bracket closes within the stretch.
            while tokens[end - 1].hasPrefix("("), !tokens[end - 1].hasSuffix(")"), end < tokens.count, !tokens[end].hasSuffix(")"), end - start < 12 { end += 1 }
            if end < tokens.count, tokens[end].hasSuffix(")"), !tokens[end].hasPrefix("(") { end += 1 }
        }
        return min(end, tokens.count)
    }

    /// Whether a preparation's word goes on into a food with an amount of its own ("3 melted butter - 1/3 cup"):
    /// then it is that food's, not the amount's.
    private func continuesFood(_ index: Int) -> Bool {
        guard let next = starts().first(where: { $0 > index }) else { return false }
        return !opensMethod(at: index + 1) && next - index <= Self.maxFoodWords + 1
    }

    /// The tokens of a food, without the mark before its amount; the stretch's first one without the title or
    /// sentence before it.
    private func trimmedFood(_ range: Range<Int>, isFirst: Bool, isHeaded: Bool) -> Range<Int> {
        var end = range.upperBound
        // R2: each pass takes a mark.
        while end > range.lowerBound, Self.separators.contains(tokens[end - 1]) { end -= 1 }
        guard isFirst, !isHeaded, end > range.lowerBound else { return range.lowerBound..<end }
        var start = range.lowerBound
        for index in range.lowerBound..<max(range.lowerBound, end - 1) where endsOpening(tokens[index]) { start = index + 1 }
        guard end - start > 2 else { return start..<end }
        if let capital = (start..<end).last(where: { tokens[$0].first?.isUppercase ?? false }) { return capital..<end }
        return (end - 2)..<end
    }

    /// Whether a word ends what is said before a list.
    private func endsOpening(_ token: String) -> Bool {
        guard let last = token.last else { return false }
        return ".!?:)".contains(last) || !token.contains { $0.isLetter || $0.isNumber }
    }

    /// Whether a range of tokens names a food: a few words, none of them a sentence's.
    private func isFood(_ range: Range<Int>) -> Bool {
        let words = tokens[range]
        guard words.count <= Self.maxFoodWords, words.contains(where: { $0.contains(where: \.isLetter) }) else { return false }
        return !words.contains { $0.hasSuffix(".") || $0.hasSuffix("!") || $0.hasSuffix("?") } && !opensMethod(at: range.lowerBound)
    }

    /// Whether no food stands behind an amount that ends at `index`: the list is over.
    private func isLast(_ index: Int) -> Bool {
        index >= tokens.count || opensMethod(at: index) || RecipeSectionHeadings.reading(of: tokens[index...].prefix(2).joined(separator: " ")) != nil
    }

    /// Whether an instruction starts at `index`: a cooking verb that takes something of the recipe.
    private func opensMethod(at index: Int) -> Bool {
        guard tokens.indices.contains(index), tokens.indices.contains(index + 1) else { return false }
        let word = RecipePostCaption.bare(tokens[index]), next = RecipePostCaption.bare(tokens[index + 1])
        guard RecipeLineKind.opensStep(word), !tokens[index + 1].hasPrefix("-"), !RecipePostCaption.opensWithNumber(tokens[index + 1]) else { return false }
        if Self.methodOpeners.contains(next) { return true }
        let named = tokens[..<index].map { FoodWordStem.of(RecipePostCaption.bare($0)) }
        return next.count > 2 && named.contains(FoodWordStem.of(next))
    }

    /// An item with its amount first, or nil when the line parser reads no food in it.
    private func amountFirst(_ item: Item) -> String? {
        let food = tokens[item.food].joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ":-–—•*, "))
        let words = tokens[item.amount].joined(separator: " ")
        let amount = RecipeLineText.replacing(#"^[x×]\s*(?=\d)"#, in: words.trimmingCharacters(in: CharacterSet(charactersIn: ", ")), with: "")
        // "1, beaten" is an amount and a note.
        let cut = amount.firstIndex(of: ",") ?? amount.endIndex
        let note = amount[cut...].trimmingCharacters(in: CharacterSet(charactersIn: ", "))
        let line = amount[..<cut] + " " + food + (note.isEmpty ? "" : ", " + note)
        guard RecipeWebImporter.parseIngredientLine(line, languages: languages) != nil || SubjectiveMeasure.reading(of: line, inList: true) != nil else { return nil }
        return line
    }
}
