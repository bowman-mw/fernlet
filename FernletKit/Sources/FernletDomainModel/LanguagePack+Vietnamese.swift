//
//  LanguagePack+Vietnamese.swift
//  FernletDomainModel
//
//  Vietnamese matching vocabulary: the units, connectors and food words of typed Vietnamese food text. These
//  are words people TYPE, not words Fernlet writes, so the southern words ("muỗng", "ly") stand beside the
//  northern ones. Every key is folded (lowercase, no tone or vowel marks, đ as d): "thìa canh" → "thia canh".
//  People type with or without the marks. The engines that match typed text in place rather than folding it
//  take the marked spellings from `vietnameseTypedSpellings`.
//

import Foundation

extension LanguagePack {
    /// Vietnamese: the units and connectors of typed Vietnamese food text, its food words
    /// (`LanguagePack+VietnameseFoodWords.swift`), and the Vietnamese terms of the clinical-language and
    /// moderation screens (`LanguagePack+VietnameseScreens.swift`). No plural rule: a Vietnamese noun has
    /// one form.
    static let vietnamese = LanguagePack(
        language: .vietnamese,
        unitSpellings: vietnameseUnitSpellings,
        // The classifiers a count puts before the food: "2 quả trứng", "3 tép tỏi".
        countWords: ["qua", "trai", "tep", "con"],
        quantityConnectors: [],
        mealJoiners: ["va"],
        mealCompanions: ["voi"],
        companionModifiers: ["them", "nhieu", "it", "extra", "double", "gap doi"],
        joinedDishNames: [],
        pluralRules: [],
        foodWords: vietnameseFoodWords,
        clinicalStems: vietnameseClinicalStems,
        clinicalWholeWords: [],
        blockedNameStems: vietnameseBlockedNameStems,
        blockedNameWholeWords: vietnameseBlockedNameWholeWords,
        typedSpellings: vietnameseTypedSpellings,
        // "gà", "cá", "mì" and "bơ" are whole foods.
        shortestMealItem: 2
    )

    /// Vietnamese unit words → the unit token each means. Matching inputs only: "2 cốc" still stores `cup`.
    ///
    /// Left out on purpose: "bát", "chén" and "tô" (bowls of any size), "lon" (a can, and pork once
    /// folded) and "cân" (a kilogram, and English "can" once folded).
    static let vietnameseUnitSpellings: [String: RecipeUnit] = [
        "gam": .gram, "gr": .gram, "ki lo": .kilogram, "ky": .kilogram,
        "mi li lit": .milliliter, "lit": .liter,
        "coc": .cup,
        "thia canh": .tablespoon, "muong canh": .tablespoon,
        "thia ca phe": .teaspoon, "muong ca phe": .teaspoon,
        "ly": .glass,
        "lat": .slice,
        "mieng": .piece,
        "cai": .each, "chiec": .each,
        "phan": .serving, "khau phan": .serving, "suat": .serving
    ]

    /// Folded words of this pack → the spellings with marks that a person types for them. "kèm" and "cùng"
    /// join a second food as "với" does, but only with their marks: unmarked, "kem" is ice cream.
    static let vietnameseTypedSpellings: [String: [String]] = [
        "coc": ["cốc"], "thia canh": ["thìa canh"], "muong canh": ["muỗng canh"],
        "thia ca phe": ["thìa cà phê"], "muong ca phe": ["muỗng cà phê"], "lat": ["lát"], "mieng": ["miếng"],
        "cai": ["cái"], "chiec": ["chiếc"], "phan": ["phần"], "khau phan": ["khẩu phần"], "suat": ["suất"],
        "lit": ["lít"], "mi li lit": ["mi li lít"], "ky": ["ký"],
        "qua": ["quả"], "trai": ["trái"], "tep": ["tép"],
        "va": ["và"], "voi": ["với", "kèm", "cùng"],
        "them": ["thêm"], "nhieu": ["nhiều"], "it": ["ít"], "gap doi": ["gấp đôi"]
    ]
}
