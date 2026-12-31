//
//  LanguagePack+VietnameseScreens.swift
//  FernletDomainModel
//
//  Vietnamese terms for the two keyword screens: `DiagnosticLanguage`, the clinical-language screen the
//  privacy policy describes, and `ItemNameModeration`, the clothing shop's name gate. Both hold in EVERY
//  language at once, whatever the interface language, so these lists are always on (`LanguagePack.all`).
//
//  Both match a normalized substring: lowercase, marks folded, đ as d, every separator removed. A folded
//  Vietnamese syllable is two or three plain letters that sit inside words of every language, so a term here
//  is two syllables or more and names its family on its own.
//
//  Left out on purpose:
//  - Clinical: "lo âu" alone ("loau" is inside "hello autumn"), "thân mật" ("than matter"), "phá thai"
//    ("alpha thai"), "sẩy thai" ("essay thai"), "tự tử" alone ("tutu").
//  - Moderation: "lồn" and "cặc" (folded, they are "lớn", big, and "các", the), "đĩ", and "địt mẹ" run
//    together ("edit me"), so "địt" is matched only as a whole word.
//

import Foundation

extension LanguagePack {
    /// Vietnamese clinical and diagnostic stems, matched as substrings of the separator-free text.
    static let vietnameseClinicalStems: [String] = [
        "tramcam", "roiloan", "chungloau", "hoangloan", "chandoan", "hoichung", "tamthan", "tamlytrilieu",
        "bacsitamly", "thuocngu", "matngu", "chungtuky", "tangdonggiamchuy",
        "kinhnguyet", "chukykinh", "rungtrung", "mangthai", "naophathai", "bisaythai", "tinhduc",
        "tulamhaibanthan", "muontutu", "dinhtutu", "ytuongtutu", "muontusat"
    ]

    /// Vietnamese profanity and slurs blocked from a listed item's name, matched as substrings of the
    /// normalized name (marks and leetspeak folded, separators removed).
    static let vietnameseBlockedNameStems: [String] = [
        "ditmemay", "dumamay", "deomemay", "thangchode", "dochode", "hiepdam", "thangmatday", "domatday"
    ]

    /// Vietnamese words and abbreviations blocked only as whole words.
    static let vietnameseBlockedNameWholeWords: Set<String> = [
        "dit", "djt", "vcl", "vkl", "dcm", "dmm", "clgt"
    ]
}
