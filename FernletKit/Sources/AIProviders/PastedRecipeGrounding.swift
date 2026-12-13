// PastedRecipeGrounding.swift
// AIProviders
//
// What of the on-device model's reading of a recipe is kept (2026-12-02). Asked for lines as written, the
// model drops units ("1/2 cup parmesean" with no unit), generalises foods (heavy cream as cream, sun-dried
// tomatoes as tomatoes), folds several foods into one ("spices") and answers a number of servings nobody
// stated. So it decides which lines are ingredients, the recipe's name and its steps; the amount, the
// unit and the food of a line are read in code from the line the model quotes, and its own food is only a
// second wording for the matcher (`PastedIngredientLine.suggestedFood`).

import Foundation
import FernletDomainModel

extension PastedRecipeReader {
    /// `draft`, the model's reading of `text`, with its ingredient lines read in code:
    /// - a line it quotes that is in the text is read as the line reader reads it, the model's food beside;
    /// - a line whose quote is not in the text is dropped;
    /// - a line the line reader finds that the model left out is added back, in the text's order;
    /// - its servings are kept only when the text states that number.
    /// Nil when no ingredient is left. R2: bounded by the capped lines of both readings.
    nonisolated static func grounded(_ draft: PastedRecipeDraft, in text: String, languages: InputLanguages) -> PastedRecipeDraft? {
        let read = readLineByLine(text, languages: languages)
        let said = " " + quoteKey(text) + " "
        let written = read?.ingredients ?? []
        var quoted: [Int: [PastedIngredientLine]] = [:]
        var unread: [Int: [PastedIngredientLine]] = [:]
        var last = -1
        for line in draft.ingredients.prefix(RecipeWebImporter.maxImportedIngredients) {
            let quote = quoteKey(line.original)
            guard !quote.isEmpty, said.contains(" " + quote + " ") else { continue }
            if let index = position(of: line, quote: quote, in: written) {
                quoted[index, default: []].append(line)
                last = index
            } else {
                unread[last, default: []].append(line)
            }
        }
        var lines = unread[-1] ?? []
        for (index, line) in written.enumerated() {
            lines += merged(line, quotes: quoted[index] ?? [], isAlone: written.filter { $0.original == line.original }.count == 1)
            lines += unread[index] ?? []
        }
        guard !lines.isEmpty else { return nil }
        var grounded = draft
        grounded.ingredients = Array(lines.prefix(RecipeWebImporter.maxImportedIngredients))
        grounded.servings = statesServings(draft.servings, in: text) ? draft.servings : (read?.servings ?? 1)
        return grounded
    }

    /// One written line with what the model says of it: the line as read in code and the model's food; or,
    /// for a line of several foods the line reader reads as one, the parts the model quotes of it.
    private nonisolated static func merged(
        _ line: PastedIngredientLine, quotes: [PastedIngredientLine], isAlone: Bool
    ) -> [PastedIngredientLine] {
        let whole = quoteKey(line.original)
        let parts = quotes.filter { quoteKey($0.original) != whole }
        if isAlone, parts.count >= 2, parts.count == quotes.count { return parts }
        var line = line
        if let suggested = quotes.first.map({ $0.suggestedFood ?? $0.food }), quoteKey(suggested) != quoteKey(line.food) {
            line.suggestedFood = suggested
        }
        return [line]
    }

    /// The written line the model's `line` quotes: the same words, else one that holds the quote (of
    /// several, the one whose food the quote says), else one the quote holds.
    private nonisolated static func position(of line: PastedIngredientLine, quote: String, in written: [PastedIngredientLine]) -> Int? {
        let keys = written.map { quoteKey($0.original) }
        if let same = keys.firstIndex(of: quote) { return same }
        let holding = keys.indices.filter { (" " + keys[$0] + " ").contains(" " + quote + " ") }
        if let exact = holding.first(where: { (" " + quote + " ").contains(" " + quoteKey(written[$0].food) + " ") }) { return exact }
        if let first = holding.first { return first }
        return keys.indices.first { !keys[$0].isEmpty && (" " + quote + " ").contains(" " + keys[$0] + " ") }
    }

    /// `text` as compared words: folded, fractions in digits, every mark a space.
    nonisolated static func quoteKey(_ text: String) -> String {
        var folded = ""
        // A vulgar fraction is the same amount however it is written.
        for character in text {
            if let ascii = RecipeWebImporter.vulgarFractions[character] {
                folded += " " + ascii + " "
            } else {
                folded.append(character)
            }
        }
        return FoodItemSearch.normalized(folded)
    }

    /// How many words may stand between a serving word and its number ("serves about 4 people").
    nonisolated static let servingNumberDistance = 3
    /// Words a number of servings is stated with, beside ``servingWords``. FROZEN matching inputs.
    nonisolated static let servingNumberWords: Set<String> = [
        "portion", "portions", "people", "person", "feeds", "persons", "personas", "persone", "porzioni", "portionen", "personen"
    ]

    /// Whether `text` states `count` near a serving word ("serves 4", "4 servings", "para 4 personas",
    /// "serves two").
    nonisolated static func statesServings(_ count: Int, in text: String) -> Bool {
        let words = LanguagePack.folded(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let counted = words.indices.filter { words[$0] == String(count) || RecipeLineAmounts.numberWords[words[$0]] == count }
        return counted.contains { position in
            let near = words[max(0, position - servingNumberDistance)...min(words.count - 1, position + servingNumberDistance)]
            return near.contains { servingWords.contains($0) || servingNumberWords.contains($0) }
        }
    }
}
