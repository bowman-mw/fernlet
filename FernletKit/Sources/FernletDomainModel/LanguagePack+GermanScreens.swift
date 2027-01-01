//
//  LanguagePack+GermanScreens.swift
//  FernletDomainModel
//
//  German terms for the two keyword screens: `DiagnosticLanguage`, the clinical-language screen the privacy
//  policy describes, and `ItemNameModeration`, the clothing shop's name gate. Both hold in EVERY language at
//  once, whatever the interface language, so these lists are always on (`LanguagePack.all`).
//
//  Both match a normalized substring: lowercase, umlauts folded, ß as ss, every separator removed. A short word
//  that sits inside ordinary words is matched only as a WHOLE word: "manisch" is inside "romanisch", "autist"
//  inside "flautist", "arsch" inside "marsch".
//
//  Left out on purpose:
//  - Clinical: "Regel" and "Tage" (a period, but far more often a rule and days), "ADS" (English "ads"),
//    "Rezept" (a recipe), "Behandlung", "Tabletten" and "erschöpft" (too common in everyday text).
//  - Moderation: "Schwanz" (a tail), "Sau" and "Mist" (mild), "Möse" and "Muschi" (also a cat's name).
//

import Foundation

extension LanguagePack {
    /// German clinical and diagnostic stems, matched as substrings of the separator-free text. Each covers its
    /// family once folded: "psychiat" is Psychiater, Psychiatrie and psychiatrisch.
    static let germanClinicalStems: [String] = [
        "depressi", "angststorung", "angstzustand", "panikattack", "personlichkeitsstorung", "zwangsstorung",
        "zwangsgedank", "essstorung", "magersucht", "schlafstorung", "schlaflosigkeit", "psychiat", "psychose",
        "psychotherap", "therapeut", "schizophren", "traumatisier", "posttraumat", "medikament", "antidepressiv",
        "diagnos", "syndrom", "dissoziat", "narzis", "borderline",
        "menstruation", "regelblutung", "regelschmerz", "zyklus", "eisprung", "schwanger", "abtreibung",
        "fehlgeburt", "intimitat", "geschlechtsverkehr",
        "selbstverletz", "selbstmord", "suizid", "umbringen"
    ]

    /// German clinical words matched only as whole words: the abbreviations for ADHD and PTSD, and words whose
    /// letters sit inside ordinary ones.
    static let germanClinicalWholeWords: Set<String> = [
        "adhs", "ptbs", "manisch", "manische", "manischen", "autist", "autistin", "autisten", "autistisch",
        "ritzen"
    ]

    /// German profanity and slurs blocked from a listed item's name, matched as substrings of the normalized name
    /// (umlauts and leetspeak folded, separators removed).
    static let germanBlockedNameStems: [String] = [
        "scheiss", "arschloch", "hurensohn", "wichser", "fotze", "schlampe", "missgeburt", "kanake", "schwuchtel",
        "gefickt", "ficken", "vergewaltig", "kinderschander", "kinderficker", "siegheil", "heilhitler", "judensau",
        "untermensch"
    ]

    /// German words blocked only as whole words, because each sits inside ordinary words
    /// ("arsch" in "marsch", "neger" in "Manegerand").
    static let germanBlockedNameWholeWords: Set<String> = [
        "arsch", "hure", "huren", "nutte", "nutten", "fick", "fickt", "titten", "neger", "negerin", "spast",
        "spasti", "hitler"
    ]
}
