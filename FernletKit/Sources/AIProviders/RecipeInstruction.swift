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
        "refrigerate", "take", "submerge", "adjust", "position", "check", "watch", "monitor", "ensure", "split", "halve", "quarter", "flatten", "pound", "twist", "tie", "truss", "fluff", "ice", "frost", "glaze", "decorate", "sprinkle", "mezcla", "anade", "agrega", "corta", "hornea", "cocina", "bate", "sofrie", "frie", "hierve", "sirve", "vierte", "calienta", "incorpora", "pica", "pela", "deja", "licua", "tritura", "cubre", "retira", "coloca", "pon", "precalienta", "amasa", "reserva", "escurre", "remueve", "echa", "reparte"
    ]
    /// Verbs that are also things or looks of food: an instruction only with a word of one behind them.
    static let eitherVerbs: Set<String> = foodVerbs.union([
        "score", "mark", "core", "stack", "split", "quarter", "pound", "ice", "frost", "glaze", "crumble", "shake", "drop", "tip", "fry", "grill", "boil", "blend", "process", "proof", "rise", "steep", "cook", "cover", "combine", "season", "chop", "slice", "melt",
        "reserve", "halve", "dock", "butterfly", "coat", "smooth", "bake", "spread", "layer", "taste", "pica", "reserva", "cocina", "corta", "cubre", "mezcla", "bate"
    ])
    /// Words that make the verb before them one ("roll INTO", "cut THE", "warm IT", "cook FOR").
    static let instructionFollowers: Set<String> = [
        "the", "your", "each", "it", "them", "all", "everything", "this", "that", "these", "those", "both", "half", "with", "w", "w/", "over", "on", "onto", "in", "into", "until", "till", "til", "for", "to", "up", "down", "out", "off", "together", "at", "and", "then", "well",
        "gently", "slowly", "lightly", "briefly", "by", "through", "around", "between", "from", "another", "again", "if", "not", "a", "an", "one", "bowl", "pan", "el", "la", "los", "las", "todo", "con", "en", "hasta", "bien", "durante", "por"
    ]

    /// Things in the order they go in. FROZEN.
    static let order = #"^[^\d:]{2,80}?,\s+then\s+\p{L}"#
    /// Foods that are done to others ("Salt the bread", "Butter each slice"), and what stands behind them then. FROZEN.
    static let saltingVerbs: Set<String> = ["salt", "butter", "oil", "flour", "pepper"]
    static let saltingFollowers: Set<String> = ["the", "your", "each", "both", "all", "generously", "lightly", "well", "it", "them"]
    /// How a food of a list says what it is for ("Cream, to serve", "Toast to taste", "Roll (to serve)"). FROZEN.
    static let served = #"^\p{L}+(?:\s(?:and|&|\+|y)\s\p{L}+(?:\s\p{L}+){0,2}|\s\p{L}+)?\s*(?:,[\p{L}\s,]{0,24}\s*|\(\s*)?(?:to\s+(?:serve|taste|garnish|finish|top|decorate|drizzle|dust|sprinkle|grease|fry|spread)|for\s+(?:the\s+)?(?:top|topping|serving|garnish|dusting|greasing|frying|tin|pan|drizzling|sprinkling|rolling|table|plate)|al\s+gusto|para\s+(?:servir|decorar|acompanar)|optional|opcional)\b[^.]{0,20}$"#

    /// Whether a line that opens with a verb's word is a food of a list: it only says what it is for, and the word names a
    /// food too.
    static func isServed(_ text: String, first: String) -> Bool {
        (eitherVerbs.contains(first) || foodVerbs.contains(first)) && !neverFoods.contains(first) && RecipeLineText.has(served, in: LanguagePack.folded(text))
    }
    /// Verbs of those that are never a food. FROZEN.
    static let neverFoods: Set<String> = ["chill", "freeze", "rest", "set", "cool", "start", "bake", "cook", "boil", "cover", "combine", "warm", "keep", "make", "finish", "fill", "wrap", "turn", "lower", "raise", "taste", "eat"]

    /// Most words of two foods with "and" between them.
    private static let mostPairWords = 5
    /// How the last food of a drink's list is said ("Top with soda", "Top up with ginger beer"). FROZEN.
    static let topping = #"^(?:top(?:\s+(?:it\s+)?(?:up|off))?|finish|float)\s+with\s+(?=\S)"#

    /// Whether a short line with no end only says what goes on top of the rest: among a list, a food of it.
    static func isTopping(_ line: String) -> Bool {
        guard line.last.map({ !".!?:,;".contains($0) }) ?? false, PastedRecipeReader.wordCount(line) <= RecipePartsReader.maxTitleWords else { return false }
        return RecipeLineText.has(topping, in: line) && !RecipeLineText.has(#"\b(?:and|then|until|bake|serve|the)\b"#, in: line)
    }

    /// Fewest words of a sentence that is an instruction though an amount stands straight behind its verb.
    private static let fewestAmountWords = 6

    /// Whether `line` opens as an instruction. See the file header.
    static func isInstruction(_ line: String) -> Bool {
        let text = RecipeLineText.withoutBullet(RecipeLineText.withoutEmoji(String(line.prefix(RecipeLineText.maxLineCharacters)))).trimmingCharacters(in: .whitespaces)
        guard let opening = text.first, opening.isLetter, !text.hasSuffix(":") else { return false }
        let words = LanguagePack.folded(text).split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "/" && $0 != "-" }.prefix(RecipePostCaption.maxTokens).map(String.init)
        guard let first = words.first, first != "to", first != "in" else { return false }
        // "Flour, then butter, then egg.", "egg in, then flour": an order of things to do.
        if RecipeLineText.has(order, in: LanguagePack.folded(text)) { return true }
        if saltingVerbs.contains(first) { return words.count >= 3 && saltingFollowers.contains(words[1]) }
        if isServed(text, first: first) { return false }
        let isVerb = opensStep(first) || instructionVerbs.contains(first)
        guard isVerb, words.count < 2 || words[1] != measureJoiner else { return false }
        let ends = text.hasSuffix(".") || text.hasSuffix("!")
        guard words.count >= 2 else { return ends || (plainVerbs.contains(first) && !eitherVerbs.contains(first)) }
        // "Salt pork", "Toast 2 slices": a verb that is also a food's word needs what makes it one.
        guard eitherVerbs.contains(first) else { return true }
        // "Rise 1 hr", "Chill 30 min", "Make 20 balls.", "Cut dough in 12 pieces."
        let counts = words.dropFirst().contains { $0.first?.isNumber ?? false }
        if words[1].first?.isNumber ?? false, words.dropFirst(2).contains(where: { ["min", "mins", "minutes", "minute", "hr", "hrs", "hour", "hours", "h"].contains($0) }) || words[1].hasSuffix("h") || words[1].hasSuffix("min") { return true }
        if counts, ["make", "form", "shape", "cut", "roll", "divide", "slice", "fill"].contains(first), words[1].first?.isNumber ?? false || words.contains("in") || words.contains("into") { return ends || words.contains("into") || words.contains("in") }
        // "Ice and lemon slices", "Toast and salted butter": two foods, unless it ends as a sentence or goes on as one.
        if words[1] == "and", !ends, words.count <= mostPairWords, !words.dropFirst(2).contains(where: { instructionFollowers.contains($0) || opensStep($0) }) { return false }
        if instructionFollowers.contains(words[1]) { return !(words[1] == "and" && words.count == 3) }
        if words.dropFirst().prefix(8).contains(where: { ["into", "until", "till", "with", "then", "over", "onto", "minutes", "min", "mins", "hour", "hours", "hrs", "hr", "overnight"].contains($0) }) { return ends || words.count >= 4 }
        // "Brown 2 lbs of pork ribs in 1/4 cup olive oil.", never "Cream 1 cup".
        if ends, words.count >= fewestAmountWords, words[1].first?.isNumber ?? false, words.dropFirst(2).contains(where: { ["in", "on", "with", "and", "over"].contains($0) }) { return true }
        // "Warm cream, milk, sugar, salt.", "Cream butter and sugar.": a sentence that lists what it takes.
        return ends && words.count >= 3 && (text.contains(",") || text.contains("&") || text.contains("+") || words.contains("and") || words.contains("the"))
    }
}
