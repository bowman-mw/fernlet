// PastedRecipeReader.swift
// AIProviders
//
// AI recipe paste-and-parse (roadmap G1, Phase P4a; owner-approved design 2026-11-13). A person pastes
// recipe text; the on-device model reads it into a name, servings, ingredient lines (amount, unit,
// food) and steps — never a nutrition number. Each ingredient then binds in CODE through the same
// line parser and `FoodCatalog` machine-generated search the web importer uses, so a pasted recipe's
// nutrition is always catalog values. The person reviews every row in the manual recipe editor before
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
    public static func read(
        _ text: String, aiEnabled: Bool, gate: FernletAIGate,
        promptLanguage: AIPromptLanguage = .english, languages: InputLanguages = .current
    ) async -> PastedRecipeDraft? {
        let (bounded, wasShortened) = boundedText(text)
        guard !bounded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if Task.isCancelled { return nil }
        var miss = PastedRecipeDraft.HelperMiss.off
        if aiEnabled {
            switch await readWithModel(bounded, gate: gate, promptLanguage: promptLanguage, languages: languages) {
            case .read(var draft):
                draft.wasShortened = wasShortened
                return draft
            case .missed(let why):
                miss = why
            }
        }
        guard var draft = readLineByLine(bounded, languages: languages) else { return nil }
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

    /// `draft`, the model's reading of `text`, with its steps kept only when they were read from the
    /// text. For a caption that lists only ingredients the model writes a whole method all the same,
    /// with times and heats nobody stated (checked on the on-device model, 2026-12-02); such steps are
    /// replaced by the ones the line-by-line reader finds in the same text, which may be none. A
    /// caption left with no steps is what sends a post's reading on to the video's spoken words.
    nonisolated static func keepingReadSteps(_ draft: PastedRecipeDraft, from text: String, languages: InputLanguages) -> PastedRecipeDraft {
        guard !draft.steps.isEmpty, !SpokenStepText.areRead(draft.steps, from: text) else { return draft }
        var kept = draft
        kept.steps = readLineByLine(text, languages: languages)?.steps ?? []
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
        _ text: String, gate: FernletAIGate, promptLanguage: AIPromptLanguage, languages: InputLanguages
    ) async -> ModelReading {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            let destination: AIDestination
            switch gate.resolveRoute(tier: .standard, userInvoked: true) {
            case .destination(let chosen): destination = chosen
            case .deterministicFallback(let reason): return .missed(miss(for: reason, availability: gate.onDeviceAvailability))
            }
            let payload = RecipeTextParsePayload(pastedTextCharCount: text.count, promptLanguage: promptLanguage)
            let session = LanguageModelSession(instructions: instructions(for: promptLanguage))
            do {
                let response = try await AIModelDeadline.run(AIModelDeadline.pageReading) {
                    try await session.respond(to: "Recipe text:\n\(text)", generating: PastedRecipeResponse.self)
                }
                let draft = response.content.draft(languages: languages).map { keepingReadSteps($0, from: text, languages: languages) }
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
    nonisolated static func instructions(for promptLanguage: AIPromptLanguage) -> String {
        AIPromptLanguage.joined(
            """
            You read one cooking recipe that a person pasted as plain text.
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

    // MARK: - Line-by-line reader

    /// Section headings, FROZEN matching inputs compared folded and without a trailing colon. Not display
    /// copy — they are the words recipe text arrives with.
    nonisolated static let ingredientHeadings: Set<String> = ["ingredients", "ingredientes", "ingredienti", "zutaten"]
    nonisolated static let stepHeadings: Set<String> = [
        "instructions", "directions", "method", "steps", "preparation",
        "instrucciones", "preparacion", "elaboracion", "pasos", "modo de preparacion",
        "procedimento", "preparazione", "zubereitung", "modo de preparo"
    ]
    /// Words a servings line opens with ("Serves 4", "Makes 12", "Raciones: 4"). FROZEN matching inputs.
    nonisolated static let servingWords: [String] = [
        "serves", "servings", "serving", "makes", "yield", "yields",
        "raciones", "porciones", "rinde", "para"
    ]

    /// Most description lines kept as notes, and their characters.
    nonisolated static let maxNoteLines = 6
    nonisolated static let maxNoteCharacters = 1_000

    /// Most lines read (R2): the text is already capped at ``maxPastedCharacters``.
    nonisolated static let maxLinesRead = 400

    /// Reads `text` without the model: the first plain line is the name; a servings line sets the
    /// servings; a line that opens with an amount, or any line under an ingredients heading, is an
    /// ingredient; every other line after the first ingredient (or under a steps heading) is a step,
    /// and prose before it is the notes. A part's name in decoration marks ("~sauce~") is a heading:
    /// never an ingredient or a step. Nil when no ingredient line is found.
    nonisolated public static func readLineByLine(_ text: String, languages: InputLanguages = .current) -> PastedRecipeDraft? {
        /// Which part of the pasted recipe the reader is in: before any heading, under ingredients, or under steps.
        enum Section { case none, ingredients, steps }
        var section = Section.none
        var name = ""
        var servings = 1
        var ingredients: [PastedIngredientLine] = []
        var steps: [String] = []
        var notes: [String] = []
        let lines = text.split(whereSeparator: \.isNewline).prefix(maxLinesRead)
        for raw in lines {
            let decorated = RecipePartsReader.decoratedHeading(String(raw))
            let line = amountFirst(strippedBullet(decorated ?? String(raw)), languages: languages, isIngredient: section == .ingredients)
            guard !line.isEmpty else { continue }
            let folded = LanguagePack.folded(line.lowercased()).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
            if ingredientHeadings.contains(folded) { section = .ingredients; continue }
            if stepHeadings.contains(folded) { section = .steps; continue }
            if let count = servingsCount(in: folded) { servings = count; continue }
            if decorated != nil {
                // "~caramelized onions~": the recipe's name when it comes first, else a part's name.
                if name.isEmpty && section == .none { name = String(line.prefix(RecipeWebImporter.maxImportedNameCharacters)) }
                continue
            }
            if let stepText = numberedStep(line) {
                steps.append(stepText)
                section = .steps
                continue
            }
            if section != .steps, let parsed = RecipeWebImporter.parseIngredientLine(line, languages: languages) {
                ingredients.append(PastedIngredientLine(
                    original: line, quantity: parsed.quantity, unit: parsed.unit, food: parsed.name))
                if section == .none { section = .ingredients }
                continue
            }
            // A bare mark ("~" alone above its amount) names no food.
            if section == .ingredients, !line.contains(where: \.isLetter) { continue }
            if section == .ingredients, readsAsMethod(line) {
                // "Drizzle the oil over the rice" under the ingredients is method, not food.
                steps.append(String(line.prefix(RecipeWebImporter.maxImportedStepTextCharacters)))
                continue
            }
            if section == .ingredients, ingredients.count < RecipeWebImporter.maxImportedIngredients,
               let unparsed = unparsedIngredient(line) {
                ingredients.append(unparsed)
                continue
            }
            if name.isEmpty && section == .none {
                name = String(line.prefix(RecipeWebImporter.maxImportedNameCharacters))
                continue
            }
            if line.hasSuffix(":") { continue }
            if section == .none {
                // Before any ingredient or heading: the recipe's description, not a step.
                if notes.count < maxNoteLines { notes.append(line) }
                continue
            }
            steps.append(String(line.prefix(RecipeWebImporter.maxImportedStepTextCharacters)))
        }
        guard !ingredients.isEmpty else { return nil }
        return PastedRecipeDraft(
            name: name, servings: servings,
            ingredients: Array(ingredients.prefix(RecipeWebImporter.maxImportedIngredients)),
            steps: Array(steps.prefix(RecipeWebImporter.maxImportedSteps)),
            reader: .lineByLine,
            notes: String(notes.joined(separator: "\n").prefix(maxNoteCharacters))
        )
    }

    /// Words that make a cooking verb before them an instruction ("drizzle THE oil", "season WITH salt").
    /// FROZEN matching inputs, English and Spanish.
    nonisolated static let methodWords: Set<String> = [
        "the", "with", "over", "on", "onto", "in", "into", "it", "them", "all", "your", "until", "con", "el", "la", "los", "las", "sobre"
    ]

    /// Whether an amount-less line opens with a cooking verb and goes on as an instruction ("Drizzle the
    /// oil over the rice", "Season with salt"). "Roast beef" and "drizzle of oil" are foods.
    nonisolated static func readsAsMethod(_ line: String) -> Bool {
        let words = LanguagePack.folded(line).split(separator: " ")
        guard words.count >= 3, let first = words.first, methodWords.contains(String(words[1])) else { return false }
        return RecipeLineKind.cookingVerbs.contains(String(first))
    }

    /// A line under an ingredients heading that the ingredient parser did not read, as a line to pick a
    /// food for, or nil when it is not an ingredient (a heading, a sentence, a step).
    ///
    /// - It opens with an amount the parser cannot read past ("2 pinches salt"): kept whole.
    /// - It states no amount and reads as an ingredient (``looksLikeIngredient(_:)``): its food is what
    ///   ``unamountedFood(_:)`` finds ("salt, pepper (I never measure)" is "salt").
    nonisolated static func unparsedIngredient(_ line: String) -> PastedIngredientLine? {
        if RecipeWebImporter.startsWithAmount(line) {
            let original = String(line.prefix(RecipeWebImporter.maxImportedIngredientLineCharacters))
            return PastedIngredientLine(original: original, quantity: nil, unit: nil, food: original)
        }
        guard !line.hasSuffix(":"), line.count <= RecipeWebImporter.maxImportedIngredientLineCharacters,
              looksLikeIngredient(line) else { return nil }
        return PastedIngredientLine(original: line, quantity: nil, unit: nil, food: unamountedFood(line))
    }

    /// A line that states its amount last, rewritten amount first: in parentheses ("Flour (250g)" reads
    /// "250g Flour" and "Eggs (2 medium)" reads "2 medium Eggs", the way video captions often list
    /// ingredients), or, for a line known to be an ingredient, a weight or volume with its unit
    /// ("Spaghetti 320 g", the way Italian recipe sites do). Any other line comes back unchanged: one that already opens with an amount, one
    /// whose parenthetical does not open with a digit ("Nutmeg (a dusting)"), a food longer than six
    /// words (a sentence), or a rewrite the ingredient parser still cannot read.
    nonisolated static func amountFirst(_ line: String, languages: InputLanguages, isIngredient: Bool = false) -> String {
        guard !RecipeWebImporter.startsWithAmount(line),
              let tail = line.range(of: #"\s*\((\d[^()]*)\)\s*$"#, options: .regularExpression)
                ?? (isIngredient ? trailingMeasure(in: line) : nil)
        else { return line }
        let food = line[line.startIndex..<tail.lowerBound].trimmingCharacters(in: .whitespaces)
        let amount = line[tail].trimmingCharacters(in: CharacterSet(charactersIn: "()").union(.whitespaces))
        let reordered = amount + " " + food
        guard !food.isEmpty, food.split(separator: " ").count <= 6,
              RecipeWebImporter.parseIngredientLine(reordered, languages: languages) != nil else { return line }
        return reordered
    }

    /// What opens a nutrition line ("Protein 40g"), which states no ingredient. FROZEN matching inputs.
    nonisolated static let nutritionWords: Set<String> = [
        "protein", "proteins", "carb", "carbs", "carbohydrate", "carbohydrates", "fat", "fats", "fiber", "fibre", "calories", "kcal",
        "energy", "sodium", "saturated", "net", "proteinas", "proteina", "carbohidratos", "hidratos", "grasa", "grasas", "fibra"
    ]

    /// Where a weight or volume ends a line of the form "Spaghetti 320 g"; nil when the line opens as a
    /// servings line ("Makes 500ml") or with a cooking verb ("Add the milk, 200 ml").
    nonisolated private static func trailingMeasure(in line: String) -> Range<String.Index>? {
        guard let first = LanguagePack.folded(line).split(whereSeparator: { !$0.isLetter }).first.map(String.init),
              !servingWords.contains(first), !nutritionWords.contains(first),
              !RecipeLineKind.cookingVerbs.contains(first) else { return nil }
        return line.range(of: #"(?i)\s+\d+(?:[.,]\d+)?\s*(?:g|kg|ml|cl|dl|l|oz|lb)\s*$"#, options: .regularExpression)
    }

    /// `line` trimmed, without a leading bullet ("-", "•", "*", "▢", "□", "·").
    nonisolated static func strippedBullet(_ line: String) -> String {
        var s = line.trimmingCharacters(in: .whitespaces)
        // R2: a bullet is a mark or two; stop after a few.
        for _ in 0..<4 {
            guard let first = s.first, "-•*▢□·–".contains(first) else { break }
            s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        return s
    }

    /// The servings a line states ("serves 4", "makes 12 cookies", "servings: 6", "para 4 personas"),
    /// clamped into the importer's range, or nil when the line is not a servings line.
    nonisolated static func servingsCount(in foldedLine: String) -> Int? {
        guard let word = servingWords.first(where: { foldedLine == $0 || foldedLine.hasPrefix($0 + " ") || foldedLine.hasPrefix($0 + ":") }),
              foldedLine.count <= 40 else { return nil }
        let rest = foldedLine.dropFirst(word.count)
        guard let digits = rest.split(whereSeparator: { !$0.isNumber }).first, let count = Int(digits) else { return nil }
        return min(max(count, 1), RecipeWebImporter.maxImportedServings)
    }

    /// A numbered step's text ("1. Heat the oven", "2) Stir") or nil. A number then a period or a
    /// parenthesis then a space marks a step, never an amount ("1 cup").
    nonisolated static func numberedStep(_ line: String) -> String? {
        guard let range = line.range(of: #"^\d{1,3}[.)]\s+"#, options: .regularExpression) else { return nil }
        let text = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !RecipeWebImporter.startsWithAmount(text) else { return nil }
        return String(text.prefix(RecipeWebImporter.maxImportedStepTextCharacters))
    }

    /// Most words in an amount-less ingredient line, a title or a part heading.
    nonisolated static let maxPhraseWords = 8

    /// Whether an amount-less line under an ingredients heading reads as one ("salt to taste") rather
    /// than a sentence: at most eight words and no sentence end. An aside in brackets is not counted,
    /// however long: "salt, pepper (I never measure, go slowly because the cheese is salty)" is still
    /// an ingredient, and the bracket stays on its line for the person to read.
    nonisolated static func looksLikeIngredient(_ line: String) -> Bool {
        let withoutAside = line.replacingOccurrences(of: #"\s*\([^()]*\)"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        let plain = withoutAside.isEmpty ? line : withoutAside
        return wordCount(plain) <= maxPhraseWords && !plain.hasSuffix(".")
    }

    /// How many words `text` holds. A run of emoji or marks with no letter or digit in it is not a
    /// word: "Mac 'n Cheese 🎄❄️" is three.
    nonisolated static func wordCount(_ text: String) -> Int {
        text.split(separator: " ").reduce(0) { count, word in
            word.contains(where: { $0.isLetter || $0.isNumber }) ? count + 1 : count
        }
    }

    /// What ends an amount-less line without being its food. FROZEN matching inputs, lower case.
    nonisolated static let unamountedTails: [String] = [
        " to taste", " to serve", " to garnish", " for garnish", " for serving", " for frying", " for drizzling", " for topping",
        " as needed", " al gusto", " para servir", " para decorar", " para adornar"
    ]
    /// What opens an amount-less line without being its food. FROZEN matching inputs, lower case.
    nonisolated static let unamountedLeads: [String] = ["some ", "a little ", "a bit of ", "un poco de "]

    /// The food an amount-less line names: no parenthetical, nothing after a comma, no "to taste",
    /// "to serve" or "for frying".
    nonisolated static func unamountedFood(_ line: String) -> String {
        var s = line.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression)
        if let comma = s.range(of: ",") { s = String(s[s.startIndex..<comma.lowerBound]) }
        for tail in unamountedTails where s.lowercased().hasSuffix(tail) {
            s = String(s.dropLast(tail.count))
        }
        s = s.trimmingCharacters(in: .whitespaces)
        if let lead = unamountedLeads.first(where: { s.lowercased().hasPrefix($0) }), s.count > lead.count + 2 {
            s = String(s.dropFirst(lead.count))
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Binding

    /// Binds every line in `draft` to an editor row (one catalog search per line; the draft is capped at
    /// `RecipeWebImporter.maxImportedIngredients` lines).
    nonisolated public static func rows(for draft: PastedRecipeDraft, catalog: FoodCatalog) -> [PastedIngredientRow] {
        draft.ingredients.prefix(RecipeWebImporter.maxImportedIngredients).map { quotingWritten($0, bind($0, catalog: catalog)) }
    }

    /// `row` quoting the line as written when it was translated first, and one to check when the
    /// translation failed a check.
    nonisolated static func quotingWritten(_ line: PastedIngredientLine, _ row: PastedIngredientRow) -> PastedIngredientRow {
        guard line.written != nil || line.isDoubted else { return row }
        let match = line.isDoubted && row.match == .confident ? .check : row.match
        return PastedIngredientRow(
            input: row.input, match: match, original: line.shown, isEstimatedAmount: row.isEstimatedAmount,
            isTranslated: line.written != nil)
    }

    /// One line's editor row.
    ///
    /// The amount is read by the importer's own line parser (``RecipeWebImporter/parseIngredientLine(_:languages:)``)
    /// so a count word, a bare count and a stated unit mean what they mean on a web import. The food
    /// binds the catalog's first `.machineGenerated` row in the recipe editor's ingredient-identity order
    /// — the row the editor's own search would show first for those words (so a bare "flour" binds
    /// all-purpose wheat flour, `FoodPlainness.recipeDefaults`). Confident only when the
    /// amount converts on that row's own data AND the row clears the meal-review rule
    /// (`FoodItemSearch.confidentBindScore`, and its name states the food as words); a typical size or
    /// an amount the row cannot weigh is a row to check, and a line with no amount is left unbound.
    /// A line nothing matched keeps the amount and unit it states (``unboundInput(named:amount:)``).
    nonisolated static func bind(_ line: PastedIngredientLine, catalog: FoodCatalog) -> PastedIngredientRow {
        let food = String(line.food.trimmingCharacters(in: .whitespacesAndNewlines).prefix(RecipeWebImporter.maxImportedIngredientLineCharacters))
        let stated = parsedLine(line)
        let unbound = PastedIngredientRow(
            input: unboundInput(named: food.isEmpty ? line.original : food, amount: stated),
            match: .noMatch, original: line.original)
        guard let parsed = stated, parsed.name.count >= FoodItemSearch.minimumQueryLength else { return unbound }
        let choice = RecipeFoodWording.openChoice(parsed.name)
        let named = choice ?? parsed.name
        guard let match = catalog.results(
            for: RecipeFoodWording.plainQuery(for: named) ?? named, limit: 1, context: .machineGenerated, ranking: .ingredientIdentity).first
        else { return unbound }
        if case .byEye(let measure) = parsed.unitReading {
            return byEyeRow(measure, count: parsed.quantity, match: match, unbound: unbound)
        }
        let mustCheck = choice != nil || RecipeAmountRange.lowEnd(of: RecipeWebImporter.foldingVulgarFractions(line.original)) != nil

        let grams = match.exactMacros
        func row(quantity: Double, unit: String, portion: RecipePortionOption?, _ result: PastedIngredientMatch) -> PastedIngredientRow {
            PastedIngredientRow(
                input: ManualRecipeIngredientInput(
                    name: match.name, selectedFoodItemId: match.id, quantity: quantity, unit: unit,
                    protein: grams.protein, carbs: grams.carbs, fat: grams.fat, portion: portion),
                match: result, original: line.original)
        }

        if parsed.unitReading == .bottle {
            // A bottle is weighed by the bottle the row states and entered in grams, to check; a row
            // that states none keeps the count, and the editor asks what one weighs.
            if let grams = RecipeWebImporter.bottleGrams(of: parsed, on: match) {
                return row(quantity: grams, unit: RecipeUnit.gram.rawValue, portion: nil, .check)
            }
            return row(quantity: parsed.quantity, unit: RecipeUnit.each.rawValue, portion: nil, .check)
        }
        let units = triedUnits(for: parsed, on: match, original: line.original)
        for unit in units where RecipeIngredient(foodItemId: match.id, quantity: parsed.quantity, unit: unit)
            .servingConversion(using: match) != nil {
            return row(quantity: parsed.quantity, unit: unit, portion: nil,
                       !mustCheck && isConfident(match, query: named, catalog: catalog) ? .confident : .check)
        }
        for unit in units {
            guard let recipeUnit = RecipeUnit.normalized(unit),
                  let assumed = RecipeAssumedAmount.reading(
                    quantity: parsed.quantity, unit: recipeUnit, line: line.original, food: match) else { continue }
            switch assumed {
            case .portion(let option, let quantity): return row(quantity: quantity, unit: unit, portion: option, .check)
            case .grams(let grams): return row(quantity: grams, unit: RecipeUnit.gram.rawValue, portion: nil, .check)
            case .unit(let one, let quantity): return row(quantity: quantity, unit: one.rawValue, portion: nil, .check)
            case .servings(let count): return row(quantity: count, unit: RecipeUnit.serving.rawValue, portion: nil, .check)
            }
        }
        for unit in units {
            guard let recipeUnit = RecipeUnit.normalized(unit),
                  let total = TypicalPortionTable.grams(quantity: parsed.quantity, unit: recipeUnit, for: match),
                  parsed.quantity > 0 else { continue }
            let perOne = total / parsed.quantity
            let option = RecipePortionPicker.choices(for: match).options.first {
                $0.source == .typicalSize && abs(($0.gramsPerOne ?? -1) - perOne) <= 0.05
            }
            if let option {
                return row(quantity: parsed.quantity, unit: unit, portion: option, .check)
            }
            return row(quantity: total, unit: RecipeUnit.gram.rawValue, portion: nil, .check)
        }
        // The food bound but cannot weigh this amount: the editor asks what one weighs (Rung E).
        return row(quantity: parsed.quantity, unit: parsed.unit, portion: nil, .check)
    }

    /// The units a line is tried in on `match`. "2 american cheese slices" counts slices before anything
    /// else one of the food may be.
    private nonisolated static func triedUnits(for parsed: ParsedIngredientLine, on match: FoodItem, original: String) -> [String] {
        let slices = parsed.unitReading == .bareCount && RecipeAssumedAmount.countsSlices(original)
        return (slices ? [RecipeUnit.slice.rawValue] : []) + parsed.candidateUnits(on: match)
    }

    /// The editor row for a line nothing matched: unbound, its food typed into the search, and the
    /// amount and unit the line states when it states them ("1 cup dragonfruit sauce" stays 1 cup), so
    /// "Make a recipe for it" opens with that amount as the new recipe's Makes and a food picked later
    /// keeps it. A line with no amount, or one out of range, keeps the editor's own default (1 serving).
    nonisolated static func unboundInput(named name: String, amount: ParsedIngredientLine?) -> ManualRecipeIngredientInput {
        if let amount, case .byEye = amount.unitReading { return ManualRecipeIngredientInput(name: amount.name) }
        guard let amount, amount.quantity.isFinite, amount.quantity > 0,
              amount.quantity <= SharedRecipeLimits.maxQuantity else {
            return ManualRecipeIngredientInput(name: name)
        }
        return ManualRecipeIngredientInput(name: name, quantity: amount.quantity, unit: amount.unit)
    }

    /// `line` as the importer's parser reads it: the model's amount, unit and food recomposed, else the
    /// original line. Nil when neither states an amount.
    nonisolated static func parsedLine(_ line: PastedIngredientLine) -> ParsedIngredientLine? {
        // A bare count ("2 american cheese slices", "2 eggs") travels as "serving": read back from its
        // parts it would be servings of 100 g, so the line itself says what it is (2026-12-02).
        if line.unit == RecipeUnit.serving.rawValue, let own = RecipeWebImporter.parseIngredientLine(line.original),
           own.unitReading == .bareCount, own.quantity == line.quantity {
            return own
        }
        if let quantity = line.quantity, quantity.isFinite, quantity > 0 {
            let amount = quantity == quantity.rounded() ? String(Int(quantity)) : String(quantity)
            let composed = [amount, line.unit ?? "", line.food].filter { !$0.isEmpty }.joined(separator: " ")
            if let parsed = RecipeWebImporter.parseIngredientLine(composed) { return parsed }
        }
        if let parsed = RecipeWebImporter.parseIngredientLine(line.original) { return parsed }
        return SubjectiveMeasure.reading(of: line.original)
            .flatMap { RecipeWebImporter.byEyeLine($0, languages: .current) }
    }

    /// The row of a measure by eye ("a drizzle of oil"): the food bound, its amount the agreed estimate
    /// and marked as one, always a row to check. A spoon the food cannot weigh keeps the estimate in
    /// spoons; a measure with no estimate for this food ("a bunch of cilantro" on a row with no bunch)
    /// leaves the line unbound, with no amount, as "salt to taste" is.
    nonisolated static func byEyeRow(
        _ measure: SubjectiveMeasure, count: Double, match: FoodItem, unbound: PastedIngredientRow
    ) -> PastedIngredientRow {
        func row(quantity: Double, unit: RecipeUnit, portion: RecipePortionOption?) -> PastedIngredientRow {
            let grams = match.exactMacros
            return PastedIngredientRow(
                input: ManualRecipeIngredientInput(
                    name: match.name, selectedFoodItemId: match.id, quantity: quantity, unit: unit.rawValue,
                    protein: grams.protein, carbs: grams.carbs, fat: grams.fat, portion: portion),
                match: .check, original: unbound.original, isEstimatedAmount: true)
        }
        switch measure.weight {
        case .volume(let each, let unit):
            return spoonRow(quantity: each * count, unit: unit, match: match, row: row)
        case .cupOfGreens:
            guard greensCategories.contains(match.category) else { return unbound }
            return spoonRow(quantity: count, unit: .cup, match: match, row: row)
        case .ownPortion:
            let own = RecipePortionPicker.usdaOptions(for: match).first {
                $0.dimension == .count && FoodItemSearch.normalized($0.label).split(separator: " ").first.map(String.init) == measure.rawValue
            }
            guard let own else { return unbound }
            return row(quantity: count, unit: .each, portion: own)
        }
    }

    /// The categories whose handful is a cup: vegetables and fresh herbs. FROZEN, compared exactly.
    nonisolated static let greensCategories: Set<String> = [
        "Pre-Packaged Fruit & Vegetables", "Spices and Herbs", "Vegetables and Vegetable Products"
    ]

    /// `quantity` `unit` of `match`: on its own data, else as an assumed or typical size, else as it is.
    private nonisolated static func spoonRow(
        quantity: Double, unit: RecipeUnit, match: FoodItem,
        row: (Double, RecipeUnit, RecipePortionOption?) -> PastedIngredientRow
    ) -> PastedIngredientRow {
        if RecipeIngredient(foodItemId: match.id, quantity: quantity, unit: unit.rawValue).servingConversion(using: match) != nil {
            return row(quantity, unit, nil)
        }
        switch RecipeAssumedAmount.reading(quantity: quantity, unit: unit, line: match.name, food: match) {
        case .portion(let option, let amount)?: return row(amount, unit, option)
        case .grams(let grams)?: return row(grams, .gram, nil)
        case .unit?, .servings?, nil: break
        }
        if let grams = TypicalPortionTable.grams(quantity: quantity, unit: unit, for: match) { return row(grams, .gram, nil) }
        return row(quantity, unit, nil)
    }

    /// The meal-review confidence rule on one bind: the row's cold score for `query` reaches
    /// `FoodItemSearch.confidentBindScore` and its name states `query` as words. Pasted recipes add one
    /// more (owner decision 2026-11-15): the name says nothing BUT the query and how it is prepared
    /// (``nameAddsOnlyPreparation(_:query:)``), so "300 g spaghetti" bound to "Spaghetti, spinach,
    /// cooked" is a row to check, not a quiet match. The row a hand-picked recipe default names for a
    /// food that is exactly its word (`FoodPlainness.recipeDefaults`: a bare "milk" is whole cow's
    /// milk) is confident whatever else its USDA name says ("Milk, whole, 3.25% milkfat, with added
    /// vitamin D"): it is the owner's plain food for exactly what was typed (2026-12-02), not a
    /// variety the line never named. The amount must still convert on the row's own data.
    nonisolated static func isConfident(_ item: FoodItem, query typed: String, catalog: FoodCatalog) -> Bool {
        // A line in the app's language is judged by the catalog's words for it, as it was bound.
        let query = FoodQueryTranslation.english(for: typed)
        if FoodPlainness.recipeDefaultID(for: FoodItemSearch.searchTokens(in: query)) == item.id { return true }
        guard FoodItemSearch.nameStatesQueryAsWords(item.name, query: query),
              nameAddsOnlyPreparation(item.name, query: query),
              let score = catalog.scoredResults(for: query, limit: 25).first(where: { $0.item.id == item.id })?.score
        else { return false }
        return score >= FoodItemSearch.confidentBindScore
    }

    /// Words a catalog name may add to the pasted food and still name the same food: how it is cooked,
    /// cut, kept or salted, a plain/regular marker, and the USDA class a name opens with ("Cheese,
    /// parmesan"). Anything else — a variety (spinach, whole-wheat), an add-in, a brand — is a
    /// different food the person should look at.
    nonisolated static let preparationWords: Set<String> = [
        "cooked", "uncooked", "raw", "dry", "dried", "boiled", "drained", "steamed", "baked", "roasted",
        "grilled", "fried", "broiled", "braised", "stewed", "poached", "sauteed", "toasted", "fresh",
        "frozen", "canned", "chopped", "minced", "sliced", "diced", "grated", "shredded", "ground",
        "crushed", "peeled", "whole", "plain", "regular", "original", "natural", "salted", "unsalted",
        "sweetened", "unsweetened", "enriched", "unenriched", "prepared", "unprepared", "boneless",
        "skinless", "skin", "meat", "only", "mature", "ripe", "with", "without", "added", "salt", "no",
        "and", "or", "of", "all", "purpose",
        "cheese", "chicken", "beef", "pork", "turkey", "lamb", "veal", "duck", "fish", "egg", "eggs",
        "spices", "nuts", "seeds", "beverages", "cereals", "peppers", "onions", "mushrooms", "squash",
        "lettuce", "cabbage"
    ]

    /// Longest catalog name read, in characters (R2: the word walk is bounded by it).
    nonisolated static let maxNameCharacters = 200

    /// True when every word of `name` is a word of `query` (any plural or singular form) or a
    /// ``preparationWords`` word.
    nonisolated static func nameAddsOnlyPreparation(_ name: String, query: String) -> Bool {
        func words(_ text: String) -> [String] {
            String(text.lowercased().prefix(maxNameCharacters))
                .split { !$0.isLetter }
                .map(String.init)
        }
        var queryForms: Set<String> = []
        for word in words(query) {
            queryForms.formUnion(FoodIngredientIdentity.forms(of: word))
        }
        // Both sides singularized: "tomato" names "Tomatoes, raw", "chicken breasts" names "Chicken breast".
        return words(name).allSatisfy {
            preparationWords.contains($0) || !FoodIngredientIdentity.forms(of: $0).isDisjoint(with: queryForms)
        }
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

    /// One model ingredient as a line; nil without a food.
    nonisolated static func modelLine(_ ingredient: ModelIngredient, languages: InputLanguages) -> PastedIngredientLine? {
        let cap = RecipeWebImporter.maxImportedIngredientLineCharacters
        let original = String(ingredient.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(cap))
        let foodName = String(ingredient.food.trimmingCharacters(in: .whitespacesAndNewlines).prefix(cap))
        guard !foodName.isEmpty else { return nil }
        let composed = [ingredient.amount, ingredient.unit, foodName].map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        let parsed = RecipeWebImporter.parseIngredientLine(composed, languages: languages)
        return PastedIngredientLine(
            original: original.isEmpty ? composed : original,
            quantity: parsed?.quantity, unit: parsed?.unit, food: parsed?.name ?? foodName)
    }
}

#if canImport(FoundationModels)
/// The `@Generable` schema for pasted recipe text: words only — the model supplies no nutrition.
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
