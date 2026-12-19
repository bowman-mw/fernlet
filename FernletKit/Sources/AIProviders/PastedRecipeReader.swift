// PastedRecipeReader.swift
// AIProviders
//
// AI recipe paste-and-parse (roadmap G1, Phase P4a; owner-approved design 2026-11-13). A person pastes
// recipe text; the on-device model reads it into a name, servings, ingredient lines (amount, unit,
// food) and steps — never a nutrition number. Each ingredient then binds in CODE through the same
// line parser and matcher the web importer uses (`RecipeFoodMatcher`, on the catalog's reference index;
// no search is made), so a pasted recipe's nutrition is always catalog values. The person reviews every row in the manual recipe editor before
// anything is saved: a confident bind is an ordinary row, a low-confidence bind is bound and marked
// "Check this match", and a line nothing matched stays unbound with its food typed into the search.
//
// With AI off, resting, or failing, the text is read line by line instead (``PastedRecipeReader/readLineByLine(_:languages:)``),
// and the draft says so (``PastedRecipeDraft/Reader/lineByLine``).

import Foundation
import AIContext
import FernletDomainModel
import FoodCatalog
#if canImport(FoundationModels)
import FoundationModels
#endif

/// One ingredient line read from pasted text: the line as written, and the amount, unit and food the
/// reader found in it. `quantity` and `unit` are nil when the line states no amount ("salt to taste").
public nonisolated struct PastedIngredientLine: Equatable, Sendable {
    /// The line as the person pasted it (trimmed, bullet removed) — shown beside a row to check.
    public var original: String
    /// The amount, or nil when the line gives none.
    public var quantity: Double?
    /// The `RecipeUnit` token (or "each"/"serving") the amount binds, or nil with no amount.
    public var unit: String?
    /// The food name the catalog is searched for.
    public var food: String
    /// The food the on-device model names in the line, when that is not the food the line's own words
    /// name: a second wording for the matcher, tried when the words find nothing surely (2026-12-02).
    public var suggestedFood: String?
    /// The line in the language the recipe was written in, when it was translated before it was read
    /// (``TranslatedRecipeText``): what the review quotes, where ``original`` is the English the
    /// matcher reads. Nil for a line read as written.
    public var written: String?
    /// The translated line failed a check, so its row is one to check whatever it bound.
    public var isDoubted = false

    /// The line as the person would recognise it.
    public var shown: String { written ?? original }

    public init(original: String, quantity: Double?, unit: String?, food: String) {
        self.original = original
        self.quantity = quantity
        self.unit = unit
        self.food = food
    }
}

/// What a pasted recipe reads as, before any binding: everything the editor is pre-filled with.
public nonisolated struct PastedRecipeDraft: Equatable, Sendable {
    /// Who read the text.
    public enum Reader: Equatable, Sendable {
        /// The on-device model.
        case model
        /// The line-by-line reader: AI is off, resting or failed, so the name and steps may need fixing.
        case lineByLine
        /// A shared web page's own recipe data (schema.org JSON-LD): name, servings, lines and steps
        /// as the page states them, read in code (``SharedRecipePageReader``).
        case pageData
    }

    /// Why the on-device model did not read a text that was then read line by line, so the review
    /// can say which it was (owner pick 5, 2026-12-02) and not "off or resting" for all of them.
    public enum HelperMiss: Equatable, Sendable {
        /// Fernlet's own AI switch is off.
        case off
        /// The day's helper calls are used up.
        case resting
        /// This iPhone cannot run the on-device model right now, and why.
        case notAvailable(OnDeviceModelAvailability)
        /// The model was asked and gave nothing usable: an error, a refusal, the time limit, or an
        /// answer with no ingredient in it.
        case couldNotRead
    }

    public var name: String
    public var servings: Int
    public var ingredients: [PastedIngredientLine]
    public var steps: [String]
    public var reader: Reader
    /// Why the model did not read this text; nil when it did, when the reading is a page's own data,
    /// and for a line-by-line reading whose caller never asked the model.
    public var helperMiss: HelperMiss?
    /// Prose the line-by-line reader found before the first ingredient (a recipe's description); it
    /// pre-fills the editor's notes. Empty from the model.
    public var notes: String
    /// Whether the pasted text was longer than ``PastedRecipeReader/maxPastedCharacters`` and cut.
    public var wasShortened: Bool
    /// What became of a recipe in another language: translated, or why not. Nil for one read as written.
    public var translation: RecipeTranslationNote?

    public init(
        name: String, servings: Int, ingredients: [PastedIngredientLine], steps: [String],
        reader: Reader, notes: String = "", wasShortened: Bool = false, helperMiss: HelperMiss? = nil
    ) {
        self.name = name
        self.servings = servings
        self.ingredients = ingredients
        self.steps = steps
        self.reader = reader
        self.helperMiss = helperMiss
        self.notes = notes
        self.wasShortened = wasShortened
    }
}

/// How one pasted ingredient bound to the catalog.
public nonisolated enum PastedIngredientMatch: Equatable, Sendable {
    /// A confident bind: an ordinary editor row.
    case confident
    /// Bound, but the person should look: a weak name match, an amount weighed only by a USDA typical
    /// size, or an amount the bound food cannot weigh.
    case check
    /// Nothing bound: the row is left unbound with its food typed into the search.
    case noMatch
}

/// One editor row seeded from a pasted line, with how it bound.
public nonisolated struct PastedIngredientRow: Equatable {
    /// The editor row: bound to `selectedFoodItemId` for a match, unbound with `name` for none.
    public let input: ManualRecipeIngredientInput
    /// How the line bound.
    public let match: PastedIngredientMatch
    /// The line as pasted, for the "Check this match" note.
    public let original: String
    /// The amount is Fernlet's estimate of a measure stated by eye ("a drizzle of oil"), so the note
    /// under the row says so (owner, 2026-12-02).
    public var isEstimatedAmount = false
    /// The line was translated before it was read, so the review quotes it under the row even when
    /// the match is confident (owner pick 3, 2026-12-02).
    public var isTranslated = false

    /// Makes a row: the reader's, or one from a recipe whose foods are already known.
    public init(input: ManualRecipeIngredientInput, match: PastedIngredientMatch, original: String,
                isEstimatedAmount: Bool = false, isTranslated: Bool = false) {
        self.input = input
        self.match = match
        self.original = original
        self.isEstimatedAmount = isEstimatedAmount
        self.isTranslated = isTranslated
    }
}

/// Reads pasted recipe text and binds its ingredients. See the file header.
public enum PastedRecipeReader {
    /// The longest pasted text read (spec: `aiParseRecipe` takes up to 4000 characters); longer text is
    /// cut there and the draft says so.
    nonisolated public static let maxPastedCharacters = 4_000

    // MARK: - Reading

    /// Reads `text`: with the on-device model when `aiEnabled` and the gate allows a user-invoked
    /// standard-tier call, else (or when the model fails or finds no ingredient) line by line. Returns
    /// nil only when neither reader finds a single ingredient line.
    ///
    /// `isPage` says the text is a web page's, with other lists and sentences around its recipe: the model is
    /// then told so (``RecipeWebImporter/pageInstructions(for:)``) and its
    /// answer is held against it as a page's is (``RecipeWebImporter/pageDraft(_:in:languages:)``), and so
    /// is the line-by-line reading (``RecipePageRows/recipe(of:)``). `pageTitle` is the page's own title, which says which of
    /// its first lines names the recipe when the model does not (``RecipePageRows/name(of:title:)``).
    public static func read(
        _ text: String, aiEnabled: Bool, gate: FernletAIGate,
        promptLanguage: AIPromptLanguage = .english, languages: InputLanguages = .current, isPage: Bool = false, pageTitle: String? = nil
    ) async -> PastedRecipeDraft? {
        let (bounded, wasShortened) = boundedText(text)
        guard !bounded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if Task.isCancelled { return nil }
        var miss = PastedRecipeDraft.HelperMiss.off
        if aiEnabled {
            switch await readWithModel(bounded, gate: gate, promptLanguage: promptLanguage, languages: languages, isPage: isPage) {
            case .read(var draft):
                draft.name = RecipePostName.shortened(draft.name, lines: draft.ingredients.map(\.original))
                draft.wasShortened = wasShortened
                return draft
            case .missed(let why):
                miss = why
            }
        }
        let read = readLineByLine(bounded, languages: languages)
        let rows = isPage ? RecipePageRows(bounded, languages: languages) : nil
        guard var draft = rows.map({ rows in read.flatMap { rows.recipe(of: $0) } }) ?? read else { return nil }
        if let rows { draft.name = rows.name(of: draft, title: pageTitle) }
        draft.name = RecipePostName.shortened(draft.name, lines: draft.ingredients.map(\.original))
        draft.wasShortened = wasShortened
        draft.helperMiss = miss
        return draft
    }

    /// What asking the model for a reading came to.
    enum ModelReading: Equatable {
        /// The model's reading.
        case read(PastedRecipeDraft)
        /// No reading, and why.
        case missed(PastedRecipeDraft.HelperMiss)
    }

    /// Why the gate sent a reading to the line-by-line reader.
    nonisolated static func miss(for reason: AIDeterministicReason, availability: OnDeviceModelAvailability) -> PastedRecipeDraft.HelperMiss {
        switch reason {
        case .aiOff: .off
        case .resting, .sleepy: .resting
        case .deviceIncapable: .notAvailable(availability)
        default: .couldNotRead
        }
    }

    /// `draft`, the model's reading of `text`, held against it: as a web page's when `isPage`, else as a
    /// pasted text's. Nil when no ingredient of it is left.
    nonisolated static func checked(
        _ draft: PastedRecipeDraft, in text: String, languages: InputLanguages, isPage: Bool
    ) -> PastedRecipeDraft? {
        if isPage { return RecipeWebImporter.pageDraft(draft, in: text, languages: languages) }
        return grounded(draft, in: text, languages: languages).map { keepingReadSteps($0, from: text, languages: languages) }
    }

    /// `draft`, the model's reading of `text`, with its steps kept only when they were read from the
    /// text. For a caption that lists only ingredients the model writes a whole method all the same,
    /// with times and heats nobody stated (checked on the on-device model, 2026-12-02); such steps are
    /// replaced by the ones the line-by-line reader finds in the same text, which may be none. A
    /// caption left with no steps is what sends a post's reading on to the video's spoken words. Steps that
    /// were read keep the text's own words and figures, and a note the model left out is kept (2026-12-03).
    nonisolated static func keepingReadSteps(_ draft: PastedRecipeDraft, from text: String, languages: InputLanguages) -> PastedRecipeDraft {
        let read = readLineByLine(text, languages: languages)
        var kept = draft
        kept.notes = RecipeStepWords.notes(draft.notes, from: read?.notes ?? "")
        guard !draft.steps.isEmpty else { return kept }
        let isRead = SpokenStepText.areRead(draft.steps, from: text)
        kept.steps = isRead ? RecipeStepWords.restored(draft.steps, from: read?.steps ?? []) : read?.steps ?? []
        return kept
    }

    /// `text` cut to ``maxPastedCharacters``, and whether it was cut.
    nonisolated static func boundedText(_ text: String) -> (String, Bool) {
        guard text.count > maxPastedCharacters else { return (text, false) }
        return (String(text.prefix(maxPastedCharacters)), true)
    }

    /// The model's reading, or why there is none: the gate falls back, the model throws, or it finds
    /// no ingredient. Every dispatched call is recorded in `AIAuditLog` with the character count only.
    static func readWithModel(
        _ text: String, gate: FernletAIGate, promptLanguage: AIPromptLanguage, languages: InputLanguages, isPage: Bool = false
    ) async -> ModelReading {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            let destination: AIDestination
            switch gate.resolveRoute(tier: .standard, userInvoked: true) {
            case .destination(let chosen): destination = chosen
            case .deterministicFallback(let reason): return .missed(miss(for: reason, availability: gate.onDeviceAvailability))
            }
            let payload = RecipeTextParsePayload(pastedTextCharCount: text.count, promptLanguage: promptLanguage)
            let session = LanguageModelSession(
                instructions: isPage ? RecipeWebImporter.pageInstructions(for: promptLanguage) : instructions(for: promptLanguage))
            do {
                let response = try await AIModelDeadline.run(AIModelDeadline.pageReading) {
                    try await session.respond(to: "Recipe text:\n\(text)", generating: PastedRecipeResponse.self)
                }
                let draft = response.content.draft(languages: languages)
                    .flatMap { checked($0, in: text, languages: languages, isPage: isPage) }
                await AIAuditLog.shared.record(
                    payloadKind: payload.payloadKind, destination: destination,
                    modelIdentifier: AIAuditEntry.onDeviceFoundationModel,
                    includedFields: payload.includedFieldNames,
                    outcome: draft == nil ? .fellBack : .succeeded
                )
                return draft.map(ModelReading.read) ?? .missed(.couldNotRead)
            } catch {
                await AIAuditLog.shared.record(
                    payloadKind: payload.payloadKind, destination: destination,
                    modelIdentifier: AIAuditEntry.onDeviceFoundationModel,
                    includedFields: payload.includedFieldNames,
                    outcome: AIAuditOutcome.fromModelError(error)
                )
                return .missed(.couldNotRead)
            }
        }
        #endif
        return .missed(.notAvailable(.deviceNotEligible))
    }

    /// The model's instructions: read, never estimate. Food names stay English (code searches the
    /// English catalog); the name and steps stay in the language they were pasted in.
    ///
    /// `opening` says where the text comes from; a web page has its own (``RecipeWebImporter/pageInstructions(for:)``).
    nonisolated static func instructions(
        for promptLanguage: AIPromptLanguage, opening: String = "You read one cooking recipe that a person pasted as plain text."
    ) -> String {
        AIPromptLanguage.joined(
            """
            \(opening)
            Give the recipe's name, how many servings it makes (1 when the text does not say), every \
            ingredient, and the cooking steps in order.
            For each ingredient give the line exactly as written, its amount as written (such as 2, \
            1 1/2 or 3/4; empty when there is none), its unit (such as cup, tbsp, g or clove; empty when \
            there is none), and the plain grocery-store name of the food without preparation words \
            (for "2 cloves garlic, minced" the food is garlic).
            Do not output nutrition, calories or any number the text does not state. Do not invent \
            ingredients or steps.
            """,
            promptLanguage.inputInstruction(
                keepingEnglish: "each food name", writingInLanguage: "the recipe name and the steps as the text writes them"
            )
        )
    }
}

extension PastedRecipeReader {
    /// One ingredient as the model answered it, in plain strings.
    struct ModelIngredient: Equatable {
        var text: String
        var amount: String
        var unit: String
        var food: String
    }

    /// Trims and caps the model's answer into a draft; nil when it holds no ingredient with a food.
    /// Each amount is read by the importer's own line parser, never trusted as a number.
    nonisolated static func modelDraft(
        name: String, servings: Int, ingredients: [ModelIngredient], steps: [String], languages: InputLanguages
    ) -> PastedRecipeDraft? {
        let lines = ingredients.prefix(RecipeWebImporter.maxImportedIngredients).compactMap { modelLine($0, languages: languages) }
        guard !lines.isEmpty else { return nil }
        let cappedSteps = steps
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(RecipeWebImporter.maxImportedSteps)
            .map { String($0.prefix(RecipeWebImporter.maxImportedStepTextCharacters)) }
        return PastedRecipeDraft(
            name: String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(RecipeWebImporter.maxImportedNameCharacters)),
            servings: min(max(servings, 1), RecipeWebImporter.maxImportedServings),
            ingredients: lines, steps: Array(cappedSteps), reader: .model)
    }

    /// One model ingredient as a line; nil without a food. The amount, unit and food are read from the
    /// line the model quotes when that line states an amount, else from its own words; its food is kept
    /// beside the line's as a second wording (``PastedIngredientLine/suggestedFood``).
    nonisolated static func modelLine(_ ingredient: ModelIngredient, languages: InputLanguages) -> PastedIngredientLine? {
        let cap = RecipeWebImporter.maxImportedIngredientLineCharacters
        let original = String(ingredient.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(cap))
        let foodName = String(ingredient.food.trimmingCharacters(in: .whitespacesAndNewlines).prefix(cap))
        // A lone mark ("~" before an amount) names no food.
        guard !foodName.isEmpty, foodName.contains(where: \.isLetter) || original.contains(where: \.isLetter) else { return nil }
        let composed = [ingredient.amount, ingredient.unit, foodName].map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        let quoted = RecipeWebImporter.parseIngredientLine(original, languages: languages).flatMap { $0.isByEye ? nil : $0 }
        let parsed = quoted ?? RecipeWebImporter.parseIngredientLine(composed, languages: languages)
        var line = PastedIngredientLine(
            original: original.isEmpty ? composed : original,
            quantity: parsed?.quantity, unit: parsed?.unit, food: parsed?.name ?? foodName)
        if !line.food.contains(where: \.isLetter) { line.food = line.original }
        if foodName.contains(where: \.isLetter), quoteKey(foodName) != quoteKey(line.food) { line.suggestedFood = foodName }
        return line
    }
}

#if canImport(FoundationModels)
/// The `@Generable` schema for recipe text, pasted or a web page's: words only — the model supplies no nutrition.
@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
@Generable
struct PastedRecipeResponse {
    var name: String
    var servings: Int
    var ingredients: [PastedRecipeIngredientResponse]
    var steps: [String]

    func draft(languages: InputLanguages) -> PastedRecipeDraft? {
        PastedRecipeReader.modelDraft(
            name: name, servings: servings,
            ingredients: ingredients.map { .init(text: $0.text, amount: $0.amount, unit: $0.unit, food: $0.food) },
            steps: steps, languages: languages)
    }
}

/// One ingredient as the model read it.
@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
@Generable
struct PastedRecipeIngredientResponse {
    var text: String
    var amount: String
    var unit: String
    var food: String
}
#endif
