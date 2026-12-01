// RecipePartHelperLinks.swift
// AIProviders
//
// A recipe in several pictures: the quiet helper match (owner-approved 2026-11-30, build spec lane
// "helper links"). The rules in `RecipePartLinker` link a line to an earlier part by its words, so
// they cannot link the same thing under another name: "3 tbsp green sauce" and a part titled "Salsa
// verde" share no word. When AI is on and the gate dispatches, ONE on-device guided-generation call
// is asked about the lines the rules left unlinked: for each, the number of the earlier part it uses,
// or 0 for a plain shop ingredient.
//
// The model is never trusted (the module's rule: guided generation guarantees shape, never validity):
//
// - Code builds the question (``RecipePartHelperQuestion``): the earlier parts by number, each with
//   its title and its ingredient foods, and the unlinked lines by number, all capped.
// - Code checks every answer (``RecipePartHelperLinks/accepted(_:to:in:)``): the line and the part
//   are ones that were asked about, the part comes EARLIER than the line's own part and is not left
//   out, a line gets one link at most, a line that already carries a link is never touched, and a
//   line that is simply one of that part's own raw ingredients ("300 g sushi rice" against a rice
//   part made from sushi rice) is that food, not the part.
// - Every accepted match is an UNSURE link, on: the person confirms it on the parts screen, and the
//   part's role follows it exactly as it follows a rule link.
//
// With AI off, the gate resting, the model missing or failing, or nothing to ask, the rule links
// stand alone and no call is made or charged.
//
// What the prompt carries: recipe text the person just shared and nothing else about them (part
// titles, ingredient food names, the unlinked lines). The call is recorded in `AIAuditLog` as a
// `RecipeTextParsePayload` (recipe text read on device), with the prompt's character count only.

import Foundation
import AIContext
import FernletDomainModel
#if canImport(FoundationModels)
import FoundationModels
#endif

/// What the helper is asked: the earlier parts and the unlinked lines, each numbered from 1 for the
/// prompt and tied back to the reading's own ids for the answer. Built in code, capped, and nil when
/// there is nothing to ask.
nonisolated struct RecipePartHelperQuestion: Equatable, Sendable {
    /// One earlier part a line may use.
    struct Part: Equatable, Sendable {
        /// Its number in the prompt, from 1.
        let number: Int
        /// The part in the reading (`RecipePart.id`).
        let partID: Int
        /// Its title, on one line and cut to ``RecipePartHelperLinks/maxTitleCharacters``.
        let title: String
        /// Its ingredients' food names, at most ``RecipePartHelperLinks/maxFoodsPerPart``.
        let foods: [String]
    }

    /// One ingredient line the rules left unlinked.
    struct Line: Equatable, Sendable {
        /// Its number in the prompt, from 1.
        let number: Int
        /// The line in the reading (`RecipePartLine.id`).
        let lineID: Int
        /// The line as written, on one line and cut to ``RecipePartHelperLinks/maxLineCharacters``.
        let text: String
    }

    /// The parts asked about, in the reading's order: titled, with ingredients, not left out, and
    /// each followed by at least one asked line.
    let parts: [Part]
    /// The lines asked about, in the reading's order: each with no link, a food to name, and at
    /// least one asked part before its own.
    let lines: [Line]

    /// The question for `reading`, or nil when no unlinked line comes after a part it could use.
    init?(reading: RecipePartsReading) {
        let linked = Set(reading.links.map(\.lineID))
        var parts: [Part] = []
        var partPositions: [Int] = []
        var lines: [Line] = []
        var lastLinePosition = -1
        for (position, part) in reading.parts.prefix(RecipePartsReader.maxBlocks).enumerated() where !part.isLeftOut {
            if !parts.isEmpty {
                let asked = Self.askedLines(of: part, skipping: linked, after: lines.count)
                if !asked.isEmpty { lastLinePosition = position }
                lines += asked
            }
            if parts.count < RecipePartHelperLinks.maxPartsSent, let asked = Self.askedPart(part, number: parts.count + 1) {
                parts.append(asked)
                partPositions.append(position)
            }
        }
        // A part no asked line comes after cannot be used. The parts are in order, so those are a tail.
        let usable = partPositions.filter { $0 < lastLinePosition }.count
        guard !lines.isEmpty, usable > 0 else { return nil }
        self.parts = Array(parts.prefix(usable))
        self.lines = lines
    }

    /// `part` as the prompt lists it, or nil when it has no title or no ingredient to be made with.
    static func askedPart(_ part: RecipePart, number: Int) -> Part? {
        let title = RecipePartHelperLinks.oneLine(part.title ?? "", limit: RecipePartHelperLinks.maxTitleCharacters)
        guard !title.isEmpty, !part.lines.isEmpty else { return nil }
        var foods: [String] = []
        for line in part.lines.prefix(RecipeWebImporter.maxImportedIngredients)
        where foods.count < RecipePartHelperLinks.maxFoodsPerPart {
            let food = RecipePartHelperLinks.oneLine(line.line.food, limit: RecipePartHelperLinks.maxFoodCharacters)
            if !food.isEmpty, !foods.contains(food) { foods.append(food) }
        }
        return Part(number: number, partID: part.id, title: title, foods: foods)
    }

    /// The lines of `part` to ask about, numbered on from `count`: those with no link that name a
    /// food, until ``RecipePartHelperLinks/maxLinesSent`` lines are asked in all.
    static func askedLines(of part: RecipePart, skipping linked: Set<Int>, after count: Int) -> [Line] {
        var lines: [Line] = []
        for line in part.lines.prefix(RecipeWebImporter.maxImportedIngredients)
        where count + lines.count < RecipePartHelperLinks.maxLinesSent && !linked.contains(line.id) {
            let written = line.line.original.isEmpty ? line.line.food : line.line.original
            let text = RecipePartHelperLinks.oneLine(written, limit: RecipePartHelperLinks.maxLineCharacters)
            guard !text.isEmpty, !RecipePartLinker.LineWords(line: line.line).words.isEmpty else { continue }
            lines.append(Line(number: count + lines.count + 1, lineID: line.id, text: text))
        }
        return lines
    }

    /// The prompt: the earlier parts, then the lines, each on its own numbered line. The headings are
    /// prompt vocabulary (frozen English), never display copy.
    var prompt: String {
        let partLines = parts.map { part in
            part.foods.isEmpty
                ? "\(part.number). \(part.title)"
                : "\(part.number). \(part.title) (made with: \(part.foods.joined(separator: ", ")))"
        }
        let lineLines = lines.map { "\($0.number). \($0.text)" }
        return (["Recipes made earlier:"] + partLines + ["", "Ingredient lines:"] + lineLines).joined(separator: "\n")
    }
}

/// One answer as the helper gave it, in the prompt's own numbers. Not yet checked.
nonisolated struct RecipePartHelperAnswer: Equatable, Sendable {
    /// The number of the line the answer is about.
    let line: Int
    /// The number of the earlier part the line uses, or 0 for a plain ingredient.
    let part: Int
}

/// Asks the on-device model which earlier part each unlinked line uses, and keeps only the answers
/// code can stand behind. See the file header.
enum RecipePartHelperLinks {
    /// The model call as a seam: the question and where the gate sent it in, the numbered answers
    /// out. The app's is ``modelAsk(promptLanguage:)``; a test passes a stand-in. One that throws
    /// leaves the rule links alone.
    typealias Ask = @MainActor (RecipePartHelperQuestion, AIDestination) async throws -> [RecipePartHelperAnswer]

    /// Most earlier parts listed in one prompt (R2/R3).
    nonisolated static let maxPartsSent = 10
    /// Most unlinked lines listed in one prompt (R2/R3). The response schema's own count guide
    /// (`RecipePartHelperResponse`) repeats it.
    nonisolated static let maxLinesSent = 30
    /// Most ingredient foods listed for one part.
    nonisolated static let maxFoodsPerPart = 8
    /// Longest title, food name and line sent, in characters.
    nonisolated static let maxTitleCharacters = 60
    nonisolated static let maxFoodCharacters = 30
    nonisolated static let maxLineCharacters = 80
    /// Most answers read from one reply (R2): two per line asked, so a line answered twice is seen.
    nonisolated static let maxAnswersRead = 60

    // MARK: - Asking

    /// The unsure links the helper adds to `reading`'s own: empty when AI is off, nothing is left to
    /// ask, the model is not there, the gate falls back, or the call fails. The gate is consulted
    /// last, so a call is charged only when one is really made.
    static func links(
        for reading: RecipePartsReading, aiEnabled: Bool, gate: FernletAIGate,
        promptLanguage: AIPromptLanguage, ask: Ask? = nil
    ) async -> [RecipePartLink] {
        guard aiEnabled, let question = RecipePartHelperQuestion(reading: reading),
              let ask = ask ?? modelAsk(promptLanguage: promptLanguage),
              let destination = gate.dispatch(tier: .standard, userInvoked: true) else { return [] }
        do {
            let answers = try await ask(question, destination)
            return accepted(answers, to: question, in: reading)
        } catch {
            // Recovery: the rule links stand alone. The model call has already recorded how it
            // failed in `AIAuditLog` (`RecipePartHelperLinks.askModel`).
            return []
        }
    }

    /// The real model call, or nil where there is no on-device model to ask (an SDK without
    /// FoundationModels, an OS before 26).
    static func modelAsk(promptLanguage: AIPromptLanguage) -> Ask? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            return { question, destination in
                try await askModel(question, destination: destination, promptLanguage: promptLanguage)
            }
        }
        #endif
        return nil
    }

    /// The model's instructions: match by meaning, and say 0 far more often than not. English prompt
    /// vocabulary; outside English one line says which language the recipe text may be in.
    nonisolated static func instructions(for promptLanguage: AIPromptLanguage) -> String {
        AIPromptLanguage.joined(
            """
            You are given one cooking recipe that was shared in several parts.
            First comes a numbered list of recipes made earlier in it, each with what it is made with. \
            Then comes a numbered list of ingredient lines from later parts.
            For every ingredient line, answer with the line's number and the number of the earlier \
            recipe the line uses, or 0.
            A line uses an earlier recipe only when it asks for that finished recipe, perhaps under \
            another name ("garlic mayonnaise" for a recipe called "Aioli") or as something left from \
            making it ("the braising liquid" for a recipe called "Braised short ribs").
            Most lines are plain ingredients bought in a shop: answer 0 for them. A line that names \
            one of the things a recipe is made with is a plain ingredient: answer 0.
            When you are not sure, answer 0.
            """,
            promptLanguage.language == .english
                ? nil
                : "The recipe text may be written in \(promptLanguage.language.promptName)."
        )
    }

    // MARK: - Checking the answers

    /// The links code accepts from `answers`, one per asked line at most, every one unsure and on.
    ///
    /// An answer is dropped when its line or part number was not asked about (0 is "a plain
    /// ingredient"), when the line was answered twice with different parts, when the line carries a
    /// link already, when the part is not EARLIER than the line's own part or either is left out,
    /// and when the line is one of that part's own raw ingredients (``isRawIngredient(_:of:)``).
    nonisolated static func accepted(
        _ answers: [RecipePartHelperAnswer], to question: RecipePartHelperQuestion, in reading: RecipePartsReading
    ) -> [RecipePartLink] {
        var chosen: [Int: Int] = [:]
        var contradicted: Set<Int> = []
        for answer in answers.prefix(maxAnswersRead) {
            if let first = chosen[answer.line], first != answer.part { contradicted.insert(answer.line) }
            chosen[answer.line] = chosen[answer.line] ?? answer.part
        }
        var links: [RecipePartLink] = []
        for line in question.lines.prefix(maxLinesSent) where !contradicted.contains(line.number) {
            guard let number = chosen[line.number],
                  let asked = question.parts.prefix(maxPartsSent).first(where: { $0.number == number }),
                  reading.link(forLine: line.lineID) == nil,
                  let holderIndex = reading.parts.firstIndex(where: { part in part.lines.contains { $0.id == line.lineID } }),
                  let partIndex = reading.parts.firstIndex(where: { $0.id == asked.partID }),
                  partIndex < holderIndex,
                  !reading.parts[partIndex].isLeftOut, !reading.parts[holderIndex].isLeftOut,
                  let written = reading.parts[holderIndex].lines.first(where: { $0.id == line.lineID }),
                  !isRawIngredient(written.line, of: reading.parts[partIndex]) else { continue }
            links.append(RecipePartLink(lineID: line.lineID, partID: asked.partID, isSure: false))
        }
        return links
    }

    /// Whether `line` is simply one of `part`'s own ingredients, by the linker's own word folding
    /// (plurals, short forms, preparation words aside): "300 g sushi rice" against a rice part made
    /// from sushi rice, "dill, to garnish" against a herb oil made with dill. Such a line is that
    /// food from the shop, whatever the model says. A line that names no food at all counts too.
    nonisolated static func isRawIngredient(_ line: PastedIngredientLine, of part: RecipePart) -> Bool {
        let words = RecipePartLinker.LineWords(line: line).words
        guard !words.isEmpty else { return true }
        return RecipePartLinker.PartWords(part: part).eachIngredientForms.contains { ingredient in
            words.allSatisfy { RecipePartLinker.says(ingredient, $0) }
        }
    }

    /// `text` on one line, runs of spaces and line breaks folded to one space, cut to `limit`
    /// characters: a title or a line never breaks the prompt's numbered list.
    nonisolated static func oneLine(_ text: String, limit: Int) -> String {
        let words = text.prefix(limit * 4).split(whereSeparator: \.isWhitespace)
        return String(words.joined(separator: " ").prefix(limit))
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
extension RecipePartHelperLinks {
    /// Asks the on-device model `question` and returns its answers unchecked. The call is recorded
    /// in `AIAuditLog` whether it answers or throws (the kind, the destination and the prompt's
    /// character count; never the text), and a thrown error is passed on for the caller to fall back.
    static func askModel(
        _ question: RecipePartHelperQuestion, destination: AIDestination, promptLanguage: AIPromptLanguage
    ) async throws -> [RecipePartHelperAnswer] {
        let prompt = question.prompt
        let payload = RecipeTextParsePayload(pastedTextCharCount: prompt.count, promptLanguage: promptLanguage)
        let session = LanguageModelSession(instructions: instructions(for: promptLanguage))
        do {
            let response = try await AIModelDeadline.run(AIModelDeadline.pageReading) {
                try await session.respond(to: prompt, generating: RecipePartHelperResponse.self)
            }
            await AIAuditLog.shared.record(
                payloadKind: payload.payloadKind, destination: destination,
                modelIdentifier: AIAuditEntry.onDeviceFoundationModel,
                includedFields: payload.includedFieldNames,
                outcome: .succeeded
            )
            return response.content.answers.prefix(maxAnswersRead).map {
                RecipePartHelperAnswer(line: $0.line, part: $0.recipe)
            }
        } catch {
            await AIAuditLog.shared.record(
                payloadKind: payload.payloadKind, destination: destination,
                modelIdentifier: AIAuditEntry.onDeviceFoundationModel,
                includedFields: payload.includedFieldNames,
                outcome: AIAuditOutcome.fromModelError(error)
            )
            throw error
        }
    }
}

/// The `@Generable` schema for the helper's reply: numbers only, which code then checks.
@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
@Generable
struct RecipePartHelperResponse {
    @Guide(description: "One entry for each ingredient line", .maximumCount(30))
    var answers: [RecipePartHelperAnswerResponse]
}

/// One line's answer as the model gave it.
@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
@Generable
struct RecipePartHelperAnswerResponse {
    @Guide(description: "The ingredient line's number")
    var line: Int
    @Guide(description: "The number of the earlier recipe the line uses, or 0 for a plain ingredient")
    var recipe: Int
}
#endif
