import Foundation
import Testing
import FernletDomainModel
import AIContext
@testable import AIProviders
@testable import Fernlet

/// French's half of the language-sensitive engines: typed food, the two keyword screens, Settings search, the
/// passport's dates and the on-device prompt lines. Fernlet writes Canadian French only; what a person TYPES may
/// be France's too. `LanguagePackTests` checks that the pack is well formed; these check what it reads.
@MainActor
struct FrenchLanguageTests {
    nonisolated private static let french = InputLanguages([.french], localization: "fr-CA")

    // MARK: - Units and recipe lines

    @Test func frenchUnitWordsNormalizeToTheFrozenTokens() {
        let cases: [(String, RecipeUnit)] = [
            ("tasse", .cup), ("Tasses", .cup), ("cuillère à soupe", .tablespoon), ("c. à soupe", .tablespoon),
            ("c. à thé", .teaspoon), ("cuillères à thé", .teaspoon), ("c. à café", .teaspoon), ("grammes", .gram),
            ("kilo", .kilogram), ("tranches", .slice), ("morceau", .piece), ("verres", .glass), ("portions", .serving),
            ("litre", .liter), ("livre", .pound), ("onces", .ounce)
        ]
        for (word, unit) in cases {
            #expect(RecipeUnit.normalized(word, languages: Self.french) == unit, "\(word)")
        }
        for word in ["tasse", "c. à thé", "tranches"] {
            #expect(RecipeUnit.normalized(word, languages: .englishOnly) == nil, "\(word) read in English")
        }
    }

    @Test func aFrenchRecipeLineReadsItsAmountUnitAndFood() throws {
        let cases: [(String, Double, String, String)] = [
            ("2 tasses de farine", 2, "cup", "farine"), ("200 grammes de poulet", 200, "g", "poulet"),
            ("3 tranches de pain", 3, "slice", "pain"), ("1 tasse de lait", 1, "cup", "lait")
        ]
        for (line, quantity, unit, name) in cases {
            let parsed = try #require(RecipeWebImporter.parseIngredientLine(line, languages: Self.french), "\(line)")
            #expect(parsed.quantity == quantity && parsed.unit == unit && parsed.name == name, "\(line): \(parsed)")
        }
    }

    // MARK: - Meals and food words

    @Test func aFrenchMealSplitsAtEtAndAvec() {
        let items = { (text: String) in MealItemSplitter.items(from: text, languages: Self.french) }
        #expect(items("poulet avec riz et brocoli") == ["poulet", "riz", "brocoli"])
        #expect(items("burger avec extra fromage") == ["burger avec extra fromage"])
        #expect(items("macaroni et fromage") == ["macaroni et fromage"])
        #expect(MealItemSplitter.items(from: "poulet avec riz", languages: .englishOnly) == ["poulet avec riz"])
    }

    @Test func frenchFoodReadsAsTheCatalogsWords() {
        let cases = [
            ("pomme", "apple"), ("pommes", "apple"), ("2 œufs", "2 egg"), ("2 oeufs", "2 egg"), ("bleuets", "blueberry"),
            ("myrtilles", "blueberry"), ("poulet", "chicken"), ("lait", "milk"), ("fromage", "cheese"),
            ("gâteaux", "cake"), ("ananas", "pineapple")
        ]
        for (typed, english) in cases {
            #expect(FoodQueryTranslation.english(for: typed, languages: Self.french) == english, "\(typed)")
        }
        #expect(FoodQueryTranslation.english(for: "bleuets", languages: .englishOnly) == "bleuets")
    }

    // MARK: - The keyword screens (on in every language)

    @Test func frenchClinicalLanguageIsCaughtAndOrdinaryFrenchIsNot() {
        for text in ["Je fais une dépression", "trouble anxieux", "Ma psychiatre a appelé", "J’ai un TDAH", "Je suis enceinte",
                     "Mes menstruations sont arrivées", "un nouveau médicament", "Je pense au suicide", "trouble alimentaire",
                     "une crise de panique"] {
            #expect(DiagnosticLanguage.contains(text), "not caught: \(text)")
        }
        for text in ["J’ai mangé des œufs avec du bacon", "Visité une église romane", "Nouvelle recette essayée",
                     "Les règles du jeu sont simples", "Aujourd’hui était une bonne journée", "Huit heures de sommeil",
                     "Au parc avec le chien", "Un tour de vélo en fin de semaine"] {
            #expect(!DiagnosticLanguage.contains(text), "over-matched: \(text)")
        }
    }

    @Test func frenchProfanityIsBlockedAndOrdinaryNamesAreNot() {
        for name in ["Chandail de merde", "Putain", "Tabarnak", "sal0pe", "M e r d e"] {
            #expect(!ItemNameModeration.isAllowedForListing(name), "\(name)")
        }
        for name in ["Salopette en jean", "Tuque de laine", "Chapeau de pique-nique", "Mitaines tricotées", "Knit mittens",
                     "Chandail du computer club"] {
            #expect(ItemNameModeration.isAllowedForListing(name), "\(name)")
        }
    }

    // MARK: - Settings search

    @Test func everySettingsEntryHasFrenchSynonymsAndIsFoundByTheFirst() throws {
        let table = SettingsSearchSynonyms.table(for: .french)
        #expect(Set(table.keys) == Set(SettingsSearchIndex.entries.map(\.title)))
        for entry in SettingsSearchIndex.entries {
            let first = try #require(table[entry.title]?.first)
            let found = SettingsSearchIndex.results(for: first, languages: Self.french, met: Set(SettingsSearchRequirement.allCases))
            #expect(found.contains { $0.id == entry.id }, "\"\(first)\" does not find \(entry.title)")
        }
    }

    @Test func frenchQueriesFindTheirScreens() {
        let cases = [("notifications", "Notifications"), ("mode sombre", "Dark mode"), ("calories", "Show calories"),
                     ("règles", "Period tracking"), ("tout supprimer", "Delete everything"), ("mot de passe", "App lock"),
                     ("eau", "Daily water target")]
        for (query, title) in cases {
            #expect(SettingsSearchIndex.results(for: query, languages: Self.french).map(\.title).contains(title), "\(query)")
        }
        #expect(SettingsSearchIndex.results(for: "mode sombre").isEmpty)
    }

    // MARK: - Dates and prompts

    @Test func aFrenchStampDateReadsTheFrenchWay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 14)))
        #expect(PassportDates.short(date, calendar: calendar, language: .french) == "14 MARS 2026")
        #expect(PassportDates.long(date, calendar: calendar, language: .french) == "14 mars 2026")
        let first = try #require(calendar.date(from: DateComponents(year: 2026, month: 8, day: 1)))
        #expect(PassportDates.long(first, calendar: calendar, language: .french) == "1er août 2026")
    }

    @Test func aFrenchPromptAsksForTuAndSendsTheTermOfAddress() throws {
        let french = AIPromptLanguage(language: .french, address: .feminine)
        #expect(french.address == .feminine)
        #expect(french.includedFieldNames == ["promptLanguage", "termOfAddress"])
        let reply = try #require(french.replyInstruction)
        #expect(reply.hasPrefix("Write your reply in French."))
        #expect(reply.contains("never vous"))
        #expect(reply.contains("feminine form"))
        #expect(AIPromptLanguage(language: .french).includedFieldNames == ["promptLanguage"])
    }

    @Test func aCanadianFrenchNumberGroupsWithANonBreakingSpace() {
        #expect(FernletLanguage.thousandsSeparator(localization: "fr-CA") == "\u{00A0}")
        #expect(FernletLanguage(identifier: "fr-CA") == .french)
    }
}
