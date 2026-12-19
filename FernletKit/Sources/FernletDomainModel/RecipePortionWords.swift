// RecipePortionWords.swift
// FernletDomainModel
//
// The drawn half of a recipe amount's word (2026-12-18). A recipe line saves what it was counted in as a frozen English
// token: a `RecipeUnit` raw value ("cup", "each") or a portion label ("clove", "medium stalk", "cup, sliced"), which is
// saved, synced, shared and matched when the line re-opens. This is the one place that turns such a token into the word a
// screen draws; nothing it returns is ever saved, matched or sent.
//
// The words are in the string catalog, by the tokens of RecipePortionWords+Table.swift. In a language that has none, and
// for a token no row knows (USDA's longer phrases, a word the person wrote), the token is drawn as it was saved.

import Foundation

/// The word a screen draws for a recipe line's unit or portion token: "clove" is "diente" or "dientes" in Spanish.
///
/// Display only. ``RecipeHouseholdMeasure/label``, ``RecipePortionOption/label`` and ``RecipeIngredient/unit`` keep the
/// token.
public nonisolated enum RecipePortionWords {
    /// A frozen token and what a screen draws for it, for one and for more than one.
    struct Word: Sendable {
        /// The frozen English the token is matched by.
        let token: String
        /// Drawn after 1 or less.
        let one: LocalizedStringResource
        /// Drawn after more than 1.
        let many: LocalizedStringResource

        init(_ token: String, one: LocalizedStringResource, many: LocalizedStringResource) {
            self.token = token
            self.one = one
            self.many = many
        }

        /// A word that is the same for one and for more.
        init(_ token: String, _ both: LocalizedStringResource) {
            self.init(token, one: both, many: both)
        }
    }

    /// A piece of a token as it is drawn, and whether the language has a word of its own for it.
    private struct Drawn {
        let text: String
        let isTranslated: Bool
    }

    /// The most comma-separated pieces of a token that are read (Rule 2); a longer one is drawn as it is.
    static let maxPieces = 6

    /// Units written as a symbol: the same in every language, alone or before a qualifier ("ml chopped").
    static let symbols: Set<String> = ["mg", "g", "kg", "ml", "l", "oz", "lb", "fl oz"]

    private static let nouns: [String: Word] = byToken(measures + produce + packs + shapes + sizes)
    private static let qualifiersByToken: [String: Word] = byToken(qualifiers)

    private static func byToken(_ words: [Word]) -> [String: Word] {
        Dictionary(words.map { ($0.token.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Whether a number is one as it is written, or less: "0.5 taza", "1 taza", "1.5 tazas".
    public static func readsAsOne(_ count: Double) -> Bool { count < 1.005 }

    /// `token` as a screen draws it after `count`, or `token` itself when the app's language has no word for it.
    ///
    /// - Parameters:
    ///   - token: A line's unit, or a portion's label.
    ///   - count: The number drawn before it, so that the noun agrees.
    ///   - locale: The language the words are read in; the app's own when nil.
    public static func shown(_ token: String, count: Double, locale: Locale? = nil) -> String {
        translated(token, count: count, locale: locale) ?? token
    }

    /// `token` in the app's language, or nil when it has no word for all of it: never half of one ("taza, sliced").
    public static func translated(_ token: String, count: Double, locale: Locale? = nil) -> String? {
        let pieces = token.split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        guard pieces.count <= maxPieces, let first = pieces.first, !first.isEmpty,
              let head = head(first, isOne: readsAsOne(count), locale: locale) else { return nil }
        var drawn = head
        // R2: bounded by `maxPieces`.
        for piece in pieces.dropFirst() {
            guard let qualifier = qualifiersByToken[piece] else { return nil }
            drawn.append(read(qualifier, isOne: true, locale: locale))
        }
        guard drawn.contains(where: \.isTranslated) else { return nil }
        return drawn.map(\.text).joined(separator: ", ")
    }

    /// What comes before the first comma: a noun ("clove"), a size and a noun ("medium stalk"), or a noun and what qualifies
    /// it with no comma between them ("cup slices").
    private static func head(_ text: String, isOne: Bool, locale: Locale?) -> [Drawn]? {
        if let noun = noun(text, isOne: isOne, locale: locale) { return [noun] }
        if let sized = sizedNoun(text, isOne: isOne, locale: locale) { return [sized] }
        let words = text.split(separator: " ").map(String.init)
        // R2: bounded by the words of a label, longest noun first.
        for length in stride(from: words.count - 1, to: 0, by: -1) {
            guard let qualifier = qualifiersByToken[words.dropFirst(length).joined(separator: " ")],
                  let noun = noun(words.prefix(length).joined(separator: " "), isOne: isOne, locale: locale) else { continue }
            return [noun, read(qualifier, isOne: true, locale: locale)]
        }
        return nil
    }

    /// A size word before a noun the table knows: "medium stalk".
    private static func sizedNoun(_ text: String, isOne: Bool, locale: Locale?) -> Drawn? {
        guard let size = FoodPortionReader.sizeWords.first(where: { text.hasPrefix($0 + " ") }),
              let noun = noun(String(text.dropFirst(size.count + 1)), isOne: isOne, locale: locale),
              let resource = sized(size, noun.text) else { return nil }
        let drawn = resolved(resource, locale: locale)
        return Drawn(text: drawn, isTranslated: drawn != "\(size) \(noun.text)")
    }

    /// The noun a token or its English plural names ("slices" is "slice"), or a symbol as it stands.
    private static func noun(_ text: String, isOne: Bool, locale: Locale?) -> Drawn? {
        if symbols.contains(text) { return Drawn(text: text, isTranslated: false) }
        let singular = text.hasSuffix("s") ? nouns[String(text.dropLast())] : nil
        return (nouns[text] ?? singular).map { read($0, isOne: isOne, locale: locale) }
    }

    private static func read(_ word: Word, isOne: Bool, locale: Locale?) -> Drawn {
        let drawn = resolved(isOne ? word.one : word.many, locale: locale)
        return Drawn(text: drawn, isTranslated: drawn != word.token)
    }

    private static func resolved(_ resource: LocalizedStringResource, locale: Locale?) -> String {
        guard let locale else { return AddressedCopy.plain(resource) }
        var resource = resource
        resource.locale = locale
        return AddressedCopy.plain(resource)
    }
}
