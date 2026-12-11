// RecipeLineForms.swift
// AIProviders
//
// How a line is typed, put the way the readers take it (2026-12-03): a food written as a tag behind its amount
// ("200 g #greekYogurt"), a copied link ("500 g [flour](https://…)"), dots between a food and its amount
// ("Flour ....... 500 g"), a mark no list uses in front of an amount ("° 2 eggs", "− 500 g flour"), and an emoji that is
// the food ("🧈 50g"). Nothing else of a line is touched, and a line put so once is the same put so again.
//
// Every word and pattern is a FROZEN matching input, never display copy:
// `LocalizationBoundaryTests.frozenRecipeLineForms` pins them.

import Foundation
import FernletDomainModel

/// A line as the readers take it. See the file header.
nonisolated enum RecipeLineForms {
    /// `text`, each of its lines put so.
    static func read(text: String) -> String {
        guard text.contains(where: { "#[.…".contains($0) || isMark($0) || RecipeLineText.isPictograph($0) }) else { return text }
        return text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { read(String($0)) }.joined(separator: "\n")
    }

    /// A wide gap between two fields of a card ("Blueberry Buckle          From the kitchen of: Jo", "Serves: 9       Oven: 375").
    static let wideGap = #"(?<=\S)(?:[ \x{00A0}]{5,}|\t+)(?=\S)"#
    /// A field with its label.
    static let field = #"^[\p{L}][\p{L} ]{1,24}:\s*\S|^(?:from|by)\s"#

    /// `text` with each line's fields on lines of their own.
    static func fields(text: String) -> String {
        guard text.contains("     ") || text.contains("\t") else { return text }
        return text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).flatMap { fields(String($0)) }.joined(separator: "\n")
    }

    /// `raw` as the fields a card sets side by side: a name or a label, a wide gap and another label. Any other line as it is,
    /// two columns of a list among them.
    static func fields(_ raw: String) -> [String] {
        guard raw.contains("     ") || raw.contains("\t"), raw.count <= RecipeCardLines.maxCharacters, !RecipeLineText.isNote(raw) else { return [raw] }
        let parts = RecipeLineText.replacing(wideGap, in: raw, with: "\u{1E}").split(separator: "\u{1E}").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 2, parts.allSatisfy({ !RecipeWebImporter.startsWithAmount($0) && $0.contains(where: \.isLetter) }), parts.dropFirst().allSatisfy({ RecipeLineText.has(field, in: $0) }) else { return [raw] }
        return parts
    }

    /// `line` put so.
    static func read(_ line: String) -> String {
        guard !RecipeLineText.isNote(line) else { return line }
        let tagged = foodTags(line)
        guard !RecipeLineText.isProse(tagged) else { return tagged }
        return emojiFood(unled(unmarked(unlinked(unbolded(tagged)))))
    }

    // MARK: - Tags

    /// Words behind which a tag is a word of the line ("Stir in the #oats", "1 cup of #oats").
    static let tagLeads: Set<String> = ["of", "the", "with", "some", "your", "de", "la", "el", "los", "las", "con"]
    /// How a food is described before its name: a tag behind only these is the food ("200 g plain #flour").
    static let describers: Set<String> = [
        "plain", "strong", "white", "brown", "dark", "light", "fresh", "frozen", "dried", "dry", "ground", "raw", "cooked", "chopped", "whole", "skinless", "boneless", "greek", "unsalted", "salted", "smoked", "large", "small", "medium", "ripe",
        "organic", "extra", "virgin", "red", "green", "yellow", "black", "big", "low-fat", "fat-free", "grated", "sliced", "diced", "minced", "shredded", "melted", "softened", "vanilla", "chocolate"
    ]
    /// A tag: its word, and the marks behind it.
    static let tag = #"^#(\p{L}[\p{L}\p{N}_]*)([.,;:)!]*)$"#
    /// Every unit's spelling, in either language.
    private static let units = RecipePostCaption.unitWords(languages: InputLanguages([.english, .spanish]))
    /// Most words of a line or a run-on caption looked through (R2).
    static let maxTokens = 1_200

    /// `line` with each tag that is a word of it without its mark. A tag behind a food is a tag.
    private static func foodTags(_ line: String) -> String {
        guard line.contains("#") else { return line }
        var tokens = line.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard tokens.count <= maxTokens else { return line }
        var words: [String] = []
        for index in tokens.indices {
            if let found = RecipeLineText.groups(tag, in: tokens[index]), let word = found[1], isFood(behind: words, ahead: tokens[(index + 1)...]) {
                tokens[index] = spaced(word) + (found[2] ?? "")
            }
            if !tokens[index].isEmpty { words.append(tokens[index]) }
        }
        return tokens.joined(separator: " ")
    }

    /// Whether a tag behind `words` is a word of the line: behind an amount and what only describes a food, behind a word
    /// that leads on, or over the amount that ends the line.
    private static func isFood(behind words: [String], ahead: ArraySlice<String>) -> Bool {
        guard let last = words.last else {
            let amount = ahead.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "-–—: "))
            return RecipeTwoAmounts.isAmountAlone([amount], languages: .current)
        }
        if tagLeads.contains(LanguagePack.folded(last)) { return true }
        let own = words.reversed().prefix { describers.contains(LanguagePack.folded($0)) }.count
        let before = Array(words.dropLast(own).suffix(2))
        guard let nearest = before.last else { return false }
        // "Fat: 18g #mealprep": a label's figure.
        let figure = RecipePostCaption.opensWithNumber(nearest) ? 1 : 2
        if let label = words.dropLast(own + figure).last, RecipeLineNoise.macroWords.contains(RecipePostCaption.bare(label)) { return false }
        if RecipePostCaption.opensWithNumber(nearest) {
            // "200g", and a bare count that opens the line ("1 #banana").
            let glued = RecipePostCaption.bare(String(nearest.drop { RecipePostCaption.isNumberCharacter($0) }))
            return glued.isEmpty ? words.count - own <= 2 && words.dropLast(own + 1).allSatisfy { !$0.contains(where: \.isLetter) } : units.contains(glued)
        }
        return before.count == 2 && RecipePostCaption.opensWithNumber(before[0]) && units.contains(RecipePostCaption.bare(nearest))
    }

    /// A tag's word with a space where its capitals say one stands ("greekYogurt").
    private static func spaced(_ word: String) -> String {
        RecipeLineText.replacing(#"(?<=\p{Ll})(?=\p{Lu})|_"#, in: word, with: " ", caseless: false)
    }

    // MARK: - Links, dots and marks

    /// Marks of bold or code around an amount or a food, with more of the line behind or before ("**100 g** sugar").
    static let bold = #"(?:\*\*|__|`)([\d½¼¾⅓⅔⅛][^*_`\n]{0,40}?)(?:\*\*|__|`)(?=\s*\p{L})"#

    private static func unbolded(_ line: String) -> String {
        guard line.contains(where: { "*_`".contains($0) }) else { return line }
        return RecipeLineText.replacing(bold, in: line, with: "$1")
    }

    /// A copied link, and a food in square brackets behind its amount.
    static let link = #"\[([^\[\]\n]{1,80})\]\([^()\s]{0,300}\)"#
    static let bracketed = #"^(\W{0,3}[\d½¼¾⅓⅔⅛][^\[\]]{0,40})\[(\p{L}[^\[\]]{1,40})\]"#

    private static func unlinked(_ line: String) -> String {
        guard line.contains("[") else { return line }
        return RecipeLineText.replacing(bracketed, in: RecipeLineText.replacing(link, in: line, with: "$1"), with: "$1$2")
    }

    /// Dots between a food and the amount that ends its line.
    static let leaders = #"^(\W{0,3}\p{L}[^.…\d]{0,40}?)\s?:?(?:(?:\s?[.…]){2,}|…|\s\.)\s?((?:\d|[½¼¾⅓⅔⅛])[^.…]{0,24})$"#

    private static func unled(_ line: String) -> String {
        guard line.contains(where: { $0 == "." || $0 == "…" }), let found = RecipeLineText.groups(leaders, in: line), let food = found[1], let amount = found[2],
              PastedRecipeReader.wordCount(food) <= PastedRecipeReader.maxFoodWords, PastedRecipeReader.wordCount(amount) <= 3, !RecipeLineNoise.isTime(amount) else { return line }
        return food + " - " + amount
    }

    /// Marks that mean something in front of an amount: about, more or less than, money, a tag, a bracket.
    static let meaningMarks: Set<Character> = ["~", "<", ">", "±", "×", "÷", "$", "€", "£", "¥", "(", "+", "&", "@", "%", "/", ",", "¿", "¡", "≈", "≥", "≤", "…", "’"]
    /// Marks typed with a space behind them only.
    static let spacedMarks: Set<Character> = ["=", "^", "\"", "“", "[", ":", ";", "!", "?", "\\", "`", "#", ".", "'", ")"]

    /// Whether a character is a mark in front of an amount that no list is known to use.
    private static func isMark(_ character: Character) -> Bool {
        if "ºª".contains(character) { return true }
        return !character.isLetter && !character.isNumber && !character.isWhitespace && !RecipeLineText.bulletMarks.contains(character)
            && !RecipeLineText.isPictograph(character) && !RecipeLineText.isTrimming(character) && !meaningMarks.contains(character) && character != RecipeLineText.noteMark
    }

    /// A letter that counts the lines of a list ("a) 1 lb rotini").
    static let lettered = #"^\(?[a-z]\)\s+(?=[\d½¼¾⅓⅔⅛])"#

    private static func unmarked(_ line: String) -> String {
        if line.prefix(3).contains(")") { return RecipeLineText.replacing(lettered, in: line, with: "") }
        guard let first = line.first, isMark(first) else { return line }
        let rest = line.dropFirst()
        guard !spacedMarks.contains(first) || rest.first == " " else { return line }
        let text = rest.drop { $0 == " " }
        return text.first.map { $0.isNumber } ?? false ? String(text) : line
    }

    // MARK: - Emoji

    /// Emoji of foods, as the ranges they stand in, and those of them that are no food.
    static let foodEmoji: [ClosedRange<UInt32>] = [0x1F32D...0x1F37B, 0x1F950...0x1F96F, 0x1F9C0...0x1F9CB, 0x1FAD0...0x1FADF, 0x1F413...0x1F414, 0x1F41F...0x1F420]
    static let noFoodEmoji: Set<UInt32> = [0x1F331, 0x1F332, 0x1F333, 0x1F334, 0x1F335, 0x1F337, 0x1F338, 0x1F339, 0x1F33A, 0x1F33B, 0x1F33C, 0x1F33F, 0x1F340, 0x1F341, 0x1F342, 0x1F343, 0x1F374, 0x1F944, 0x1F961, 0x1F962, 0x1F963, 0x1F964]
    /// An emoji alone before an amount.
    static let pictured = #"^\W{0,2}?([\x{1F300}-\x{1FAFF}]\x{FE0F}?)\s?[-–—:]?\s?(?:[x×]\s?)?((?:\d|[½¼¾⅓⅔⅛])[\d\s./½¼¾⅓⅔⅛]*)\s?(\p{L}{0,12})\.?$"#

    /// An emoji alone before a measure by eye.
    static let picturedByEye = #"^\W{0,2}?([\x{1F300}-\x{1FAFF}]\x{FE0F}?)\s?[-–—:]?\s?((?:an?\s)?(?:pinch|dash|handful|splash|drizzle|knob|squeeze|sprinkle|pizca|chorrito|puñado))$"#

    /// "🧈 50g" as "50g 🧈": an emoji of a food alone before its amount is the food.
    private static func emojiFood(_ line: String) -> String {
        guard line.contains(where: { RecipeLineText.isPictograph($0) }), let found = RecipeLineText.groups(pictured, in: line) ?? RecipeLineText.groups(picturedByEye, in: line), let emoji = found[1], let amount = found[2]?.trimmingCharacters(in: .whitespaces),
              let scalar = emoji.unicodeScalars.first?.value, foodEmoji.contains(where: { $0.contains(scalar) }), !noFoodEmoji.contains(scalar) else { return line }
        let unit = found.count > 3 ? found[3] ?? "" : ""
        guard unit.isEmpty || units.contains(LanguagePack.folded(unit)) else { return line }
        return [amount, unit, emoji].filter { !$0.isEmpty }.joined(separator: " ")
    }
}
