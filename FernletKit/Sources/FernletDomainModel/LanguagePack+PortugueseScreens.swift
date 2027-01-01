//
//  LanguagePack+PortugueseScreens.swift
//  FernletDomainModel
//
//  Portuguese terms for the two keyword screens: `DiagnosticLanguage`, the clinical-language screen the privacy
//  policy describes, and `ItemNameModeration`, the clothing shop's name gate. Both hold in EVERY language at
//  once, whatever the interface language, so these lists are always on (`LanguagePack.all`).
//
//  Both match a normalized substring: lowercase, accents folded, every separator removed. A short word that
//  sits inside ordinary words is matched only as a WHOLE word: "toc" (the Portuguese OCD) is inside "toca",
//  "porra" inside "porrada", "foda" inside "fodase" and little else, "viado" beside "viaduto".
//
//  Left out on purpose:
//  - Clinical: "regras" (a period in Portugal, but far more often rules), "ciclo" alone (Spanish already has it),
//    "tratamento", "comprimidos", "remédio" and "esgotado" (too common in everyday text).
//  - Moderation: "piranha" (a fish), "macaco" (a monkey, and a jumpsuit the shop could sell), "sapatão" (a big
//    shoe), "crioulo" (also Creole), "corno" and "otário" (mild; "otario" sits inside "notario"), "pau", "pica"
//    and "rola" (everyday words).
//

import Foundation

extension LanguagePack {
    /// Portuguese clinical and diagnostic stems, matched as substrings of the separator-free text. Each covers
    /// its family once folded: "ansios" is ansioso and ansiosa, "menstrua" is menstruação and menstrual.
    static let portugueseClinicalStems: [String] = [
        "transtorno", "sindrome", "depressao", "depressiv", "deprimid", "ansiedade", "ansios", "ansiolitic",
        "antidepressiv", "esquizofren", "psicose", "psicotic", "psiquiatr", "psicoterap", "terapeut",
        "medicament", "medicacao", "diagnostic", "postraumat", "obsessivocompulsiv", "ataquedepanico",
        "crisedepanico", "crisedeansiedade", "transtornoalimentar", "anorexi", "bulimi", "insonia",
        "dissocia", "narcisis", "burnout",
        "menstrua", "ovulacao", "gravidez", "aborto", "endometriose", "intimidade", "relacaosexual",
        "automutila", "suicid", "mematar"
    ]

    /// Portuguese clinical words matched only as whole words: the abbreviations for OCD, ADHD and PTSD,
    /// and words whose letters sit inside ordinary ones or that have an everyday meaning too.
    static let portugueseClinicalWholeWords: Set<String> = [
        "toc", "tdah", "tept", "maniaco", "maniaca", "maniacos", "maniacas", "autista", "autistas",
        "gravida", "gravidas"
    ]

    /// Portuguese profanity and slurs blocked from a listed item's name, matched as substrings of the normalized
    /// name (accents and leetspeak folded, separators removed).
    static let portugueseBlockedNameStems: [String] = [
        "merda", "caralho", "foder", "fodase", "fodid", "filhodaputa", "filhadaputa", "putaquepariu", "putaria",
        "buceta", "boceta", "xoxota", "cuzao", "arrombad", "babaca", "punheta", "vagabund", "desgracad",
        "traveco", "estuprador", "pedofil"
    ]

    /// Portuguese words blocked only as whole words, because each sits inside ordinary words
    /// ("porra" in "porrada", "viado" beside "viaduto", "puta" in "reputation").
    static let portugueseBlockedNameWholeWords: Set<String> = [
        "porra", "foda", "fodas", "viado", "viados", "bicha", "bichas", "pqp", "vsf", "puta", "putas",
        "puto", "putos"
    ]
}
