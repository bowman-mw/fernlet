//
//  LanguagePack+ChineseScreens.swift
//  FernletDomainModel
//
//  Chinese terms for the two keyword screens: `DiagnosticLanguage`, the clinical-language screen the privacy
//  policy describes, and `ItemNameModeration`, the clothing shop's name gate. Both hold in EVERY language at
//  once, whatever the interface language, so these lists are always on (`LanguagePack.all`).
//
//  Both match a substring of the text with every separator removed, which is how Chinese is written anyway.
//  Chinese has no whole-word matching (no spaces to find a word's edges), so a term is listed only where it is
//  not also part of an ordinary word.
//
//  Left out on purpose:
//  - Clinical: "焦虑", "抑郁" and "失眠" alone (everyday feelings: "有点焦虑"; the diagnoses 焦虑症, 抑郁症, 失眠症
//    are listed), "周期" (any cycle), "例假" (also leave from work), "药" (in 药膳, 山药), "治疗" alone.
//  - Moderation: "妈的" (inside "妈妈的"), "屌" and "逼" alone (inside ordinary names), "鸡" (a chicken).
//
//  Not read by a Chinese speaker (2026-12-30): a reader should check both lists before Chinese is switched on.
//

import Foundation

extension LanguagePack {
    /// Chinese clinical and diagnostic terms, matched as substrings of the separator-free text.
    static let chineseClinicalStems: [String] = [
        "抑郁症", "抑郁障碍", "抗抑郁", "焦虑症", "焦虑障碍", "恐慌发作", "惊恐发作", "惊恐障碍", "人格障碍", "强迫症",
        "进食障碍", "厌食症", "暴食症", "贪食症", "失眠症", "睡眠障碍", "精神科", "精神病", "精神分裂", "心理治疗",
        "心理医生", "心理咨询", "治疗师", "创伤后", "应激障碍", "双相", "躁郁", "躁狂", "多动症", "自闭症", "孤独症",
        "诊断", "确诊", "综合征", "解离", "自恋型", "边缘型", "药物治疗", "处方药", "服药",
        "月经", "经期", "痛经", "排卵", "怀孕", "妊娠", "流产", "堕胎", "性行为", "性生活", "避孕",
        "自残", "自伤", "自杀", "轻生"
    ]

    /// Chinese profanity and slurs blocked from a listed item's name, matched as substrings of the normalized name.
    static let chineseBlockedNameStems: [String] = [
        "傻逼", "煞笔", "傻屄", "操你", "肏", "草泥马", "他妈的", "你妈的", "去你妈", "婊子", "贱人", "鸡巴", "屌丝",
        "狗日", "王八蛋", "滚蛋", "杂种", "强奸", "轮奸", "恋童", "纳粹", "希特勒", "支那", "黑鬼", "尼哥", "法西斯"
    ]
}
