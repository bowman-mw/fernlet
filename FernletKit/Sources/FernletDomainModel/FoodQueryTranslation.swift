//
//  FoodQueryTranslation.swift
//  FernletDomainModel
//
//  Reads typed food text in the app's language as the English words the catalog is named in
//  (localization plan §5.3, owner 2026-12-02).
//

import Foundation

/// Reads a food text in an active language beyond English as the catalog's English words:
/// "arroz con pollo asado" → "rice with chicken roasted".
///
/// The catalog's names, its index and every ranking rule ("the plain rice first") are English, so a
/// Spanish word is translated on the way in and the same engine answers it. The text itself is never
/// changed: a meal is named as typed, a recipe line keeps its words, and an English-only app never
/// reaches a table (``InputLanguages``), so nothing about it changes.
///
/// Stateless and pure; R2: one pass over at most `maximumWords` words.
public nonisolated enum FoodQueryTranslation {
    /// The most words read; the rest of a longer text is left as typed.
    static let maximumWords = 48
    /// The shortest word part a half-typed word is completed from.
    static let minimumCompletionLength = 4

    /// What a text read as.
    public struct Reading: Equatable, Sendable {
        /// The text in the catalog's words, the ones no table knows left as typed.
        public let english: String
        /// ``english`` without the words no table knows; equal to it when every word was read. Empty
        /// when nothing else is left.
        public let readWords: String
        /// Whether the only word read was completed from its first letters ("poll" as "pollo"), so it
        /// is a guess about a word still being typed.
        public let isCompletion: Bool
    }

    /// `text` in the catalog's English, or nil when no active language's table knows any of its words
    /// (then it is searched as typed).
    ///
    /// - Parameter text: What was typed or written.
    /// - Parameter languages: The active languages, whose packs are tried in order.
    /// - Parameter completing: Whether the last word may still be being typed, and so be read from its
    ///   first letters when nothing else in the text is known. A typed search passes true.
    public static func reading(
        of text: String, completing: Bool = false, languages: InputLanguages = .current
    ) -> Reading? {
        // R2: bounded by the active packs. The first pack that knows a word reads the text.
        for pack in languages.packs {
            let words = pack.foodWords.words(inRegion: languages.foodRegion(of: pack))
            // Chinese is typed without spaces: its words are cut apart first (`ChineseTextSpacing`).
            let typed = LanguagePack.folded(languages.spaced(text, splittingFoods: true)).split(separator: " ").map(String.init)
            // The same words with their marks kept, for the readings that depend on them.
            let spelled = text.precomposedStringWithCanonicalMapping.lowercased()
                .split(whereSeparator: \.isWhitespace).map(String.init)
            if let reading = reading(of: typed, spelled: spelled, in: words, pack: pack) { return reading }
            if completing, let guess = completionReading(of: typed, words: words, pack: pack, languages: languages) {
                return guess
            }
        }
        return nil
    }

    /// ``reading(of:completing:languages:)``'s English, or `text` itself.
    public static func english(for text: String, languages: InputLanguages = .current) -> String {
        reading(of: text, languages: languages)?.english ?? text
    }

    /// A food phrase in a KNOWN language, whatever the app runs in ("es", "es-MX"), in the catalog's
    /// English; nil when Fernlet has no table for that language or knows none of the words. For text
    /// whose language was detected, such as a recipe imported from another country.
    public static func english(forFood phrase: String, inLanguage identifier: String) -> String? {
        guard let language = FernletLanguage(identifier: identifier), language != .english else { return nil }
        return reading(of: phrase, languages: InputLanguages([language], localization: identifier))?.english
    }

    /// A whole typed meal in English, read item by item where the meal splitter splits it. Nil when
    /// nothing in it was read.
    public static func meal(_ description: String, languages: InputLanguages = .current) -> MealReading? {
        guard !languages.packs.isEmpty else { return nil }
        let items = MealItemSplitter.items(from: description, languages: languages)
        // R2: bounded by the description's items.
        let readings = items.map { reading(of: $0, languages: languages)?.english }
        guard readings.contains(where: { $0 != nil }) else { return nil }
        return MealReading(english: zip(items, readings).map { $1 ?? $0 }, typed: items)
    }

    /// A typed meal read in English, item by item.
    public struct MealReading: Equatable, Sendable {
        /// Each item in the catalog's words (as typed, for one no table knows).
        let english: [String]
        /// The same items as typed.
        let typed: [String]

        /// The whole meal in the catalog's words, its items joined by "and".
        public var text: String { english.joined(separator: " and ") }

        /// The words the person typed for an English item a resolver names, matched through `spelling`,
        /// the rewrite the resolver applied to ``text`` ("2 Eggs" → "dos huevos"); the item itself when
        /// it was not one of these.
        public func typed(for item: String, spelling: (String) -> String = { $0 }) -> String {
            let sought = item.lowercased()
            // R2: bounded by the meal's items.
            for (read, original) in zip(english, typed) where spelling(read).lowercased() == sought { return original }
            return item
        }
    }

    // MARK: - Reading

    /// `typed` read phrase by phrase, the longest first; nil when no phrase is known but function words
    /// ("de", "con").
    private static func reading(
        of typed: [String], spelled: [String], in words: [String: String], pack: LanguagePack
    ) -> Reading? {
        let marks = spelled.count == typed.count ? spelled : typed
        var english: [String] = []
        var read: [String] = []
        var isRead = false
        var index = 0
        while index < typed.count {
            guard index < maximumWords, let match = phrase(at: index, of: typed, spelled: marks, in: words, pack: pack) else {
                english.append(typed[index])
                if typed[index].contains(where: \.isNumber) { read.append(typed[index]) }
                index += 1
                continue
            }
            if !match.value.isEmpty {
                isRead = isRead || !FoodItemSearch.isFunctionWord(match.value)
                english.append(match.leading + match.value + match.trailing)
                read.append(match.leading + match.value + match.trailing)
            }
            index += match.length
        }
        guard isRead, !english.isEmpty else { return nil }
        return Reading(english: english.joined(separator: " "), readWords: read.joined(separator: " "), isCompletion: false)
    }

    /// A phrase found in the table: its English, how many typed words it covers and the punctuation
    /// around it ("pollo," keeps its comma).
    private struct Match {
        let value: String
        let length: Int
        let leading: String
        let trailing: String
    }

    private static func phrase(
        at index: Int, of typed: [String], spelled: [String], in words: [String: String], pack: LanguagePack
    ) -> Match? {
        let longest = min(FoodWordTable.maximumPhraseWords, typed.count - index)
        guard longest > 0 else { return nil }
        for length in stride(from: longest, through: 1, by: -1) {
            let slice = Array(typed[index..<index + length])
            let edges = trimmed(slice)
            let own = trimmed(Array(spelled[index..<index + length])).words.joined(separator: " ")
            if let value = pack.foodWords.marked[own] {
                return Match(value: value, length: length, leading: edges.leading, trailing: edges.trailing)
            }
            for key in keys(for: edges.words, pack: pack) {
                if let value = words[key] {
                    return Match(value: value, length: length, leading: edges.leading, trailing: edges.trailing)
                }
            }
        }
        return nil
    }

    /// `slice` without the punctuation before its first word and after its last.
    private static func trimmed(_ slice: [String]) -> (words: [String], leading: String, trailing: String) {
        var words = slice
        let opening = words[0].prefix { !$0.isLetter && !$0.isNumber }
        words[0] = String(words[0].dropFirst(opening.count))
        let last = words.count - 1
        let closing = String(words[last].reversed().prefix { !$0.isLetter && !$0.isNumber }.reversed())
        words[last] = String(words[last].dropLast(closing.count))
        return (words, String(opening), closing)
    }

    /// The table keys `words` may be under: as typed, with the last word singular, with every word
    /// singular ("patatas fritas" under "patata frita").
    private static func keys(for words: [String], pack: LanguagePack) -> [String] {
        var keys = [words.joined(separator: " ")]
        guard let last = words.last, !last.isEmpty else { return keys }
        for form in pack.singularForms(of: last) {
            keys.append((words.dropLast() + [form]).joined(separator: " "))
        }
        if words.count > 1 {
            // Each word's own plural rule: the first reading of every word, then the last ("verdes" is
            // "verd" by one rule and "verde" by the next).
            keys.append(words.map { pack.singularForms(of: $0).first ?? $0 }.joined(separator: " "))
            keys.append(words.map { pack.singularForms(of: $0).last ?? $0 }.joined(separator: " "))
        }
        return keys
    }

    /// The reading of a text whose one known word is its last, still being typed.
    private static func completionReading(
        of typed: [String], words: [String: String], pack: LanguagePack, languages: InputLanguages
    ) -> Reading? {
        guard typed.count <= maximumWords, let last = typed.last, last.count >= minimumCompletionLength,
              let key = pack.foodWords.completion(of: last, inRegion: languages.foodRegion(of: pack)),
              let value = words[key], !value.isEmpty else { return nil }
        let english = (typed.dropLast() + [value]).joined(separator: " ")
        return Reading(english: english, readWords: value, isCompletion: true)
    }
}
