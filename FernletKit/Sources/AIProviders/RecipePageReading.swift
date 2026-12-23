// RecipePageReading.swift
// AIProviders
//
// A web page with no recipe data of its own, read by the on-device model the way pasted recipe text is
// (2026-12-12). It used to be asked for a name, the lines and a
// summary, so every such import was one serving, its whole nutrition a portion's, with no steps. Now the
// answer has servings and steps, and code holds it against the page. Nobody reviews this import before it is
// saved, so the checks are narrower than a pasted text's: a page has other lists and sentences around its
// recipe, and none of them may join it. A page shared to Fernlet (`SharedRecipePageReader`), which is reviewed,
// is asked and checked the same way: its review showed the page's menu and comments as ingredients and steps.

import Foundation
import AIContext
import FernletDomainModel
import FoodCatalog

extension RecipeWebImporter {
    /// The model's instructions for a page: the pasted-recipe ones (``PastedRecipeReader/instructions(for:opening:)``)
    /// opening with what a page has around its recipe.
    nonisolated static func pageInstructions(for promptLanguage: AIPromptLanguage) -> String {
        PastedRecipeReader.instructions(
            for: promptLanguage,
            opening: """
            You read the one main cooking recipe from the text of a web page. Skip menus, comments, ratings, \
            adverts and links to other recipes.
            """)
    }

    /// ``pageDraft(_:in:languages:)`` for the link import, which nobody reviews before it is saved. Throws
    /// ``RecipeWebImportError/incompleteRecipe`` when no ingredient of `reading` stands in the page, or it
    /// names no recipe.
    nonisolated static func groundedDraft(
        _ reading: PastedRecipeDraft?, in text: String, languages: InputLanguages = .current
    ) throws -> PastedRecipeDraft {
        guard let reading, !reading.name.isEmpty,
              let draft = pageDraft(reading, in: text, languages: languages) else { throw RecipeWebImportError.incompleteRecipe }
        return draft
    }

    /// `reading`, the model's answer for a page's `text`, held against that text:
    /// - its lines as a pasted recipe's (``PastedRecipeReader/grounded(_:in:languages:)``), but a line it left
    ///   out comes back only from the list it read (``inItsList(_:read:in:)``), and one it quotes from a comment
    ///   is dropped (``RecipePageRows/withoutRemarks(_:steps:)``);
    /// - its servings when the page states them, else one;
    /// - each step that was read from the page, in the page's words; a step that was not is dropped;
    /// - the notes that are the recipe's (``RecipePageRows/notes(_:of:)``), never the page's comments.
    ///
    /// Nil when no ingredient of it stands in the page. A page shared to Fernlet is read with it too
    /// (``SharedRecipePageReader``); its name may be missing, since the person reviews it.
    nonisolated static func pageDraft(
        _ reading: PastedRecipeDraft, in text: String, languages: InputLanguages
    ) -> PastedRecipeDraft? {
        guard var draft = PastedRecipeReader.grounded(reading, in: text, languages: languages) else { return nil }
        draft.ingredients = inItsList(draft.ingredients, read: reading.ingredients, in: text)
        guard !draft.ingredients.isEmpty else { return nil }
        let steps = reading.steps.filter { SpokenStepText.areRead([$0], from: text) }
        let written = PastedRecipeReader.readLineByLine(text, languages: languages)
        draft.steps = RecipeStepWords.restored(steps, from: written?.steps ?? [], isPage: true)
        let rows = RecipePageRows(text, languages: languages)
        draft.ingredients = rows.withoutRemarks(draft.ingredients, steps: draft.steps)
        guard !draft.ingredients.isEmpty else { return nil }
        draft.notes = rows.notes(RecipeStepWords.notes(reading.notes, from: written?.notes ?? ""), of: draft)
        return draft
    }

    /// How many lines may stand between two ingredients of one list: a part's name, a blank amount.
    nonisolated static let mostLinesApart = 2

    /// `lines` without the ones the model did not give that stand apart from the list it read: a page's "5
    /// easy soups" opens with an amount too. A line counts as in the list when it stands at most
    /// ``mostLinesApart`` lines from one that is, and not above the list's heading, where the page's title and
    /// menu are. R2: each pass adds a line or is the last.
    nonisolated static func inItsList(
        _ lines: [PastedIngredientLine], read: [PastedIngredientLine], in text: String
    ) -> [PastedIngredientLine] {
        let rows = RecipePageRows(text)
        let start = rows.listHeading(over: read) ?? 0
        let places = lines.map { rows.place(of: $0.original, from: start) }
        let quotes = read.map { PastedRecipeReader.quoteKey($0.original) }.filter { !$0.isEmpty }
        var kept = Set(lines.indices.filter { index in
            let key = PastedRecipeReader.quoteKey(lines[index].original)
            return quotes.contains { (" " + $0 + " ").contains(" " + key + " ") || (" " + key + " ").contains(" " + $0 + " ") }
        })
        for _ in lines.indices {
            let near = Set(kept.compactMap { places[$0] })
            let added = lines.indices.filter { index in
                guard !kept.contains(index), let place = places[index], place >= start else { return false }
                return near.contains { abs($0 - place) <= mostLinesApart }
            }
            guard !added.isEmpty else { break }
            kept.formUnion(added)
        }
        return lines.indices.filter(kept.contains).map { lines[$0] }
    }

    /// A page's reading as the recipe that is saved without a review: its lines and steps in the app's
    /// language, its nutrition a serving's, worked out from the lines in English. Throws
    /// ``RecipeWebImportError/incompleteRecipe`` when no line of it can be counted.
    nonisolated static func pageRecipe(from draft: PastedRecipeDraft, sourceURL: URL, catalog: FoodCatalog) throws -> ImportedRecipe {
        let steps = RecipeStepReader.filled(draft.steps.map { RecipeStep(text: $0) })
        guard let estimate = ingredientEstimate(
            draft.ingredients.map(\.original), servings: draft.servings, catalog: catalog, steps: steps
        ) else { throw RecipeWebImportError.incompleteRecipe }
        let summary = briefSummary(from: draft.steps.joined(separator: " "))
        return ImportedRecipe(
            sourceURL: sourceURL, name: draft.name, ingredients: keptLines(of: draft),
            summary: summary.isEmpty ? "Imported with on-device extraction." : summary,
            servings: draft.servings, protein: estimate.protein, carbs: estimate.carbs, fat: estimate.fat,
            alcohol: estimate.alcohol, fiber: estimate.fiber, steps: steps.isEmpty ? nil : steps,
            uncountedIngredientCount: estimate.uncountedLines, estimatedIngredientCount: estimate.estimatedLines)
    }
}
