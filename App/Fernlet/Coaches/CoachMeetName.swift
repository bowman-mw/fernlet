import Foundation

/// How a coach's name stands in a sentence of Fernlet's. A coach types their own name, so one that reads like
/// more than a name is put in quotes: what is inside them is theirs, and the rest is Fernlet's.
nonisolated enum CoachMeetName {
    /// The most words a name may have before it is quoted.
    private static let mostWords = 4
    /// The words that may end in a full stop, besides an initial. Any other ends a sentence.
    private static let shortForms: Set<String> = ["dr.", "dra.", "sr.", "sra.", "srta.", "jr.", "st.", "mr.", "mrs.", "ms.", "mx.", "prof."]
    private static let quotes = CharacterSet(charactersIn: "\"“”„‟«»‹›＂〝〞〟❝❞❠「」『』🙶🙷🙸")

    /// `name` as it is written inside a sentence.
    static func inSentence(_ name: String) -> String {
        let plain = String(String.UnicodeScalarView(name.unicodeScalars.filter { !quotes.contains($0) }))
        return plain != name || readsLikeMore(plain) ? "“\(plain)”" : name
    }

    /// The letter in a coach's hexagon.
    static func letter(_ name: String) -> String {
        String(name.first(where: \.isLetter) ?? name.first ?? "?").uppercased()
    }

    /// Letters, accents, digits, a plain space, an apostrophe, a hyphen, a full stop and emoji. Anything else can be a sentence's, or look like a
    /// space and glue a whole sentence into one word.
    private static func belongsInName(_ scalar: Unicode.Scalar) -> Bool {
        if " '’-.\u{FE0F}".unicodeScalars.contains(scalar) { return true }
        let kind = scalar.properties
        if kind.isDefaultIgnorableCodePoint { return false }
        return kind.isAlphabetic || kind.isEmojiPresentation || [.decimalNumber, .nonspacingMark, .spacingMark, .enclosingMark].contains(kind.generalCategory)
    }

    private static func readsLikeMore(_ name: String) -> Bool {
        let words = name.split(whereSeparator: \.isWhitespace)
        return words.count > mostWords || !name.unicodeScalars.allSatisfy(belongsInName)
            || words.contains { $0.hasSuffix(".") && $0.count > 2 && !shortForms.contains($0.lowercased()) }
    }
}
