import Foundation
import Testing
import FernletDomainModel
import AIContext
@testable import AIProviders
@testable import Fernlet

/// Portuguese's half of the language-sensitive engines: typed food, the two keyword screens, Settings search, the
/// passport's dates and the on-device prompt lines. Fernlet writes Brazilian Portuguese only; what a person TYPES
/// may be Portugal's too. `LanguagePackTests` checks that the pack is well formed; these check what it reads.
@MainActor
struct PortugueseLanguageTests {
    nonisolated private static let portuguese = InputLanguages([.portuguese], localization: "pt-BR")

    // MARK: - Units and recipe lines

    @Test func portugueseUnitWordsNormalizeToTheFrozenTokens() {
        let cases: [(String, RecipeUnit)] = [
            ("xícara", .cup), ("Xícaras", .cup), ("colher de sopa", .tablespoon), ("c. sopa", .tablespoon),
            ("colher de chá", .teaspoon), ("colheres de chá", .teaspoon), ("gramas", .gram), ("quilo", .kilogram),
            ("fatias", .slice), ("pedaço", .piece), ("copos", .glass), ("porções", .serving), ("litro", .liter),
            ("libra", .pound), ("onças", .ounce), ("unidades", .each)
        ]
        for (word, unit) in cases {
            #expect(RecipeUnit.normalized(word, languages: Self.portuguese) == unit, "\(word)")
        }
        for word in ["xícara", "colher de chá", "fatias"] {
            #expect(RecipeUnit.normalized(word, languages: .englishOnly) == nil, "\(word) read in English")
        }
    }

    @Test func aPortugueseRecipeLineReadsItsAmountUnitAndFood() throws {
        let cases: [(String, Double, String, String)] = [
            ("2 xícaras de farinha", 2, "cup", "farinha"), ("200 gramas de frango", 200, "g", "frango"),
            ("3 fatias de pão", 3, "slice", "pão"), ("1 xícara de leite", 1, "cup", "leite"),
            ("2 colheres de chá de açúcar", 2, "tsp", "açúcar")
        ]
        for (line, quantity, unit, name) in cases {
            let parsed = try #require(RecipeWebImporter.parseIngredientLine(line, languages: Self.portuguese), "\(line)")
            #expect(parsed.quantity == quantity && parsed.unit == unit && parsed.name == name, "\(line): \(parsed)")
        }
    }

    // MARK: - Meals and food words

    @Test func aPortugueseMealSplitsAtEAndCom() {
        let items = { (text: String) in MealItemSplitter.items(from: text, languages: Self.portuguese) }
        #expect(items("frango com arroz e brócolis") == ["frango", "arroz", "brócolis"])
        #expect(items("hambúrguer com extra queijo") == ["hambúrguer com extra queijo"])
        #expect(items("café com leite") == ["café com leite"])
        #expect(MealItemSplitter.items(from: "frango com arroz", languages: .englishOnly) == ["frango com arroz"])
    }

    @Test func portugueseFoodReadsAsTheCatalogsWords() {
        let cases = [
            ("maçã", "apple"), ("maçãs", "apple"), ("2 ovos", "2 egg"), ("frango", "chicken"), ("leite", "milk"),
            ("queijo", "cheese"), ("abacaxi", "pineapple"), ("ananás", "pineapple"), ("pães", "bread"),
            ("feijões", "beans"), ("nozes", "walnut")
        ]
        for (typed, english) in cases {
            #expect(FoodQueryTranslation.english(for: typed, languages: Self.portuguese) == english, "\(typed)")
        }
        #expect(FoodQueryTranslation.english(for: "abacaxi", languages: .englishOnly) == "abacaxi")
    }

    // MARK: - The keyword screens (on in every language)

    @Test func portugueseClinicalLanguageIsCaughtAndOrdinaryPortugueseIsNot() {
        for text in ["Estou com depressão", "transtorno de ansiedade", "Minha psiquiatra ligou", "Tenho TDAH", "Estou grávida",
                     "Minha menstruação chegou", "um novo medicamento", "Penso em suicídio", "transtorno alimentar",
                     "uma crise de pânico"] {
            #expect(DiagnosticLanguage.contains(text), "not caught: \(text)")
        }
        for text in ["Comi ovos com bacon", "Visitei uma igreja antiga", "Testei uma receita nova",
                     "As regras do jogo são simples", "Hoje foi um bom dia", "Oito horas de sono",
                     "No parque com o cachorro", "Um passeio de bicicleta no fim de semana", "Toquei violão à tarde"] {
            #expect(!DiagnosticLanguage.contains(text), "over-matched: \(text)")
        }
    }

    @Test func portugueseProfanityIsBlockedAndOrdinaryNamesAreNot() {
        for name in ["Camiseta de merda", "Caralho", "Filho da puta", "p0rra", "M e r d a"] {
            #expect(!ItemNameModeration.isAllowedForListing(name), "\(name)")
        }
        for name in ["Macacão jeans", "Gorro de lã", "Chapéu de piquenique", "Luvas de tricô", "Knit mittens",
                     "Camiseta do viaduto", "Moletom do computer club"] {
            #expect(ItemNameModeration.isAllowedForListing(name), "\(name)")
        }
    }

    // MARK: - Settings search

    @Test func everySettingsEntryHasPortugueseSynonymsAndIsFoundByTheFirst() throws {
        let table = SettingsSearchSynonyms.table(for: .portuguese)
        #expect(Set(table.keys) == Set(SettingsSearchIndex.entries.map(\.title)))
        for entry in SettingsSearchIndex.entries {
            let first = try #require(table[entry.title]?.first)
            let found = SettingsSearchIndex.results(for: first, languages: Self.portuguese, met: Set(SettingsSearchRequirement.allCases))
            #expect(found.contains { $0.id == entry.id }, "\"\(first)\" does not find \(entry.title)")
        }
    }

    @Test func portugueseQueriesFindTheirScreens() {
        let cases = [("notificações", "Notifications"), ("modo escuro", "Dark mode"), ("calorias", "Show calories"),
                     ("menstruação", "Period tracking"), ("apagar tudo", "Delete everything"), ("senha", "App lock"),
                     ("água", "Daily water target")]
        for (query, title) in cases {
            #expect(SettingsSearchIndex.results(for: query, languages: Self.portuguese).map(\.title).contains(title), "\(query)")
        }
        #expect(SettingsSearchIndex.results(for: "modo escuro").isEmpty)
    }

    // MARK: - Dates and prompts

    @Test func aPortugueseStampDateReadsThePortugueseWay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 14)))
        #expect(PassportDates.short(date, calendar: calendar, language: .portuguese) == "14 MAR 2026")
        #expect(PassportDates.long(date, calendar: calendar, language: .portuguese) == "14 de março de 2026")
    }

    @Test func aPortuguesePromptAsksForVoceAndSendsTheTermOfAddress() throws {
        let portuguese = AIPromptLanguage(language: .portuguese, address: .feminine)
        #expect(portuguese.address == .feminine)
        #expect(portuguese.includedFieldNames == ["promptLanguage", "termOfAddress"])
        let reply = try #require(portuguese.replyInstruction)
        #expect(reply.hasPrefix("Write your reply in Brazilian Portuguese."))
        #expect(reply.contains("never tu"))
        #expect(reply.contains("feminine form"))
        #expect(AIPromptLanguage(language: .portuguese).includedFieldNames == ["promptLanguage"])
    }

    @Test func aBrazilianNumberGroupsWithAPeriodAndEveryPortugueseIsBrazils() {
        #expect(FernletLanguage.thousandsSeparator(localization: "pt-BR") == ".")
        #expect(FernletLanguage(identifier: "pt-BR") == .portuguese)
        #expect(FernletLanguage(identifier: "pt-PT") == .portuguese)
    }

    /// The system agrees a marked Portuguese word with the term of address it is handed, as it does Spanish and
    /// French (measured 2027-01-01: pronto → pronta, cansado → cansada, bem-vindo → bem-vinda).
    @Test func aMarkedPortugueseWordAgreesWithThePerson() {
        let resource = LocalizedStringResource(
            "test.addressedCopy.readyPortuguese", defaultValue: "Estou ^[pronto](inflect: true)",
            locale: Locale(identifier: "pt_BR"), comment: "Test-only Portuguese default value")
        #expect(AddressedCopy.string(resource, addressing: BiologicalSex.female.termOfAddress) == "Estou pronta")
        #expect(AddressedCopy.string(resource, addressing: BiologicalSex.male.termOfAddress) == "Estou pronto")
    }
}
