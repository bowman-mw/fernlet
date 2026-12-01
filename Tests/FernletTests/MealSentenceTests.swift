// MealSentenceTests.swift
// FernletTests
//
// Log meal hides its catalog rows and says "Build my meal" when the field holds a meal described in
// words (owner, 2026-11-29). These pin which typed text counts as one.

import Testing
import FernletDomainModel
import FoodCatalog
@testable import Fernlet

/// ``MealSentence/describesMeal(_:languages:)``: more than one food, or a leading amount.
struct MealSentenceTests {
    @Test(arguments: ["2 eggs and toast", "eggs, toast", "burger with fries", "1/2 avocado",
                      "1.5 cups rice", "2 eggs", "coffee & a muffin", "toast plus jam"])
    func aDescribedMealCounts(_ text: String) {
        #expect(MealSentence.describesMeal(text, languages: InputLanguages([.english])))
    }

    @Test(arguments: ["toast", "greek yogurt", "2% milk", "7up", "burger with 2 patties", "", "   "])
    func oneFoodToLookUpDoesNot(_ text: String) {
        #expect(!MealSentence.describesMeal(text, languages: InputLanguages([.english])))
    }

    @Test func spanishJoinersCountWhileSpanishIsActive() {
        #expect(MealSentence.describesMeal("huevos y pan", languages: InputLanguages([.english, .spanish])))
        #expect(!MealSentence.describesMeal("chili con carne", languages: InputLanguages([.english, .spanish])))
    }

    /// Owner, 2026-11-30: a catalog row's own name with a comma in it is one food, so Change selection
    /// on "Chicken breast, roasted" lists its rows again instead of "Build my meal". Commas only.
    @Test func aCommaInACatalogRowsNameIsOneFood() {
        let names: Set = ["chicken breast roasted", "mac and cheese"]
        let english = InputLanguages([.english])
        let isName: (String) -> Bool = { names.contains($0) }
        #expect(!MealSentence.describesMeal("Chicken breast, roasted", languages: english, isCatalogName: isName))
        #expect(!MealSentence.describesMeal(" chicken BREAST, roasted ", languages: english, isCatalogName: isName))
        // Commas only: a joiner in a row's name still reads as a sentence, and a typed list is not a name.
        #expect(MealSentence.describesMeal("mac and cheese", languages: english, isCatalogName: isName))
        #expect(MealSentence.describesMeal("eggs, toast", languages: english, isCatalogName: isName))
        #expect(MealSentence.describesMeal("Chicken breast, roasted and rice", languages: english, isCatalogName: isName))
        #expect(MealSentence.describesMeal("2 Chicken breast, roasted", languages: english, isCatalogName: isName))
    }

    /// The normalized key the view asks with finds the bundled catalog's rows by their whole names.
    @Test(arguments: ["Chicken breast, roasted", "Bread, white, commercially prepared, toasted"])
    @MainActor
    func bundledRowNamesWithCommasAreOneFood(_ name: String) throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount == FoodSearchCorpusTests.loadedRowCount)
        #expect(!MealSentence.describesMeal(name, languages: InputLanguages([.english])) {
            catalog.exactNameMatch(forNormalized: $0) != nil
        })
        #expect(MealSentence.describesMeal("eggs, toast", languages: InputLanguages([.english])) {
            catalog.exactNameMatch(forNormalized: $0) != nil
        })
    }
}
