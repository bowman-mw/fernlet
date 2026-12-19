// RecipeSplitAmounts.swift
// AIProviders
//
// An ingredient whose amount, unit and food stand on lines of their own ("2" / "tablespoons" / "olive oil"; 2026-12-19).
// Recipe cards put each in a block of its own, and a browser's text of the page breaks the line at every block, so one
// ingredient was three rows. Here they are one line again, before any reader looks: a site's own counts are taken off a
// page later (``RecipeSiteLines``), and a bare "2" looks like one of them.
//
// A unit alone on its line behind a bare figure is the sign of such a list. Without it nothing is changed, but for a web
// page (`isPage`), whose lines are looked up again as they were written (``RecipePageRows``).

import Foundation
import FernletDomainModel

/// Puts the pieces of an ingredient back on one line. See the file header.
nonisolated enum RecipeSplitAmounts {
    /// Most lines looked at (R2); the rest of a text comes back as it is.
    static let maxLines = 4_000
    /// Most words of a food that stands under its amount.
    static let mostFoodWords = 14
    /// Fewest bare figures over foods for a page's list to be written so, where no unit says it.
    static let fewestCounts = 2

    /// `text` with a split list's lines joined (``joined(_:languages:isPage:)``); unchanged when it holds none.
    static func joined(_ text: String, languages: InputLanguages, isPage: Bool) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        let whole = joined(lines, languages: languages, isPage: isPage)
        return whole == lines ? text : whole.joined(separator: "\n")
    }

    /// `lines` with each figure joined to the unit under it and, in a list that opens on an amount straight under its
    /// heading, to the food under that. A list written food first keeps its foods where they stand.
    static func joined(_ lines: [String], languages: InputLanguages, isPage: Bool) -> [String] {
        let looked = Array(lines.prefix(maxLines))
        let filled = looked.indices.filter { looked[$0].contains { !$0.isWhitespace } }
        let pieces = filled.map { Piece(looked[$0], languages: languages) }
        let hasUnits = zip(pieces, pieces.dropFirst()).contains { $0.kind == .count && $1.kind == .unit }
        guard hasUnits || isPage else { return lines }
        var text = looked.map(Optional.some)
        var position = 0
        var isList = false
        // R2: every pass takes one piece or more.
        while position < pieces.count {
            if pieces[position].kind == .heading {
                isList = pieces[position].isIngredients && opensList(pieces[(position + 1)...], hasUnits: hasUnits)
                position += 1
                continue
            }
            let taken = length(of: pieces[position...], isList: isList)
            if taken > 1 {
                text[filled[position]] = pieces[position..<position + taken].map(\.text).joined(separator: " ")
                for index in filled[position]..<filled[position + taken - 1] { text[index + 1] = nil }
            }
            position += taken
        }
        return text.compactMap(\.self) + lines.dropFirst(maxLines)
    }

    /// How many of `pieces`, from the first on, are one ingredient's.
    private static func length(of pieces: ArraySlice<Piece>, isList: Bool) -> Int {
        let next = Array(pieces.prefix(3))
        guard let first = next.first, first.kind == .count || first.kind == .amount else { return 1 }
        let amount = first.kind == .count && next.count > 1 && next[1].kind == .unit ? 2 : 1
        guard isList, next.count > amount, next[amount].kind == .food else { return amount }
        return amount + 1
    }

    /// Whether the list under a heading states each amount over its food: it opens on one, and a unit alone, an amount with
    /// its unit or several bare figures say that they are amounts. Figures that only count 1, 2, 3 number the lines.
    private static func opensList(_ pieces: ArraySlice<Piece>, hasUnits: Bool) -> Bool {
        let list = pieces.prefix { $0.kind != .heading }
        guard let first = list.first, first.kind == .count || first.kind == .amount else { return false }
        if hasUnits || list.contains(where: { $0.kind == .amount }) { return true }
        let counts = list.filter { $0.kind == .count }.map(\.text)
        return counts.count >= fewestCounts && counts != (1...counts.count).map(String.init)
    }

    /// One line, and what it is.
    private struct Piece {
        /// What a line holds and nothing else.
        enum Kind { case count, unit, amount, food, heading, other }

        /// The line, its spaces closed up.
        let text: String
        /// What it holds.
        let kind: Kind
        /// Whether it heads the ingredients.
        var isIngredients = false

        init(_ line: String, languages: InputLanguages) {
            text = RecipeLineText.line(line)
            let figure = RecipeWebImporter.foldingVulgarFractions(text).trimmingCharacters(in: .whitespaces)
            if RecipeLineText.has("^" + RecipeLineAmounts.number + #"(?:\s*[-–—]\s*"# + RecipeLineAmounts.number + ")?$", in: figure) {
                kind = .count
            } else if let heading = RecipeSectionHeadings.reading(of: text), heading.rest.isEmpty {
                kind = .heading
                isIngredients = heading.kind == .ingredients
            } else if Self.isUnit(text, languages: languages) {
                kind = .unit
            } else if RecipeTextPreparation.isAmountAlone(text, languages: languages) {
                kind = .amount
            } else {
                kind = Self.isFood(text) ? .food : .other
            }
        }

        /// Whether a line is a unit or a count's noun alone ("tablespoons", "g", "cloves").
        private static func isUnit(_ text: String, languages: InputLanguages) -> Bool {
            guard text.first?.isLetter ?? false, PastedRecipeReader.wordCount(text) <= 2 else { return false }
            return RecipeTextPreparation.isAmountAlone("1 " + text, languages: languages) || ["clove", "cloves"].contains(RecipeLineNoise.bare(text))
        }

        /// Whether a line may be the food of the amount over it: words, with no amount, no end and nothing under it.
        private static func isFood(_ text: String) -> Bool {
            guard let first = text.first, first.isLetter, let last = text.last, !".!?:".contains(last) else { return false }
            return PastedRecipeReader.wordCount(text) <= mostFoodWords && !RecipeCardLines.isServingsLine(text) && !RecipeLineKind.isInstruction(text)
        }
    }
}
