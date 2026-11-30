// FernletStore+PastedRecipe.swift
// Fernlet
//
// AI recipe paste-and-parse (roadmap G1, Phase P4a; owner-approved design 2026-11-13): the Import
// recipe screen's text field reads pasted recipe text (``AIProviders/PastedRecipeReader``) and opens
// the manual recipe editor pre-filled with it. Nothing is saved until the person taps Save.

import Foundation
import AIContext
import AIProviders
import FernletDomainModel
import FernletUI
import SwiftUI

/// What the manual recipe editor opens with for pasted text: the draft's name, servings, notes and
/// steps, each ingredient's editor row, and a note on every row the person should look at.
struct PastedRecipeSeed {
    /// The note a pasted row carries while it still holds what the reader put there.
    struct RowNote: Equatable {
        /// How the line bound.
        let match: PastedIngredientMatch
        /// The line as pasted.
        let original: String
        /// The food the row was seeded with (nil for a line nothing matched). The note shows only while
        /// the row still holds it — picking another food answers the question.
        let seededFoodItemId: UUID?

        /// Whether the line came from something shared to Fernlet (a page, a caption, a photo) and not
        /// from text the person pasted, which decides how the note names it.
        var isShared = false

        /// Nothing matched the line: the row waits for a food.
        var isUnmatched: Bool { match == .noMatch }

        func applies(to row: ManualRecipeIngredientInput) -> Bool {
            row.selectedFoodItemId == seededFoodItemId
        }
    }

    let name: String
    let servings: Int
    let notes: String
    let steps: [RecipeStep]
    let ingredients: [ManualRecipeIngredientInput]
    /// Keyed by the row's id; confident rows carry none.
    let rowNotes: [UUID: RowNote]
    /// The text was read line by line (AI off, resting or failed).
    let readLineByLine: Bool
    /// The text was longer than the reader takes and was cut.
    let wasShortened: Bool
    /// Where a shared recipe came from (``SharedRecipeSource``); nil for pasted text.
    let shared: SharedRecipeSource?

    init(draft: PastedRecipeDraft, rows: [PastedIngredientRow], shared: SharedRecipeSource? = nil) {
        name = draft.name
        servings = draft.servings
        notes = Self.notes(draft.notes, keeping: shared?.url)
        // Each step's method, time and heat read from its words (2026-11-30), on pasted text and on a
        // shared page, caption or photo alike; the words stay as written.
        steps = RecipeStepReader.filled(draft.steps.map { RecipeStep(text: $0) })
        ingredients = rows.map(\.input)
        var notesByRow: [UUID: RowNote] = [:]
        for row in rows where row.match != .confident {
            notesByRow[row.input.id] = RowNote(
                match: row.match, original: row.original, seededFoodItemId: row.input.selectedFoodItemId,
                isShared: shared != nil)
        }
        rowNotes = notesByRow
        readLineByLine = draft.reader == .lineByLine
        wasShortened = draft.wasShortened
        self.shared = shared
    }

    /// The editor's notes for a shared recipe: the draft's own, then the page's address on its own line,
    /// so the saved recipe keeps where it came from.
    static func notes(_ notes: String, keeping url: URL?) -> String {
        guard let url else { return notes }
        return notes.isEmpty ? url.absoluteString : notes + "\n" + url.absoluteString
    }

    /// The first row nothing matched, which the editor opens expanded so its suggestions show.
    var firstUnmatchedRowID: UUID? {
        ingredients.first { rowNotes[$0.id]?.match == .noMatch }?.id
    }
}

extension FernletStore {
    /// Reads pasted recipe text and binds its ingredients against the catalog; nil when no ingredient
    /// line was found. Runs the on-device model only when AI is not off (a user tap, standard tier).
    func pastedRecipeSeed(from text: String) async -> PastedRecipeSeed? {
        guard let draft = await PastedRecipeReader.read(
            text, aiEnabled: settings.aiStatus != .off, gate: aiGate, promptLanguage: AIPromptLanguage.forApp()
        ) else { return nil }
        return PastedRecipeSeed(draft: draft, rows: PastedRecipeReader.rows(for: draft, catalog: foodCatalog))
    }
}

/// The line a pasted or shared recipe's editor opens with when the reading needs a word: where a shared
/// recipe came from and what its page or caption says its nutrition is (owner picks 2 and 3,
/// 2026-11-30), that it was read line by line (AI off, resting or failed), and/or that the text was cut
/// at the reader's limit. Nil when none of those apply.
struct PastedReadNote: Equatable {
    let readLineByLine: Bool
    let wasShortened: Bool
    /// The shared page's host ("seriouseats.com"), or nil.
    let sourceHost: String?
    /// The page's or caption's own nutrition, shown beside Fernlet's totals, never in place of them.
    let label: SharedPageLabel?

    init?(seed: PastedRecipeSeed) {
        let host = seed.shared?.displayHost
        let label = seed.shared?.label
        guard seed.readLineByLine || seed.wasShortened || host != nil || label != nil else { return nil }
        readLineByLine = seed.readLineByLine
        wasShortened = seed.wasShortened
        sourceHost = host
        self.label = label
    }

    /// The note's sentences, in reading order.
    var sentences: [String] {
        var lines: [String] = []
        if let sourceHost {
            lines.append(String(localized: "From \(sourceHost)."))
        }
        if let label, let line = Self.labelSentence(label) {
            lines.append(line)
            lines.append(String(localized: "The numbers below are worked out from the ingredients."))
        }
        switch (readLineByLine, wasShortened) {
        case (true, true):
            lines.append(String(localized: "The quiet helper is off or resting, so I read this line by line, and only its first part because it was long. Check the name, ingredients and steps."))
        case (true, false):
            lines.append(String(localized: "The quiet helper is off or resting, so I read this line by line. Check the name, ingredients and steps."))
        case (false, true):
            lines.append(String(localized: "The text was long, so I read only its first part. Check that nothing is missing."))
        case (false, false):
            break
        }
        return lines
    }

    var text: Text { Text(verbatim: sentences.joined(separator: " ")) }

    /// What the page or caption says its nutrition is, or nil when it states neither figure. A page's
    /// figures are per serving by definition; a caption's are quoted without saying per what.
    static func labelSentence(_ label: SharedPageLabel) -> String? {
        switch (label.origin, label.calories, label.protein) {
        case (.page, let kcal?, let protein?):
            String(localized: "The page says \(kcal) kcal and \(protein) g protein a serving.")
        case (.page, let kcal?, nil):
            String(localized: "The page says \(kcal) kcal a serving.")
        case (.page, nil, let protein?):
            String(localized: "The page says \(protein) g protein a serving.")
        case (.caption, let kcal?, let protein?):
            String(localized: "The text says \(kcal) kcal and \(protein) g protein.")
        case (.caption, let kcal?, nil):
            String(localized: "The text says \(kcal) kcal.")
        case (.caption, nil, let protein?):
            String(localized: "The text says \(protein) g protein.")
        case (_, nil, nil):
            nil
        }
    }
}

/// The note under a pasted ingredient row the person should look at (``PastedRecipeSeed/RowNote``).
struct PastedRowNoteView: View {
    let note: PastedRecipeSeed.RowNote

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            WorldSpriteView(sprite: WorldSprites.pen, scale: 1)
                .accessibilityHidden(true)
            Group {
                switch note.match {
                case .noMatch:
                    Text("Pick a food for “\(note.original)”.")
                default:
                    if note.isShared {
                        Text("Check this match. The recipe says “\(note.original)”.")
                    } else {
                        Text("Check this match. You pasted “\(note.original)”.")
                    }
                }
            }
            .font(FernletFramedFont.note)
            .foregroundStyle(WorldPalette.dim)
            .fernletWrappingText()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recipeEditor.pastedRowNote")
    }
}
