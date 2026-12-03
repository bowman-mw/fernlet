// RecipeInstruction.swift
// AIProviders
//
// Whether a line tells the cook to do something, by how it opens (2026-12-03): "Roll into 12 balls.", "Warm cream, milk,
// sugar, salt.", "Reserve 1 cup, then drain the pasta." Such a line is a step whatever amounts stand in it: it is never
// turned round, cut at an amount or read as foods. Asked before any of those.
//
// Many verbs also open a food's name ("brown sugar", "cream cheese", "roll of pastry"): those are an instruction only
// where what follows says so.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeInstruction` pins them.

import Foundation
import FernletDomainModel

nonisolated extension RecipeLineKind {
    /// Verbs that tell the cook to do something, beside the ones steps are known to open with.
    static let instructionVerbs: Set<String> = [
        "reserve", "soak", "rise", "proof", "prove", "temper", "steep", "stretch", "punch", "score", "sift", "pulse", "process", "shake", "mark", "hull", "core", "crumble", "stack", "skewer", "dredge", "baste", "unmold", "invert", "drop", "push", "tip", "crimp",
        "prick", "dock", "smear", "smooth", "tuck", "seal", "thread", "wait", "boil", "grill", "fry", "blend", "bake", "rub", "stuff", "turn", "lower", "raise", "uncover", "cook", "rehydrate", "butterfly", "spatchcock", "tenderize", "caramelize", "reheat",
        "refrigerate", "take", "split", "halve", "quarter", "flatten", "pound", "twist", "tie", "truss", "fluff", "ice", "frost", "glaze", "decorate", "sprinkle", "mezcla", "anade", "agrega", "corta", "hornea", "cocina", "bate", "sofrie", "frie", "hierve", "sirve", "vierte", "calienta", "incorpora", "pica", "pela", "deja", "licua", "tritura", "cubre", "retira", "coloca", "pon", "precalienta", "amasa", "reserva", "escurre", "remueve"
    ]
    /// Verbs that are also things or looks of food: an instruction only with a word of one behind them.
    static let eitherVerbs: Set<String> = foodVerbs.union([
        "score", "mark", "core", "stack", "split", "quarter", "pound", "ice", "frost", "glaze", "crumble", "shake", "drop", "tip", "fry", "grill", "boil", "blend", "process", "proof", "rise", "steep", "cook", "cover", "combine", "season", "chop", "slice", "melt",
        "reserve", "halve", "dock", "butterfly", "coat", "smooth", "bake", "spread", "layer", "taste", "pica", "reserva", "cocina", "corta", "cubre", "mezcla", "bate"
    ])
    /// Words that make the verb before them one ("roll INTO", "cut THE", "warm IT", "cook FOR").
    static let instructionFollowers: Set<String> = [
        "the", "your", "each", "it", "them", "all", "everything", "this", "that", "these", "those", "both", "half", "with", "w", "w/", "over", "on", "onto", "in", "into", "until", "till", "til", "for", "to", "up", "down", "out", "off", "together", "at", "and", "then", "well",
        "gently", "slowly", "lightly", "briefly", "through", "around", "between", "from", "another", "again", "if", "not", "a", "an", "one", "bowl", "pan", "el", "la", "los", "las", "todo", "con", "en", "hasta", "bien", "durante", "por"
    ]

    /// Fewest words of a sentence that is an instruction though an amount stands straight behind its verb.
    private static let fewestAmountWords = 6

    /// Whether `line` opens as an instruction. See the file header.
    static func isInstruction(_ line: String) -> Bool {
        let text = RecipeLineText.withoutBullet(RecipeLineText.withoutEmoji(String(line.prefix(RecipeLineText.maxLineCharacters)))).trimmingCharacters(in: .whitespaces)
        guard let opening = text.first, opening.isLetter, !text.hasSuffix(":") else { return false }
        let words = LanguagePack.folded(text).split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "/" && $0 != "-" }.prefix(RecipePostCaption.maxTokens).map(String.init)
        guard let first = words.first, first != "to", first != "in" else { return false }
        let isVerb = opensStep(first) || instructionVerbs.contains(first)
        guard isVerb, words.count < 2 || words[1] != measureJoiner else { return false }
        let ends = text.hasSuffix(".") || text.hasSuffix("!")
        guard words.count >= 2 else { return ends || (plainVerbs.contains(first) && !eitherVerbs.contains(first)) }
        // "Salt pork", "Toast 2 slices": a verb that is also a food's word needs what makes it one.
        guard eitherVerbs.contains(first) else { return true }
        // "Rise 1 hr", "Chill 30 min", "Make 20 balls.", "Cut dough in 12 pieces."
        let counts = words.dropFirst().contains { $0.first?.isNumber ?? false }
        if words[1].first?.isNumber ?? false, words.dropFirst(2).contains(where: { ["min", "mins", "minutes", "minute", "hr", "hrs", "hour", "hours", "h"].contains($0) }) || words[1].hasSuffix("h") || words[1].hasSuffix("min") { return true }
        if counts, ["make", "form", "shape", "cut", "roll", "divide", "slice"].contains(first), words[1].first?.isNumber ?? false || words.contains("in") || words.contains("into") { return ends || words.contains("into") || words.contains("in") }
        if instructionFollowers.contains(words[1]) { return !(words[1] == "and" && words.count == 3) }
        if words.dropFirst().prefix(8).contains(where: { ["into", "until", "till", "with", "then", "over", "onto", "minutes", "min", "mins", "hour", "hours", "hrs", "hr", "overnight"].contains($0) }) { return ends || words.count >= 4 }
        // "Brown 2 lbs of pork ribs in 1/4 cup olive oil.", never "Cream 1 cup".
        if ends, words.count >= fewestAmountWords, words[1].first?.isNumber ?? false, words.dropFirst(2).contains(where: { ["in", "on", "with", "and", "over"].contains($0) }) { return true }
        // "Warm cream, milk, sugar, salt.", "Cream butter and sugar.": a sentence that lists what it takes.
        return ends && words.count >= 3 && (text.contains(",") || words.contains("and") || words.contains("the"))
    }
}
