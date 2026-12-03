// FoodWordStem.swift
// FernletDomainModel
//
// One spelling for a food word's singular and plural, so "tomato", "tomatoes" and the misspelt
// "tomatos" meet (the recipe importer's matcher, 2026-12-02). Used on both sides of a comparison and
// never shown.

import Foundation

/// The singular a food word is compared by.
public nonisolated enum FoodWordStem {
    /// Plurals the endings below cannot undo, and words they would cut wrongly. FROZEN ENGLISH MATCHING
    /// INPUTS (`LocalizationBoundaryTests.frozenRecipeFoodMatching`).
    static let irregular: [String: String] = [
        "leaves": "leaf", "halves": "half", "loaves": "loaf", "calves": "calf", "knives": "knife",
        "hummus": "hummus", "asparagus": "asparagus", "couscous": "couscous", "molasses": "molasses",
        "swiss": "swiss", "grits": "grits", "brussels": "brussel", "gas": "gas", "haas": "haas",
        "schnapps": "schnapps", "citrus": "citrus", "cactus": "cactus", "octopus": "octopus", "anise": "anise",
        "cookie": "cookie", "cookies": "cookie", "veggie": "veggie", "veggies": "veggie",
        "chilies": "chili", "chillies": "chilli", "chile": "chili", "chiles": "chili", "chilis": "chili", "lasagne": "lasagna", "lasagnes": "lasagna"
    ]
    /// The endings a noun takes "es" after.
    static let esEndings = ["ch", "sh", "ss", "x", "z", "o"]

    /// Singulars that end in "is" ("kiwis" is a plural).
    static let singularsInIs: Set<String> = ["cassis", "pastis", "basis", "cannabis", "chassis"]

    /// `word` (one normalized word) in the singular: "berries" and "berry" are both "berry", "brownies"
    /// and "brownie" both "browny" (a spelling of its own that nothing shows). R2: bounded by the endings.
    public static func of(_ word: String) -> String {
        if let known = irregular[word] { return known }
        guard word.count >= 4 else { return word }
        if word.hasSuffix("ies"), word.count >= 5 { return String(word.dropLast(3)) + "y" }
        if word.hasSuffix("ie"), word.count >= 5 { return String(word.dropLast(2)) + "y" }
        if word.hasSuffix("es") {
            let bare = String(word.dropLast(2))
            if esEndings.contains(where: bare.hasSuffix) { return bare }
        }
        guard word.hasSuffix("s"), !word.hasSuffix("ss"), !word.hasSuffix("us"), !singularsInIs.contains(word) else { return word }
        return String(word.dropLast())
    }

    /// The normalized words of `text`, in order.
    public static func words(in text: String) -> [String] {
        FoodItemSearch.normalized(text).split(separator: " ").map(String.init)
    }

    /// The stems of `text`'s normalized words.
    public static func stems(in text: String) -> Set<String> { Set(words(in: text).map(of)) }

    /// The folded words of a recipe line, letters only, in order.
    public static func letters(of line: String) -> [String] {
        LanguagePack.folded(line).split { !$0.isLetter }.map(String.init)
    }
}
