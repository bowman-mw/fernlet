//
//  LanguagePack+Chinese.swift
//  FernletDomainModel
//
//  Chinese matching vocabulary: the units, connectors and food words of typed Chinese food text. These are words
//  people TYPE, not words Fernlet writes. Chinese is typed without spaces, so `ChineseTextSpacing` cuts the text
//  into these words first; every key is therefore one unbroken word.
//

import Foundation

extension LanguagePack {
    /// Chinese (Simplified): the units and connectors of typed Chinese food text, its food words
    /// (`LanguagePack+ChineseFoodWords.swift`), and the Chinese terms of the clinical-language and moderation
    /// screens (`LanguagePack+ChineseScreens.swift`).
    static let chinese = LanguagePack(
        language: .chinese,
        unitSpellings: chineseUnitSpellings,
        countWords: [
            "瓣", "颗", "粒", "根", "条", "枚", "朵", "头", "把", "棵", "张", "段", "串", "包", "袋", "罐", "瓶", "听", "盒"
        ],
        // "的" after a unit ("两杯的牛奶") is rare, and inside a name ("妈妈的汤") it must stay.
        quantityConnectors: [],
        mealJoiners: ["和", "加", "还有", "以及", "外加", "加上"],
        mealCompanions: ["配", "搭配"],
        // "汉堡配双份芝士" reads as two foods: a modifier cannot be told from a food without a space after it.
        companionModifiers: [],
        // Whole dish names are kept whole by `chineseWholeWords`, which needs no connector between spaces.
        joinedDishNames: [],
        pluralRules: [
            // Chinese has no plural; "们" on a food word is the one ending that can be dropped.
            PluralRule(suffix: "们", minimumStemLength: 1)
        ],
        foodWords: chineseFoodWords,
        clinicalStems: chineseClinicalStems,
        clinicalWholeWords: [],
        blockedNameStems: chineseBlockedNameStems,
        blockedNameWholeWords: []
    )

    /// Chinese unit words → the unit token each means. Matching inputs only: "2 杯" still stores `cup`.
    ///
    /// "斤" is 500 g and reads as the pound (454 g), the nearest unit there is; "两" (50 g) is left out, since it is
    /// also the number two. "碗", "盘" and "碟" hold one serving. "勺" alone reads as a tablespoon.
    static let chineseUnitSpellings: [String: RecipeUnit] = [
        "毫克": .milligram, "克": .gram, "公克": .gram,
        "千克": .kilogram, "公斤": .kilogram,
        "斤": .pound, "磅": .pound, "盎司": .ounce, "安士": .ounce,
        "液量盎司": .fluidOunce,
        "毫升": .milliliter, "升": .liter, "公升": .liter,
        "杯": .cup, "量杯": .cup,
        "汤匙": .tablespoon, "大勺": .tablespoon, "大匙": .tablespoon, "汤勺": .tablespoon, "勺": .tablespoon,
        "茶匙": .teaspoon, "小勺": .teaspoon, "小匙": .teaspoon,
        "玻璃杯": .glass,
        "片": .slice,
        "块": .piece,
        "个": .each, "只": .each,
        "份": .serving, "人份": .serving, "碗": .serving, "盘": .serving, "碟": .serving
    ]

    /// Words that hold a connector's character ("和", "加", "配") and are one word: `ChineseTextSpacing`
    /// reads them whole, so "和牛" is never "and" + "牛". Dish names whose number is part of the name stand here too.
    static let chineseWholeWords: Set<String> = [
        "和牛", "和风", "和果子", "温和", "加拿大", "加州", "加餐", "加仑", "配菜", "配料", "配方", "搭配",
        "三杯鸡", "三明治", "三文鱼", "五花肉", "八角", "千层面", "百香果", "四季豆", "九层塔", "一品锅", "八宝粥",
        "五香", "十三香", "半熟", "全麦", "添加", "增加", "加热", "加工", "加入", "加量", "饱和", "暖和", "和面",
        "配送", "配餐", "分配", "调配", "配比"
    ]
}
