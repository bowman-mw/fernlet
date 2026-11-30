// AlcoholDrinkQuestionTests.swift
// FernletTests
//
// "Is this an alcoholic drink?" (the owner's choice, 2026-11-30). The barcode naming screen
// (`BarcodeNotFoundView`) told a real beer label "These numbers don't add up" and saved it as 60 of
// its 150 kcal, and told a spirit "No macros yet" and saved it as 0. It now asks one question in
// place of either, and only "Yes, count the alcohol" stores the grams; a product record that states
// its strength is not asked at all. The grams are never shown.
//
// The screen is reached only after a live camera scan, so what it does is held here at its seams:
// `RememberProductSaveGate.decision` (which dialog a tap on "Remember this food" leads to), the
// facts and the serving the screen hands it (`BarcodeNotFoundView.reviewFacts`,
// `.reviewServingMilliliters`), and the two saves (`BarcodeNotFoundView.manualInput` through
// `FernletStore.saveCustomIngredient`, and `FernletStore.saveOpenFoodFactsFood`). Not held here,
// because only a simulator can show it: the dialogs themselves, and the review dialog opening
// after the question closes.
//
// Every expected number is worked by hand in the comment beside it. Energy is 4 kcal a gram of
// protein and of carbohydrate, 9 of fat, 7 of alcohol. The check's tolerance is the larger of 10 %
// of the stated calories and the label's rounding slack: 5 kcal for the calorie line above 50 kcal
// (2.5 at or below), 2 for protein, 2 for carbohydrate, and 2.25 for fat under 5 g (4.5 from 5 g up).

import Foundation
import Testing
import AppServices
import FernletDomainModel
@testable import Fernlet

@MainActor
struct AlcoholDrinkQuestionTests {

    // MARK: - Fixtures

    /// A label as the camera reads it: whole numbers, and nothing for a line it did not read.
    static func label(
        serving: String? = "1 can (355 ml)", calories: Int?, protein: Int?, carbs: Int?, fat: Int?
    ) -> NutritionLabelResult {
        var scan = NutritionLabelResult()
        scan.servingSize = serving
        scan.calories = calories
        scan.protein = protein
        scan.carbs = carbs
        scan.fat = fat
        return scan
    }

    /// The real beer label of the findings note: 150 kcal, 2 g protein, 13 g carbohydrate, 0 g fat.
    static let beerScan = label(calories: 150, protein: 2, carbs: 13, fat: 0)

    /// A spirit's label: 97 kcal and a zero read for each macro.
    static let spiritScan = label(serving: "1.5 fl oz (44 ml)", calories: 97, protein: 0, carbs: 0, fat: 0)

    /// Whether the screen counts the macros as empty: all three missing or zero (its `macrosAreEmpty`).
    static func macrosAreEmpty(_ scan: NutritionLabelResult?) -> Bool {
        (scan?.protein ?? 0) == 0 && (scan?.carbs ?? 0) == 0 && (scan?.fat ?? 0) == 0
    }

    /// The gate's answer for what the screen holds: a scan, the Open Food Facts product it may have
    /// been prefilled from, and the alcohol the person has confirmed.
    static func decision(
        scan: NutritionLabelResult?,
        imported: OpenFoodFactsProduct? = nil,
        confirmedAlcoholGrams: Int? = nil
    ) -> RememberProductSaveGate.Decision {
        RememberProductSaveGate.decision(
            for: BarcodeNotFoundView.reviewFacts(
                scan: scan, imported: imported, confirmedAlcoholGrams: confirmedAlcoholGrams),
            servingMilliliters: BarcodeNotFoundView.reviewServingMilliliters(scan: scan, imported: imported),
            macrosAreEmpty: macrosAreEmpty(scan)
        )
    }

    // MARK: - The question, in place of "These numbers don't add up" and "No macros yet"

    @Test func aBeerLabelIsAskedAboutThirteenGrams() {
        // 4 × 2 + 4 × 13 = 60 kcal of grams (the highest target). 150 − 60 = 90, past the
        // tolerance max(15, 5 + 2 + 2 + 2.25 = 11.25) = 15. 90 ÷ 7 = 12.86 → 13 g.
        #expect(Self.decision(scan: Self.beerScan) == .alcoholQuestion(grams: 13))
        // A label the camera read has no serving in millilitres to fit the grams in.
        #expect(BarcodeNotFoundView.reviewServingMilliliters(scan: Self.beerScan, imported: nil) == nil)
        #expect(BarcodeNotFoundView.reviewFacts(scan: Self.beerScan, imported: nil).alcohol == 0)
    }

    @Test func aSpiritIsAskedAboutFourteenGramsAndNotToldItHasNoMacros() {
        // Nothing from the grams, so the gap is all 97 kcal, past max(9.7, 11.25) = 11.25.
        // 97 ÷ 7 = 13.86 → 14 g. The macros are empty, and the question still comes first.
        #expect(Self.macrosAreEmpty(Self.spiritScan))
        #expect(Self.decision(scan: Self.spiritScan) == .alcoholQuestion(grams: 14))
    }

    // MARK: - Without a proposed figure, everything is as before

    @Test func nothingScannedOrNoCaloriesStatedIsStillNoMacrosYet() {
        // No scan at all: the screen's ordinary case.
        #expect(Self.decision(scan: nil) == .noMacrosNudge)
        // Three zeros read and no calorie line: there is no gap to explain.
        #expect(Self.decision(scan: Self.label(calories: nil, protein: 0, carbs: 0, fat: 0)) == .noMacrosNudge)
        // Calories of 0 beside three zeros: no gap either.
        #expect(Self.decision(scan: Self.label(calories: 0, protein: 0, carbs: 0, fat: 0)) == .noMacrosNudge)
        // Calories read but the three macro lines not read at all: a gap in the reading, not a
        // drink. Nothing is proposed from an incomplete label, so this is "No macros yet" too.
        #expect(Self.decision(scan: Self.label(calories: 97, protein: nil, carbs: nil, fat: nil)) == .noMacrosNudge)
    }

    @Test func anOrdinaryContradictionIsStillReviewed() {
        // Calories BELOW the grams: 4 × 10 + 4 × 30 + 9 × 10 = 250 (and 40 + 90 + 2 × 30 = 190 with
        // the carbohydrate at 2 kcal). 100 is outside both windows of max(10, 5 + 2 + 2 + 4.5 =
        // 13.5), and calories under the grams never show alcohol.
        let low = Self.label(calories: 100, protein: 10, carbs: 30, fat: 10)
        #expect(Self.decision(scan: low) == .review)

        // A fat breakdown bigger than the fat, on a label whose calories do add up:
        // 4 × 4 + 4 × 30 + 9 × 12 = 244. Saturated fat 20 g is more than the 12 g of fat + 1.
        var fractions = Self.label(calories: 244, protein: 4, carbs: 30, fat: 12)
        fractions.saturatedFat = 20
        #expect(Self.decision(scan: fractions) == .review)
    }

    @Test func aCleanLabelIsSaved() {
        // 4 × 4 + 4 × 30 + 9 × 12 = 244, exactly the stated figure.
        #expect(Self.decision(scan: Self.label(calories: 244, protein: 4, carbs: 30, fat: 12)) == .save)
    }

    // MARK: - A stated strength is silent and exact

    @Test func anOpenFoodFactsBeerThatStatesItsStrengthIsSavedWithoutAQuestion() throws {
        // The 250 ml lager: 112 kcal, 9 g carbohydrate, 5.5 % vol.
        let lager = try AlcoholLabelAndBarcodeTests.product(AlcoholLabelAndBarcodeTests.lagerBottleJSON)
        let scan = try #require(lager.labelResult())
        #expect(BarcodeNotFoundView.savesAsOnlineImport(scan: scan, imported: lager))
        // 250 × 5.5 ÷ 100 × 0.789 = 10.85 → 11 g, which the gate's facts carry.
        #expect(BarcodeNotFoundView.reviewFacts(scan: scan, imported: lager).alcohol == 11)
        #expect(BarcodeNotFoundView.reviewServingMilliliters(scan: scan, imported: lager) == 250)
        // 4 × 9 + 7 × 11 = 113 against 112 stated: inside the tolerance of 11.25.
        #expect(Self.decision(scan: scan, imported: lager) == .save)

        // The same numbers with the record's alcohol left out are what the screen checked before:
        // 112 − 36 = 76, past 11.25; 76 ÷ 7 = 10.86 → 11 g. That was "These numbers don't add up".
        #expect(Self.decision(scan: scan) == .alcoholQuestion(grams: 11))
    }

    @Test func anOpenFoodFactsSpiritThatStatesItsStrengthIsNotToldItHasNoMacros() throws {
        // Whisky per 100: 224 kcal, 0 / 0 / 0, 40 % vol. 100 × 40 ÷ 100 × 0.789 = 31.56 → 32 g,
        // and 7 × 32 = 224. Its macros are empty, and it still counts toward the day.
        let whisky = try AlcoholLabelAndBarcodeTests.product(AlcoholLabelAndBarcodeTests.whiskyJSON)
        let scan = try #require(whisky.labelResult())
        #expect(Self.macrosAreEmpty(scan))
        #expect(BarcodeNotFoundView.reviewFacts(scan: scan, imported: whisky).alcohol == 32)
        #expect(Self.decision(scan: scan, imported: whisky) == .save)
    }

    @Test func aRescannedLabelDoesNotKeepTheRecordsAlcoholAndIsAskedInstead() throws {
        // After a rescan the numbers are the label's, on the label's own serving, so the record's
        // 11 g (worked out for its 250 ml) are not carried across.
        let lager = try AlcoholLabelAndBarcodeTests.product(AlcoholLabelAndBarcodeTests.lagerBottleJSON)
        var rescanned = try #require(lager.labelResult())
        rescanned.carbs = 10
        #expect(!BarcodeNotFoundView.savesAsOnlineImport(scan: rescanned, imported: lager))
        #expect(BarcodeNotFoundView.reviewFacts(scan: rescanned, imported: lager).alcohol == 0)
        #expect(BarcodeNotFoundView.reviewServingMilliliters(scan: rescanned, imported: lager) == nil)
        // 112 − 4 × 10 = 72, past 11.25; 72 ÷ 7 = 10.29 → 10 g.
        #expect(Self.decision(scan: rescanned, imported: lager) == .alcoholQuestion(grams: 10))
    }

    @Test func aGapThatWouldNotFitInTheProductsServingIsReviewedNotAsked() throws {
        // A 40 g bar stating 380 kcal beside 2 / 10 / 1 g: 8 + 40 + 9 = 57, a gap of 323, which is
        // 323 ÷ 7 = 46.14 → 46 g of alcohol. A 40 g serving holds at most 40 × 0.789 = 31.56 g.
        let json = #"""
        {"status":"success","product":{"product_name":"Suspicious bar","serving_size":"1 bar (40 g)","serving_quantity":40,
         "nutriments":{"energy-kcal_serving":380,"proteins_serving":2,"carbohydrates_serving":10,"fat_serving":1}}}
        """#
        let bar = try AlcoholLabelAndBarcodeTests.product(json)
        let scan = try #require(bar.labelResult())
        #expect(BarcodeNotFoundView.reviewServingMilliliters(scan: scan, imported: bar) == 40)
        #expect(Self.decision(scan: scan, imported: bar) == .review)
        // Read off a label by the camera, the same numbers have no serving to be held to, so the
        // person is asked (and "No, rescan the nutrition label" is the answer for a misread).
        #expect(Self.decision(scan: scan) == .alcoholQuestion(grams: 46))
    }

    // MARK: - After "Yes, count the alcohol"

    @Test func yesSavesWhenTheAlcoholWasAllThatWasWrong() {
        // Beer: 60 + 7 × 13 = 151 against 150. Spirit: 7 × 14 = 98 against 97; its macros are
        // still empty, and a food that carries alcohol is not told it will not count.
        #expect(Self.decision(scan: Self.beerScan, confirmedAlcoholGrams: 13) == .save)
        #expect(Self.decision(scan: Self.spiritScan, confirmedAlcoholGrams: 14) == .save)
    }

    @Test func yesLeadsToTheReviewWhenSomethingElseIsStillWrong() {
        // The beer label with 3 g of saturated fat read beside 0 g of fat. The question comes
        // first (the gap is still 90 kcal, 13 g).
        var scan = Self.beerScan
        scan.saturatedFat = 3
        #expect(Self.decision(scan: scan) == .alcoholQuestion(grams: 13))
        // With the 13 g counted the calories agree (151 against 150), and the fat does not:
        // 3 g of saturated fat is more than 0 g of fat plus the rounding slack of 0.25 + 0.25.
        #expect(Self.decision(scan: scan, confirmedAlcoholGrams: 13) == .review)
        let facts = BarcodeNotFoundView.reviewFacts(scan: scan, imported: nil, confirmedAlcoholGrams: 13)
        #expect(RememberProductSaveGate.reviewFindings(in: NutritionPlausibility.report(for: facts))
                == [.fatBelowReportedFractions(totalFat: 0, fractionSum: 3)],
                "the review speaks about the fat only; the calories are answered")
    }

    @Test func countingReplacesTheAlcoholAndNilLeavesTheFactsAlone() {
        let facts = NutritionFacts(calories: 150, protein: 2, carbs: 13, fat: 0, alcohol: 5)
        #expect(RememberProductSaveGate.counting(nil, in: facts) == facts)
        #expect(RememberProductSaveGate.counting(13, in: facts).alcohol == 13)
        #expect(RememberProductSaveGate.counting(-4, in: facts).alcohol == 0)
        // Nothing but the alcohol moves.
        var expected = facts
        expected.alcohol = 13
        #expect(RememberProductSaveGate.counting(13, in: facts) == expected)
    }

    // MARK: - What is saved

    @Test func aScannedLabelSavedAfterYesCountsItsAlcohol() throws {
        let store = makeTestStore()
        let input = BarcodeNotFoundView.manualInput(
            named: "Pale ale", scan: Self.beerScan, barcode: "0123456789012", confirmedAlcoholGrams: 13)
        #expect(input.alcohol == 13)
        let food = try #require(store.saveCustomIngredient(input))
        #expect(food.source == .manual)
        #expect(food.macros == Macros(protein: 2, carbs: 13, fat: 0, alcohol: 13))
        // 4 × 2 + 4 × 13 + 7 × 13 = 8 + 52 + 91 = 151, against 150 on the label (it was 60).
        #expect(food.macros.calories == 151)
        // One serving logged counts the same 151.
        #expect(store.logBarcodeScannedFoodItem(food, mealType: .snack, servings: 1).macros.calories == 151)

        // The spirit: 7 × 14 = 98, against 97 on the label (it was 0).
        let spirit = try #require(store.saveCustomIngredient(BarcodeNotFoundView.manualInput(
            named: "Rye whiskey", scan: Self.spiritScan, barcode: "", confirmedAlcoholGrams: 14)))
        #expect(spirit.macros == Macros(protein: 0, carbs: 0, fat: 0, alcohol: 14))
        #expect(spirit.macros.calories == 98)
    }

    @Test func rememberItAnywaySavesAScannedLabelAsBefore() throws {
        let store = makeTestStore()
        let input = BarcodeNotFoundView.manualInput(
            named: "Pale ale", scan: Self.beerScan, barcode: "0123456789012", confirmedAlcoholGrams: nil)
        #expect(input.alcohol == 0)
        let food = try #require(store.saveCustomIngredient(input))
        #expect(food.macros == Macros(protein: 2, carbs: 13, fat: 0))
        #expect(food.macros.calories == 60)                  // 8 + 52, no alcohol
        // A figure below zero is no alcohol either, and nothing scanned is three zeros.
        let none = BarcodeNotFoundView.manualInput(named: "Mystery", scan: nil, barcode: "", confirmedAlcoholGrams: -3)
        #expect(none.alcohol == 0)
        #expect(none.protein == 0 && none.carbs == 0 && none.fat == 0)
    }

    @Test func anOpenFoodFactsProductSavedAfterYesCountsItsAlcoholAndKeepsItsProvenance() throws {
        let store = makeTestStore()
        // The lager per 100 ml with no strength in the record: 45 kcal, 3.6 g carbohydrate → 4 g.
        let unstated = try AlcoholLabelAndBarcodeTests.product(AlcoholLabelAndBarcodeTests.lagerPer100JSON(alcohol: nil))
        let scan = try #require(unstated.labelResult())
        // 45 − 4 × 4 = 29, past the tolerance 2.5 + 2 + 2 + 2.25 = 8.75 (10 % is 4.5).
        // 29 ÷ 7 = 4.14 → 4 g, and 100 ml holds 78.9 g.
        #expect(Self.decision(scan: scan, imported: unstated) == .alcoholQuestion(grams: 4))
        #expect(Self.decision(scan: scan, imported: unstated, confirmedAlcoholGrams: 4) == .save)

        let food = try #require(store.saveOpenFoodFactsFood(unstated, named: "Lager", confirmedAlcoholGrams: 4))
        #expect(food.source == .openFoodFacts)
        #expect(food.macros == Macros(protein: 0, carbs: 4, fat: 0, alcohol: 4))
        #expect(food.macros.calories == 44)                  // 4 × 4 + 7 × 4, against 45 stated
        #expect(store.foodItems.contains { $0.id == food.id && $0.macros.alcohol == 4 })

        // "Remember it anyway" passes nothing, and the same record is saved as before, in place.
        let anyway = try #require(store.saveOpenFoodFactsFood(unstated, named: "Lager"))
        #expect(anyway.id == food.id)
        #expect(anyway.macros == Macros(protein: 0, carbs: 4, fat: 0))
        #expect(anyway.macros.calories == 16)

        // A record that states its strength keeps its own figure when nothing is passed:
        // 250 × 5.5 ÷ 100 × 0.789 = 10.85 → 11 g; 4 × 9 + 7 × 11 = 113, against 112 stated.
        let bottle = try AlcoholLabelAndBarcodeTests.product(AlcoholLabelAndBarcodeTests.lagerBottleJSON)
        let saved = try #require(store.saveOpenFoodFactsFood(bottle, named: "Lager bottle"))
        #expect(saved.macros == Macros(protein: 0, carbs: 9, fat: 0, alcohol: 11))
        #expect(saved.macros.calories == 113)
    }
}
