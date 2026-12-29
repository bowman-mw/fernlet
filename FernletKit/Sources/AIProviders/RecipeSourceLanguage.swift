// RecipeSourceLanguage.swift
// AIProviders
//
// Which language a recipe is written in, and what that means for reading it (owner picks 2026-12-02).
// Judged on the recipe's own lines, the ones with an amount first: a German list under an English
// sign-off is German, and English prose around "spaghetti alla carbonara" stays English. Unsure means
// the recipe is left alone.

import Foundation
import NaturalLanguage
import FernletDomainModel

/// Finds a recipe's language and what has to be translated. See the file header.
public nonisolated enum RecipeSourceLanguage {
    /// The least confidence a language is taken with.
    static let leastConfidence = 0.75
    /// The fewest letters judged; a shorter text is too little to tell by.
    static let fewestLetters = 24
    /// Most lines judged (R2) and most characters (R3).
    static let maxLines = 200
    static let maxCharacters = 4_000

    /// The language `text` is written in ("it", "pt", "zh-Hans"), or nil when it can't be told.
    public static func detect(in text: String) -> String? {
        let lines = text.split(whereSeparator: \.isNewline).prefix(maxLines).map(String.init)
        let amounts = lines.filter { $0.contains(where: \.isNumber) && $0.count <= ForeignRecipeLine.maxCharacters }
        let whole = language(of: lines.joined(separator: "\n"))
        guard let found = language(of: amounts.joined(separator: "\n")) ?? whole else { return nil }
        // A list of foreign foods under prose in another language ("2 avocados, 1 cup queso fresco") is
        // that other language's, unless the list measures in its own ("2 EL", "1 cucchiaio").
        if whole.map(base) != base(found), !measuresInItsOwn(amounts, language: found) { return nil }
        return base(found) != "en" && measuresInEnglish(amounts) ? nil : found
    }

    /// Words only an English list measures or prepares with. FROZEN matching inputs. A short English list
    /// of foreign foods ("2 aubergines, 3 courgettes, 1 tbsp herbes de provence") reads as French without
    /// them.
    static let englishMeasureWords: Set<String> = [
        "tbsp", "tbsps", "tsp", "tsps", "cup", "cups", "tablespoon", "tablespoons", "teaspoon", "teaspoons",
        "lb", "lbs", "cloves", "chopped", "diced", "minced", "sliced"
    ]
    /// The share of amount lines with such a word that makes a list English, or too mixed to tell.
    static let englishShare = 0.2

    private static func measuresInItsOwn(_ lines: [String], language: String) -> Bool {
        guard let words = RecipeSourceWords.words(for: language) else { return false }
        return lines.contains { line in
            let folded = LanguagePack.folded(line)
            return words.measures.keys.contains { $0.count > 1 && ForeignRecipeLine.containsPhrase($0, in: folded) }
        }
    }

    private static func measuresInEnglish(_ lines: [String]) -> Bool {
        let english = lines.filter { line in
            line.lowercased().split { !$0.isLetter }.contains { englishMeasureWords.contains(String($0)) }
        }
        return !lines.isEmpty && Double(english.count) >= englishShare * Double(lines.count)
    }

    private static func language(of text: String) -> String? {
        // Tags, links and numbers say nothing about the language, and unit marks look like English.
        let words = String(text.prefix(maxCharacters))
            .replacingOccurrences(of: #"[#@]\S+|https?://\S+|[\d¼½¾⅓⅔⅛]+(?:[.,/]\d+)?\s*(?:kg|mg|ml|cl|dl|g|l)?\b"#, with: " ", options: .regularExpression)
        guard words.filter(\.isLetter).count >= (RecipeTranslationCheck.isUnspaced(words) ? fewestLetters / 3 : fewestLetters) else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(words)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first, best.value >= leastConfidence else { return nil }
        return best.key.rawValue
    }

    /// The language part of an identifier ("es" of "es-MX").
    public static func base(_ identifier: String) -> String {
        Locale(identifier: identifier).language.languageCode?.identifier.lowercased() ?? identifier.lowercased()
    }
}

/// What a recipe in `source` needs before the readers can read it and the person can.
public nonisolated struct RecipeTranslationPlan: Equatable, Sendable {
    /// The language the recipe is written in.
    public let source: String
    /// The localization the app is showing ("en", "es-MX"), which the name and steps are read in.
    public let display: String

    /// A plan for a recipe in `source` shown in `display`.
    public init(source: String, display: String) {
        self.source = source
        self.display = display
    }

    /// The localization a display language is asked of the translator in. Spain's copy is `es` in
    /// Fernlet and Spanish for Spain in Apple's list; `es-419` mirrors Mexico's copy, so it is asked for
    /// as Mexico's.
    public var displayForTranslator: String {
        switch display {
        case "es": "es-ES"
        case "es-419": "es-MX"
        default: display
        }
    }

    /// Foods are matched in English, so any other source has its ingredient lines put into English. The
    /// app's own language is not another: the readers know its words (`LanguagePack`), food names included.
    public var translatesForMatching: Bool { RecipeSourceLanguage.base(source) != "en" && translatesForReading }
    /// The person reads the name and steps in the app's language.
    public var translatesForReading: Bool { RecipeSourceLanguage.base(source) != RecipeSourceLanguage.base(display) }
    /// Whether anything is translated at all.
    public var isNeeded: Bool { translatesForReading }
    /// Whether the name and steps are read in a language other than the one foods are matched in.
    public var readsInAnotherLanguage: Bool { RecipeSourceLanguage.base(display) != "en" }

    /// The plan for `text`, or nil when its language can't be told or nothing needs translating.
    ///
    /// - Parameter text: The recipe's text as it came.
    /// - Parameter localizations: The app's resolved localizations, best first. Nothing here names a
    ///   language Fernlet ships, so a new localization needs no change.
    public static func plan(for text: String, localizations: [String] = Bundle.main.preferredLocalizations) -> RecipeTranslationPlan? {
        guard let source = RecipeSourceLanguage.detect(in: text) else { return nil }
        let plan = RecipeTranslationPlan(source: source, display: localizations.first ?? "en")
        return plan.isNeeded ? plan : nil
    }
}
