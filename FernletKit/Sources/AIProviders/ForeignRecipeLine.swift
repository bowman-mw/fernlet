// ForeignRecipeLine.swift
// AIProviders
//
// Recipes in another language (owner picks 2026-12-02, page CwAHZkSmw9LEzdagTYGxhg): the amount of one
// line, read from the line AS WRITTEN, so a translator never touches it. Checked on the real
// translators: they turned half a tablespoon into half a teaspoon and "1/4 cup" into words.
//
// 1. ``amount(of:words:)`` finds what a line states: "400 g tagliatelle", "2 EL Olivenöl",
//    "1 à 2 cuillères à soupe d'huile", "Spaghetti 320 g", "sale e pepe qb".
// 2. ``food(inTranslation:)`` takes the amount back off the translated line, leaving its food.
// 3. ``Amount/english(food:)`` puts the two together as the English line the recipe readers know.

import Foundation
import FernletDomainModel

/// One ingredient line of a recipe in another language. See the file header.
public nonisolated enum ForeignRecipeLine {
    /// The amount a line states, in the words the English readers know.
    public struct Amount: Equatable, Sendable {
        /// The number as it goes into the English line ("400", "1/2", "1-2"); empty for a measure with
        /// no number ("un filo d'olio").
        public var number: String
        /// The unit or measure in English ("g", "tbsp", "pinch"); empty for a bare count.
        public var unit: String
        /// The line uses the food to taste or as needed, and states no number.
        public var isToTaste: Bool
        /// The unit is a vessel of no fixed size, so the row is one to check.
        public var isAssumed: Bool
        /// The food in the recipe's own words, for a word table asked before the translator. Empty when
        /// the line's amount leaves it unclear.
        public var food = ""

        /// The English line for `food`: "1-2 tbsp olive oil", "salt and pepper to taste".
        public func english(food: String) -> String {
            if isToTaste { return food + " to taste" }
            return [number, unit, food].filter { !$0.isEmpty }.joined(separator: " ")
        }
    }

    /// Units written alike in every language Fernlet reads, and what each becomes; `factor` scales the
    /// number ("60 cl" is 600 ml). FROZEN matching inputs.
    static let sharedUnits: [String: (unit: String, factor: Double)] = [
        "g": ("g", 1), "kg": ("kg", 1), "mg": ("mg", 1), "ml": ("ml", 1), "l": ("l", 1), "cl": ("ml", 10), "dl": ("ml", 100)
    ]
    /// A number as recipes write it: "1 1/2", "1/2", "0,5", "1½".
    static let numberPattern = #"(?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:[.,]\d+)?[¼½¾⅓⅔⅛]?|[¼½¾⅓⅔⅛])"#
    /// Most words in a line whose last word is its count.
    static let maxBareTrailingWords = 6
    /// Most words in a line that states only "to taste", and in one that opens with a word like "etwas".
    static let maxToTasteWords = 9
    static let maxOpenedWords = 3
    /// Longest line read (R3).
    static let maxCharacters = RecipeWebImporter.maxImportedIngredientLineCharacters

    /// The amount `line` states, or nil when it states none. `words` nil reads numbers and
    /// `sharedUnits` only.
    public static func amount(of line: String, words: RecipeSourceWords?) -> Amount? {
        // Chinese has no spaces for these patterns to find: it is read apart (`ChineseRecipeText`).
        if words?.code == RecipeSourceWords.chinese.code { return ChineseRecipeText.amount(of: plain(line)) }
        return stated(in: plain(String(line.prefix(maxCharacters))), words: words)
    }

    /// The amount `text`, a plain line with spaces between its words, states.
    static func stated(in text: String, words: RecipeSourceWords?) -> Amount? {
        if let contained = containedAmount(text) { return contained }
        if let leading = leadingAmount(text, words: words) { return leading }
        if let trailing = trailingAmount(text, words: words) { return trailing }
        if let measure = measureWithNoNumber(text, words: words) { return measure }
        let folded = LanguagePack.folded(text)
        guard let words else { return nil }
        let count = folded.split(separator: " ").count
        if count <= maxOpenedWords, let opener = words.toTasteOpeners.first(where: { folded.hasPrefix($0 + " ") }) {
            return Amount(number: "", unit: "", isToTaste: true, isAssumed: false, food: String(folded.dropFirst(opener.count + 1)))
        }
        guard count <= maxToTasteWords, let phrase = words.toTaste.first(where: { containsPhrase($0, in: folded) }) else { return nil }
        // The table is asked for the food with the phrase off its end ("sal y pimienta al gusto").
        let food = folded.hasSuffix(phrase) ? String(folded.dropLast(phrase.count)) : ""
        return Amount(number: "", unit: "", isToTaste: true, isAssumed: false, food: food.trimmingCharacters(in: .whitespaces))
    }

    /// `line` without its bullet and any bracketed note at its front ("(Optionnel) ½ c. à café").
    static func plain(_ line: String) -> String {
        PastedRecipeReader.strippedBullet(line)
            .replacingOccurrences(of: #"^\([^)]*\)\s*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: - The amount

    /// "2 x 125 g Mozzarella" and "1 boîte de 400 g de tomates": the count times the weight each holds.
    private static func containedAmount(_ text: String) -> Amount? {
        let each = #"("# + numberPattern + #")\s*(kg|g|ml|cl|dl|l)\b\s*(?:(?:de|d|di|von)[\s'’]\s*)?(.*)$"#
        let times = #"^(\d+)\s*[x×]\s*"# + each
        let container = #"^(\d+)\s+\p{L}+\s+(?:de|da|di|von|mit|zu|je|à|a)\s+"# + each
        guard let groups = groups(of: times, in: text) ?? groups(of: container, in: text),
              let count = groups[1].flatMap(Double.init), let size = groups[2].flatMap(RecipeTranslationCheck.value),
              let unit = groups[3], let shared = sharedUnits[unit] else { return nil }
        return Amount(
            number: number(count * size * shared.factor), unit: shared.unit, isToTaste: false, isAssumed: false,
            food: groups[4] ?? "")
    }

    private static func leadingAmount(_ text: String, words: RecipeSourceWords?) -> Amount? {
        let range = rangePattern(words)
        let pattern = "^(" + numberPattern + ")(?:" + range + "(" + numberPattern + "))?\\s*(.*)$"
        guard let groups = groups(of: pattern, in: text), let first = groups[1] else { return nil }
        let rest = groups[3] ?? ""
        let unit = unit(opening: rest, words: words)
        guard unit != nil || rest.contains(where: \.isLetter) else { return nil }
        // "10 Minuten köcheln", "180 grados": a time or a heat, never an amount.
        let follower = LanguagePack.folded(rest).split { !$0.isLetter }.first.map(String.init) ?? ""
        guard unit != nil || !RecipeSourceWords.notAmountFollowers.contains(follower), !rest.hasPrefix("°"), !rest.hasPrefix("%") else { return nil }
        var found = amount(first: first, second: groups[2], unit: unit)
        found.food = rest.split(separator: " ").dropFirst(unit?.wordCount ?? 0).joined(separator: " ")
        return found
    }

    /// "Spaghetti 320 g", "Tuorli (di uova medie) 6", "醤油 大さじ2": the amount last. With no unit only
    /// a number after a word and a space counts, so a food's own number ("farina 00") never does.
    private static func trailingAmount(_ text: String, words: RecipeSourceWords?) -> Amount? {
        let pattern = #"^(.*\D)\s(\#(numberPattern))\s*([\p{L}.]*)$"#
        guard let groups = groups(of: pattern, in: text), let number = groups[2], groups[1]?.contains(where: \.isLetter) == true else { return nil }
        let word = groups[3] ?? ""
        if word.isEmpty {
            // "Tuorli 6", never the end of a sentence.
            guard text.split(separator: " ").count <= maxBareTrailingWords, !text.contains(". ") else { return nil }
            guard !number.hasPrefix("0") || number.contains(",") || number.contains(".") else { return nil }
            return named(groups[1], amount(first: number, second: nil, unit: nil))
        }
        guard let unit = unit(opening: word, words: words) else { return nil }
        return named(groups[1], amount(first: number, second: nil, unit: unit))
    }

    private static func named(_ food: String?, _ amount: Amount) -> Amount {
        var found = amount
        found.food = (food ?? "").trimmingCharacters(in: .whitespaces)
        return found
    }

    /// "un pizzico di sale", "filo d'olio": a measure with no number. One article at most before it.
    private static func measureWithNoNumber(_ text: String, words: RecipeSourceWords?) -> Amount? {
        guard let words else { return nil }
        let folded = LanguagePack.folded(text)
        let tokens = folded.split(separator: " ").prefix(4).map(String.init)
        // R2: the first two words only.
        for start in 0..<min(2, tokens.count) where start == 0 || tokens[0].count <= 4 {
            guard let measure = words.measures[tokens[start]], let english = byEyeWord(measure, of: folded),
                  tokens.count > start + 1 else { continue }
            return Amount(number: "1", unit: english, isToTaste: false, isAssumed: false)
        }
        return nil
    }

    /// The by-eye measure `measure` is in a line about `folded`, or nil.
    private static func byEyeWord(_ measure: RecipeSourceWords.Measure, of folded: String) -> String? {
        switch measure {
        case .word(let english): byEye.contains(english) ? english : nil
        case .wordOf(let english, let foods): foods.contains { containsPhrase($0, in: folded) } ? english : nil
        case .about: nil
        }
    }

    /// The English measures that mean an amount by eye: the only ones a line may state with no number.
    static let byEye: Set<String> = ["pinch", "drizzle", "splash", "handful", "bunch", "sprig", "knob"]

    /// A unit found at the front of the words after a number.
    private struct Unit {
        var english: String
        var factor = 1.0
        var isAssumed = false
        /// How many words of the line the unit took.
        var wordCount = 1
    }

    private static func unit(opening rest: String, words: RecipeSourceWords?) -> Unit? {
        let folded = LanguagePack.folded(rest)
        // Longest first, so "cuilleres a soupe" is read before a shorter word inside it.
        for word in (words?.measures.keys.sorted { $0.count > $1.count }) ?? [] where opens(folded, with: word) {
            switch words?.measures[word] {
            case .word(let english)?: return Unit(english: english, wordCount: Self.wordCount(of: word))
            case .wordOf(let english, let foods)?:
                guard foods.contains(where: { containsPhrase($0, in: folded) }) else { continue }
                return Unit(english: english, wordCount: Self.wordCount(of: word))
            case .about(let milliliters)?:
                return Unit(english: "ml", factor: milliliters, isAssumed: true, wordCount: Self.wordCount(of: word))
            case nil: continue
            }
        }
        for (word, shared) in sharedUnits where opens(folded, with: word) {
            return Unit(english: shared.unit, factor: shared.factor)
        }
        return nil
    }

    private static func wordCount(of phrase: String) -> Int { phrase.split(separator: " ").count }

    private static func opens(_ text: String, with word: String) -> Bool {
        guard text.hasPrefix(word) else { return false }
        guard let next = text.dropFirst(word.count).first else { return true }
        return !next.isLetter && !next.isNumber
    }

    private static func amount(first: String, second: String?, unit: Unit?) -> Amount {
        let scale = unit?.factor ?? 1
        let low = scaled(first, by: scale)
        var number = low
        if let second { number = low + "-" + scaled(second, by: scale) }
        // "2 etti": the unit carries its own number, so the count multiplies it.
        if let unit, let space = unit.english.firstIndex(of: " "), let each = Double(unit.english[..<space]) {
            return Amount(number: scaled(first, by: each), unit: String(unit.english[unit.english.index(after: space)...]),
                          isToTaste: false, isAssumed: false)
        }
        return Amount(number: number, unit: unit?.english ?? "", isToTaste: false, isAssumed: unit?.isAssumed ?? false)
    }

    /// `number` in the English readers' form (a decimal point), multiplied when `factor` is not 1.
    static func scaled(_ number: String, by factor: Double) -> String {
        let english = number.replacingOccurrences(of: ",", with: ".")
        guard factor != 1, let value = RecipeTranslationCheck.value(of: english) else { return english }
        return self.number(value * factor)
    }

    private static func number(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }

    private static func rangePattern(_ words: RecipeSourceWords?) -> String {
        let joined = (words?.rangeWords ?? []).map { NSRegularExpression.escapedPattern(for: $0) }
        // "a" also stands for an accented "à", as the tables are folded.
        let spoken = joined.flatMap { $0 == "a" ? ["a", "à"] : [$0] }
        return #"\s*(?:[-–]"# + (spoken.isEmpty ? "" : #"|\s(?i:"# + spoken.joined(separator: "|") + #")\s"#) + #")\s*"#
    }

    // MARK: - The food of a translated line

    /// English words an amount is written with, taken off a translated line. FROZEN matching inputs.
    static let englishMeasures = #"(?:tablespoons?|teaspoons?|tbsps?|tsps?|glass(?:es)?|cups?|cloves?|slices?|pieces?|bunch(?:es)?|pinch(?:es)?|handfuls?|sprigs?|splash|drizzle|dash|knob|packs?|packets?|grams?|kilograms?|millilit(?:er|re)s?|lit(?:er|re)s?|kg|mg|ml|cl|dl|g|l)"#

    /// Whether `line`, translated, states a measure the original's amount does not ("2 tablespoons of
    /// sugar" for a "2 c.à.s" no table knows): taking it off would leave two sugars.
    public static func statesAMeasure(_ line: String) -> Bool {
        plain(line).range(
            of: #"(?i)^(?:\#(numberPattern)|a|an|one)(?:\s*(?:to|or|[-–])\s*\#(numberPattern))?\s*\#(englishMeasures)\b"#,
            options: .regularExpression) != nil
    }

    /// The food a translated line names: the line without its amount, at either end, and without the
    /// words that say it is used to taste.
    public static func food(inTranslation line: String) -> String {
        var text = plain(line)
        let steps: [(String, String)] = [
            // "1 to 2 tablespoons of olive oil", "80 cl to 1 L of hot water"
            (#"(?i)^\#(numberPattern)\s*(?:\#(englishMeasures)\b\.?)?(?:\s*(?:to|or|[-–])\s*\#(numberPattern)\s*)?(?:\s*\#(englishMeasures)\b\.?)?\s*(?:of\s+)?"#, ""),
            // "a pinch of salt", "some parsley", "enough oil"
            (#"(?i)^(?:a|an|some|enough|a little|one|half an?)\s+(?:\#(englishMeasures)\s+of\s+)?"#, ""),
            (#"(?i)^\#(englishMeasures)\s+of\s+"#, ""),
            // "Spaghetti 320 g", "Mirin 1 teaspoon"
            (#"(?i)[\s,]+\#(numberPattern)\s*\#(englishMeasures)?\.?$"#, ""),
            (#"(?i)[\s,]*\(?\b(?:to taste|just enough|as needed|as desired|for serving|to serve|for garnish|quantum satis|q\.?b\.?)\)?\.?$"#, "")
        ]
        // R2: a fixed list.
        for (pattern, template) in steps {
            let next = text.replacingOccurrences(of: pattern, with: template, options: .regularExpression).trimmingCharacters(in: .whitespaces)
            if next.contains(where: \.isLetter) { text = next }
        }
        return text
    }

    // MARK: - Text

    static func containsPhrase(_ phrase: String, in folded: String) -> Bool {
        guard let range = folded.range(of: phrase) else { return false }
        let before = folded[..<range.lowerBound].last, after = folded[range.upperBound...].first
        return !(before?.isLetter ?? false) && !(after?.isLetter ?? false)
    }

    private static func groups(of pattern: String, in text: String) -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)) else { return nil }
        return (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
    }
}
