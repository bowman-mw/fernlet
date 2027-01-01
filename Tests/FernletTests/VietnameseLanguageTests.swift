import Foundation
import Testing
import FernletDomainModel
import AIContext
@testable import AIProviders
@testable import Fernlet

/// Vietnamese's half of the language-sensitive engines: typed food, the two keyword screens, Settings search,
/// the passport's dates and the on-device prompt lines. `LanguagePackTests` checks that the pack is well
/// formed; these check what it reads.
@MainActor
struct VietnameseLanguageTests {
    nonisolated private static let vietnamese = InputLanguages([.vietnamese])

    // MARK: - Units and recipe lines

    @Test func vietnameseUnitWordsNormalizeToTheFrozenTokens() {
        let cases: [(String, RecipeUnit)] = [
            ("cốc", .cup), ("coc", .cup), ("thìa canh", .tablespoon), ("muỗng canh", .tablespoon),
            ("thìa cà phê", .teaspoon), ("thia ca phe", .teaspoon), ("ly", .glass), ("lát", .slice),
            ("miếng", .piece), ("cái", .each), ("khẩu phần", .serving), ("g", .gram), ("kg", .kilogram),
            ("ml", .milliliter)
        ]
        for (word, unit) in cases {
            #expect(RecipeUnit.normalized(word, languages: Self.vietnamese) == unit, "\(word)")
        }
        for word in ["cốc", "thìa canh", "lát"] {
            #expect(RecipeUnit.normalized(word, languages: .englishOnly) == nil, "\(word) read in English")
        }
    }

    @Test func aVietnameseRecipeLineReadsItsAmountUnitAndFood() throws {
        let cases: [(String, Double, String, String)] = [
            ("2 cốc sữa", 2, "cup", "sữa"), ("1 thìa canh dầu ăn", 1, "tbsp", "dầu ăn"),
            ("1 thìa cà phê muối", 1, "tsp", "muối"), ("200 g ức gà", 200, "g", "ức gà"),
            ("3 lát bánh mì", 3, "slice", "bánh mì")
        ]
        for (line, quantity, unit, name) in cases {
            let parsed = try #require(RecipeWebImporter.parseIngredientLine(line, languages: Self.vietnamese), "\(line)")
            #expect(parsed.quantity == quantity && parsed.unit == unit && parsed.name == name, "\(line): \(parsed)")
        }
        let eggs = try #require(RecipeWebImporter.parseIngredientLine("3 quả trứng", languages: Self.vietnamese))
        #expect(eggs.unit == "each" && eggs.name == "trứng")
    }

    // MARK: - Meals and food words

    @Test func aVietnameseMealSplitsAtItsJoinersWithOrWithoutMarks() {
        let items = { (text: String) in MealItemSplitter.items(from: text, languages: Self.vietnamese) }
        #expect(items("cơm với gà và rau") == ["cơm", "gà", "rau"])
        #expect(items("com voi ga va rau") == ["com", "ga", "rau"])
        #expect(items("trà sữa với ít đường") == ["trà sữa với ít đường"])
        #expect(items("bánh kem") == ["bánh kem"])
        #expect(MealItemSplitter.items(from: "cơm với gà", languages: .englishOnly) == ["cơm với gà"])
    }

    @Test func vietnameseFoodReadsAsTheCatalogsWords() {
        let cases = [
            ("cơm", "rice"), ("com", "rice"), ("gà", "chicken"), ("thịt bò", "beef"), ("trứng", "egg"),
            ("sữa", "milk"), ("phở", "pho"), ("bún", "rice noodles"), ("bánh mì", "bread french"),
            ("đậu phụ", "tofu"), ("dau phu", "tofu"), ("rau", "vegetable"), ("cá", "fish"), ("tôm", "shrimp"),
            ("2 quả trứng luộc", "2 qua egg boiled"), ("ức gà nướng", "chicken breast grilled")
        ]
        for (typed, english) in cases {
            #expect(FoodQueryTranslation.english(for: typed, languages: Self.vietnamese) == english, "\(typed)")
        }
        #expect(FoodQueryTranslation.english(for: "thịt bò", languages: .englishOnly) == "thịt bò")
    }

    @Test func marksSeparateTheWordsFoldingMakesOne() {
        let cases = [
            ("bò", "beef"), ("bo", "beef"), ("bơ", "butter"), ("dừa", "coconut"), ("dưa", "melon"),
            ("dứa", "pineapple"), ("dâu", "strawberry"), ("đậu", "beans"), ("dầu", "oil"), ("tỏi", "garlic"),
            ("cà", "eggplant")
        ]
        for (typed, english) in cases {
            #expect(FoodQueryTranslation.english(for: typed, languages: Self.vietnamese) == english, "\(typed)")
        }
        #expect(FoodQueryTranslation.english(for: "tôi", languages: Self.vietnamese) == "tôi")
    }

    @Test func aMarkedReadingIsNeverReadASecondTime() throws {
        let table = try #require(LanguagePack.pack(for: .vietnamese)).foodWords
        for (word, english) in table.marked {
            #expect(word == word.lowercased() && !word.isEmpty, "\(word)")
            #expect(FoodQueryTranslation.english(for: english, languages: Self.vietnamese) == english, "\(word)")
        }
    }

    // MARK: - The keyword screens (on in every language)

    @Test func vietnameseClinicalLanguageIsCaughtAndOrdinaryTextIsNot() {
        for text in ["Tôi bị trầm cảm", "tram cam", "rối loạn lo âu", "Đi gặp bác sĩ tâm lý", "Chẩn đoán mới",
                     "Tôi đang mang thai", "Kinh nguyệt đến sớm", "Đêm qua mất ngủ"] {
            #expect(DiagnosticLanguage.contains(text), "not caught: \(text)")
        }
        for text in ["Hôm nay ăn phở bò", "Ngủ đủ tám tiếng", "Đi dạo trong công viên", "Hello autumn leaves",
                     "Une tutu rose", "More than matter", "Pad thai with tofu"] {
            #expect(!DiagnosticLanguage.contains(text), "over-matched: \(text)")
        }
    }

    @Test func vietnameseProfanityIsBlockedAndOrdinaryNamesAreNot() {
        for name in ["Địt", "đụ má mày", "VCL", "Đồ chó đẻ"] {
            #expect(!ItemNameModeration.isAllowedForListing(name), "\(name)")
        }
        for name in ["Áo lớn", "Các màu", "Mũ len", "Edit me", "Dumas cape", "Chicken hat"] {
            #expect(ItemNameModeration.isAllowedForListing(name), "\(name)")
        }
    }

    // MARK: - Settings search

    @Test func everySettingsEntryHasVietnameseSynonymsAndIsFoundByTheFirst() throws {
        let table = SettingsSearchSynonyms.table(for: .vietnamese)
        #expect(Set(table.keys) == Set(SettingsSearchIndex.entries.map(\.title)))
        for entry in SettingsSearchIndex.entries {
            let first = try #require(table[entry.title]?.first)
            let found = SettingsSearchIndex.results(for: first, languages: Self.vietnamese, met: Set(SettingsSearchRequirement.allCases))
            #expect(found.contains { $0.id == entry.id }, "\"\(first)\" does not find \(entry.title)")
        }
    }

    @Test func vietnameseQueriesFindTheirScreensWithOrWithoutMarks() {
        let cases = [("thông báo", "Notifications"), ("thong bao", "Notifications"), ("chế độ tối", "Dark mode"),
                     ("calo", "Show calories"), ("kinh nguyệt", "Period tracking"), ("xoa tat ca", "Delete everything"),
                     ("mật mã", "App lock"), ("đồng bộ", "Sync to iCloud"), ("dong bo", "Sync to iCloud")]
        for (query, title) in cases {
            #expect(SettingsSearchIndex.results(for: query, languages: Self.vietnamese).map(\.title).contains(title), "\(query)")
        }
        #expect(SettingsSearchIndex.results(for: "thông báo").isEmpty)
    }

    // MARK: - Dates and prompts

    @Test func aVietnameseStampDateReadsTheVietnameseWay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 14)))
        #expect(PassportDates.short(date, calendar: calendar, language: .vietnamese) == "14 THG 3 2026")
        #expect(PassportDates.long(date, calendar: calendar, language: .vietnamese) == "14 tháng 3 năm 2026")
    }

    @Test func aVietnamesePromptAsksForBanAndSendsNoTermOfAddress() throws {
        let vietnamese = AIPromptLanguage(language: .vietnamese, address: .feminine)
        #expect(vietnamese.address == nil)
        #expect(vietnamese.includedFieldNames == ["promptLanguage"])
        let reply = try #require(vietnamese.replyInstruction)
        #expect(reply.hasPrefix("Write your reply in Vietnamese."))
        #expect(reply.contains("Address the person as bạn"))
    }
}
