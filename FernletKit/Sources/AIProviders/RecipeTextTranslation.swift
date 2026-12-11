// RecipeTextTranslation.swift
// AIProviders
//
// A recipe's text in another language, put into the English the recipe readers know, with the way back
// to what was written (owner picks 2026-12-02, page CwAHZkSmw9LEzdagTYGxhg). It stands between getting a
// recipe's text (a caption, a page, a picture, pasted text) and reading it, so every reader is served by
// the one place.
//
// - An ingredient line's amount is read from the line AS WRITTEN (``ForeignRecipeLine``); only its food
//   comes from the translator, and from Fernlet's own food words first when they know it.
// - Headings and servings lines become the English ones the readers know.
// - Every other line is translated whole for the readers, and into the app's language for the person. A
//   line whose numbers changed on the way keeps its own words.
// - A line that fails a check (``RecipeTranslationCheck``) is one to check, and every line keeps its
//   original for the review.
//
// With no translator ready the text is read as it is, and the review asks the person to copy the
// translated caption over (the owner's words, 2026-12-02).

import Foundation
import AIContext
import FernletDomainModel

/// One recipe line in its three forms, and what it is.
public nonisolated struct TranslatedRecipeLine: Equatable, Sendable {
    /// As written.
    public var original: String
    /// As the readers are handed it.
    public var english: String
    /// As the person reads it, in the app's language.
    public var display: String
    /// It failed a check, so a row or step made from it is marked Check.
    public var isToCheck: Bool
    /// It is an ingredient line (its amount was read from the original).
    public var isIngredient: Bool
    /// The sentences it was translated by, each a line of its own, for the steps a method's paragraph is cut into; empty
    /// for one sentence.
    public var pieces: [TranslatedRecipeLine] = []

    /// One line made of `pieces`, one behind the other.
    static func joined(_ pieces: [TranslatedRecipeLine]) -> TranslatedRecipeLine {
        TranslatedRecipeLine(
            original: pieces.map(\.original).joined(separator: " "), english: pieces.map(\.english).joined(separator: " "), display: pieces.map(\.display).joined(separator: " "),
            isToCheck: pieces.contains(where: \.isToCheck), isIngredient: false)
    }
}

/// A recipe's text put into English for the readers. See the file header.
public nonisolated struct TranslatedRecipeText: Equatable, Sendable {
    /// What was translated, and into what.
    public let plan: RecipeTranslationPlan
    /// The lines, in order.
    public let lines: [TranslatedRecipeLine]

    /// The text for the readers.
    public var english: String { lines.map(\.english).joined(separator: "\n") }
    /// The text in the app's language, for the rules that look for the dish's name in it.
    public var display: String { lines.map(\.display).joined(separator: "\n") }
    /// The lines as written, for the review's "Original words" row. A heading that also states the
    /// servings is one line.
    public var originalLines: [String] {
        lines.enumerated().compactMap { index, line in
            index > 0 && lines[index - 1].original == line.original ? nil : line.original
        }
    }

    /// The line whose English is `text`, for a row or step the readers made from it. Compared folded and
    /// without bullets or step numbers, which a reader takes off.
    public func line(forEnglish text: String) -> TranslatedRecipeLine? {
        let wanted = Self.key(text)
        guard !wanted.isEmpty else { return nil }
        return lines.first { Self.key($0.english) == wanted }
    }

    /// ``line(forEnglish:)`` for a row, step or note, which may be a part of its line. A title never is: a word
    /// of it stands in lines of its own meaning.
    nonisolated func line(readAs text: String) -> TranslatedRecipeLine? {
        line(forEnglish: text) ?? pieces(saying: text, as: \.english) ?? line(holding: text)
    }

    /// The sentences of one line that say `text`, one behind the other, as a line: a step its method's paragraph was
    /// cut into.
    private func pieces(saying text: String, as side: KeyPath<TranslatedRecipeLine, String>) -> TranslatedRecipeLine? {
        let wanted = Self.key(text)
        guard !wanted.isEmpty else { return nil }
        for line in lines where !line.pieces.isEmpty {
            for start in line.pieces.indices where wanted.hasPrefix(Self.key(line.pieces[start][keyPath: side])) {
                // R2: a line holds at most `maxSentences`.
                for end in start..<line.pieces.count {
                    let said = TranslatedRecipeLine.joined(Array(line.pieces[start...end]))
                    if Self.key(said[keyPath: side]) == wanted { return said }
                }
            }
        }
        return nil
    }

    /// The line a reader made `text` from when it is not the whole of it: one food of several ("pepper" of
    /// "Salt, pepper"), or its amount put first ("225 ml egg whites" of "Egg whites, 225ml"; 2026-12-02). The
    /// shortest line that has every word of it.
    private func line(holding text: String) -> TranslatedRecipeLine? {
        let wanted = Self.words(of: text)
        guard !wanted.isEmpty, wanted.contains(where: { $0.count > 2 }) else { return nil }
        return lines.filter { wanted.isSubset(of: Self.words(of: $0.english)) && $0.english.count <= Self.maxHoldingCharacters }
            .min { $0.english.count < $1.english.count }
    }

    /// Longest line looked into for one of its foods.
    private static let maxHoldingCharacters = RecipeWebImporter.maxImportedIngredientLineCharacters

    /// The words and numbers of `text`, folded, a unit apart from its number.
    private static func words(of text: String) -> Set<String> {
        let folded = LanguagePack.folded(RecipeWebImporter.foldingVulgarFractions(text))
            .replacingOccurrences(of: #"(?<=\d)(?=\p{L})"#, with: " ", options: .regularExpression)
        return Set(folded.split { !$0.isLetter && !$0.isNumber && $0 != "/" && $0 != "." }.map(String.init))
    }

    /// The line shown to the person as `text`, for putting a step back into its original words.
    public func line(forDisplay text: String) -> TranslatedRecipeLine? {
        let wanted = Self.key(text)
        return wanted.isEmpty ? nil : lines.first { Self.key($0.display) == wanted } ?? pieces(saying: text, as: \.display)
    }

    /// `text` without a step's number, which the readers take off and the editor draws itself.
    public static func unnumbered(_ text: String) -> String {
        ForeignRecipeText.afterStepNumber(text) ?? text
    }

    private static func key(_ text: String) -> String {
        LanguagePack.folded(unnumbered(text))
            .trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces).union(.symbols))
    }
}

/// What became of a recipe in another language, carried by its reading to the review.
public nonisolated enum RecipeTranslationNote: Equatable, Sendable {
    /// It was translated; the text holds the way back.
    case translated(TranslatedRecipeText)
    /// It was read as written, because nothing could translate it here.
    case unavailable(RecipeTranslationPlan, RecipeTranslatorStanding.Reason)

    /// The language the recipe is written in.
    public var source: String {
        switch self {
        case .translated(let text): text.plan.source
        case .unavailable(let plan, _): plan.source
        }
    }
}

/// What asking for a translation came to.
public nonisolated enum RecipeTranslationOutcome<Value: Sendable>: Sendable {
    /// Nothing needed translating (or the language couldn't be told): read it as it is.
    case notNeeded
    /// The translation.
    case translated(Value)
    /// It is in another language and can't be translated here; the plan says which.
    case unavailable(RecipeTranslationPlan, RecipeTranslatorStanding.Reason)
}

/// A video's spoken words in another language.
public nonisolated struct TranslatedSpeech: Equatable, Sendable {
    /// What was translated, and into what.
    public let plan: RecipeTranslationPlan
    /// The sentences as spoken.
    public let spoken: [String]
    /// The same in English, for the rules that find the steps.
    public let english: [String]
    /// The same in the app's language, for "What was said".
    public let display: [String]
    /// Whether the speech arrived with sentence marks. Without them a translator runs its sentences
    /// together, and no step is made from it (owner pick 5, 2026-12-02).
    public let hasSentenceMarks: Bool
}

/// Translates a recipe. See the file header.
@MainActor
public struct RecipeTextTranslation {
    /// Fernlet's AI switch: off means nothing is translated (owner pick 4).
    let aiEnabled: Bool
    /// Who translates: Apple's on the phone in the app, a stand-in in tests.
    let translator: any RecipeTranslating
    /// The app's resolved localizations, best first. Nothing here names a language Fernlet ships.
    let localizations: [String]
    /// Where the call is written down (``AIContext/AIAuditLog``): what kind, how long, how it ended.
    let log: AIAuditLog

    /// Most characters translated (R3).
    nonisolated static let maxCharacters = RecipePostCaption.maxCaptionCharacters
    /// Most lines translated (R2); the readers read no more.
    nonisolated static let maxLines = PastedRecipeReader.maxLinesRead
    /// Most sentences of one line translated apart (R2).
    nonisolated static let maxSentences = 40
    /// The share of spoken lines that must end a sentence for the speech to count as marked.
    nonisolated static let markedShare = 0.5

    /// A translation into the app's language.
    public init(
        aiEnabled: Bool, translator: any RecipeTranslating = AppleRecipeTranslator(),
        localizations: [String] = Bundle.main.preferredLocalizations, log: AIAuditLog = .shared
    ) {
        self.aiEnabled = aiEnabled
        self.translator = translator
        self.localizations = localizations
        self.log = log
    }

    // MARK: - Text, a page's own data, pictures

    /// `text` put into English when its language is another than the app's.
    ///
    /// English shown in another language keeps its lines exactly as the readers take them: `preparing`
    /// is what is done to it first (a run-on caption's line breaks), and nothing is read from it here.
    public func text(
        _ text: String, preparing: (String) -> String = { $0 }
    ) async -> RecipeTranslationOutcome<TranslatedRecipeText> {
        let bounded = String(text.prefix(Self.maxCharacters))
        return await translated(judging: bounded) { plan in
            guard !plan.translatesForMatching else {
                return ForeignRecipeText.lines(of: bounded, words: RecipeSourceWords.words(for: plan.source))
            }
            return preparing(bounded).split(whereSeparator: \.isNewline).prefix(Self.maxLines)
                .map { ForeignRecipeText.Line(original: String($0), text: String($0), kind: .text) }
        }
    }

    /// A page's own recipe data put into English: its name, its ingredient lines and its steps, each
    /// already a line of its own.
    public func draft(_ draft: PastedRecipeDraft) async -> RecipeTranslationOutcome<PastedRecipeDraft> {
        let judged = (draft.ingredients.map(\.original) + draft.steps).joined(separator: "\n")
        let outcome = await translated(judging: String(judged.prefix(Self.maxCharacters))) { plan in
            let words = RecipeSourceWords.words(for: plan.source)
            return ([draft.name].map { ForeignRecipeText.sentence($0, words: words) })
                + draft.ingredients.map { ForeignRecipeText.ingredient($0.original, words: words) }
                + draft.steps.map { ForeignRecipeText.sentence($0, words: words) }
        }
        switch outcome {
        case .notNeeded: return .notNeeded
        case .unavailable(let plan, let reason): return .unavailable(plan, reason)
        case .translated(let text): return .translated(text.draft(from: draft))
        }
    }

    /// Several pictures' lines put into English, each picture keeping its own.
    public func pictures(
        _ pictures: [PictureRecipeLines]
    ) async -> RecipeTranslationOutcome<(text: TranslatedRecipeText, pictures: [PictureRecipeLines])> {
        var counts: [Int] = []
        let judged = pictures.map(\.text).joined(separator: "\n")
        let outcome = await translated(judging: String(judged.prefix(Self.maxCharacters))) { plan in
            let words = RecipeSourceWords.words(for: plan.source)
            let groups = pictures.map { picture in
                plan.translatesForMatching ? ForeignRecipeText.lines(of: picture.text, words: words)
                    : picture.lines.map { ForeignRecipeText.Line(original: $0, text: $0, kind: .text) }
            }
            counts = groups.map(\.count)
            return groups.flatMap(\.self)
        }
        switch outcome {
        case .notNeeded: return .notNeeded
        case .unavailable(let plan, let reason): return .unavailable(plan, reason)
        case .translated(let text):
            var start = 0
            let english = zip(pictures, counts).map { picture, count in
                let lines = text.lines[start..<min(start + count, text.lines.count)].flatMap { $0.english.split(whereSeparator: \.isNewline).map(String.init) }
                start += count
                return PictureRecipeLines(lines: lines, title: picture.title == nil ? nil : lines.first)
            }
            return .translated((text, english))
        }
    }

    // MARK: - Speech

    /// A video's words, one sentence to a line, put into English and the app's language.
    public func speech(_ words: String) async -> RecipeTranslationOutcome<TranslatedSpeech> {
        let sentences = words.split(whereSeparator: \.isNewline).prefix(RecipePostCaption.maxLines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let marked = sentences.filter { $0.last.map { ".!?…。！？".contains($0) } ?? false }.count
        let hasMarks = sentences.count >= 2 && Double(marked) >= Self.markedShare * Double(sentences.count)
        let outcome = await translated(judging: sentences.joined(separator: "\n")) { _ in
            sentences.map { ForeignRecipeText.Line(original: $0, text: $0, kind: .text) }
        }
        switch outcome {
        case .notNeeded: return .notNeeded
        case .unavailable(let plan, let reason): return .unavailable(plan, reason)
        case .translated(let text):
            return .translated(TranslatedSpeech(
                plan: text.plan, spoken: sentences, english: text.lines.map(\.english),
                display: text.lines.map(\.display), hasSentenceMarks: hasMarks))
        }
    }

    /// English lines (steps written from translated speech) in the app's language, each kept in English
    /// when its numbers changed on the way or nothing could translate it.
    public func forReading(_ english: [String]) async -> [String] {
        let display = localizations.first ?? "en"
        let plan = RecipeTranslationPlan(source: "en", display: display)
        if Task.isCancelled { return english }
        guard plan.readsInAnotherLanguage, aiEnabled, !english.isEmpty,
              case .ready = await translator.standing(from: "en", to: plan.displayForTranslator),
              let answer = try? await AIModelDeadline.run(AIModelDeadline.quickAnswer, {
                  try await Self.one(for: english, translator.translate(english, from: "en", to: plan.displayForTranslator))
              }) else { return english }
        return zip(english, answer).map { line, shown in
            RecipeTranslationCheck.keepsNumbers(line, shown) ? shown : line
        }
    }

    // MARK: - Translating

    /// The lines `lines` makes for the plan `judged` calls for, translated. Records the call.
    private func translated(
        judging judged: String, lines makeLines: (RecipeTranslationPlan) -> [ForeignRecipeText.Line]
    ) async -> RecipeTranslationOutcome<TranslatedRecipeText> {
        guard let plan = RecipeTranslationPlan.plan(for: judged, localizations: localizations) else { return .notNeeded }
        // English is read as it is on any phone: without a translator there is nothing to ask for.
        let missing = { (reason: RecipeTranslatorStanding.Reason) -> RecipeTranslationOutcome<TranslatedRecipeText> in
            plan.translatesForMatching ? .unavailable(plan, reason) : .notNeeded
        }
        guard aiEnabled else { return missing(.off) }
        if Task.isCancelled { return .notNeeded }
        if let reason = await firstGap(plan) { return missing(reason) }
        let lines = makeLines(plan)
        guard !lines.isEmpty else { return .notNeeded }
        let payload = RecipeTranslationPayload(charCount: lines.reduce(0) { $0 + $1.text.count })
        do {
            let translated = try await AIModelDeadline.run(AIModelDeadline.pageReading) {
                try await Self.translated(lines, plan: plan, translator: translator)
            }
            await record(payload, .succeeded)
            return .translated(TranslatedRecipeText(plan: plan, lines: translated))
        } catch {
            await record(payload, .fellBack)
            return missing(.failed)
        }
    }

    private func record(_ payload: RecipeTranslationPayload, _ outcome: AIAuditOutcome) async {
        await log.record(
            payloadKind: payload.payloadKind, destination: translator.destination,
            modelIdentifier: AIAuditEntry.onDeviceTranslation, includedFields: payload.includedFieldNames,
            outcome: outcome)
    }

    /// Why the translator can't make the translations `plan` needs, or nil when it can make them all.
    private func firstGap(_ plan: RecipeTranslationPlan) async -> RecipeTranslatorStanding.Reason? {
        var pairs: [(String, String)] = []
        if plan.translatesForMatching { pairs += [(plan.source, "en"), ("en", plan.source)] }
        if plan.readsInAnotherLanguage { pairs.append((plan.source, plan.displayForTranslator)) }
        // R2: at most three pairs.
        for (source, target) in pairs {
            if case .unavailable(let reason) = await translator.standing(from: source, to: target) { return reason }
        }
        return nil
    }

    /// The three forms of every line. Each target is one request of all its lines.
    nonisolated private static func translated(
        _ lines: [ForeignRecipeText.Line], plan: RecipeTranslationPlan, translator: any RecipeTranslating
    ) async throws -> [TranslatedRecipeLine] {
        // A step of several sentences is translated and checked sentence by sentence, so one that fails
        // keeps only its own words.
        let pieces = lines.map(pieces)
        let originals = pieces.flatMap(\.self).map(\.text)
        var english = originals, back = originals
        if plan.translatesForMatching {
            english = try await one(for: originals, translator.translate(originals, from: plan.source, to: "en"))
            try Task.checkCancellation()
            back = try await one(for: originals, translator.translate(english, from: "en", to: plan.source))
        }
        var display = english
        try Task.checkCancellation()
        if plan.readsInAnotherLanguage {
            display = try await one(for: originals, translator.translate(originals, from: plan.source, to: plan.displayForTranslator))
        }
        var next = 0
        return zip(lines, pieces).map { whole, parts in
            let read = parts.indices.map { offset in
                line(parts[offset], english: english[next + offset], back: back[next + offset], display: display[next + offset], plan: plan)
            }
            next += parts.count
            return read.count == 1 ? read[0] : TranslatedRecipeLine(
                original: whole.original,
                english: plan.translatesForMatching ? read.map(\.english).joined(separator: " ") : whole.text,
                display: read.map(\.display).joined(separator: " "),
                isToCheck: read.contains(where: \.isToCheck), isIngredient: false, pieces: read)
        }
    }

    /// A line of text as its sentences; any other line as itself.
    nonisolated static func pieces(_ line: ForeignRecipeText.Line) -> [ForeignRecipeText.Line] {
        guard case .text = line.kind else { return [line] }
        let sentences = RecipeMethodSteps.sentences(line.text).prefix(maxSentences)
        guard sentences.count > 1 else { return [line] }
        return sentences.map { ForeignRecipeText.Line(original: $0, text: $0, kind: .text) }
    }

    nonisolated private static func one(for lines: [String], _ answer: [String]) throws -> [String] {
        guard answer.count == lines.count else { throw RecipeTranslationMismatch() }
        return answer
    }

    /// The readers' heading for a translated line that is one ("Ingredients (for 2 people)", "How to
    /// make"), which is how a language with no table of its own gets its headings. FROZEN matching inputs.
    nonisolated static func englishHeading(_ english: String) -> String? {
        let folded = LanguagePack.folded(english).trimmingCharacters(in: CharacterSet(charactersIn: ": .").union(.symbols))
        if folded.range(of: #"^(?:the )?ingredients?(?:\s*\(?for \d+ (?:people|persons|servings)\)?)?$"#, options: .regularExpression) != nil {
            let servings = folded.split(whereSeparator: { !$0.isNumber }).first.flatMap { Int($0) }
            return "Ingredients:" + (servings.map { "\nServes \($0)" } ?? "")
        }
        return ["how to make", "how to make it", "preparation", "instructions", "directions", "method", "procedure", "steps"]
            .contains(folded) ? "Method:" : nil
    }

    /// One line in its three forms.
    nonisolated static func line(
        _ line: ForeignRecipeText.Line, english: String, back: String, display: String, plan: RecipeTranslationPlan
    ) -> TranslatedRecipeLine {
        if case .heading = line.kind {} else if plan.translatesForMatching, let heading = englishHeading(english) {
            return .init(original: line.original, english: heading, display: display, isToCheck: false, isIngredient: false)
        }
        switch line.kind {
        case .heading(let canonical):
            return .init(original: line.original, english: canonical, display: display, isToCheck: false, isIngredient: false)
        case .ingredient(let amount):
            return ingredient(line, amount: amount, english: english, back: back, display: display, plan: plan)
        case .text:
            // A sentence whose numbers changed on the way keeps its own words.
            let shown = RecipeTranslationCheck.keepsNumbers(line.text, display) ? display : line.text
            let read = RecipeTranslationCheck.keepsNumbers(line.text, english) ? english : line.text
            return .init(original: line.original, english: read, display: shown, isToCheck: shown == line.text, isIngredient: false)
        }
    }

    /// An ingredient line: the amount as written, then the food.
    nonisolated private static func ingredient(
        _ line: ForeignRecipeText.Line, amount: ForeignRecipeLine.Amount?, english: String, back: String,
        display: String, plan: RecipeTranslationPlan
    ) -> TranslatedRecipeLine {
        guard plan.translatesForMatching else {
            return .init(original: line.original, english: line.text, display: display, isToCheck: false, isIngredient: true)
        }
        if amount == nil, let known = knownFood(line.text, in: plan.source) {
            return .init(original: line.original, english: known, display: display, isToCheck: false, isIngredient: true)
        }
        if let amount, let known = knownFood(amount.food, in: plan.source) {
            return .init(
                original: line.original, english: amount.english(food: known), display: display,
                isToCheck: amount.isAssumed, isIngredient: true)
        }
        let doubt = RecipeTranslationCheck.doubt(line: line.text, translation: english, back: back)
        // A measure only the translation states is the translator's, so the line keeps it and is checked.
        if let amount, amount.unit.isEmpty, !amount.isToTaste, ForeignRecipeLine.statesAMeasure(english) {
            return .init(original: line.original, english: english, display: display, isToCheck: true, isIngredient: true)
        }
        let food = ForeignRecipeLine.food(inTranslation: english)
        let readable = food.isEmpty ? english : amount?.english(food: food) ?? english
        return .init(
            original: line.original, english: readable, display: display,
            isToCheck: doubt != nil || amount == nil || amount?.isAssumed == true, isIngredient: true)
    }

    /// `food` in the catalog's words when Fernlet's own table for its language knows every one of them;
    /// nil otherwise. Asked before the translator, which read "sal y pimienta" as "spark".
    nonisolated static func knownFood(_ food: String, in source: String) -> String? {
        guard let language = FernletLanguage(identifier: source), language != .english else { return nil }
        // "de harina" is "harina": the word that joins an amount to its food is no part of it.
        let connectors = LanguagePack.pack(for: language)?.quantityConnectors ?? []
        var words = food.split(separator: " ")
        if let first = words.first, connectors.contains(LanguagePack.folded(String(first))) { words.removeFirst() }
        let food = words.joined(separator: " ")
        guard !food.isEmpty, let reading = FoodQueryTranslation.reading(
                of: food, languages: InputLanguages([language], localization: source)),
              !reading.isCompletion, reading.readWords == reading.english else { return nil }
        return reading.english
    }
}
