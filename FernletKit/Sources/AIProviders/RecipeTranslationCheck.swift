// RecipeTranslationCheck.swift
// AIProviders
//
// Whether a translated line may be trusted (owner pick 3, 2026-12-02: only a row that fails a check is
// marked Check). Two tests, both in code:
//
// 1. Every number in the line as written is in its translation, and no other ("375°F" came back as
//    "190°C" in Mexican Spanish).
// 2. The translation, translated back, still says most of what the line said. On the real translator
//    this caught "spark" for "sal y pimienta", "pillow" for guanciale and cream cheese for Schmand. It
//    cannot catch every slip: walnut written as pecan comes back as a walnut.

import Foundation
import FernletDomainModel

/// The checks on one translated line. See the file header.
public nonisolated enum RecipeTranslationCheck {
    /// Why a translated line is one to check.
    public enum Doubt: Equatable, Sendable {
        /// Its numbers are not the line's own.
        case numbers
        /// Translated back, it does not say what the line said.
        case meaning
    }

    /// The share of a line's words that must come back, for a language that writes spaces, and the
    /// share of its characters for one that does not.
    static let wordsKept = 0.6
    static let charactersKept = 0.7
    /// Letters of a word compared: endings differ between two wordings of one thing.
    static let stemLength = 4
    /// Most numbers and words compared (R2).
    static let maxTokens = 200

    /// What makes `translation` of `line` one to check, or nil. `back` is the translation translated
    /// back, or nil when it was not asked for (then only the numbers are compared).
    public static func doubt(line: String, translation: String, back: String?) -> Doubt? {
        guard numbers(in: line) == numbers(in: translation) else { return .numbers }
        guard let back else { return nil }
        return saysTheSame(line, back) ? nil : .meaning
    }

    /// Whether `translation` states the numbers of `sentence`, for a name or a step. A sentence may say
    /// "a fork" for "1 fourchette" and "two eggs" for "2 œufs", so ones are passed over and small numbers
    /// count as words too.
    public static func keepsNumbers(_ sentence: String, _ translation: String) -> Bool {
        spokenNumbers(in: sentence) == spokenNumbers(in: translation)
    }

    /// Number words of the languages recipes are shown and arrive in. FROZEN matching inputs, folded;
    /// "one" and its like are left out, because they are articles in most of these.
    static let numberWords: [String: Double] = [
        "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "twelve": 12,
        "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "siete": 7, "ocho": 8, "nueve": 9, "diez": 10, "doce": 12,
        "due": 2, "tre": 3, "quattro": 4, "cinque": 5, "sei": 6, "sette": 7, "otto": 8, "dieci": 10, "dodici": 12,
        "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "sept": 7, "huit": 8, "neuf": 9, "dix": 10, "douze": 12,
        "zwei": 2, "drei": 3, "vier": 4, "funf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9, "zehn": 10, "zwolf": 12,
        "dois": 2, "duas": 2, "quatro": 4, "sete": 7, "oito": 8, "nove": 9, "dez": 10, "doze": 12
    ]

    private static func spokenNumbers(in text: String) -> [Double] {
        let words = LanguagePack.folded(text).split { !$0.isLetter }.prefix(maxTokens).compactMap { numberWords[String($0)] }
        return (numbers(in: text) + words).filter { $0 != 1 }.sorted()
    }

    /// The numbers `text` states, in order, however each language writes them ("0,5" and "0.5", "½" and
    /// "1/2" are one number). A full-width digit is its plain one.
    public static func numbers(in text: String) -> [Double] {
        let folded = RecipeWebImporter.foldingVulgarFractions(text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text)
            .replacingOccurrences(of: #"(?<![\d.,])(\d{1,3}),(\d{3})(?![\d])"#, with: "$1$2", options: .regularExpression)
        guard let regex = try? NSRegularExpression(pattern: #"\d+\s+\d+/\d+|\d+/\d+|\d+(?:[.,]\d+)?"#) else { return [] }
        return regex.matches(in: folded, range: NSRange(folded.startIndex..<folded.endIndex, in: folded)).prefix(maxTokens)
            .compactMap { Range($0.range, in: folded).map { String(folded[$0]) } }
            .compactMap { value(of: $0) }
            .sorted()
    }

    /// What one written number is worth ("1 1/2", "0,5", "1½"), or nil when it is not a number.
    static func value(of text: String) -> Double? {
        let parts = RecipeWebImporter.foldingVulgarFractions(text.replacingOccurrences(of: ",", with: "."))
            .split(separator: " ").prefix(2)
        let values = parts.compactMap { part -> Double? in
            let sides = part.split(separator: "/").compactMap { Double($0) }
            if sides.count == 2, part.contains("/") { return sides[1] == 0 ? nil : sides[0] / sides[1] }
            return Double(part)
        }
        guard !parts.isEmpty, values.count == parts.count else { return nil }
        return values.reduce(0, +)
    }

    /// Whether enough of `line`'s words are in `back`. A line of short words only ("olio") must come
    /// back whole.
    static func saysTheSame(_ line: String, _ back: String) -> Bool {
        let original = stems(line), returned = stems(back)
        if original.isEmpty {
            let a = characters(line), b = characters(back)
            guard !a.isEmpty else { return true }
            return Double(a.intersection(b).count) / Double(a.count) >= charactersKept
        }
        return Double(original.intersection(returned).count) / Double(original.count) >= wordsKept
    }

    /// The first letters of each longer word of `text`; empty for a language written without spaces.
    private static func stems(_ text: String) -> Set<String> {
        guard text.unicodeScalars.contains(where: { $0.properties.isAlphabetic }), !isUnspaced(text) else { return [] }
        return Set(LanguagePack.folded(text).split { !$0.isLetter }.prefix(maxTokens)
            .filter { $0.count > 3 }.map { String($0.prefix(stemLength)) })
    }

    private static func characters(_ text: String) -> Set<Character> {
        // A unit's own letters ("200g") come back whatever the food became.
        Set(LanguagePack.folded(text).filter { $0.isLetter && !($0.isASCII && isUnspaced(text)) })
    }

    /// Whether `text` is written in a script that puts no spaces between words.
    static func isUnspaced(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) || (0x0E00...0x0E7F).contains($0.value) }
    }
}
