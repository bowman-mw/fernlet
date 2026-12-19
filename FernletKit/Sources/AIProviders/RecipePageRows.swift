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
    /// The lines that are other recipes' or what readers said (``RecipePageEnds/asides(in:languages:)``).
    private let asides: Set<Int>
    /// Of those, the readers'.
    private let remarks: Set<Int>

    /// How many lines under an ingredients heading its first ingredient may stand: a part's name, the scale
    /// buttons, the servings. A heading with none that near is a link or a menu's.
    static let headingReach = 4

    /// The lines of `text`.
    init(_ text: String, languages: InputLanguages = .current) {
        rows = text.split(whereSeparator: \.isNewline).map(String.init)
        keys = rows.map { " " + PastedRecipeReader.quoteKey($0) + " " }
        let found = RecipePageEnds.asides(in: rows, languages: languages)
        (asides, remarks) = (found.others.union(found.remarks), found.remarks)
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
        } else if !draft.ingredients.contains(where: { Self.isMeasured($0) && !isRemark($0.original) }) {
            return nil
        }
        kept.ingredients = kept.ingredients.filter { !isRemark($0.original) }
        kept.steps = kept.steps.filter { !isRemark($0) }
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
            guard !asides.contains(place) else { return false }
            return (start...max(start, end)).contains(place) || said.contains(place)
        }.joined(separator: "\n")
    }

    /// `ingredients` without the ones that only stand in a sentence below the last of `steps`: the model now and
    /// then quotes a comment ("I added 1 cup cheese!"). A list that stands below the method is kept. One that only stands under
    /// a heading of comments or of other recipes goes whether or not the page has steps: such a page may hold no recipe at all.
    func withoutRemarks(_ ingredients: [PastedIngredientLine], steps: [String]) -> [PastedIngredientLine] {
        let start = listHeading(over: ingredients) ?? 0
        let ingredients = ingredients.filter { line in place(of: line.original, from: start).map { !asides.contains($0) } ?? true }
        guard let last = lastStep(of: steps, from: start) else { return ingredients }
        return ingredients.filter { line in
            guard let place = place(of: line.original, from: start), place > last else { return true }
            return !endsAsSentence(place)
        }
    }

    /// Whether every line that holds `said` is a reader's.
    private func isRemark(_ said: String) -> Bool {
        let key = PastedRecipeReader.quoteKey(said)
        guard !remarks.isEmpty, !key.isEmpty else { return false }
        let holding = keys.indices.filter { keys[$0].contains(" " + key + " ") }
        return !holding.isEmpty && holding.allSatisfy(remarks.contains)
    }

    // MARK: - The recipe's name

    /// What stands between a page's title and its site's name ("Lentil Soup | The Maple Table"). FROZEN.
    static let titleBreaks = #"\s+[|•·»›:–—-]+\s+|\s*\|\s*|:\s+"#
    /// A page's menus, buttons and bylines over its recipe, over the whole line: no name. FROZEN.
    static let menu = #"^(?:skip|jump|go|back)\s+to\b.{0,40}$|^(?:print|pin|save|rate|share|email)(?:\s+(?:this|the|it|recipe))*$|^(?:by|from|posted|published|updated|written|author)\b.{0,60}$|^(?:(?:all|our|my|more|new|latest|popular|browse|easy|quick|best|\p{L}+)\s+){0,2}(?:recipes|recetas|dinners|lunches|breakfasts|desserts|appetizers|starters|mains|sides|drinks|snacks|soups|salads)$|^(?:menu|main\s+menu|navigation|contact(?:\s+us)?|about(?:\s+(?:us|me))?|blog|newsletter|subscribe|account|my\s+account|cart|videos|cookbook|cookbooks|faq|start\s+here|work\s+with\s+me|ingredients?|servings?)$"#
    /// Fewest words of a line that a page's title need not match whole.
    static let fewestSharedWords = 2

    /// The name of the recipe `draft` the line-by-line reader took from a page. That reader names a text after its first line,
    /// and a page's first line is its menu (2026-12-19).
    ///
    /// 1. The line over the ingredients that the page's own `title` says, the one with most of the recipe's words of several; else
    ///    the piece of the title that has some.
    /// 2. With no title, the line over the ingredients with most of the recipe's words, the nearest of several, no menu's.
    /// 3. The reader's own, unless it is a menu's: then the nearest line of two words over the ingredients, else none, and the
    ///    review asks for one.
    func name(of draft: PastedRecipeDraft, title: String?) -> String {
        let listed = draft.ingredients.compactMap { place(of: $0.original) }
        let end = min(listHeading(over: draft.ingredients) ?? listed.min() ?? rows.count, rows.count)
        let body = RecipePartLinker.forms((draft.ingredients.map(\.food) + draft.steps).flatMap { RecipePartLinker.contentWords($0) })
        let said = { (line: String) -> Int in RecipePartLinker.contentWords(line).filter { RecipePartLinker.says(body, $0) }.count }
        let lines = rows[..<end].indices.filter { isName(rows[$0]) }
        let pieces = Self.pieces(of: title)
        let titled = lines.filter { line in pieces.contains { isSame(line, as: $0) } }
        let best = { (lines: [Int]) -> Int? in lines.max { (said(rows[$0]), $0) < (said(rows[$1]), $1) } }
        if let line = best(titled) { return RecipeNameLine.name(rows[line]) }
        if let piece = pieces.first(where: { said($0) > 0 && isName($0) }) { return RecipeNameLine.name(piece) }
        if let line = best(lines.filter { said(rows[$0]) > 0 }) { return RecipeNameLine.name(rows[line]) }
        guard isMenu(draft.name) else { return draft.name }
        return lines.last { PastedRecipeReader.wordCount(rows[$0]) >= Self.fewestSharedWords }.map { RecipeNameLine.name(rows[$0]) } ?? ""
    }

    /// The pieces of a page's title: the recipe's, and the site's name.
    private static func pieces(of title: String?) -> [String] {
        guard let title, !title.isEmpty else { return [] }
        let line = RecipeLineText.line(String(title.prefix(RecipeLineText.maxLineCharacters)))
        return RecipeLineText.replacing(titleBreaks, in: line, with: "\n").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Whether a line and a piece of the page's title say the same name, the one perhaps with more around it.
    private func isSame(_ line: Int, as piece: String) -> Bool {
        let key = keys[line], other = " " + PastedRecipeReader.quoteKey(piece) + " "
        if key == other { return true }
        let shorter = key.count < other.count ? key : other
        return PastedRecipeReader.wordCount(shorter) >= Self.fewestSharedWords && (key.contains(other) || other.contains(key))
    }

    /// Whether a line over a page's list may be its recipe's name: as long as one, and neither a menu's nor a card's.
    private func isName(_ line: String) -> Bool {
        RecipeNameLine.isTitle(line) && !isMenu(line) && !RecipeLineNoise.isTime(line) && !RecipeCardLines.isServingsLine(line) && !RecipeCardLines.isFurniture(line) && !RecipeCardLines.isFact(line)
    }

    /// Whether a line is a menu's, a button or a byline.
    private func isMenu(_ line: String) -> Bool {
        let text = RecipeLineNoise.bare(line)
        return RecipeSiteLines.buttons.contains(text) || RecipeLineText.has(Self.menu, in: text)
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
