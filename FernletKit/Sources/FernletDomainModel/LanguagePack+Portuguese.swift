//
//  LanguagePack+Portuguese.swift
//  FernletDomainModel
//
//  Portuguese matching vocabulary: the units, connectors and dish names of typed Portuguese food text. Fernlet
//  WRITES Brazilian Portuguese only (`pt-BR`), but these are words people TYPE, so Portugal's everyday words stand
//  beside Brazil's where they name the same thing ("chávena" beside "xícara"). Every key is folded (lowercase, no
//  accents): "colher de chá" → "colher de cha".
//

import Foundation

extension LanguagePack {
    /// Portuguese: the units and connectors of typed Portuguese food text, its food words
    /// (`LanguagePack+PortugueseFoodWords.swift`), and the Portuguese terms of the clinical-language and
    /// moderation screens (`LanguagePack+PortugueseScreens.swift`).
    static let portuguese = LanguagePack(
        language: .portuguese,
        unitSpellings: portugueseUnitSpellings,
        countWords: [
            "dente", "dentes", "grande", "grandes", "pequeno", "pequena", "pequenos", "pequenas",
            "medio", "media", "medios", "medias"
        ],
        quantityConnectors: ["de", "do", "da", "dos", "das"],
        mealJoiners: ["e"],
        mealCompanions: ["com"],
        companionModifiers: [
            "dois", "duas", "tres", "quatro", "cinco", "seis", "sete", "oito", "nove", "dez",
            "extra", "duplo", "dupla", "triplo", "tripla", "muito", "muita", "pouco", "pouca", "mais"
        ],
        joinedDishNames: ["cafe com leite", "arroz com feijao", "arroz e feijao", "sal e pimenta", "romeu e julieta"]
            + portugueseFoodWords.phrases(containing: ["e", "com"]),
        pluralRules: [
            // limões → limao, feijões → feijao, melões → melao
            PluralRule(suffix: "oes", replacement: "ao", minimumStemLength: 2),
            // pães → pao, alemães → alemao
            PluralRule(suffix: "aes", replacement: "ao", minimumStemLength: 1),
            // pastéis → pastel
            PluralRule(suffix: "eis", replacement: "el"),
            // vegetais → vegetal, cereais → cereal
            PluralRule(suffix: "ais", replacement: "al"),
            // girassóis → girassol
            PluralRule(suffix: "ois", replacement: "ol"),
            // atuns → atum
            PluralRule(suffix: "ns", replacement: "m", minimumStemLength: 2),
            // nozes → noz, hambúrgueres → hamburguer, flores → flor
            PluralRule(suffix: "es", after: "rz", minimumStemLength: 2),
            // ovos → ovo, tomates → tomate, bananas → banana. A word that ends in "s" in the singular
            // ("arroz" does not, "lapis" does) is a key of its own in the food table, and a key wins.
            PluralRule(suffix: "s", after: "aeiou")
        ],
        foodWords: portugueseFoodWords,
        clinicalStems: portugueseClinicalStems,
        clinicalWholeWords: portugueseClinicalWholeWords,
        blockedNameStems: portugueseBlockedNameStems,
        blockedNameWholeWords: portugueseBlockedNameWholeWords,
        typedSpellings: portugueseTypedSpellings
    )

    /// The folded unit, count and modifier words that carry an accent or a cedilla as people type them
    /// ("xicara" is typed "xícara"): a recipe line is matched as typed, so both spellings must be looked for.
    static let portugueseTypedSpellings: [String: [String]] = [
        "xicara": ["xícara"], "xicaras": ["xícaras"], "xic": ["xíc"], "xic.": ["xíc."],
        "chavena": ["chávena"], "chavenas": ["chávenas"],
        "colher de cha": ["colher de chá"], "colheres de cha": ["colheres de chá"],
        "c. cha": ["c. chá"], "c cha": ["c chá"], "col. cha": ["col. chá"], "col cha": ["col chá"],
        "c. de cha": ["c. de chá"], "col. de cha": ["col. de chá"],
        "onca": ["onça"], "oncas": ["onças"], "onca liquida": ["onça líquida"], "oncas liquidas": ["onças líquidas"],
        "pedaco": ["pedaço"], "pedacos": ["pedaços"], "porcao": ["porção"], "porcoes": ["porções"],
        "medio": ["médio"], "media": ["média"], "medios": ["médios"], "medias": ["médias"], "tres": ["três"]
    ]

    /// Portuguese unit words and their abbreviations → the unit token each means. Matching inputs only:
    /// "2 xícaras" still stores `cup`.
    ///
    /// Left out on purpose: "xícara de chá" (a recipe's cup, but in a typed meal a cup of tea; the recipe reader
    /// has it in `RecipeSourceWords.portuguese`), "colher de sobremesa" and "colher de café" (Fernlet has no
    /// such unit), "pitada" (a pinch: no pinch unit), "lata" and "pote", which hold whatever the maker filled in.
    static let portugueseUnitSpellings: [String: RecipeUnit] = [
        "miligrama": .milligram, "miligramas": .milligram,
        "grama": .gram, "gramas": .gram, "gr": .gram, "grs": .gram,
        "quilo": .kilogram, "quilos": .kilogram, "kilo": .kilogram, "kilos": .kilogram,
        "quilograma": .kilogram, "quilogramas": .kilogram,
        "mililitro": .milliliter, "mililitros": .milliliter,
        "litro": .liter, "litros": .liter,
        "onca": .ounce, "oncas": .ounce,
        "libra": .pound, "libras": .pound,
        "onca liquida": .fluidOunce, "oncas liquidas": .fluidOunce,
        "xicara": .cup, "xicaras": .cup, "xic": .cup, "xic.": .cup, "chavena": .cup, "chavenas": .cup,
        "colher de sopa": .tablespoon, "colheres de sopa": .tablespoon,
        "c. sopa": .tablespoon, "c sopa": .tablespoon, "col. sopa": .tablespoon, "col sopa": .tablespoon,
        "c. de sopa": .tablespoon, "col. de sopa": .tablespoon,
        "colher de cha": .teaspoon, "colheres de cha": .teaspoon,
        "c. cha": .teaspoon, "c cha": .teaspoon, "col. cha": .teaspoon, "col cha": .teaspoon,
        "c. de cha": .teaspoon, "col. de cha": .teaspoon,
        "copo": .glass, "copos": .glass,
        "fatia": .slice, "fatias": .slice, "rodela": .slice, "rodelas": .slice,
        "pedaco": .piece, "pedacos": .piece,
        "unidade": .each, "unidades": .each,
        "porcao": .serving, "porcoes": .serving
    ]
}
