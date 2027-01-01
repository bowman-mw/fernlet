//
//  LanguagePack+FrenchScreens.swift
//  FernletDomainModel
//
//  French terms for the two keyword screens: `DiagnosticLanguage`, the clinical-language screen the privacy
//  policy describes, and `ItemNameModeration`, the clothing shop's name gate. Both hold in EVERY language at
//  once, whatever the interface language, so these lists are always on (`LanguagePack.all`).
//
//  Both match a normalized substring: lowercase, accents folded, every separator removed. A short word that
//  sits inside ordinary words is matched only as a WHOLE word: "pute" is inside "computer", "salope" inside
//  "salopette" (overalls, a thing the shop sells), "ostie" inside "frostier".
//
//  Left out on purpose:
//  - Clinical: "règles" (a period, but far more often rules), "cycle" alone (a bicycle in English), "trouble"
//    alone (English), "traitement", "comprimés" and "épuisé" (too common in everyday text).
//  - Moderation: "bâtard" (a loaf), "chatte" (a cat), "bite" (English), "con" (inside half the language),
//    "nique" (inside "pique-nique"), "tapette" (a fly swatter), "bordel" (mild).
//

import Foundation

extension LanguagePack {
    /// French clinical and diagnostic stems, matched as substrings of the separator-free text. Each covers its
    /// family once folded: "anxieu" is anxieux and anxieuse, "menstru" is menstruation and menstruel.
    static let frenchClinicalStems: [String] = [
        "depressi", "deprime", "anxiete", "anxieu", "troubleanxieux", "troublepanique", "crisedepanique",
        "crisedangoisse", "troubledelapersonnalite", "troublealimentaire", "troubleobsessionnel", "troublebipolaire",
        "bipolaire", "anorexi", "boulimi", "insomni", "psychiatr", "psychose", "psychotherap", "therapeut",
        "schizophren", "traumatis", "posttraumat", "medicament", "antidepresseur", "anxiolytique", "diagnosti",
        "syndrome", "dissociati", "narcissi", "epuisementprofessionnel",
        "menstru", "cyclemenstruel", "ovulation", "grossesse", "avortement", "faussecouche", "endometriose",
        "intimite", "rapportsexuel", "relationsexuelle",
        "automutil", "suicid", "metuer"
    ]

    /// French clinical words matched only as whole words: the abbreviations for ADHD, PTSD, OCD and eating
    /// disorders, and words whose letters sit inside ordinary ones or that have an everyday meaning too.
    static let frenchClinicalWholeWords: Set<String> = [
        "tdah", "tspt", "toc", "tca", "sopk", "maniaque", "maniaques", "autiste", "autistes", "enceinte"
    ]

    /// French profanity and slurs blocked from a listed item's name, matched as substrings of the normalized
    /// name (accents and leetspeak folded, separators removed). Quebec's own swear words are here too.
    static let frenchBlockedNameStems: [String] = [
        "merde", "putain", "connard", "connasse", "encule", "enfoire", "salaud", "petasse", "branleur",
        "trouducul", "couille", "niquer", "filsdepute", "tabarnak", "tabarnac", "calisse", "bougnoule", "youpin",
        "gouine", "tarlouze", "violeur", "pedophil"
    ]

    /// French words blocked only as whole words, because each sits inside ordinary words
    /// ("pute" in "computer", "salope" in "salopette", "pede" in "pedestal").
    static let frenchBlockedNameWholeWords: Set<String> = [
        "pute", "putes", "salope", "salopes", "pede", "pedes", "negre", "negres", "negresse", "ostie", "estie",
        "crisse", "plotte", "fdp"
    ]
}
