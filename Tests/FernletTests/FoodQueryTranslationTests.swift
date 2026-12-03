import Foundation
import Testing
import FernletDomainModel
import FoodCatalog
@testable import Fernlet

/// A food text in the app's language is read in the catalog's English (localization plan §5.3, owner
/// 2026-12-02): "pollo asado" is searched as chicken, and nothing is stored, shown or changed for an
/// English-only app.
///
/// The test host ships English alone, so each Spanish case passes `languages:` or binds
/// `InputLanguages.$testOverride`.
struct FoodQueryTranslationTests {
    private static let spain = InputLanguages([.spanish], localization: "es")
    private static let mexico = InputLanguages([.spanish], localization: "es-MX")
    private static let latinAmerica = InputLanguages([.spanish], localization: "es-419")

    private static func english(_ text: String, _ languages: InputLanguages = spain) -> String? {
        FoodQueryTranslation.reading(of: text, languages: languages)?.english
    }

    // MARK: - Reading

    @Test func anEnglishAppReadsNothing() {
        for text in ["arroz", "pollo asado", "tortilla", "2 huevos"] {
            #expect(FoodQueryTranslation.reading(of: text, completing: true, languages: .englishOnly) == nil)
            #expect(FoodQueryTranslation.english(for: text, languages: .englishOnly) == text)
            #expect(FoodQueryTranslation.meal(text, languages: .englishOnly) == nil)
        }
    }

    @Test func aWordAPluralAndAnAccentReadTheSame() {
        #expect(Self.english("arroz") == "rice")
        #expect(Self.english("Limón") == Self.english("limones"))
        #expect(Self.english("JAMÓN") == Self.english("jamon"))
        #expect(Self.english("nueces") == Self.english("nuez"))
    }

    @Test func theLongestPhraseWins() {
        #expect(Self.english("jugo de naranja") == "orange juice")
        #expect(Self.english("carne de res")?.contains("beef") == true)
        #expect(Self.english("carne de res")?.contains("meat") == false)
    }

    @Test func wordsNoTableKnowsStayAsTyped() {
        let reading = FoodQueryTranslation.reading(of: "arroz zzyzx 2 tazas", languages: Self.spain)
        #expect(reading?.english.contains("zzyzx") == true)
        #expect(reading?.readWords.contains("zzyzx") == false)
        #expect(reading?.readWords.contains("rice") == true)
        #expect(FoodQueryTranslation.reading(of: "zzyzx", languages: Self.spain) == nil)
    }

    @Test func functionWordsAloneAreNotAReading() {
        #expect(FoodQueryTranslation.reading(of: "de la", languages: Self.spain) == nil)
        #expect(FoodQueryTranslation.reading(of: "la zzyzx", languages: Self.spain) == nil)
    }

    @Test func punctuationStaysAroundAReadWord() {
        #expect(Self.english("(arroz), pollo") == "(rice), chicken")
    }

    @Test func readingTwiceChangesNothing() {
        for languages in [Self.spain, Self.mexico] {
            for text in ["arroz con pollo", "leche", "huevos", "manzana", "pan", "queso"] {
                let once = FoodQueryTranslation.english(for: text, languages: languages)
                #expect(FoodQueryTranslation.english(for: once, languages: languages) == once)
            }
        }
    }

    @Test func spainAndMexicoReadTheirOwnTortillaAndLimon() {
        #expect(Self.english("tortilla", Self.spain)?.contains("omelet") == true)
        #expect(Self.english("tortilla", Self.mexico)?.contains("omelet") != true)
        #expect(Self.english("limón", Self.spain) == "lemon" && Self.english("limón", Self.mexico) == "lime")
        #expect(Self.english("limón", Self.latinAmerica) == Self.english("limón", Self.mexico))
    }

    @Test func aFoodTheTableReadsWholeIsNeverSplit() {
        let items = MealItemSplitter.items(from: "Café con leche y tostada", languages: Self.spain)
        #expect(items == ["Café con leche", "tostada"])
        #expect(Self.english("café con leche")?.contains("cafe con leche") == true
                || Self.english("café con leche")?.contains("coffee") == true)
    }

    @Test func aDetectedLanguageIsReadWhateverTheAppRunsIn() {
        #expect(FoodQueryTranslation.english(forFood: "arroz", inLanguage: "es") == "rice")
        #expect(FoodQueryTranslation.english(forFood: "limón", inLanguage: "es-MX") == "lime")
        #expect(FoodQueryTranslation.english(forFood: "riso", inLanguage: "it") == nil)
        #expect(FoodQueryTranslation.english(forFood: "rice", inLanguage: "en") == nil)
    }

    @Test func aHalfTypedWordIsCompletedOnlyWhenAsked() {
        #expect(FoodQueryTranslation.reading(of: "zanah", languages: Self.spain) == nil)
        let guess = FoodQueryTranslation.reading(of: "zanah", completing: true, languages: Self.spain)
        #expect(guess?.english == "carrot" && guess?.isCompletion == true)
        #expect(FoodQueryTranslation.reading(of: "zan", completing: true, languages: Self.spain) == nil)
    }

    @Test func aMealIsReadItemByItemAndNamedAsTyped() throws {
        let meal = try #require(FoodQueryTranslation.meal("Pollo asado y arroz", languages: Self.spain))
        #expect(meal.text.contains(" and "))
        #expect(meal.text.contains("chicken") && meal.text.contains("rice"))
        let items = meal.text.components(separatedBy: " and ")
        #expect(meal.typed(for: items[1].capitalized) == "arroz")
        #expect(meal.typed(for: "Something else") == "Something else")
    }

    // MARK: - Catalog search

    @Test func typedSpanishFindsTheSameFoodAsEnglish() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000)
        InputLanguages.$testOverride.withValue(Self.spain) {
            for (typed, word) in [("pollo", "chicken"), ("arroz", "rice"), ("leche", "milk"), ("manzana", "apple")] {
                let rows = catalog.results(for: typed, context: .userTyped)
                #expect(rows.first?.name.lowercased().hasPrefix(word) == true, "\(typed): \(rows.map(\.name))")
                #expect(!rows.contains { $0.name.lowercased().contains("pollock") }, "\(typed): \(rows.map(\.name))")
            }
        }
    }

    @Test func aPersonsOwnFoodStaysAboveTheEnglishAnswer() throws {
        let catalog = FoodCatalog.bundled()
        let own = FoodItem(
            name: "Pollo de mamá", servingSize: 100, servingUnit: "g", macros: Macros(protein: 20, carbs: 1, fat: 8),
            micronutrients: Micronutrients(), category: "Own", source: FoodItemSource.manual, tags: []
        )
        catalog.setUserItems([own])
        InputLanguages.$testOverride.withValue(Self.spain) {
            let rows = catalog.results(for: "pollo", context: .userTyped)
            #expect(rows.first?.id == own.id)
            #expect(rows.contains { $0.name.lowercased().hasPrefix("chicken") })
        }
    }

    @Test func anEnglishAppSearchesTheSameAsBefore() throws {
        let catalog = FoodCatalog.bundled()
        let english = InputLanguages.$testOverride.withValue(.englishOnly) {
            catalog.results(for: "chicken breast", context: .userTyped).map(\.id)
        }
        let inSpanish = InputLanguages.$testOverride.withValue(Self.spain) {
            catalog.results(for: "chicken breast", context: .userTyped).map(\.id)
        }
        #expect(english == inSpanish && !english.isEmpty)
    }

    @Test func aSpanishRecipeLinesEggIsAHens() throws {
        let catalog = FoodCatalog.bundled()
        InputLanguages.$testOverride.withValue(Self.spain) {
            for line in ["huevo", "huevos", "huevos grandes"] {
                let row = catalog.results(for: line, limit: 1, context: .machineGenerated, ranking: .ingredientIdentity).first
                #expect(row?.name == "Eggs, Grade A, Large, egg whole", "\(line): \(row?.name ?? "nothing")")
            }
        }
    }

    // MARK: - Log meal

    @MainActor
    @Test func aSpanishMealBindsAndKeepsItsOwnName() async throws {
        let store = makeTestStore(foodCatalog: FoodCatalog.bundled())
        await InputLanguages.$testOverride.withValue(Self.spain) {
            let one = await store.resolveMeals(from: "200 g de pollo asado")
            #expect(one.meals.first?.componentSnapshots.contains { $0.name.lowercased().contains("chicken") } == true)
            #expect(one.meals.first?.name.lowercased().contains("pollo") == true, "\(one.meals.map(\.name))")
            let two = await store.resolveMeals(from: "dos huevos y arroz")
            let names = (two.meals.first?.componentSnapshots ?? []).map { $0.name.lowercased() }
            #expect(names.contains { $0.contains("egg") } && names.contains { $0.contains("rice") }, "\(names)")
        }
    }
}
