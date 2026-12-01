// AlcoholLeftoversTests.swift
// FernletTests
//
// The alcohol leftovers the owner decided on 2026-12-01 (Decision Desk II, ALC-1 and ALC-5):
//
// ALC-1. A product imported from a web page asks "Is this an alcoholic drink?" on "Confirm & save
//        product" (`FoodProductReviewSheet`) when its calories sit above its grams by an amount
//        alcohol would explain (`WebProductAlcoholQuestion`); only "Yes, count the alcohol" stores
//        the grams, and "No, save as it is" saves it as before. The model tier believes a drink
//        whose calories its macros do not explain (`FoodProductWebImporter.isPlausibleModelExtraction`),
//        so a spirit per 100 ml reaches the question instead of failing.
// ALC-5. Log meal's "By hand" takes "Add alcohol %" (the custom food editor's `CustomFoodAlcoholEntry`),
//        and a label scanned inside the recipe editor asks the question for the row it filled.
//
// The dialogs themselves are SwiftUI and were checked on a simulator (the PR lists the screenshots);
// what they decide and what is saved are held here. Energy is 4 kcal a gram of protein and of
// carbohydrate, 9 of fat, 7 of alcohol.

import Foundation
import Testing
import AppServices
import FernletDomainModel
@testable import Fernlet

@MainActor
struct AlcoholLeftoversTests {
    static let pageURL = URL(string: "https://example.com/product") ?? URL(fileURLWithPath: "/")

    static func product(serving: String, calories: Int?, protein: Int, carbs: Int, fat: Int) -> ImportedFoodProduct {
        ImportedFoodProduct(sourceURL: pageURL, name: "Test product", brand: nil, servingSize: serving,
                            calories: calories, macros: Macros(protein: protein, carbs: carbs, fat: fat),
                            micronutrients: Micronutrients())
    }

    /// A spirit's page: 97 kcal a 44 ml serving and 0 g of each macro.
    static let spirit = product(serving: "1.5 fl oz (44 ml)", calories: 97, protein: 0, carbs: 0, fat: 0)

    // MARK: - ALC-1: the question on a web-imported product

    @Test func aSpiritPageIsAskedAboutFourteenGrams() {
        // 97 kcal against 0 for the grams; the tolerance is 5 + 2 + 2 + 2.25 = 11.25 (10 % is 9.7).
        // 97 ÷ 7 = 13.9 → 14 g, and 44.4 ml holds 35 g of pure alcohol.
        #expect(WebProductAlcoholQuestion.proposedGrams(for: Self.spirit) == 14)
    }

    @Test func aBeerPageIsAskedAboutThirteenGrams() {
        // 150 kcal against 4 × 2 + 4 × 13 = 60: 90 ÷ 7 = 12.9 → 13 g.
        let beer = Self.product(serving: "1 can (355 ml)", calories: 150, protein: 2, carbs: 13, fat: 0)
        #expect(WebProductAlcoholQuestion.proposedGrams(for: beer) == 13)
    }

    @Test func anOrdinaryProductIsNotAsked() {
        // The oat bar: 4 × 4 + 4 × 24 + 9 × 9 = 193 against 190 stated; and a page with no calories.
        #expect(WebProductAlcoholQuestion.proposedGrams(
            for: Self.product(serving: "1 bar (40 g)", calories: 190, protein: 4, carbs: 24, fat: 9)) == nil)
        #expect(WebProductAlcoholQuestion.proposedGrams(
            for: Self.product(serving: "1 bar (40 g)", calories: nil, protein: 4, carbs: 24, fat: 9)) == nil)
        // Calories BELOW the grams never suggest alcohol.
        #expect(WebProductAlcoholQuestion.proposedGrams(
            for: Self.product(serving: "1 bar (40 g)", calories: 50, protein: 4, carbs: 24, fat: 9)) == nil)
    }

    @Test func aGapThatWouldNotFitInTheServingIsNotAsked() {
        // 240 kcal on a 15 ml serving: 34 g of alcohol, and 15 ml holds 11.8 g.
        let misread = Self.product(serving: "1 tbsp (15 ml)", calories: 240, protein: 0, carbs: 0, fat: 0)
        #expect(WebProductAlcoholQuestion.proposedGrams(for: misread) == nil)
        // The same gap with no size on the serving line is asked: nothing to test the fit against.
        let unsized = Self.product(serving: "1 serving", calories: 240, protein: 0, carbs: 0, fat: 0)
        #expect(WebProductAlcoholQuestion.proposedGrams(for: unsized) == 34)
    }

    @Test func aProductThatAlreadyCarriesAlcoholIsNotAskedAgain() {
        let counted = WebProductAlcoholQuestion.counting(14, in: Self.spirit)
        #expect(WebProductAlcoholQuestion.proposedGrams(for: counted) == nil)
    }

    @Test func theServingLineIsReadInMillilitres() {
        let read = WebProductAlcoholQuestion.servingMilliliters(in:)
        #expect(read("100ml") == 100)
        #expect(read("330 mL bottle") == 330)
        #expect(read("25 cl") == 250)
        #expect(read("1 l") == 1000)
        #expect(read("1,5 l") == 1500)
        #expect(read("100 g") == 100)                       // gram for millilitre
        #expect(abs((read("1.5 fl oz (44 ml)") ?? 0) - 44.36) < 0.01)
        #expect(abs((read("12 fl. oz") ?? 0) - 354.88) < 0.01)
        #expect(read("1 serving") == nil)
        #expect(read("1 bottle") == nil)
        #expect(read("1 glass") == nil)                     // "g" followed by a letter is not grams
        #expect(read("") == nil)
    }

    @Test func yesCountsTheGramsAndNoSavesItAsItIs() {
        let yes = WebProductAlcoholQuestion.counting(14, in: Self.spirit)
        #expect(yes.macros == Macros(protein: 0, carbs: 0, fat: 0, alcohol: 14))
        #expect(yes.macros.calories == 98)                  // 7 × 14, against 97 on the page (it was 0)
        #expect(yes.servingSize == Self.spirit.servingSize && yes.calories == 97)
        #expect(WebProductAlcoholQuestion.counting(nil, in: Self.spirit) == Self.spirit)
        #expect(WebProductAlcoholQuestion.counting(-3, in: Self.spirit).macros.alcohol == 0)
    }

    @Test func theSavedWebProductKeepsTheCountedAlcohol() {
        let store = makeTestStore()
        let saved = store.saveWebImportedFoodProduct(WebProductAlcoholQuestion.counting(14, in: Self.spirit))
        #expect(saved.macros.alcohol == 14)
        #expect(saved.macros.calories == 98)
        // The cached fast path rebuilds the product from the saved food, alcohol and all.
        let cached = ImportedFoodProduct(foodItem: saved, lookupQuery: "whisky")
        #expect(cached.macros.alcohol == 14)
        // "No, save as it is": the product as the page gave it.
        let asItIs = store.saveWebImportedFoodProduct(Self.spirit)
        #expect(asItIs.macros == Macros(protein: 0, carbs: 0, fat: 0))
    }

    @Test func theModelTierBelievesASpiritPer100Millilitres() {
        // 231 kcal beside 0 g of each macro: under the old check's low bound (231 ÷ 2 − 50 = 65 kcal).
        let per100 = Self.product(serving: "100 ml", calories: 231, protein: 0, carbs: 0, fat: 0)
        #expect(FoodProductWebImporter.isPlausibleModelExtraction(per100))
        // A shot per serving passed before and still does.
        #expect(FoodProductWebImporter.isPlausibleModelExtraction(Self.spirit))
    }

    @Test func theModelTierStillRejectsWhatAlcoholCannotExplain() {
        // 2,000 kcal on a 40 g bar: 283 g of "alcohol" would not fit in it.
        #expect(!FoodProductWebImporter.isPlausibleModelExtraction(
            Self.product(serving: "1 bar (40 g)", calories: 2000, protein: 1, carbs: 1, fat: 1)))
        // Past the calorie ceiling, and grams far above the calories, as before.
        #expect(!FoodProductWebImporter.isPlausibleModelExtraction(
            Self.product(serving: "1 serving", calories: 6000, protein: 0, carbs: 0, fat: 0)))
        #expect(!FoodProductWebImporter.isPlausibleModelExtraction(
            Self.product(serving: "1 bar (40 g)", calories: 20, protein: 40, carbs: 60, fat: 30)))
        // An ordinary product is believed as before.
        #expect(FoodProductWebImporter.isPlausibleModelExtraction(
            Self.product(serving: "1 bar (40 g)", calories: 190, protein: 4, carbs: 24, fat: 9)))
    }

    // MARK: - ALC-5: By hand, and a label scanned in the recipe editor

    @Test func aByHandDrinkCountsTheAlcoholItsStrengthAndSizeMake() {
        // 330 ml at 5 %: 330 × 5 ÷ 100 × 0.789 = 13.0 g.
        var entry = CustomFoodAlcoholEntry(isAdding: true, percentText: "5", sizeText: "330", sizeUnit: .milliliter)
        #expect(Macros.clampedInt(entry.grams) == 13)
        #expect(!entry.isIncomplete)
        let store = makeTestStore()
        let meal = store.logHandEnteredMacroMeal(
            description: "Pale ale", mealType: .snack,
            macros: Macros(protein: 2, carbs: 13, fat: 0, alcohol: Macros.clampedInt(entry.grams)))
        #expect(meal.macros.alcohol == 13)
        #expect(meal.macros.calories == 151)                // 8 + 52 + 91
        // A strength with no size yet holds Save (the sheet's `byHandAlcoholIsIncomplete`).
        entry.sizeText = ""
        #expect(entry.isIncomplete)
        #expect(entry.grams == 0)
    }

    @Test func aRecipeEditorLabelScanOfADrinkIsAsked() {
        // The rule `RecipeSheet.applyLabelScan` asks by: the scanned label's own facts, no serving fit.
        var spirit = NutritionLabelResult()
        spirit.servingSize = "1.5 fl oz (44 ml)"
        spirit.calories = 97
        spirit.protein = 0
        spirit.carbs = 0
        spirit.fat = 0
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(spirit.nutritionFacts) == 14)
        var bar = NutritionLabelResult()
        bar.calories = 190
        bar.protein = 4
        bar.carbs = 24
        bar.fat = 9
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(bar.nutritionFacts) == nil)

        // After "Yes" the row (one serving) carries the grams and says "Alcohol counted", with no
        // "Change": a serving is not a volume a percent could multiply.
        let row = ManualRecipeIngredientInput(name: "1.5 fl oz (44 ml)", quantity: 1,
                                              unit: RecipeUnit.serving.rawValue, alcohol: 14)
        #expect(row.alcoholRowState(isTypingPercent: false) == .counted(canChange: false))
    }
}
