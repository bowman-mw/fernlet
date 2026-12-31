//
//  RecipeSourceWords.swift
//  FernletDomainModel
//
//  The words a recipe in another language states its AMOUNTS with (owner picks 2026-12-02, page
//  CwAHZkSmw9LEzdagTYGxhg: a translator changes the words, never the amounts). One table per source
//  language, each mapped onto the English the recipe readers already understand.
//
//  A source language is not a `FernletLanguage`: these are languages recipes ARRIVE in, most of which
//  Fernlet's interface does not speak, so adding one touches nothing else. A language with no table
//  still reads plain numbers with the units every language shares (g, kg, ml, l, cl, dl).
//
//  Every entry is a FROZEN matching input in `LanguagePack.folded(_:)` form (lower case, no accents),
//  never display copy: `LocalizationBoundaryTests`' rule for matching tables, checked by
//  `RecipeSourceWordsTests`.
//

import Foundation

/// The amount words of one language recipes arrive in. See the file header.
public nonisolated struct RecipeSourceWords: Sendable {
    /// What a measure word becomes in the English line the readers are handed.
    public enum Measure: Sendable, Equatable {
        /// A unit every recipe reader knows ("cucchiai" is "tbsp"), or a measure stated by eye the
        /// readers have a word for ("pizzico" is "pinch").
        case word(String)
        /// A vessel with no fixed size, read as that many millilitres and always a row to check: an
        /// Italian "bicchiere" is about 200 ml, where Fernlet's own glass is 12 US fl oz.
        case about(milliliters: Double)
        /// A measure by eye only of the foods named, because the word is a food of its own otherwise:
        /// "une noix de beurre" is a knob, "8 noix de Saint-Jacques" are scallops.
        case wordOf(String, foods: [String])
    }

    /// The language's ISO 639-1 code ("it").
    public let code: String
    /// Measure words → what each becomes, longest phrases included ("cuilleres a soupe").
    public let measures: [String: Measure]
    /// Phrases that say a food is used to taste or as needed ("quanto basta", "a piacere").
    public let toTaste: [String]
    /// Words a line may OPEN with to say the same ("etwas Öl"); elsewhere in a line they say nothing.
    public let toTasteOpeners: [String]
    /// Abbreviations spelled out before a line is translated, whole words only: a translator reads
    /// "qb" as a name and "evo" as nothing.
    public let expansions: [String: String]
    /// The word between the two ends of a range ("2 o 3", "1 à 2").
    public let rangeWords: [String]
    /// Headings the ingredient list opens with.
    public let ingredientHeadings: [String]
    /// Headings the method opens with.
    public let stepHeadings: [String]
    /// What a servings line opens with ("per 4 persone", "pour 4 personnes").
    public let servingOpeners: [String]
    /// What servings are counted in ("persone", "portions").
    public let servingNouns: [String]
    /// What a part's heading opens with ("per il pesto:", "fur den teig:").
    public let partOpeners: [String]
    /// Whether a capital letter inside a line marks a new sentence. False for German, whose nouns all
    /// take one.
    public let capitalStartsASentence: Bool

    /// Words after a number that make it a time, a heat, a size or a count of times or people, in any of
    /// these languages: never an amount. FROZEN matching inputs, folded.
    public static let notAmountFollowers: Set<String> = [
        "min", "mins", "minute", "minutes", "minuten", "minuto", "minuti", "minutos", "sek", "sekunden", "secondi", "secondes",
        "segundos", "seconds", "stunde", "stunden", "std", "ora", "ore", "heure", "heures", "hora", "horas", "hour", "hours", "h",
        "grad", "grado", "gradi", "grados", "grau", "graus", "degre", "degres", "degrees", "c", "f", "cm", "mm",
        "tag", "tage", "giorno", "giorni", "jour", "jours", "dia", "dias", "mal", "volta", "volte", "fois", "vez", "veces", "vezes",
        "person", "personen", "persona", "persone", "personne", "personnes", "personas", "pessoa", "pessoas", "uhr", "kcal", "watt"
    ]
    /// Words before a number that hold it to what came before ("mit 200 ml", "boite de 400 g", "2 x 125 g"):
    /// no new line starts there. FROZEN matching inputs, folded.
    public static let holdingWords: Set<String> = [
        "und", "mit", "oder", "bei", "auf", "nach", "in", "ca", "etwa", "je", "bis", "dann", "a", "zu", "fur", "von",
        "e", "ed", "con", "di", "da", "per", "circa", "poi", "o", "et", "avec", "de", "ou", "environ", "puis", "pour", "sur", "pendant",
        "y", "por", "para", "unos", "unas", "durante", "com", "cerca", "ate", "x", "to", "or", "and", "with", "about", "for", "at", "of"
    ]

    /// The table for a language code or identifier ("it", "it-CH"), or nil when there is none.
    public static func words(for identifier: String) -> RecipeSourceWords? {
        let code = Locale(identifier: identifier).language.languageCode?.identifier.lowercased()
        return all.first { $0.code == code }
    }

    /// Every table, in the order languages were added (owner pick 8, 2026-12-02).
    public static let all: [RecipeSourceWords] = [.italian, .french, .german, .portuguese, .spanish, .chinese]
}

extension RecipeSourceWords {
    /// Chinese, in Simplified characters: the reader (`ChineseRecipeText`) turns Traditional ones into them first, and
    /// puts the spaces in. "斤" and "两" are grams by then (`ChineseTextSpacing`). Here `partOpeners` are whole headings
    /// of a part of the list ("调料"), and "一杯" is a baker's cup.
    public static let chinese = RecipeSourceWords(
        code: "zh",
        measures: [
            "克": .word("g"), "公克": .word("g"), "毫克": .word("mg"), "千克": .word("kg"), "公斤": .word("kg"),
            "毫升": .word("ml"), "升": .word("l"), "公升": .word("l"), "磅": .word("lb"), "盎司": .word("oz"), "安士": .word("oz"),
            "杯": .word("cup"), "量杯": .word("cup"), "碗": .about(milliliters: 250), "小碗": .about(milliliters: 200), "大碗": .about(milliliters: 400),
            "汤匙": .word("tbsp"), "大勺": .word("tbsp"), "大匙": .word("tbsp"), "汤勺": .word("tbsp"), "勺": .word("tbsp"), "匙": .word("tbsp"),
            "茶匙": .word("tsp"), "小勺": .word("tsp"), "小匙": .word("tsp"), "茶勺": .word("tsp"),
            "瓣": .word("clove"), "片": .word("slice"), "块": .word("piece"), "小块": .word("piece"), "大块": .word("piece"),
            "撮": .word("pinch"), "小撮": .word("pinch"), "把": .word("handful"), "小把": .word("handful"), "大把": .word("handful"),
            "滴": .word("splash"), "份": .word("serving")
        ],
        toTaste: ["按个人口味", "依个人口味", "根据口味", "按口味", "适量", "少许", "少量", "若干", "酌量", "随意"],
        toTasteOpeners: [],
        expansions: [:],
        rangeWords: [],
        ingredientHeadings: [
            "食材", "材料", "用料", "主料", "原料", "原材料", "食材清单", "所需食材", "所需材料", "准备食材", "准备材料", "食材准备", "主要食材", "需要准备"
        ],
        stepHeadings: [
            "做法", "步骤", "制作步骤", "制作方法", "烹饪步骤", "烹饪方法", "做法步骤", "具体做法", "具体步骤", "操作步骤", "制作过程", "制作流程", "制作", "方法", "作法"
        ],
        servingOpeners: ["份量", "分量", "适合", "可供", "供", "约"],
        servingNouns: ["人份", "人食用", "人", "份"],
        partOpeners: ["辅料", "配料", "调料", "调味料", "调味", "腌料", "腌制", "酱汁", "酱料", "料汁", "蘸料", "配菜", "馅料", "面团", "装饰", "汤底"],
        capitalStartsASentence: false)

    static let italian = RecipeSourceWords(
        code: "it",
        measures: [
            "cucchiaio": .word("tbsp"), "cucchiai": .word("tbsp"),
            "cucchiaio da tavola": .word("tbsp"), "cucchiai da tavola": .word("tbsp"),
            "cucchiaino": .word("tsp"), "cucchiaini": .word("tsp"),
            "cucchiaino da te": .word("tsp"), "cucchiaini da te": .word("tsp"),
            "bicchiere": .about(milliliters: 200), "bicchieri": .about(milliliters: 200),
            "bicchierino": .about(milliliters: 40), "bicchierini": .about(milliliters: 40),
            "tazza": .about(milliliters: 240), "tazze": .about(milliliters: 240),
            "spicchio": .word("clove"), "spicchi": .word("cloves"),
            "fetta": .word("slice"), "fette": .word("slices"),
            "pizzico": .word("pinch"), "pizzichi": .word("pinches"), "presa": .word("pinch"),
            "filo": .word("drizzle"), "goccio": .word("splash"), "spruzzata": .word("splash"),
            "manciata": .word("handful"), "manciate": .word("handfuls"),
            "mazzetto": .word("bunch"), "mazzetti": .word("bunches"), "ciuffo": .word("sprig"), "ciuffi": .word("sprigs"), "rametto": .word("sprig"), "rametti": .word("sprigs"),
            "noce": .wordOf("knob", foods: ["burro"]), "grammi": .word("g"), "gr": .word("g"), "etto": .word("100 g"), "etti": .word("100 g"),
            "litro": .word("l"), "litri": .word("l")
        ],
        toTaste: ["quanto basta", "a piacere", "a gusto", "per guarnire", "per servire"],
        toTasteOpeners: [],
        expansions: ["qb": "quanto basta", "q.b.": "quanto basta", "q.b": "quanto basta", "evo": "extravergine di oliva"],
        rangeWords: ["o", "a"],
        ingredientHeadings: ["ingredienti"],
        stepHeadings: ["procedimento", "preparazione", "istruzioni", "metodo", "passaggi"],
        servingOpeners: ["per", "dosi per", "porzioni"],
        servingNouns: ["persone", "persona", "porzioni", "porzione"],
        partOpeners: ["per il", "per la", "per lo", "per i", "per gli", "per le", "per l"],
        capitalStartsASentence: true)

    static let french = RecipeSourceWords(
        code: "fr",
        measures: [
            "cuillere a soupe": .word("tbsp"), "cuilleres a soupe": .word("tbsp"),
            "cuilleree a soupe": .word("tbsp"), "cuillerees a soupe": .word("tbsp"),
            "c. a soupe": .word("tbsp"), "c a soupe": .word("tbsp"), "cas": .word("tbsp"), "c. a s.": .word("tbsp"),
            "c.a.s": .word("tbsp"), "c.a.s.": .word("tbsp"), "c. a s": .word("tbsp"), "c a s": .word("tbsp"),
            "c.a.c": .word("tsp"), "c.a.c.": .word("tsp"), "c. a c": .word("tsp"), "c a c": .word("tsp"),
            "cs": .word("tbsp"), "cuillere a cafe": .word("tsp"), "cuilleres a cafe": .word("tsp"),
            "cuilleree a cafe": .word("tsp"), "cuillerees a cafe": .word("tsp"),
            "c. a cafe": .word("tsp"), "c a cafe": .word("tsp"), "cac": .word("tsp"), "c. a c.": .word("tsp"), "cc": .word("tsp"),
            "verre": .about(milliliters: 200), "verres": .about(milliliters: 200),
            "tasse": .about(milliliters: 240), "tasses": .about(milliliters: 240), "bol": .about(milliliters: 350),
            "gousse": .word("clove"), "gousses": .word("cloves"),
            "tranche": .word("slice"), "tranches": .word("slices"),
            "pincee": .word("pinch"), "pincees": .word("pinches"),
            "filet": .wordOf("drizzle", foods: ["huile", "citron", "vinaigre", "miel", "sirop", "lait"]),
            "trait": .word("splash"),
            "poignee": .word("handful"), "poignees": .word("handfuls"),
            "bouquet": .word("bunch"), "bouquets": .word("bunches"), "botte": .word("bunch"), "bottes": .word("bunches"), "brin": .word("sprig"), "brins": .word("sprigs"),
            "noisette": .wordOf("knob", foods: ["beurre", "margarine"]), "noix": .wordOf("knob", foods: ["beurre", "margarine"]),
            "grammes": .word("g"), "gramme": .word("g"), "gr": .word("g"), "litre": .word("l"), "litres": .word("l")
        ],
        toTaste: ["a volonte", "au gout", "selon le gout", "selon les gouts", "selon votre gout", "pour servir", "pour la decoration", "q.s."],
        toTasteOpeners: [],
        expansions: ["qs": "quantité suffisante"],
        rangeWords: ["a", "ou"],
        ingredientHeadings: ["ingredients", "les ingredients"],
        stepHeadings: ["preparation", "recette", "etapes", "instructions", "realisation", "la preparation"],
        servingOpeners: ["pour", "portions"],
        servingNouns: ["personnes", "personne", "portions", "portion", "parts"],
        partOpeners: ["pour la", "pour le", "pour les", "pour l"],
        capitalStartsASentence: true)

    static let german = RecipeSourceWords(
        code: "de",
        measures: [
            "el": .word("tbsp"), "essloffel": .word("tbsp"), "tl": .word("tsp"), "teeloffel": .word("tsp"),
            "glas": .about(milliliters: 200), "glaser": .about(milliliters: 200),
            "tasse": .about(milliliters: 240), "tassen": .about(milliliters: 240),
            "zehe": .word("clove"), "zehen": .word("cloves"),
            "scheibe": .word("slice"), "scheiben": .word("slices"),
            "prise": .word("pinch"), "prisen": .word("pinches"), "messerspitze": .word("pinch"), "msp": .word("pinch"),
            "schuss": .word("splash"), "spritzer": .word("splash"),
            "handvoll": .word("handful"), "bund": .word("bunch"), "zweig": .word("sprig"), "zweige": .word("sprigs"),
            "stuck": .word("piece"), "stk": .word("piece"),
            "gramm": .word("g"), "gr": .word("g"), "liter": .word("l")
        ],
        toTaste: ["nach belieben", "nach geschmack", "zum servieren", "zum garnieren", "zum braten"],
        toTasteOpeners: ["etwas"],
        expansions: ["n.b.": "nach Belieben", "n.b": "nach Belieben"],
        rangeWords: ["bis", "oder"],
        ingredientHeadings: ["zutaten"],
        stepHeadings: ["zubereitung", "anleitung", "schritte", "so gehts", "so geht's"],
        servingOpeners: ["fur", "portionen", "ergibt"],
        servingNouns: ["personen", "person", "portionen", "portion", "stuck"],
        partOpeners: ["fur den", "fur die", "fur das"],
        capitalStartsASentence: false)

    static let portuguese = RecipeSourceWords(
        code: "pt",
        measures: [
            "colher de sopa": .word("tbsp"), "colheres de sopa": .word("tbsp"),
            "colher (sopa)": .word("tbsp"), "colheres (sopa)": .word("tbsp"), "c. sopa": .word("tbsp"),
            "colher de cha": .word("tsp"), "colheres de cha": .word("tsp"),
            "colher (cha)": .word("tsp"), "colheres (cha)": .word("tsp"), "c. cha": .word("tsp"),
            "xicara": .word("cup"), "xicaras": .word("cups"),
            "xicara de cha": .word("cup"), "xicaras de cha": .word("cups"),
            "chavena": .about(milliliters: 240), "chavenas": .about(milliliters: 240),
            "copo": .about(milliliters: 200), "copos": .about(milliliters: 200),
            "dente": .word("clove"), "dentes": .word("cloves"),
            "fatia": .word("slice"), "fatias": .word("slices"),
            "pitada": .word("pinch"), "pitadas": .word("pinches"),
            "fio": .word("drizzle"), "punhado": .word("handful"), "punhados": .word("handfuls"),
            "maco": .word("bunch"), "ramo": .word("sprig"), "ramos": .word("sprigs"),
            "gramas": .word("g"), "grama": .word("g"), "gr": .word("g"), "litro": .word("l"), "litros": .word("l")
        ],
        toTaste: ["a gosto", "q.b.", "quanto baste", "para servir", "para decorar"],
        toTasteOpeners: [],
        expansions: ["qb": "quanto baste", "q.b.": "quanto baste", "q.b": "quanto baste"],
        rangeWords: ["a", "ou"],
        ingredientHeadings: ["ingredientes"],
        stepHeadings: ["modo de preparo", "preparo", "preparacao", "modo de fazer", "instrucoes"],
        servingOpeners: ["para", "rende", "serve", "porcoes"],
        servingNouns: ["pessoas", "pessoa", "porcoes", "porcao"],
        partOpeners: ["para a", "para o", "para as", "para os"],
        capitalStartsASentence: true)

    /// Spanish measures outside a Spanish app. Inside one, `LanguagePack.spanish` reads the same words;
    /// the units here come from that pack so the two never drift.
    static let spanish = RecipeSourceWords(
        code: "es",
        measures: spanishMeasures,
        toTaste: ["al gusto", "para servir", "para decorar", "la necesaria", "el necesario", "cantidad necesaria"],
        toTasteOpeners: [],
        expansions: ["c/n": "cantidad necesaria"],
        rangeWords: ["a", "o"],
        ingredientHeadings: ["ingredientes"],
        stepHeadings: ["preparacion", "elaboracion", "instrucciones", "pasos", "modo de preparacion", "procedimiento"],
        servingOpeners: ["para", "raciones", "porciones", "rinde"],
        servingNouns: ["personas", "persona", "raciones", "racion", "porciones", "porcion"],
        partOpeners: ["para la", "para el", "para los", "para las"],
        capitalStartsASentence: true)

    private static let spanishMeasures: [String: Measure] = {
        var measures = LanguagePack.spanish.unitSpellings.mapValues { Measure.word($0.rawValue) }
        for word in LanguagePack.spanish.countWords { measures[word] = .word("cloves") }
        for (word, english) in [
            "pizca": "pinch", "pizcas": "pinches", "chorrito": "drizzle", "chorro": "drizzle",
            "punado": "handful", "punados": "handfuls", "manojo": "bunch", "ramita": "sprig", "ramitas": "sprigs"
        ] { measures[word] = .word(english) }
        return measures
    }()
}
