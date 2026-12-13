// RecipePageRows.swift
// AIProviders
//
// The lines of a web page, and where its recipe stands among them (2026-12-12). A page puts a menu above its
// recipe and comments and other recipes below, and some of those lines open with an amount ("5 Easy Salads")
// or order something done ("Use butter instead"). Here code tells them from the recipe's by place: the
// ingredients heading they stand above, the last step they stand below. Pasted text is never asked.

import Foundation
import FernletDomainModel

/// A page's lines, as the recipe read from them is looked up in. See the file header.
nonisolated struct RecipePageRows {
    /// The page's lines, as written.
    private let rows: [String]
    /// The same as compared words (``PastedRecipeReader/quoteKey(_:)``).
    private let keys: [String]

    /// How many lines under an ingredients heading its first ingredient may stand: a part's name, the scale
    /// buttons, the servings. A heading with none that near is a link or a menu's.
    static let headingReach = 4

    /// The lines of `text`.
    init(_ text: String) {
        rows = text.split(whereSeparator: \.isNewline).map(String.init)
        keys = rows.map { " " + PastedRecipeReader.quoteKey($0) + " " }
    }

    /// Where `said` stands: the first line from `start` on that holds it, else the first of all; nil when none does.
    func place(of said: String, from start: Int = 0) -> Int? {
        let key = PastedRecipeReader.quoteKey(said)
        guard !key.isEmpty else { return nil }
        let holding = keys.indices.filter { keys[$0].contains(" " + key + " ") }
        return holding.first { $0 >= start } ?? holding.first
    }

    /// The line of the ingredients heading `ingredients` stand under, or nil when the page has none over them.
    func listHeading(over ingredients: [PastedIngredientLine]) -> Int? {
        let listed = ingredients.map { PastedRecipeReader.quoteKey($0.original) }.filter { !$0.isEmpty }.map { " " + $0 + " " }
        return rows.indices.first { index in
            guard RecipeSectionHeadings.reading(of: rows[index])?.kind == .ingredients else { return false }
            return keys[(index + 1)...].prefix(Self.headingReach).contains { row in listed.contains { row.contains($0) } }
        }
    }

    /// The line-by-line reader's `draft` of a page, without what stands above its ingredients heading: the
    /// page's menu and title read as ingredients there, its story as steps. Nil when nothing is left, or when a
    /// page with no such heading states no weight or volume: "5 Easy Salads" alone makes no recipe.
    func recipe(of draft: PastedRecipeDraft) -> PastedRecipeDraft? {
        var kept = draft
        if let start = listHeading(over: draft.ingredients) {
            kept.ingredients = draft.ingredients.filter { (place(of: $0.original, from: start) ?? start) >= start }
            kept.steps = draft.steps.filter { (place(of: $0, from: start) ?? start) >= start }
        } else if !draft.ingredients.contains(where: Self.isMeasured) {
            return nil
        }
        guard !kept.ingredients.isEmpty else { return nil }
        kept.notes = notes(draft.notes, of: kept)
        return kept
    }

    /// The lines of `notes` that are the recipe's and not the page's: what stands between its ingredients
    /// heading and its last step, the sentences under a heading of notes, and what the reader put together
    /// itself ("Sauce: 2 tbsp soy sauce, 1 lime").
    func notes(_ notes: String, of draft: PastedRecipeDraft) -> String {
        let listed = draft.ingredients.compactMap { place(of: $0.original) }
        let start = listHeading(over: draft.ingredients) ?? listed.min() ?? 0
        let end = lastStep(of: draft.steps, from: start) ?? listed.max() ?? start
        let said = saidUnderNotes()
        return notes.split(whereSeparator: \.isNewline).map(String.init).filter { note in
            guard let place = place(of: note, from: start) else { return true }
            return (start...max(start, end)).contains(place) || said.contains(place)
        }.joined(separator: "\n")
    }

    /// `ingredients` without the ones that only stand in a sentence below the last of `steps`: the model now and
    /// then quotes a comment ("I added 1 cup cheese!"). A list that stands below the method is kept.
    func withoutRemarks(_ ingredients: [PastedIngredientLine], steps: [String]) -> [PastedIngredientLine] {
        let start = listHeading(over: ingredients) ?? 0
        guard let last = lastStep(of: steps, from: start) else { return ingredients }
        return ingredients.filter { line in
            guard let place = place(of: line.original, from: start), place > last else { return true }
            return !endsAsSentence(place)
        }
    }

    /// The line of the last of `steps`, or nil when none is on the page.
    private func lastStep(of steps: [String], from start: Int) -> Int? {
        steps.compactMap { place(of: $0, from: start) }.max()
    }

    /// Whether the line at `index` ends as a sentence does.
    private func endsAsSentence(_ index: Int) -> Bool {
        rows[index].last.map { ".!?".contains($0) } ?? false
    }

    /// The lines under each heading of notes, up to the first that does not end as a sentence.
    private func saidUnderNotes() -> Set<Int> {
        var said: Set<Int> = []
        var isUnder = false
        for index in rows.indices {
            if RecipeSectionHeadings.reading(of: rows[index])?.kind == .notes {
                isUnder = true
            } else if isUnder {
                isUnder = endsAsSentence(index)
                if isUnder { said.insert(index) }
            }
        }
        return said
    }

    /// Whether a line states a weight or a volume.
    private static func isMeasured(_ line: PastedIngredientLine) -> Bool {
        guard let unit = line.unit.flatMap({ RecipeUnit.normalized($0) }) else { return false }
        return unit.dimension == .mass || unit.dimension == .volume
    }
}
