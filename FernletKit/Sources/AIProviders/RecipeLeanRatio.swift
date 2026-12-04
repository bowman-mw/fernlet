// RecipeLeanRatio.swift
// AIProviders
//
// The lean and fat a line states of ground meat ("80/20", "93% lean", "90% lean ground beef"), which picks
// USDA's row of that lean (2026-12-02).

import Foundation
import FernletDomainModel

/// The percent lean a recipe line states.
nonisolated struct RecipeLeanRatio: Equatable, Sendable {
    /// Percent lean, 50 to 99.
    let lean: Int
    /// The line says only "lean" or "extra lean", which a label may say of meat this lean or leaner.
    var isLabel = false

    /// Words that make a ratio one of meat. FROZEN ENGLISH MATCHING INPUTS.
    static let meats: Set<String> = ["beef", "turkey", "chicken", "pork", "lamb", "bison", "veal", "mince", "meat", "chuck", "sirloin", "round", "hamburger"]

    /// The ratio `line` states of meat, or nil.
    static func stated(in line: String) -> RecipeLeanRatio? {
        let folded = LanguagePack.folded(line)
        guard folded.split(whereSeparator: { !$0.isLetter }).contains(where: { meats.contains(FoodWordStem.of(String($0))) }) else { return nil }
        if let range = folded.range(of: #"\b[5-9]\d\s*/\s*[0-4]?\d\b"#, options: .regularExpression) {
            let parts = folded[range].split(separator: "/").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count == 2, parts[0] + parts[1] == 100 { return RecipeLeanRatio(lean: parts[0]) }
        }
        // "500 g beef mince (5% fat)" says the fat instead, and so does "5% lean", which no meat is.
        if let range = folded.range(of: #"\b[1-4]?\d\s*(?:%|percent)\s*(?:fat|lean)\b"#, options: .regularExpression),
           let fat = Int(folded[range].prefix { $0.isNumber }), fat > 0, fat < 50 { return RecipeLeanRatio(lean: 100 - fat) }
        guard let range = folded.range(of: #"\b[5-9]\d\s*(?:%|percent)\s*lean"#, options: .regularExpression),
              let lean = Int(folded[range].prefix { $0.isNumber }) else { return labelled(folded) }
        return RecipeLeanRatio(lean: lean)
    }

    /// Percent lean of meat a label calls lean, and extra lean (USDA's claims: under 10 and under 5 g of fat in 100 g).
    static let labels = (lean: 90, extraLean: 95)
    /// Words that make meat ground. FROZEN ENGLISH MATCHING INPUTS.
    static let groundWords: Set<String> = ["ground", "mince", "minced"]

    /// The ratio "lean ground beef" says without a number, or nil.
    private static func labelled(_ folded: String) -> RecipeLeanRatio? {
        let words = folded.split { !$0.isLetter }.map(String.init)
        guard let lean = words.firstIndex(of: "lean"), !groundWords.isDisjoint(with: words) else { return nil }
        let isExtra = lean > 0 && words[lean - 1] == "extra"
        return RecipeLeanRatio(lean: isExtra ? labels.extraLean : labels.lean, isLabel: true)
    }

    /// The percent lean of a row named fat free.
    static let fatFree = 99
    /// How far a row that states no lean is taken to be.
    static let unstated = 12

    /// How many points of lean a row's name states away from this, ``unstated`` when it states none.
    func distance(fromName name: String) -> Int {
        if FoodItemSearch.normalized(name).contains("fat free") { return abs(Self.fatFree - lean) }
        guard let range = name.range(of: #"\b[5-9]\d\s*%\s*lean"#, options: [.regularExpression, .caseInsensitive]),
              let stated = Int(name[range].prefix { $0.isNumber }) else { return Self.unstated }
        return abs(stated - lean)
    }

    /// `words` without the ratio's own words.
    static func dropping(from words: [String]) -> [String] {
        var words = words
        if let lean = words.firstIndex(of: "lean"), lean > 0, words[lean - 1] == "extra" { words.remove(at: lean - 1) }
        return words.filter { $0 != "lean" && !($0.count <= 2 && $0.allSatisfy(\.isNumber)) }
    }
}
