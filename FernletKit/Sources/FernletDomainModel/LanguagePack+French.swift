//
//  LanguagePack+French.swift
//  FernletDomainModel
//
//  French matching vocabulary: the units, connectors and dish names of typed French food text. Fernlet WRITES
//  Canadian French only (`fr-CA`), but these are words people TYPE, so France's everyday words stand beside
//  Quebec's ("c. à café" beside "c. à thé"). Every key is folded (lowercase, no accents): "cuillère à thé" →
//  "cuillere a the".
//

import Foundation

extension LanguagePack {
    /// French: the units and connectors of typed French food text, its food words
    /// (`LanguagePack+FrenchFoodWords.swift`), and the French terms of the clinical-language and moderation
    /// screens (`LanguagePack+FrenchScreens.swift`).
    static let french = LanguagePack(
        language: .french,
        unitSpellings: frenchUnitSpellings,
        countWords: [
            "gousse", "gousses", "gros", "grosse", "grosses", "petit", "petite", "petits", "petites",
            "moyen", "moyenne", "moyens", "moyennes"
        ],
        quantityConnectors: ["de", "du", "des", "d"],
        mealJoiners: ["et"],
        mealCompanions: ["avec"],
        companionModifiers: [
            "deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf", "dix",
            "extra", "double", "triple", "beaucoup", "peu"
        ],
        joinedDishNames: ["macaroni et fromage", "sel et poivre"]
            + frenchFoodWords.phrases(containing: ["et", "avec"]),
        pluralRules: [
            // gâteaux → gateau, choux → chou, poireaux → poireau
            PluralRule(suffix: "x", after: "u"),
            // oeufs → oeuf, tomates → tomate, oignons → oignon. A word that ends in "s" in the singular
            // ("ananas", "radis", "pois") is a key of its own in the food table, and a key wins.
            PluralRule(suffix: "s")
        ],
        foodWords: frenchFoodWords,
        clinicalStems: frenchClinicalStems,
        clinicalWholeWords: frenchClinicalWholeWords,
        blockedNameStems: frenchBlockedNameStems,
        blockedNameWholeWords: frenchBlockedNameWholeWords
    )

    /// French unit words and their abbreviations → the unit token each means. Matching inputs only:
    /// "2 tasses" still stores `cup`.
    ///
    /// Quebec's spoons are "à soupe" (also "à table") and "à thé"; France's small one is "à café". "Livre" is
    /// the pound Quebec groceries still price by. Left out on purpose: "litre" and "millilitre" are English
    /// spellings already; "pincée" (a pinch: Fernlet has no pinch unit); "pot", "boîte" and "canne", which hold
    /// whatever the maker filled in.
    static let frenchUnitSpellings: [String: RecipeUnit] = [
        "milligramme": .milligram, "milligrammes": .milligram,
        "gramme": .gram, "grammes": .gram, "gr": .gram,
        "kilo": .kilogram, "kilos": .kilogram, "kilogramme": .kilogram, "kilogrammes": .kilogram,
        "once": .ounce, "onces": .ounce,
        "livre": .pound, "livres": .pound,
        "once liquide": .fluidOunce, "onces liquides": .fluidOunce,
        "tasse": .cup, "tasses": .cup,
        "cuillere a soupe": .tablespoon, "cuilleres a soupe": .tablespoon,
        "cuilleree a soupe": .tablespoon, "cuillerees a soupe": .tablespoon,
        "cuillere a table": .tablespoon, "cuilleres a table": .tablespoon,
        "c. a soupe": .tablespoon, "c a soupe": .tablespoon, "c. a table": .tablespoon, "c a table": .tablespoon,
        "c. a s": .tablespoon, "c a s": .tablespoon, "cas": .tablespoon,
        "cuillere a the": .teaspoon, "cuilleres a the": .teaspoon,
        "cuilleree a the": .teaspoon, "cuillerees a the": .teaspoon,
        "cuillere a cafe": .teaspoon, "cuilleres a cafe": .teaspoon,
        "cuilleree a cafe": .teaspoon, "cuillerees a cafe": .teaspoon,
        "c. a the": .teaspoon, "c a the": .teaspoon, "c. a cafe": .teaspoon, "c a cafe": .teaspoon,
        "c. a c": .teaspoon, "c a c": .teaspoon, "cac": .teaspoon,
        "verre": .glass, "verres": .glass,
        "tranche": .slice, "tranches": .slice,
        "morceau": .piece, "morceaux": .piece,
        "unite": .each, "unites": .each,
        "portion": .serving, "portions": .serving
    ]
}
