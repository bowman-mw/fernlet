import Foundation
import Testing
import FernletDomainModel
import AIContext
@testable import AIProviders
@testable import Fernlet

/// German's half of the language-sensitive engines: typed food, the two keyword screens, Settings search, the
/// passport's dates and the on-device prompt lines. `LanguagePackTests` checks that the pack is well formed; these
/// check what it reads.
@MainActor
struct GermanLanguageTests {
    nonisolated private static let german = InputLanguages([.german])

    // MARK: - Units and recipe lines

    @Test func germanUnitWordsNormalizeToTheFrozenTokens() {
        let cases: [(String, RecipeUnit)] = [
            ("Tasse", .cup), ("Tassen", .cup), ("Esslöffel", .tablespoon), ("EL", .tablespoon), ("TL", .teaspoon),
            ("Teelöffel", .teaspoon), ("Gramm", .gram), ("Kilo", .kilogram), ("Scheiben", .slice), ("Stück", .piece),
            ("Stk.", .piece), ("Gläser", .glass), ("Portionen", .serving), ("Liter", .liter), ("Pfund", .pound)
        ]
        for (word, unit) in cases {
            #expect(RecipeUnit.normalized(word, languages: Self.german) == unit, "\(word)")
        }
        for word in ["Tasse", "Esslöffel", "Scheiben"] {
            #expect(RecipeUnit.normalized(word, languages: .englishOnly) == nil, "\(word) read in English")
        }
    }

    @Test func aGermanRecipeLineReadsItsAmountUnitAndFood() throws {
        let cases: [(String, Double, String, String)] = [
            ("2 Tassen Mehl", 2, "cup", "Mehl"), ("1 EL Olivenöl", 1, "tbsp", "Olivenöl"),
            ("½ TL Salz", 0.5, "tsp", "Salz"), ("200 Gramm Hähnchenbrust", 200, "g", "Hähnchenbrust"),
            ("3 Scheiben Brot", 3, "slice", "Brot")
        ]
        for (line, quantity, unit, name) in cases {
            let parsed = try #require(RecipeWebImporter.parseIngredientLine(line, languages: Self.german), "\(line)")
            #expect(parsed.quantity == quantity && parsed.unit == unit && parsed.name == name, "\(line): \(parsed)")
        }
        let garlic = try #require(RecipeWebImporter.parseIngredientLine("3 Zehen Knoblauch", languages: Self.german))
        #expect(garlic.unit == "each" && garlic.name == "Knoblauch")
    }

    // MARK: - Meals and food words

    @Test func aGermanMealSplitsAtUndAndMit() {
        let items = { (text: String) in MealItemSplitter.items(from: text, languages: Self.german) }
        #expect(items("Hähnchen mit Reis und Brokkoli") == ["Hähnchen", "Reis", "Brokkoli"])
        #expect(items("Burger mit extra Käse") == ["Burger mit extra Käse"])
        #expect(items("Himmel und Erde") == ["Himmel und Erde"])
        #expect(MealItemSplitter.items(from: "Hähnchen mit Reis", languages: .englishOnly) == ["Hähnchen mit Reis"])
    }

    @Test func germanFoodReadsAsTheCatalogsWords() {
        let cases = [
            ("Apfel", "apple"), ("Äpfel", "apple"), ("2 Eier", "2 egg"), ("Rührei", "egg scrambled"),
            ("gebratener Reis", "rice fried"), ("Vollkornbrot", "bread whole wheat"), ("Hähnchenbrust", "chicken breast"),
            ("gekochte Kartoffeln", "potato boiled"), ("Weißbrot", "bread white"), ("Avocados", "avocado"),
            ("Magerquark", "cottage cheese nonfat"), ("Espresso", "coffee espresso"), ("Paprika", "pepper sweet"),
            ("gegrillter Lachs", "grilled salmon"), ("Pommes", "french fries")
        ]
        for (typed, english) in cases {
            #expect(FoodQueryTranslation.english(for: typed, languages: Self.german) == english, "\(typed)")
        }
        #expect(FoodQueryTranslation.english(for: "Äpfel", languages: .englishOnly) == "Äpfel")
    }

    // MARK: - The keyword screens (on in every language)

    @Test func germanClinicalLanguageIsCaughtAndOrdinaryGermanIsNot() {
        for text in ["Ich habe Depressionen", "Angststörung", "Meine Psychiaterin rief an", "Ich habe ADHS", "Ich bin schwanger",
                     "Mein Zyklus kam früher", "ein neues Medikament", "Ich denke an Selbstmord", "Essstörung", "eine manische Phase"] {
            #expect(DiagnosticLanguage.contains(text), "not caught: \(text)")
        }
        for text in ["Ich habe Eier mit Speck gegessen", "Romanische Kirchen angesehen", "Der Flautist war toll", "Neues Rezept ausprobiert",
                     "In der Regel laufe ich morgens", "Heute war ein guter Tag", "Acht Stunden geschlafen", "Mit dem Hund im Park"] {
            #expect(!DiagnosticLanguage.contains(text), "over-matched: \(text)")
        }
    }

    @Test func germanProfanityIsBlockedAndOrdinaryNamesAreNot() {
        for name in ["Scheißhose", "Arschloch", "Sch3isse", "Arsch", "F i c k e n"] {
            #expect(!ItemNameModeration.isAllowedForListing(name), "\(name)")
        }
        for name in ["Marschstiefel", "Pferdeschwanz", "Strickmütze", "Schicke Jacke", "Knit mittens", "Chicken hat"] {
            #expect(ItemNameModeration.isAllowedForListing(name), "\(name)")
        }
    }

    // MARK: - Settings search

    @Test func everySettingsEntryHasGermanSynonymsAndIsFoundByTheFirst() throws {
        let table = SettingsSearchSynonyms.table(for: .german)
        #expect(Set(table.keys) == Set(SettingsSearchIndex.entries.map(\.title)))
        for entry in SettingsSearchIndex.entries {
            let first = try #require(table[entry.title]?.first)
            let found = SettingsSearchIndex.results(for: first, languages: Self.german, met: Set(SettingsSearchRequirement.allCases))
            #expect(found.contains { $0.id == entry.id }, "\"\(first)\" does not find \(entry.title)")
        }
    }

    @Test func germanQueriesFindTheirScreens() {
        let cases = [("Mitteilungen", "Notifications"), ("Benachrichtigungen", "Notifications"), ("Dunkelmodus", "Dark mode"),
                     ("Kalorien", "Show calories"), ("Regel", "Period tracking"), ("alles löschen", "Delete everything"),
                     ("KI", "AI status"), ("Passwort", "App lock"), ("Wasser", "Daily water target")]
        for (query, title) in cases {
            #expect(SettingsSearchIndex.results(for: query, languages: Self.german).map(\.title).contains(title), "\(query)")
        }
        #expect(SettingsSearchIndex.results(for: "Dunkelmodus").isEmpty)
    }

    // MARK: - Dates and prompts

    @Test func aGermanStampDateReadsTheGermanWay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 14)))
        #expect(PassportDates.short(date, calendar: calendar, language: .german) == "14 MÄR 2026")
        #expect(PassportDates.long(date, calendar: calendar, language: .german) == "14. März 2026")
    }

    @Test func aGermanPromptAsksForDuAndSendsNoTermOfAddress() throws {
        let german = AIPromptLanguage(language: .german, address: .feminine)
        #expect(german.address == nil)
        #expect(german.includedFieldNames == ["promptLanguage"])
        let reply = try #require(german.replyInstruction)
        #expect(reply.hasPrefix("Write your reply in German."))
        #expect(reply.contains("never Sie"))
    }
}
