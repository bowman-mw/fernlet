// RecipeNarrative.swift
// AIProviders
//
// A recipe told in sentences (2026-12-02): "Into a pan of hot stock, stir 1 cup yogurt", a list, "Let it
// bubble for 12 minutes", "brush with 2 tsp oil and bake". Its amounts stand inside its instructions,
// so reading it line by line made "Let it bubble" an ingredient and "Into a pan of hot stock, stir" a step
// with nothing behind it. Here each sentence is put back whole, as a step, and the foods are read out of
// the amounts the sentences state.
//
// A text is told in sentences when its first amount stands inside an instruction and no heading or
// numbered steps say otherwise. An ordinary recipe lists its foods first, so it never is.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeNarrative` pins them.

import Foundation
import FernletDomainModel

/// Reads a recipe told in sentences. See the file header.
nonisolated enum RecipeNarrative {
    /// Verbs that take a food with an amount, as instructions use them mid-sentence.
    static let takingVerbs: Set<String> = [
        "add", "adding", "mix", "take", "toss", "drizzle", "pour", "combine", "stir", "throw", "whisk", "blend", "use", "using", "put", "place", "melt", "heat", "with", "season", "sprinkle", "fold", "crack", "mince", "chop", "fry", "boil", "cook",
        "marinate", "coat", "top", "grate", "sear", "saute", "roast", "beat", "cream", "crush", "simmer", "squeeze", "along"
    ]
    /// Words that end a food inside a sentence.
    static let stopWords: Set<String> = [
        "and", "then", "to", "into", "in", "on", "onto", "at", "for", "until", "till", "til", "over", "with", "from", "while", "when", "before", "after", "as", "so", "is", "it", "cut", "along", "plus", "or", "if", "per", "let", "give", "which", "that", "by", "through",
        "back", "again", "together", "mixed", "stirring", "well", "but", "now", "once", "followed", "under", "around", "off", "out", "up"
    ]
    /// Fewest instructions that hold an amount for a text to be told in sentences.
    static let minInstructions = 2
    /// Most words in a food read out of a sentence.
    static let maxFoodWords = 5

    // MARK: - Which texts

    /// Whether prepared `lines` tell their recipe in sentences.
    static func isNarrative(_ lines: [String], languages: InputLanguages) -> Bool {
        let kinds = lines.map { RecipeLineKind($0, languages: languages) }
        guard !kinds.contains(.stepsHeading), !lines.contains(where: { PastedRecipeReader.numberedStep($0) != nil }) else { return false }
        // What stands over an ingredients heading is the description, whatever figures it holds.
        let start = kinds.firstIndex(of: .ingredientsHeading) ?? 0
        let holding = lines.indices.filter { index in
            guard index >= start, index > 0 || opensInstruction(lines[index]) else { return false }
            return (isInstruction(lines[index]) && holdsAmount(lines[index], kind: kinds[index], languages: languages))
                || (leadsOn(lines[index], kind: kinds[index]) && kinds.indices.contains(index + 1) && kinds[index + 1] == .amount)
        }
        let listed = kinds.indices.first { kinds[$0] == .amount }
        // "Mix 3 tbsp chia seeds, 1 cup milk and 1 tbsp honey.": one instruction with the whole list in it.
        if holding.count == 1, listed == nil, let only = holding.first { return ingredients(in: lines[only], languages: languages).count >= minInstructions }
        guard holding.count >= minInstructions, let first = holding.first else { return false }
        return listed.map { first < $0 } ?? true
    }

    /// Words an instruction may open with before its verb ("Into the warm stock, stir …", "Once golden, fold
    /// in …"). FROZEN.
    static let clauseOpeners: Set<String> = ["to", "into", "in", "once", "when", "while", "then", "next", "now", "after", "meanwhile", "on", "for", "with", "over", "start", "begin", "first", "finally"]
    /// Verbs of ``takingVerbs`` that take a food only behind a cooking verb ("brush with 1 tbsp butter"): a title or
    /// a blurb says them too ("Chicken with 40 cloves of garlic", "I use 1 pot"). FROZEN.
    static let looseVerbs: Set<String> = ["with", "use", "using", "along", "take", "cook", "top"]

    /// Whether a line opens as an instruction does: a step's verb, or a clause before one.
    static func opensInstruction(_ line: String) -> Bool {
        let words = LanguagePack.folded(line).split { !$0.isLetter && $0 != "'" }.prefix(RecipePostCaption.maxTokens).map(String.init)
        guard let first = words.first else { return false }
        if RecipeLineKind.opensStep(first) || takingVerbs.subtracting(looseVerbs).contains(first) { return true }
        return clauseOpeners.contains(first) && words.contains { takingVerbs.subtracting(looseVerbs).contains($0) || RecipeLineKind.plainVerbs.contains($0) || $0 == "take" }
    }

    /// Whether a line tells the cook to take an amount: it opens as an instruction, speaks of nobody, and a verb
    /// that takes a food stands straight before an amount.
    static func isInstruction(_ line: String) -> Bool {
        guard opensInstruction(line), !RecipeLineText.has(#"\b(?:i|i'm|i've|we|you|my|your|our)\b(?!\s+(?:oven|pan|pot|blender))"#, in: String(line.prefix(RecipeLineText.maxLineCharacters))) || RecipeLineKind.plainVerbs.contains(String(LanguagePack.folded(line).prefix { $0.isLetter })) else { return false }
        let tokens = line.split(separator: " ").prefix(RecipePostCaption.maxTokens).map { LanguagePack.folded(String($0)).trimmingCharacters(in: .punctuationCharacters) }
        return tokens.indices.contains { index in
            guard index > 0, tokens[index].first?.isNumber == true || tokens[index] == "a" || RecipeWebImporter.vulgarFractions[tokens[index].first ?? " "] != nil else { return false }
            return tokens[max(0, index - 3)..<index].contains { takingVerbs.contains($0) || RecipeLineKind.cookingVerbs.contains($0) }
        }
    }

    /// Whether an instruction stops short of the list it leads to ("… into the pan, followed by").
    private static func leadsOn(_ line: String, kind: RecipeLineKind) -> Bool {
        guard kind == .step || kind == .phrase, PastedRecipeReader.wordCount(line) >= 2, let last = line.split(separator: " ").last else { return false }
        let word = LanguagePack.folded(String(last)).trimmingCharacters(in: .punctuationCharacters)
        return takingVerbs.contains(word) || (stopWords.contains(word) && line.last?.isLetter == true && PastedRecipeReader.wordCount(line) >= 4)
    }

    /// Whether a line is an instruction with an amount in it: "…, stir 1 cup yogurt", never a list line.
    static func holdsAmount(_ line: String, kind: RecipeLineKind, languages: InputLanguages) -> Bool {
        guard kind == .step || kind == .phrase, !line.hasSuffix(":"), !RecipeLineNoise.isMacros(line) else { return false }
        let words = LanguagePack.folded(line).split { !$0.isLetter && $0 != "'" }.map(String.init)
        guard words.contains(where: { takingVerbs.contains($0) || RecipeLineKind.cookingVerbs.contains($0) }) else { return false }
        return !ingredients(in: line, languages: languages).isEmpty
    }

    // MARK: - Sentences

    /// `lines` with the sentences of a recipe told in them whole; any other text unchanged.
    static func joined(_ lines: [String], languages: InputLanguages) -> [String] {
        guard isNarrative(lines.filter { !$0.isEmpty }, languages: languages) else { return lines }
        var joined: [String] = []
        var isOpen = false
        for line in lines {
            guard !line.isEmpty else {
                if !isOpen { joined.append("") }
                continue
            }
            let kind = RecipeLineKind(line, languages: languages)
            if kind == .note { joined.append(line); continue }
            if isOpen, let last = joined.indices.last, let link = link(joined[last], to: line, kind: kind) {
                joined[last] += link + line
            } else {
                joined.append(line)
            }
            isOpen = staysOpen(joined[joined.count - 1], languages: languages)
        }
        return joined.flatMap { sentences($0, languages: languages) }
    }

    /// Whether a sentence is still open: an instruction that has not ended.
    private static func staysOpen(_ text: String, languages: InputLanguages) -> Bool {
        guard let last = text.last, !".!?:".contains(last) else { return false }
        let kind = RecipeLineKind(text, languages: languages)
        guard kind == .step || kind == .phrase else { return false }
        let words = LanguagePack.folded(text).split { !$0.isLetter }.map(String.init)
        return words.contains { takingVerbs.contains($0) || RecipeLineKind.cookingVerbs.contains($0) } || words.first.map { RecipeLineKind.opensStep($0) } == true
    }

    /// What joins a line to the open sentence before it, or nil when it starts one of its own.
    private static func link(_ open: String, to line: String, kind: RecipeLineKind) -> String? {
        switch kind {
        case .amount:
            let word = LanguagePack.folded(String(open.split(separator: " ").last ?? "")).trimmingCharacters(in: .punctuationCharacters)
            let leads = takingVerbs.contains(word) || stopWords.contains(word)
            return leads || open.hasSuffix(",") ? " " : ", "
        case .step, .phrase:
            guard let first = line.first else { return nil }
            if first.isLowercase { return " " }
            return RecipeLineText.has(#"^And\b"#, in: line, caseless: false) ? " " : nil
        case .ingredientsHeading, .stepsHeading, .makes, .servings, .heading, .note: return nil
        }
    }

    /// A long line of sentences, one to a line.
    private static func sentences(_ text: String, languages: InputLanguages) -> [String] {
        guard RecipeLineText.has(#"[.!?]\s+\p{Lu}"#, in: text, caseless: false), RecipeLineKind(text, languages: languages) != .amount else { return [text] }
        return RecipePostCaption.sentences(text)
    }

    // MARK: - Foods

    /// The foods an instruction states an amount of, each as a line of its own ("1 cup yogurt (240g)", "a sprinkle
    /// of fresh dill").
    static func ingredients(in sentence: String, languages: InputLanguages) -> [String] {
        let text = RecipeLineText.replacing(#"(?<=\d)\s*[x×]\s*\d+(?:\s*(?:inch|cm|in))?"#, in: sentence, with: " x")
        let tokens = text.split(separator: " ", omittingEmptySubsequences: true).prefix(RecipePostCaption.maxTokens).map(String.init)
        let starts = RecipePostCaption.amountStarts(tokens).union(byEyeStarts(tokens)).sorted()
        var found: [String] = []
        for (position, start) in starts.enumerated() {
            let end = position + 1 < starts.count ? starts[position + 1] : tokens.count
            if let food = phrase(Array(tokens[start..<end]), languages: languages) { found.append(food) }
        }
        return found
    }

    /// Where a measure by eye opens among `tokens`, with its article: "a handful of".
    private static func byEyeStarts(_ tokens: [String]) -> Set<Int> {
        var starts: Set<Int> = []
        for index in tokens.indices {
            let word = LanguagePack.folded(tokens[index])
            guard SubjectiveMeasure.words[word] != nil, tokens.indices.contains(index + 1), LanguagePack.folded(tokens[index + 1]) == "of", index > 0,
                  ["a", "good", "generous", "small", "big"].contains(LanguagePack.folded(tokens[index - 1])) else { continue }
            starts.insert(LanguagePack.folded(tokens[index - 1]) == "a" ? index - 1 : max(0, index - 2))
        }
        return starts
    }

    /// The amount and food at the start of `tokens`, up to the word that ends the food; nil when no food is named.
    static func phrase(_ tokens: [String], languages: InputLanguages) -> String? {
        var kept: [String] = []
        var hasFood = false
        for token in tokens {
            let word = LanguagePack.folded(token).trimmingCharacters(in: .punctuationCharacters)
            let opensAmount = kept.isEmpty || token.first?.isNumber == true || token == "to" && kept.count == 1
            let isJoin = word == "of"
            // "12 ounces of mixed dried fruit": only behind a food does it end one.
            if !opensAmount, !isJoin, stopWords.contains(word) && (hasFood || word != "mixed") || (hasFood && RecipeLineKind.cookingVerbs.contains(word) && word != "dressing") { break }
            // A capital after a food starts a sentence that lost its mark.
            if hasFood, token.first?.isUppercase == true, RecipeLineKind.opensStep(word) { break }
            kept.append(token)
            let isUnit = RecipeLineAmounts.isUnit(word, languages: languages)
            if !opensAmount, !isJoin, !isUnit, word.contains(where: \.isLetter) { hasFood = true }
            if let last = token.last, ".,;!?".contains(last), hasFood || last != "." { break }
        }
        let line = RecipeLineText.replacing(#"[.,;!?\s]+$"#, in: kept.joined(separator: " "), with: "")
        guard hasFood, !kept.contains("x"), PastedRecipeReader.wordCount(line) <= maxFoodWords + 4, !RecipeLineNoise.isTime(line), !RecipeLineNoise.isHeat(line) else { return nil }
        let parsed = RecipeWebImporter.parseIngredientLine(line, languages: languages)
            ?? SubjectiveMeasure.reading(of: line).flatMap { RecipeWebImporter.byEyeLine($0, languages: languages) }
        guard let parsed, PastedRecipeReader.wordCount(parsed.name) <= maxFoodWords, parsed.unitReading != .bareCount || line.first?.isNumber == true else { return nil }
        return line
    }
}
