// FernletStore+PastedRecipe.swift
// Fernlet
//
// AI recipe paste-and-parse (roadmap G1, Phase P4a; owner-approved design 2026-11-13): the Import
// recipe screen's text field reads pasted recipe text (``AIProviders/PastedRecipeReader``) and opens
// the manual recipe editor pre-filled with it. Nothing is saved until the person taps Save.

import FernletLook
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

        /// The name of the person's own recipe the row was bound to, for a line that uses another part
        /// of the same reading ("90 ml dill oil" bound to "Herb oil"); nil for every other row. A link
        /// Fernlet is unsure of carries `match == .check` (``isLinkToCheck``). `original` is empty for
        /// the whole-batch row of a part no line names. See `FernletStore+RecipeParts.swift`.
        var linkedRecipeName: String?

        /// The amount is Fernlet's estimate of a measure stated by eye ("a drizzle of oil"), which the
        /// note says (owner, 2026-12-02).
        var isEstimatedAmount = false

        /// The line was translated, so the note quotes it as written even under a confident match
        /// (owner pick 3, 2026-12-02).
        var isTranslated = false

        /// Nothing matched the line: the row waits for a food.
        var isUnmatched: Bool { match == .noMatch }

        /// The row is bound to one of the person's own recipes by a link they should look at.
        var isLinkToCheck: Bool { linkedRecipeName != nil && match == .check }

        func applies(to row: ManualRecipeIngredientInput) -> Bool {
            row.selectedFoodItemId == seededFoodItemId
        }
    }

    /// The recipe's name; empty when the reading found none. A `var` so the share review can fill in
    /// the name it asked the person for (owner pick 10, 2026-11-30).
    var name: String
    let servings: Int
    let notes: String
    /// The recipe's steps. Set once more only by ``setSpokenSteps(_:said:)``.
    private(set) var steps: [RecipeStep]
    /// The editor's rows. A `var` so the linked save can bind a row to a recipe saved a moment ago
    /// (`FernletStore+RecipeParts.swift`); a row keeps its id when it is re-bound.
    var ingredients: [ManualRecipeIngredientInput]
    /// Keyed by the row's id; confident rows carry none (a row linked to another recipe always does).
    var rowNotes: [UUID: RowNote]
    /// The text was read line by line (AI off, resting or failed).
    let readLineByLine: Bool
    /// Why the on-device model did not read it, when the reader says (owner pick 5, 2026-12-02).
    let helperMiss: PastedRecipeDraft.HelperMiss?
    /// The text was longer than the reader takes and was cut.
    let wasShortened: Bool
    /// What became of a recipe in another language; nil for one read as written.
    let translation: RecipeTranslationNote?
    /// Where a shared recipe came from (``SharedRecipeSource``); nil for pasted text.
    private(set) var shared: SharedRecipeSource?
    /// The "Makes" amount the editor's field opens with, or nil to leave it empty: set for a recipe
    /// that another recipe of the same reading uses by the millilitre or gram.
    var makes: RecipeYield?
    /// Whether ``makes`` was filled in by Fernlet from the reading (owner pick 5A), so the editor
    /// shows a Check note beside the field while it still holds that amount.
    var makesIsProposed = false

    /// - Parameters:
    ///   - draft: The reading: name, servings, notes, steps and which reader made it.
    ///   - rows: The ingredient rows the matcher bound, one editor row each.
    ///   - shared: Where a shared recipe came from; nil for pasted text.
    ///   - checkEveryRow: Marks every bound row Check, not only the ones the matcher was
    ///     unsure of: set for a recipe read from a video's spoken words, where a heard amount is easily
    ///     wrong. Such a reading's first line is a sentence of speech, so a line-by-line reading of it
    ///     carries no name and the review asks for one.
    init(
        draft: PastedRecipeDraft, rows: [PastedIngredientRow], shared: SharedRecipeSource? = nil,
        checkEveryRow: Bool = false
    ) {
        name = checkEveryRow && draft.reader == .lineByLine ? "" : draft.name
        servings = draft.servings
        notes = Self.notes(draft.notes, keeping: shared?.url)
        // Each step's method, time and heat read from its words (2026-11-30), on pasted text and on a
        // shared page, caption or photo alike; the words stay as written.
        steps = RecipeStepReader.filled(draft.steps.map { RecipeStep(text: $0) })
        ingredients = rows.map(\.input)
        var notesByRow: [UUID: RowNote] = [:]
        for row in rows where row.match != .confident || checkEveryRow || row.isTranslated {
            // A seasoning that counts nothing binds no food, so there is no match to check.
            let isBound = row.input.selectedFoodItemId != nil
            guard row.match != .confident || isBound || row.isTranslated else { continue }
            notesByRow[row.input.id] = RowNote(
                match: row.match == .confident && checkEveryRow && isBound ? .check : row.match, original: row.original,
                seededFoodItemId: row.input.selectedFoodItemId, isShared: shared != nil,
                isEstimatedAmount: row.isEstimatedAmount, isTranslated: row.isTranslated)
        }
        rowNotes = notesByRow
        readLineByLine = draft.reader == .lineByLine
        helperMiss = draft.reader == .lineByLine ? draft.helperMiss : nil
        wasShortened = draft.wasShortened
        translation = draft.translation
        self.shared = shared
    }

    /// Keeps the video's words to look at, with no step made from them (``SharedRecipeSource/speechMadeNoSteps``).
    mutating func setSpeechOnly(_ said: [String]) {
        steps = []
        var source = shared ?? SharedRecipeSource()
        source.spokenWords = said
        source.speechMadeNoSteps = true
        shared = source
    }

    /// Puts steps in as they are, tags and all: those of a recipe that was already one (My version of a household's).
    mutating func keepSteps(_ kept: [RecipeStep]) { steps = kept }

    /// Replaces the steps with ones written from the words spoken in the post's video (owner picks
    /// 2026-12-02), each filled in as a written step is, and has the source say so
    /// (``SharedRecipeSource/noting(_:said:)``) for the editor's note and its "What was said" row.
    mutating func setSpokenSteps(_ spoken: SpokenSteps, said: [String]) {
        let kept = spoken.steps.prefix(RecipeWebImporter.maxImportedSteps).map { RecipeStep(text: $0) }
        steps = RecipeStepReader.filled(Array(kept))
        shared = (shared ?? SharedRecipeSource()).noting(spoken, said: said)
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
    func pastedRecipeSeed(from text: String, note: RecipeTranslationNote? = nil) async -> PastedRecipeSeed? {
        var language = AIPromptLanguage.forApp()
        if case .translated = note { language = .english }
        guard let draft = await PastedRecipeReader.read(
            text, aiEnabled: settings.aiStatus != .off, gate: aiGate, promptLanguage: language
        ) else { return nil }
        let noted = SharedRecipeReader.noting(note, on: draft)
        return PastedRecipeSeed(draft: noted, rows: PastedRecipeReader.rows(for: noted, catalog: foodCatalog))
    }

    /// Reads pasted recipe text as ``pastedRecipeSeed(from:note:)`` does, except that text with part
    /// headings ("For the sauce:") that reads as two or more parts comes back as the parts screen's
    /// seed (owner pick 7B, 2026-11-30), and text with several separate recipes as the list of them
    /// (owner, 2026-12-02), unless `allowsDishes` is false: the person has said it is one recipe. Nil
    /// when no ingredient line was found.
    ///
    /// Text in another language is translated first, as shared text is.
    func pastedRecipeReading(from pasted: String, allowsDishes: Bool = true) async -> PastedRecipeReading? {
        let reader = sharedRecipeReader()
        var text = pasted
        var note: RecipeTranslationNote?
        switch await reader.translation.text(pasted) {
        case .notNeeded: break
        case .unavailable(let plan, let reason): note = .unavailable(plan, reason)
        case .translated(let translated): (text, note) = (translated.english, .translated(translated))
        }
        if allowsDishes, var dishes = await reader.textDishes(in: text, source: SharedRecipeSource(), note: note) {
            // Pasted text was not shared from anywhere: its recipes carry no source.
            for index in dishes.dishes.indices {
                let parts = dishes.dishes[index].parts
                dishes.dishes[index].parts = SharedRecipePartsSeed(reading: parts.reading, pictures: [], source: nil)
            }
            return .dishes(dishes)
        }
        if let reading = await reader.partsReading(inText: text, note: note) {
            return .parts(SharedRecipePartsSeed(reading: reading, pictures: [], source: nil))
        }
        return await pastedRecipeSeed(from: text, note: note).map(PastedRecipeReading.recipe)
    }
}

/// What text pasted into Import recipe reads as: one recipe for the editor, two or more parts for the
/// parts screen, or several recipes for the list.
enum PastedRecipeReading {
    /// One recipe: the editor's seed.
    case recipe(PastedRecipeSeed)
    /// Text with part headings: the parts screen's seed (no pictures, no source).
    case parts(SharedRecipePartsSeed)
    /// Text with several separate recipes: the list's seed (no pictures, no source).
    case dishes(SharedRecipeDishesSeed)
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
    /// The recipe was read from the words spoken in a video, so every row is marked Check.
    let isSpokenWords: Bool
    /// Only the steps were read from the words spoken in a video (the caption gave the ingredients).
    let stepsAreSpokenWords: Bool
    /// The on-device model wrote at least one of the steps read from the spoken words.
    let stepsWrittenByHelper: Bool
    /// What was said in the video where the steps came from, one sentence each: the review's
    /// "What was said" row. Empty when no step came from speech.
    let spokenWords: [String]
    /// Why the on-device model did not read the text, when the reader says.
    let helperMiss: PastedRecipeDraft.HelperMiss?
    /// What became of a recipe in another language; nil for one read as written.
    let translation: RecipeTranslationNote?
    /// The video's words are in another language and no step was made from them.
    let speechMadeNoSteps: Bool

    init?(seed: PastedRecipeSeed) {
        let host = seed.shared?.displayHost
        let label = seed.shared?.label
        isSpokenWords = seed.shared?.isSpokenWords == true
        stepsAreSpokenWords = seed.shared?.stepsAreSpokenWords == true
        stepsWrittenByHelper = seed.shared?.stepsWrittenByHelper == true
        spokenWords = seed.shared?.spokenWords ?? []
        helperMiss = seed.helperMiss
        translation = seed.translation
        speechMadeNoSteps = seed.shared?.speechMadeNoSteps == true
        guard seed.readLineByLine || translation != nil || speechMadeNoSteps || seed.wasShortened || host != nil || label != nil
                || isSpokenWords || stepsAreSpokenWords else { return nil }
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
        if let translation { lines.append(Self.translationSentence(translation)) }
        if speechMadeNoSteps {
            lines.append(String(localized: "I couldn't tell the steps apart in what's said in the video, so I made none. “What was said” has the words."))
        }
        if isSpokenWords {
            lines.append(String(localized: "I read this from the words spoken in the video, so check every ingredient and amount."))
        }
        if stepsAreSpokenWords {
            lines.append(stepsWrittenByHelper
                ? String(localized: "The caption has no steps, so I wrote them from the words spoken in the video and left out the chat. Check each one.")
                : String(localized: "The caption has no steps, so I took them from the words spoken in the video and left out the chat. Check each one."))
        }
        if let label, let line = Self.labelSentence(label) {
            lines.append(line)
            lines.append(String(localized: "The numbers below are worked out from the ingredients."))
        }
        lines.append(contentsOf: readerSentences)
        return lines
    }

    /// What the note says about who read the text: the reason the helper did not (owner pick 5,
    /// 2026-12-02) and that it was read line by line, and/or that a long text was cut.
    private var readerSentences: [String] {
        switch (readLineByLine, wasShortened) {
        case (true, true):
            guard let reason = Self.missSentence(helperMiss) else {
                return [String(localized: "The quiet helper is off or resting, so I read this line by line, and only its first part because it was long. Check the name, ingredients and steps.")]
            }
            return [reason, String(localized: "So I read this line by line, and only its first part because it was long. Check the name, ingredients and steps.")]
        case (true, false):
            guard let reason = Self.missSentence(helperMiss) else {
                return [String(localized: "The quiet helper is off or resting, so I read this line by line. Check the name, ingredients and steps.")]
            }
            return [reason, String(localized: "So I read this line by line. Check the name, ingredients and steps.")]
        case (false, true):
            return [String(localized: "The text was long, so I read only its first part. Check that nothing is missing.")]
        case (false, false):
            return []
        }
    }

    /// Why the quiet helper did not read the text, as the note's sentence; nil when the reader gave
    /// no reason (a reading in parts), which keeps the older "off or resting" sentence.
    static func missSentence(_ miss: PastedRecipeDraft.HelperMiss?) -> String? {
        switch miss {
        case nil: nil
        case .off: String(localized: "The quiet helper is off.")
        case .resting: String(localized: "The quiet helper is resting until tomorrow.")
        case .couldNotRead: String(localized: "The quiet helper couldn't read this one.")
        case .notAvailable(.appleIntelligenceNotEnabled): String(localized: "Apple Intelligence is off.")
        case .notAvailable(.modelNotReady): String(localized: "Apple Intelligence is still getting ready.")
        case .notAvailable(.deviceNotEligible): String(localized: "This iPhone can't run the quiet helper.")
        case .notAvailable(.languageNotSupported): String(localized: "The quiet helper can't read in this language yet.")
        case .notAvailable(.available), .notAvailable(.unavailable): String(localized: "The quiet helper isn't available right now.")
        }
    }

    /// What the note says about a recipe in another language: it was translated, or it was read as
    /// written and the person may paste a translated one.
    static func translationSentence(_ translation: RecipeTranslationNote) -> String {
        let language = RecipeLanguageName.name(of: translation.source)
        return switch translation {
        case .translated:
            String(localized: "Translated from \(language) on your iPhone. Check the foods, amounts and steps against the original words.")
        case .unavailable:
            String(localized: "This recipe is in \(language) and I couldn't translate it, so I read it as it is. Paste a translated copy for better matches.")
        }
    }

    /// The recipe as written, for the review's "Original words" row (owner pick 6, 2026-12-02). Empty
    /// for a recipe that was not translated.
    var originalWords: [String] {
        guard case .translated(let text) = translation else { return [] }
        return text.originalLines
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
            WorldPlaqueIcon(sprite: WorldSprites.pen, scale: 1)
                .accessibilityHidden(true)
            Self.text(for: note)
                .font(FernletFramedFont.note)
                .foregroundStyle(WorldPalette.dim)
                .fernletWrappingText()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(note.linkedRecipeName == nil ? "recipeEditor.pastedRowNote" : "recipeEditor.linkedRowNote")
    }

    /// What the note says: pick a food, check a match, or which of the person's recipes the row uses.
    static func text(for note: PastedRecipeSeed.RowNote) -> Text {
        if let recipe = note.linkedRecipeName { return linkedText(for: note, recipe: recipe) }
        switch (note.match, note.isShared) {
        case (.confident, _):
            return Text("The recipe says “\(note.original)”.")
        case (.noMatch, _):
            return Text("Pick a food for “\(note.original)”.")
        case (_, true) where note.isEstimatedAmount:
            return Text("Check this match. The recipe says “\(note.original)”, so the amount is an estimate.")
        case (_, false) where note.isEstimatedAmount:
            return Text("Check this match. You pasted “\(note.original)”, so the amount is an estimate.")
        case (_, true):
            return Text("Check this match. The recipe says “\(note.original)”.")
        case (_, false):
            return Text("Check this match. You pasted “\(note.original)”.")
        }
    }

    /// The note on a row bound to one of the person's own recipes (a recipe in several parts): the
    /// recipe's name, the line it came from, and "Check" first when Fernlet is unsure of the link.
    static func linkedText(for note: PastedRecipeSeed.RowNote, recipe: String) -> Text {
        let original = note.original
        guard !original.isEmpty else {
            return Text("This uses all of your recipe “\(recipe)”.")
        }
        switch (note.isLinkToCheck, note.isShared) {
        case (true, true):
            return Text("Check this link to your recipe “\(recipe)”. The recipe says “\(original)”.")
        case (true, false):
            return Text("Check this link to your recipe “\(recipe)”. You pasted “\(original)”.")
        case (false, true):
            return Text("Linked to your recipe “\(recipe)”. The recipe says “\(original)”.")
        case (false, false):
            return Text("Linked to your recipe “\(recipe)”. You pasted “\(original)”.")
        }
    }
}

/// The note beside the editor's Makes field while it still holds the amount Fernlet filled in from a
/// recipe read in several parts (owner pick 5A): the person checks it before saving.
struct PastedMakesNoteView: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            WorldPlaqueIcon(sprite: WorldSprites.pen, scale: 1)
                .accessibilityHidden(true)
            Text("Check this amount. I filled it in from the recipe.")
                .font(FernletFramedFont.note)
                .foregroundStyle(WorldPalette.dim)
                .fernletWrappingText()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recipeEditor.makesCheckNote")
    }
}
