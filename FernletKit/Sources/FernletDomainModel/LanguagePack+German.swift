//
//  LanguagePack+German.swift
//  FernletDomainModel
//
//  German matching vocabulary: the units, connectors and dish names of typed German food text. These are
//  words people TYPE, not words Fernlet writes, so Austria's and Switzerland's everyday words stand beside
//  Germany's. Every key is folded (lowercase, no umlauts): "Esslöffel" → "essloffel", "groß" → "gross".
//

import Foundation

extension LanguagePack {
    /// German: the units and connectors of typed German food text, its food words
    /// (`LanguagePack+GermanFoodWords.swift`), and the German terms of the clinical-language and moderation
    /// screens (`LanguagePack+GermanScreens.swift`).
    static let german = LanguagePack(
        language: .german,
        unitSpellings: germanUnitSpellings,
        countWords: [
            "zehe", "zehen", "grosse", "grosser", "grosses", "kleine", "kleiner", "kleines",
            "mittelgrosse", "mittelgrosser", "mittelgrosses"
        ],
        quantityConnectors: ["von"],
        mealJoiners: ["und"],
        mealCompanions: ["mit"],
        companionModifiers: [
            "zwei", "drei", "vier", "funf", "sechs", "sieben", "acht", "neun", "zehn",
            "extra", "viel", "wenig", "doppelt", "doppelter", "doppeltem", "doppelten", "dreifach"
        ],
        joinedDishNames: ["himmel und erde", "birnen bohnen und speck"]
            + germanFoodWords.phrases(containing: ["und", "mit"]),
        pluralRules: [
            // Only the loan words' -s has a safe rule: avocados → avocado, muslis → musli. Every other plural
            // ("apfel", "eier", "tomaten") is a word of its own in the food table.
            PluralRule(suffix: "s", after: "aiou")
        ],
        foodWords: germanFoodWords,
        clinicalStems: germanClinicalStems,
        clinicalWholeWords: germanClinicalWholeWords,
        blockedNameStems: germanBlockedNameStems,
        blockedNameWholeWords: germanBlockedNameWholeWords
    )

    /// German unit words and their abbreviations → the unit token each means. Matching inputs only:
    /// "2 Tassen" still stores `cup`.
    ///
    /// Left out on purpose: "Liter", "Gramm"'s "g" and "Milliliter" are English spellings already; "Prise"
    /// (a pinch: Fernlet has no pinch unit), and "Becher" and "Dose", which hold whatever the maker filled in.
    /// "Pfund" is 500 g in a German kitchen and reads as the pound, the nearest unit there is.
    static let germanUnitSpellings: [String: RecipeUnit] = [
        "milligramm": .milligram, "gramm": .gram, "gr": .gram,
        "kilo": .kilogram, "kilos": .kilogram, "kilogramm": .kilogram,
        "unze": .ounce, "unzen": .ounce, "pfund": .pound,
        "flussigunze": .fluidOunce, "flussigunzen": .fluidOunce,
        "tasse": .cup, "tassen": .cup,
        "essloffel": .tablespoon, "el": .tablespoon,
        "teeloffel": .teaspoon, "tl": .teaspoon,
        "glas": .glass, "glaser": .glass,
        "scheibe": .slice, "scheiben": .slice,
        "stuck": .piece, "stucke": .piece, "stucken": .piece, "stk": .piece,
        "einheit": .each, "einheiten": .each,
        "portion": .serving, "portionen": .serving
    ]
}
