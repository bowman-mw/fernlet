import Foundation
import Testing
import FernletDomainModel
import AIContext
@testable import AIProviders
@testable import Fernlet

/// Chinese's half of the language-sensitive engines: the spacing of unspaced text, typed food, the two keyword
/// screens, Settings search, the passport's dates and the on-device prompt lines. `LanguagePackTests` checks that
/// the pack is well formed; these check what it reads.
@MainActor
struct ChineseLanguageTests {
    nonisolated private static let chinese = InputLanguages([.chinese], localization: "zh-Hans")

    // MARK: - Spacing

    @Test func unspacedChineseIsCutAtNumbersUnitsAndConnectors() {
        let cases = [
            ("2个鸡蛋", "2 个 鸡蛋"), ("两杯牛奶", "2 杯 牛奶"), ("半个牛油果", "0.5 个 牛油果"), ("十二片面包", "12 片 面包"),
            ("鸡肉和米饭", "鸡肉 和 米饭"), ("200克鸡胸肉沙拉", "200 克 鸡胸肉沙拉"), ("和牛汉堡", "和牛汉堡"),
            ("三明治", "三明治"), ("三杯鸡", "三杯鸡"), ("鸡胸肉，200克", "鸡胸肉,200 克"), ("1/2杯燕麦", "1/2 杯 燕麦")
        ]
        for (typed, spaced) in cases {
            #expect(ChineseTextSpacing.spaced(typed, splittingFoods: false) == spaced, "\(typed)")
        }
        #expect(ChineseTextSpacing.spaced("鸡胸肉沙拉", splittingFoods: true) == "鸡胸肉 沙拉")
        #expect(ChineseTextSpacing.spaced("2 eggs and toast", splittingFoods: true) == "2 eggs and toast")
        #expect(InputLanguages.englishOnly.spaced("2个鸡蛋") == "2个鸡蛋")
        // A jin is 500 g and a liang 50 g; "一两个" is one or two.
        #expect(ChineseTextSpacing.spaced("2斤牛腩", splittingFoods: false) == "1000 克 牛腩")
        #expect(ChineseTextSpacing.spaced("一两肉末", splittingFoods: false) == "50 克 肉末")
        #expect(ChineseTextSpacing.spaced("一两个鸡蛋", splittingFoods: false) == "1-2 个 鸡蛋")
    }

    // MARK: - Units and recipe lines

    @Test func chineseUnitWordsNormalizeToTheFrozenTokens() {
        let cases: [(String, RecipeUnit)] = [
            ("杯", .cup), ("汤匙", .tablespoon), ("大勺", .tablespoon), ("茶匙", .teaspoon), ("克", .gram), ("公斤", .kilogram),
            ("毫升", .milliliter), ("片", .slice), ("块", .piece), ("个", .each), ("份", .serving), ("碗", .serving)
        ]
        for (word, unit) in cases {
            #expect(RecipeUnit.normalized(word, languages: Self.chinese) == unit, "\(word)")
        }
        #expect(RecipeUnit.normalized("杯", languages: .englishOnly) == nil)
    }

    @Test func aChineseRecipeLineReadsItsAmountUnitAndFood() throws {
        let cases: [(String, Double, String, String)] = [
            ("2杯面粉", 2, "cup", "面粉"), ("1汤匙橄榄油", 1, "tbsp", "橄榄油"), ("200克鸡胸肉", 200, "g", "鸡胸肉"),
            ("鸡胸肉200克", 200, "g", "鸡胸肉"), ("三片面包", 3, "slice", "面包"), ("2个鸡蛋", 2, "serving", "鸡蛋"),
            ("1又1/2杯牛奶", 1.5, "cup", "牛奶"), ("一杯半面粉", 1.5, "cup", "面粉"), ("半斤虾仁", 250, "g", "虾仁"),
            ("鸡胸肉（去皮）约200克", 200, "g", "鸡胸肉"), ("番茄2个（约300克）", 300, "g", "番茄"), ("生抽：2勺", 2, "tbsp", "生抽"),
            ("姜 5-6片", 5, "slice", "姜"), ("盐2g", 2, "g", "盐")
        ]
        for (line, quantity, unit, name) in cases {
            let parsed = try #require(RecipeWebImporter.parseIngredientLine(line, languages: Self.chinese), "\(line)")
            #expect(parsed.quantity == quantity && parsed.unit == unit && parsed.name == name, "\(line): \(parsed)")
        }
    }

    // MARK: - Whole recipes

    @Test func aChineseCaptionReadsItsListItsPartsAndItsNumberedSteps() throws {
        let caption = "红烧肉🔥 用料：五花肉500克、冰糖30克、生抽2勺、盐少许 做法：第一步，五花肉切块焯水。第二步，炒糖色，放入肉块翻炒。#红烧肉"
        let draft = try #require(PastedRecipeReader.readLineByLine(caption, languages: Self.chinese))
        #expect(draft.name == "红烧肉" && draft.ingredients.map(\.food) == ["五花肉", "冰糖", "生抽", "盐"])
        #expect(draft.ingredients.map(\.quantity) == [500, 30, 2, nil] && draft.ingredients.map(\.unit) == ["g", "g", "tbsp", nil])
        #expect(draft.steps == ["五花肉切块焯水。", "炒糖色，放入肉块翻炒。"])
    }

    @Test func aChineseCardReadsItsBracketedHeadingsAndServings() throws {
        let card = "【牛腩煲】\n【材料】（4人份）\n牛腩 2斤\n白萝卜 1根\n【调料】\n生抽 3大勺\n【步骤】\n①牛腩焯水10分钟\n②加水炖1.5小时"
        let draft = try #require(PastedRecipeReader.readLineByLine(card, languages: Self.chinese))
        #expect(draft.name == "牛腩煲" && draft.servings == 4)
        #expect(draft.ingredients.map(\.food) == ["牛腩", "白萝卜", "生抽"] && draft.ingredients.first?.quantity == 1000)
        #expect(draft.steps == ["牛腩焯水10分钟", "加水炖1.5小时"])
    }

    @Test func traditionalCharactersReadAndTheLineKeepsThem() throws {
        let draft = try #require(PastedRecipeReader.readLineByLine("電鍋雞湯\n材料\n雞腿 2隻\n薑 三片\n鹽 少許\n作法\n1. 雞腿洗淨", languages: Self.chinese))
        #expect(draft.ingredients.map(\.food) == ["鸡腿", "姜", "盐"] && draft.ingredients.first?.original == "雞腿 2隻")
        #expect(draft.steps == ["雞腿洗淨"])
    }

    @Test func aListWithNoHeadingEndsAtTheFirstSentenceAndProseIsNoRecipe() throws {
        let draft = try #require(PastedRecipeReader.readLineByLine("减脂餐\n鸡胸肉200g\n西兰花100g\n鸡胸肉切成小块，腌制15分钟。\n煎熟即可。", languages: Self.chinese))
        #expect(draft.ingredients.count == 2 && draft.steps == ["鸡胸肉切成小块，腌制15分钟。", "煎熟即可。"])
        #expect(ChineseRecipeText.draft(of: "今天去了公园，走了3公里，天气很好。") == nil)
        for line in ["煮10分钟", "烤箱预热180度", "3人份", "6成热", "切成2厘米的段"] {
            #expect(ForeignRecipeLine.amount(of: line, words: .chinese) == nil, "\(line)")
        }
    }

    /// The translate-first path, for a Chinese recipe in an app shown in English: the same lines, sorted.
    @Test func aChineseRecipeIsSortedForTheTranslator() {
        #expect(RecipeSourceWords.words(for: "zh-Hans")?.code == "zh" && RecipeSourceWords.words(for: "zh-Hant")?.code == "zh")
        let lines = ForeignRecipeText.lines(of: "食材：鸡蛋3个、盐适量\n做法：打散", words: .chinese)
        #expect(lines.map(\.isIngredient) == [false, true, true, false, false])
        #expect(lines.first?.kind == .heading("Ingredients:") && lines[3].kind == .heading("Method:"))
    }

    // MARK: - Meals and food words

    @Test func aChineseMealSplitsAtItsConnectors() {
        let items = { (text: String) in MealItemSplitter.items(from: text, languages: Self.chinese) }
        #expect(items("鸡肉和米饭") == ["鸡肉", "米饭"])
        #expect(items("牛排配土豆，还有沙拉") == ["牛排", "土豆", "沙拉"])
        #expect(items("和牛汉堡") == ["和牛汉堡"])
        #expect(items("米饭") == ["米饭"])
        #expect(items("一碗米饭，两个鸡蛋和一杯豆浆") == ["1 碗 米饭", "2 个 鸡蛋", "1 杯 豆浆"])
        #expect(MealItemSplitter.items(from: "鸡肉和米饭", languages: .englishOnly) == ["鸡肉和米饭"])
    }

    @Test func chineseFoodReadsAsTheCatalogsWords() {
        let cases = [
            ("苹果", "apple"), ("2个鸡蛋", "2 egg"), ("炒饭", "rice fried"), ("全麦面包", "bread whole wheat"),
            ("鸡胸肉", "chicken breast"), ("牛油果", "avocado"), ("一杯牛奶", "1 cup milk"), ("一碗米饭", "1 bowl rice white cooked"), ("三瓣大蒜", "3 garlic"), ("鸡胸肉沙拉", "chicken breast salad"),
            ("煮土豆", "boiled potato"), ("浓缩咖啡", "coffee espresso")
        ]
        for (typed, english) in cases {
            #expect(FoodQueryTranslation.english(for: typed, languages: Self.chinese) == english, "\(typed)")
        }
        #expect(FoodQueryTranslation.english(for: "苹果", languages: .englishOnly) == "苹果")
    }

    // MARK: - The keyword screens (on in every language)

    @Test func chineseClinicalLanguageIsCaughtAndOrdinaryChineseIsNot() {
        for text in ["我有抑郁症", "被确诊为焦虑症", "今天去看了心理医生", "我怀孕了", "这个月月经提前了", "我想自杀", "开始服药了"] {
            #expect(DiagnosticLanguage.contains(text), "not caught: \(text)")
        }
        for text in ["今天吃了鸡蛋和培根", "最近有点焦虑", "晚上炖了山药排骨汤", "睡了八个小时", "和狗狗去了公园", "试了一个新食谱"] {
            #expect(!DiagnosticLanguage.contains(text), "over-matched: \(text)")
        }
    }

    @Test func chineseProfanityIsBlockedAndOrdinaryNamesAreNot() {
        for name in ["傻逼帽子", "操你", "他 妈 的"] {
            #expect(!ItemNameModeration.isAllowedForListing(name), "\(name)")
        }
        for name in ["妈妈的帽子", "毛线手套", "小鸡帽", "红色围巾", "Knit mittens"] {
            #expect(ItemNameModeration.isAllowedForListing(name), "\(name)")
        }
    }

    // MARK: - Settings search

    @Test func everySettingsEntryHasChineseSynonymsAndIsFoundByTheFirst() throws {
        let table = SettingsSearchSynonyms.table(for: .chinese)
        #expect(Set(table.keys) == Set(SettingsSearchIndex.entries.map(\.title)))
        for entry in SettingsSearchIndex.entries {
            let first = try #require(table[entry.title]?.first)
            let found = SettingsSearchIndex.results(for: first, languages: Self.chinese, met: Set(SettingsSearchRequirement.allCases))
            #expect(found.contains { $0.id == entry.id }, "\"\(first)\" does not find \(entry.title)")
        }
    }

    @Test func chineseQueriesFindTheirScreens() {
        let cases = [("通知", "Notifications"), ("深色", "Dark mode"), ("热量", "Show calories"), ("月经", "Period tracking"),
                     ("全部删除", "Delete everything"), ("AI", "AI status"), ("密码", "App lock"), ("喝水", "Daily water target")]
        for (query, title) in cases {
            #expect(SettingsSearchIndex.results(for: query, languages: Self.chinese).map(\.title).contains(title), "\(query)")
        }
        #expect(SettingsSearchIndex.results(for: "深色").isEmpty)
    }

    // MARK: - Dates and prompts

    @Test func aChineseStampDateReadsTheChineseWay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 14)))
        #expect(PassportDates.short(date, calendar: calendar, language: .chinese) == "2026年3月14日")
        #expect(PassportDates.long(date, calendar: calendar, language: .chinese) == "2026年3月14日")
    }

    @Test func aChinesePromptAsksForSimplifiedChineseAndSendsNoTermOfAddress() throws {
        let chinese = AIPromptLanguage(language: .chinese, address: .feminine)
        #expect(chinese.address == nil)
        #expect(chinese.includedFieldNames == ["promptLanguage"])
        let reply = try #require(chinese.replyInstruction)
        #expect(reply.hasPrefix("Write your reply in Simplified Chinese."))
        #expect(reply.contains("never 您"))
    }
}
