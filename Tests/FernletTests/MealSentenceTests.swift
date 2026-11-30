// MealSentenceTests.swift
// FernletTests
//
// Log meal hides its catalog rows and says "Build my meal" when the field holds a meal described in
// words (owner, 2026-11-29). These pin which typed text counts as one.

import Testing
import FernletDomainModel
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
}
