import Foundation
import Testing
@testable import FernletDomainModel

/// The words a screen draws for a recipe amount's frozen token, and the side and tag of a workout line (2026-12-18).
///
/// The tokens are saved, shared and matched in English; these hold that only the DRAWN word follows the app's language, that
/// English draws the token as it always did, and that the closed lists the app offers have a Spanish word for every token.
struct RecipePortionWordsTests {
    static let spain = Locale(identifier: "es")
    static let mexico = Locale(identifier: "es-MX")
    static let latinAmerica = Locale(identifier: "es-419")
    static let english = Locale(identifier: "en")

    /// Nouns whose Spanish for one is the English word, so nothing about one of them reads as translated.
    static let sameInSpanish: Set<String> = ["mango", "tortilla"]

    static var rows: [RecipePortionWords.Word] {
        RecipePortionWords.measures + RecipePortionWords.produce + RecipePortionWords.packs + RecipePortionWords.shapes
            + RecipePortionWords.sizes + RecipePortionWords.qualifiers
    }

    // MARK: - Spanish

    /// The words the report of 2026-12-18 saw in English, with one and with more than one.
    @Test(arguments: [
        ("clove", 3.0, "dientes"), ("clove", 1, "diente"), ("cucumber", 1, "pepino"), ("item", 1, "unidad"),
        ("each", 3, "unidades"), ("cup", 1, "taza"), ("cup", 0.5, "taza"), ("cup", 1.5, "tazas"), ("tbsp", 2, "cucharadas"),
        ("medium", 1, "unidad mediana"), ("medium", 2, "unidades medianas")
    ])
    func spanishAgreesWithTheCount(token: String, count: Double, drawn: String) {
        #expect(RecipePortionWords.shown(token, count: count, locale: Self.spain) == drawn)
    }

    /// Each Spanish is its own: Mexico's word where it differs, and Latin America's mirror of it.
    @Test func eachSpanishHasItsOwnWord() {
        #expect(RecipePortionWords.shown("beet", count: 2, locale: Self.spain) == "remolachas")
        #expect(RecipePortionWords.shown("beet", count: 2, locale: Self.mexico) == "betabeles")
        #expect(RecipePortionWords.shown("beet", count: 2, locale: Self.latinAmerica) == "betabeles")
        #expect(RecipePortionWords.shown("serving", count: 1, locale: Self.spain) == "ración")
        #expect(RecipePortionWords.shown("serving", count: 1, locale: Self.mexico) == "porción")
    }

    /// A label of several pieces: a size and a noun, a noun and what qualifies it, an English plural, and a symbol.
    @Test func aLabelOfSeveralPiecesIsDrawnWhole() {
        #expect(RecipePortionWords.shown("medium stalk", count: 2, locale: Self.spain) == "tallos de tamaño mediano")
        #expect(RecipePortionWords.shown("cup, sliced", count: 2, locale: Self.spain) == "tazas, en rodajas")
        #expect(RecipePortionWords.shown("cup slices", count: 1, locale: Self.spain) == "taza, en rodajas")
        #expect(RecipePortionWords.shown("slices", count: 2, locale: Self.spain) == "rebanadas")
        #expect(RecipePortionWords.shown("ml chopped", count: 250, locale: Self.spain) == "ml, en trozos")
        #expect(RecipePortionWords.shown("Clove", count: 1, locale: Self.spain) == "diente")
    }

    /// A word no row knows is drawn as saved, all of it: never half of one, and a symbol is the same in every language.
    @Test(arguments: ["my blue mug", "cup, my way", "", " ", ",", "g", "fl oz", "slice, crust not eaten", "a,b,c,d,e,f,g,h"])
    func anUnknownWordIsDrawnAsSaved(token: String) {
        #expect(RecipePortionWords.shown(token, count: 2, locale: Self.spain) == token)
        #expect(RecipePortionWords.translated(token, count: 2, locale: Self.spain) == nil)
    }

    /// Every token of the closed lists the app offers or saves by itself has a Spanish word, for one and for more.
    @Test func everyTokenTheAppOffersHasASpanishWord() {
        let named = FoodPortionReader.countNouns.union(RecipeHouseholdMeasure.pluralNouns).union(FoodPortionReader.sizeWords)
        let units = RecipeUnit.allCases.map(\.rawValue)
        let typical = TypicalPortionTable.entries.flatMap { $0.portions.map(\.label) }
        let agreed = RecipeAgreedSize.table.flatMap { $0.nouns.split(separator: " ").map(String.init) }
        let tokens = named.union(units).union(typical).union(agreed).subtracting(RecipePortionWords.symbols)
        #expect(tokens.count > 90)
        for locale in [Self.spain, Self.mexico, Self.latinAmerica] {
            for token in tokens.sorted() {
                for count in [1.0, 2.0] {
                    if count == 1, Self.sameInSpanish.contains(token) { continue }
                    #expect(RecipePortionWords.translated(token, count: count, locale: locale) != nil, "\(locale.identifier): \(token)")
                }
            }
        }
    }

    // MARK: - English

    /// English draws every token as it is saved, whatever the count.
    @Test func englishDrawsTheToken() {
        #expect(Self.rows.count > 150)
        for word in Self.rows {
            #expect(RecipePortionWords.shown(word.token, count: 1, locale: Self.english) == word.token)
            #expect(RecipePortionWords.shown(word.token, count: 3, locale: Self.english) == word.token)
        }
        for label in ["medium stalk", "cup, sliced", "cup slices", "ml chopped"] {
            #expect(RecipePortionWords.translated(label, count: 2, locale: Self.english) == nil, "\(label)")
        }
    }

    /// No token is listed twice, so none has two words.
    @Test func eachTokenHasOneRow() {
        let nouns = Self.rows.dropLast(RecipePortionWords.qualifiers.count).map { $0.token.lowercased() }
        #expect(Set(nouns).count == nouns.count)
        let qualifiers = RecipePortionWords.qualifiers.map { $0.token.lowercased() }
        #expect(Set(qualifiers).count == qualifiers.count)
    }

    // MARK: - What is stored

    /// The text a logged meal's note keeps has the tokens, in every language.
    @Test func theStoredAmountKeepsTheToken() {
        let line = RecipeIngredient(foodItemId: UUID(), quantity: 9, unit: "g",
                                    householdMeasure: RecipeHouseholdMeasure(label: "clove", gramsPerUnit: 3))
        #expect(line.storedAmountText(locale: Self.english) == "3 clove (9 g)")
        #expect(RecipeIngredient(foodItemId: UUID(), quantity: 3, unit: "each").storedAmountText(locale: Self.english) == "3 each")
        #expect(line.householdMeasure?.label == "clove" && line.unit == "g")
    }

    // MARK: - A workout line's side and tag

    /// The stored line keeps its frozen English side and tag; only the drawn one takes the words it is given.
    @Test func onlyTheDrawnWorkoutLineTakesTheLanguagesWords() {
        let hold = PrescribedExercise(name: "Single-leg balance", sets: 1, reps: "20 s", role: .accessory,
                                      fromCatalog: true, block: .warmUp, holdSeconds: 20, side: .left)
        #expect(hold.line == "Single-leg balance (left) - 20 s")
        #expect(hold.planLine(naming: "Equilibrio a una pierna", side: { $0 == .left ? "lado izquierdo" : "lado derecho" })
                == "Equilibrio a una pierna (lado izquierdo) - 20 s")
        for side in ExerciseSide.allCases { #expect(side.displayName == side.rawValue, "the tests run in English") }
        for step in [CalibrationStep.ramp, .test, .attempt] {
            #expect(ExerciseResult.displayedCalibrationTag(step) == ExerciseResult.calibrationTag(step))
        }
    }

    /// The sides and tags have their Spanish, in each of the three.
    @Test func theSidesAndTagsHaveTheirSpanish() throws {
        let data = try Data(contentsOf: RepoRoot.url("FernletKit/Sources/FernletDomainModel/Localizable.xcstrings"))
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(root["strings"] as? [String: [String: Any]])
        let expected = ["exerciseSide.left": "lado izquierdo", "exerciseSide.right": "lado derecho",
                        "workoutLine.calibration.ramp": "serie de aproximación", "workoutLine.calibration.test": "serie de prueba",
                        "workoutLine.calibration.attempt": "intento máximo"]
        for (key, spanish) in expected {
            let entries = try #require(strings[key]?["localizations"] as? [String: [String: [String: String]]], "\(key)")
            for language in ["es", "es-MX", "es-419"] {
                #expect(entries[language]?["stringUnit"]?["value"] == spanish, "\(language): \(key)")
            }
        }
    }
}
