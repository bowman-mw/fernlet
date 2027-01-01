// ForeignRecipeText.swift
// AIProviders
//
// The lines of a recipe in another language, and what each one is (owner picks 2026-12-02). A caption
// arrives on one line, and the marks `RecipePostCaption` breaks it at are English and Spanish; this does
// the same with the source language's own headings and amounts, before anything is translated, because
// a translator given a whole caption runs its lines together.

import Foundation
import FernletDomainModel

/// Splits and sorts a foreign recipe's text. See the file header.
public nonisolated enum ForeignRecipeText {
    /// What a line is.
    public enum Kind: Equatable, Sendable {
        /// A heading or servings line, as the English one the readers know.
        case heading(String)
        /// An ingredient, with the amount read from it (nil for one that states none).
        case ingredient(ForeignRecipeLine.Amount?)
        /// Anything else: the name, a sentence, a step.
        case text
    }

    /// One line.
    public struct Line: Equatable, Sendable {
        /// As written, for the review.
        public let original: String
        /// As it is handed to the translator: abbreviations spelled out, capitals calmed.
        public let text: String
        /// What it is.
        public let kind: Kind

        /// Whether it is an ingredient line.
        public var isIngredient: Bool {
            if case .ingredient = kind { true } else { false }
        }
    }

    /// Most words in an ingredient line that states no amount, and in one that does.
    static let maxPlainWords = 6
    static let maxAmountWords = 16
    /// Most lines kept (R2).
    static let maxLines = 400

    /// The lines of `text`. `words` nil reads the numbers and units every language shares.
    public static func lines(of text: String, words: RecipeSourceWords?) -> [Line] {
        if words?.code == RecipeSourceWords.chinese.code { return ChineseRecipeText.lines(of: text) }
        var section = Section.none
        var result: [Line] = []
        // R2: at most `maxLines`.
        for raw in broken(text, words: words).split(whereSeparator: \.isNewline).prefix(maxLines) {
            let original = PastedRecipeReader.strippedBullet(String(raw))
            guard original.contains(where: \.isLetter) else { continue }
            let prepared = prepared(original, words: words)
            for kind in kinds(of: prepared, words: words, section: &section) {
                result.append(Line(original: original, text: prepared, kind: kind))
            }
        }
        return result
    }

    /// A line a page's own data says is an ingredient.
    static func ingredient(_ text: String, words: RecipeSourceWords?) -> Line {
        let original = PastedRecipeReader.strippedBullet(text)
        let prepared = prepared(original, words: words)
        return Line(original: original, text: prepared, kind: .ingredient(ForeignRecipeLine.amount(of: prepared, words: words)))
    }

    /// A line a page's own data says is a name or a step.
    static func sentence(_ text: String, words: RecipeSourceWords?) -> Line {
        Line(original: text, text: prepared(text, words: words), kind: .text)
    }

    /// Which part of the recipe the lines have reached.
    private enum Section { case none, ingredients, steps }

    /// What `text` is: two for a heading that also states the servings ("Ingredienti per 2 persone").
    private static func kinds(of text: String, words: RecipeSourceWords?, section: inout Section) -> [Kind] {
        if let headings = headings(in: text, words: words, section: &section) { return headings }
        // "1. Far bollire l'acqua": a numbered step, unless it numbers the ingredients.
        if let rest = afterStepNumber(text), ForeignRecipeLine.amount(of: rest, words: words)?.number.isEmpty != false {
            if section == .ingredients { section = .steps }
            return [.text]
        }
        let count = PastedRecipeReader.wordCount(text)
        let amount = section == .steps ? nil : ForeignRecipeLine.amount(of: text, words: words)
        if let amount, count <= maxAmountWords, !text.hasSuffix(":"), section == .ingredients || !amount.isToTaste {
            section = .ingredients
            return [.ingredient(amount)]
        }
        if section == .ingredients, count <= maxPlainWords, !text.hasSuffix("."), !text.hasSuffix(":"), !text.hasSuffix("!"), !text.hasSuffix("?") {
            return [.ingredient(nil)]
        }
        return [.text]
    }

    /// The readers' headings a line is, or nil. An ingredients heading stands alone, with the servings or
    /// before a colon ("Zutaten gut verrühren." is a step); "Recette", which also opens a caption, is the
    /// method's only once an ingredient has been read.
    private static func headings(in text: String, words: RecipeSourceWords?, section: inout Section) -> [Kind]? {
        guard let words else { return nil }
        let folded = LanguagePack.folded(text).trimmingCharacters(in: CharacterSet(charactersIn: ": ").union(.symbols))
        for heading in words.ingredientHeadings.sorted(by: { $0.count > $1.count }) where folded.hasPrefix(heading) {
            let rest = String(folded.dropFirst(heading.count))
            let servings = servings(in: rest, words: words)
            guard servings != nil || !rest.contains(where: \.isLetter) || (text.hasSuffix(":") && rest.count <= 40) else { continue }
            section = .ingredients
            return [.heading("Ingredients:")] + (servings.map { [.heading("Serves \($0)")] } ?? [])
        }
        if words.stepHeadings.contains(folded), section == .ingredients || !lateStepHeadings.contains(folded) {
            section = .steps
            return [.heading("Method:")]
        }
        return servings(in: folded, words: words).map { [.heading("Serves \($0)")] }
    }

    /// Method headings that open a caption as often as they open a method. FROZEN matching inputs.
    static let lateStepHeadings: Set<String> = ["recette"]

    /// What follows a step's number ("1. Heat", "2) Stir", "3️⃣ Serve"); nil for a line with none.
    static func afterStepNumber(_ text: String) -> String? {
        guard let range = RecipeLineText.range(of: #"^(?:\d{1,3}[.)]\s+|\d\x{FE0F}?\x{20E3}\s*)"#, in: text, caseless: false) else { return nil }
        return String(text[range.upperBound...])
    }

    /// How many servings a line states ("per 2 persone", "pour 4 personnes", "4 Portionen").
    static func servings(in folded: String, words: RecipeSourceWords) -> Int? {
        let openers = words.servingOpeners.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        let nouns = words.servingNouns.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        let pattern = "^\\W*(?:(?:" + openers + ")\\W*)?(\\d{1,3})\\s*(?:" + nouns + ")\\W*$"
        guard let range = RecipeLineText.range(of: pattern, in: folded, caseless: false),
              let count = folded[range].split(whereSeparator: { !$0.isNumber }).first.flatMap({ Int($0) }) else { return nil }
        return min(max(count, 1), RecipeWebImporter.maxImportedServings)
    }

    /// `line` as the translator is handed it: abbreviations spelled out, a line in capitals calmed
    /// ("NOCI" came back as pecans, "noci" as walnuts), a decimal comma made a point.
    static func prepared(_ line: String, words: RecipeSourceWords?) -> String {
        var text = line
        let letters = line.filter(\.isLetter)
        if letters.count > 6, letters.allSatisfy(\.isUppercase) {
            text = text.prefix(1) + text.dropFirst().lowercased()
        }
        // R2: a short fixed table, longest first so "q.b." is read before "q.b".
        for (short, long) in (words?.expansions ?? [:]).sorted(by: { $0.key.count > $1.key.count }) {
            let pattern = "(?i)(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: short) + "(?![\\p{L}\\p{N}])"
            text = RecipeLineText.replacing(pattern, in: text, with: long, caseless: false)
        }
        // "1.000 g" and "1 000 g" are a thousand in every language with a table; "1.250 kg" is not.
        if words != nil {
            text = RecipeLineText.replacing(#"(?<![\d.,])(\d{1,3})[.\x{00A0}\x{202F} ](\d{3})(?=\s*(?:g|gr|ml)\b)"#, in: text, with: "$1$2", caseless: false)
        }
        return RecipeLineText.replacing(#"(?<=\d),(?=\d)"#, in: text, with: ".", caseless: false)
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Lines

    /// `text` with its lines put back: at tabs, bullets and double spaces, around the source language's
    /// headings, at a dash, before each new amount in a list, and at a new sentence.
    static func broken(_ text: String, words: RecipeSourceWords?) -> String {
        var s = RecipePostCaption.withoutTrailingTags(RecipeLineText.withoutLongGaps(text.replacingOccurrences(of: "\u{00A0}", with: " ")))
        var rules: [(String, String)] = [
            // "PASTA CON LE NOCI 😍 Vi piace?": a title in capitals is a line of its own.
            (#"^\s*((?:[\p{Lu}'’]+\s+){2,}[\p{Lu}'’]{2,})\s+(?=[^\p{L}\d\s]|\p{Lu}\p{Ll})"#, "$1\n"),
            // "Auflauf 🥬 Teil 2": a title ends at the emoji after it.
            (#"^\s*([^\n.!?]{3,80}?\p{Extended_Pictographic}[\x{FE0F}\x{1F3FB}-\x{1F3FF}\p{Extended_Pictographic}]*)\s+(?=\p{Lu}\p{Ll}*\s)"#, "$1\n"),
            (#"[ \t]*[•·▪‣◦●▢□☑✅✔➡👉🔸🔹▫◾◽✳➤►▶→➜★☆✦❖◆🟢🔴🟠🟡🟣⚪⚫🔘☐✓][\x{FE0F}\x{1F3FB}-\x{1F3FF}]*\s*"#, "\n"),
            (#"\t+|[ ]{2,}"#, "\n"),
            (#"(?<![\d¼½¾⅓⅔⅛])\s+[-–—]\s*(?=[\p{L}\d¼½¾⅓⅔⅛(])"#, "\n")
        ]
        rules += headingRules(words)
        // R2: a fixed list of rules.
        for (pattern, template) in rules {
            s = RecipeLineText.replacing(pattern, in: s, with: template, caseless: false)
        }
        let lines = s.split(whereSeparator: \.isNewline).prefix(maxLines)
            .flatMap { amountsBroken(String($0), words: words).split(whereSeparator: \.isNewline) }
            .map { sentencesBroken(String($0), words: words) }
        return methodApart(lines, words: words).joined(separator: "\n")
    }

    /// `lines` with a method that arrived as one paragraph cut into its sentences, as a run-on English one is
    /// (2026-12-02): the one line after a steps heading.
    private static func methodApart(_ lines: [String], words: RecipeSourceWords?) -> [String] {
        guard let words, lines.count >= 2, let last = lines.last else { return lines }
        let heading = LanguagePack.folded(lines[lines.count - 2]).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        guard words.stepHeadings.contains(heading) else { return lines }
        return lines.dropLast() + RecipeMethodSteps.paragraph(last)
    }

    private static func headingRules(_ words: RecipeSourceWords?) -> [(String, String)] {
        guard let words else { return [] }
        let headings = alternatives(words.ingredientHeadings + words.stepHeadings)
        let openers = alternatives(words.servingOpeners), nouns = alternatives(words.servingNouns)
        let parts = alternatives(words.partOpeners)
        let serving = "(?:\\s+(?:" + openers + ")\\s+\\d+\\s+(?:" + nouns + "))"
        let before = "(?<![\\p{L}\\p{N}])"
        return [
            // A second copy in English: "… la sal. ENGLISH 🇺🇸 INGREDIENTS: …".
            ("\\s+((?:IN\\s+)?ENGLISH(?:\\s+VERSION)?|English\\s+version)\\b", "\n$1"),
            ("(?<![\\p{L}\\p{N}])(INGREDIENTS|Ingredients|INSTRUCTIONS|Instructions|DIRECTIONS|Directions|METHOD|Method)\\s*:\\s*", "\n$1:\n"),
            // With a colon or its servings, wherever it stands.
            // "Tiempo de preparación: 15 min" is a card's line.
            ("(?i)" + before + "(?<!tiempo de )(?<!tempo di )(?<!temps de )((?:" + headings + ")(?:" + serving + "\\s*:?|\\s*:))(?!" + RecipePostCaption.timeBehind + ")\\s*", "\n$1\n"),
            // Without one, only capitalised and before a bullet or an emoji, never in a sentence
            // ("Mescolare tutti gli ingredienti.").
            (before + "((?=\\p{Lu})(?i:" + headings + "))[ \\t]*(?=[-–—•▪·*\\n]|\\p{Extended_Pictographic})", "\n$1\n"),
            // A steps heading before its first sentence ("Zubereitung Den Ofen vorheizen …"), never after an article.
            ("(?<![\\p{L}\\p{N}])(?<!\\b(?:der|die|das|zur|fur|für|la|le|il|del|de|di|da|do)\\s)((?=\\p{Lu})(?i:" + alternatives(words.stepHeadings.filter { !lateStepHeadings.contains($0) }) + "))\\s+(?=\\p{Lu}\\p{Ll}+\\s+\\p{Ll})", "\n$1\n"),
            ("(?i)(?<=\\s)((?:" + parts + ")[ '’]\\p{L}[\\p{L} ]{1,28}:)\\s*", "\n$1\n")
        ]
    }

    /// The folded words as a pattern that also matches their accents.
    private static func alternatives(_ words: [String]) -> String {
        let accents: [Character: String] = ["a": "[aàáâãä]", "e": "[eèéêë]", "i": "[iìíîï]", "o": "[oòóôõö]", "u": "[uùúûü]", "c": "[cç]"]
        return words.sorted { $0.count > $1.count }.map { word in
            word.map { accents[$0] ?? NSRegularExpression.escapedPattern(for: String($0)) }.joined()
        }.joined(separator: "|")
    }

    /// A new sentence inside an ingredient line starts a line of its own, in a language where a capital
    /// shows it ("1 cucharada de vinagre Sirves los tacos con …"). Never straight after the amount, where
    /// a capital is the food's ("2 cucchiai Olio di oliva").
    private static func sentencesBroken(_ line: String, words: RecipeSourceWords?) -> String {
        guard let words, words.capitalStartsASentence else { return line }
        let candidate = RecipeLineText.replacing(#"(?<=\p{Ll}{2})\s+(?=\p{Lu}\p{Ll}*,?\s+\p{Ll}+\s+\p{Ll})"#, in: line, with: "\n", caseless: false)
        guard let first = candidate.split(whereSeparator: \.isNewline).first.map(String.init),
              ForeignRecipeLine.amount(of: prepared(first, words: words), words: words) != nil,
              namesAFood(first, words: words) else { return line }
        return candidate
    }

    /// Whether `line` holds a word beyond its amount and measure.
    private static func namesAFood(_ line: String, words: RecipeSourceWords) -> Bool {
        var folded = LanguagePack.folded(prepared(line, words: words))
        for word in (Array(words.measures.keys) + words.toTaste).sorted(by: { $0.count > $1.count })
        where ForeignRecipeLine.containsPhrase(word, in: folded) {
            folded = folded.replacingOccurrences(of: word, with: " ")
        }
        return folded.split { !$0.isLetter }.contains { $0.count > 2 }
    }

    /// A line of several amounts ("1 Avocado 0,5 Zitrone 100 g Schmand") broken before each one. Never
    /// after a word that holds the number to what came before ("mit 200 ml", "2 x 125 g", "1 à 2") or a
    /// comma, so a step that names amounts stays whole, and never before a time or a heat.
    static func amountsBroken(_ text: String, words: RecipeSourceWords?) -> String {
        let pattern = "(?<=[\\p{L}):])\\s+(?=" + ForeignRecipeLine.numberPattern + "\\s*\\p{L})"
        let held = RecipeSourceWords.holdingWords.union(words?.rangeWords ?? [])
        return text.split(whereSeparator: \.isNewline).map { line -> String in
            let pieces = RecipeLineText.replacing(pattern, in: String(line), with: "\n", caseless: false)
                .split(whereSeparator: \.isNewline).map(String.init)
            var joined: [String] = []
            // R2: bounded by the line's own pieces.
            for piece in pieces {
                let last = joined.last.map { LanguagePack.folded($0).split { !$0.isLetter }.last.map(String.init) ?? "" }
                let starts = ForeignRecipeLine.amount(of: prepared(piece, words: words), words: words) != nil
                if let last, held.contains(last) || !starts {
                    joined[joined.count - 1] += " " + piece
                } else {
                    joined.append(piece)
                }
            }
            let starting = joined.filter { ForeignRecipeLine.amount(of: prepared($0, words: words), words: words) != nil }.count
            return starting >= 2 ? joined.joined(separator: "\n") : String(line)
        }.joined(separator: "\n")
    }
}
