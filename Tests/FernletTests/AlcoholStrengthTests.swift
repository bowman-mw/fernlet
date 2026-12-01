// AlcoholStrengthTests.swift
// FernletTests
//
// The "Alcohol %" row (owner decision 2026-11-30, alcohol calories step two, choice 1B). A hand-made
// drink had nowhere to say it has alcohol, so a typed beer counted about 60 of its 150 kcal. The
// recipe editor's hand-typed row and the custom food editor take the strength printed on the bottle;
// `AlcoholStrength` turns it into the grams the row carries:
//
//     grams = millilitres × percent ÷ 100 × 0.789, kept at a tenth of a gram
//
// The grams are never shown and the percent is never stored, so what is held here is the arithmetic,
// which amounts can be measured, what a row shows, and that the food a row mints counts 7 kcal for
// each whole gram.

import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

struct AlcoholStrengthTests {
    static let savedAt = Date(timeIntervalSince1970: 1_779_588_000)
    static let english = Locale(identifier: "en_US")
    static let spain = Locale(identifier: "es_ES")
    static let mexico = Locale(identifier: "es_MX")

    /// A hand-typed lager: 330 ml with 1 g of protein and 11 g of carbohydrate, 48 kcal before alcohol.
    static func lager() -> ManualRecipeIngredientInput {
        ManualRecipeIngredientInput(name: "House lager", quantity: 330, unit: RecipeUnit.milliliter.rawValue,
                                    protein: 1, carbs: 11, fat: 0)
    }

    // MARK: - The arithmetic

    @Test func gramsComeFromVolumePercentAndDensity() {
        #expect(AlcoholStrength.ethanolGramsPerMilliliter == 0.789)
        // A 330 ml bottle at 5 %: 330 × 0.05 = 16.5 ml of alcohol, × 0.789 = 13.0185 g, 13.0 at a tenth.
        #expect(AlcoholStrength.grams(percent: 5, milliliters: 330) == 13.0)
        // A 44 ml shot at 40 %: 44 × 0.40 = 17.6 ml, × 0.789 = 13.8864 g, 13.9.
        #expect(AlcoholStrength.grams(percent: 40, milliliters: 44) == 13.9)
        // A 750 ml bottle of wine at 12.5 %: 750 × 0.125 = 93.75 ml, × 0.789 = 73.96875 g, 74.0.
        #expect(AlcoholStrength.grams(percent: 12.5, milliliters: 750) == 74.0)
        // The strongest accepted: 100 ml at 96 % is 96 ml, × 0.789 = 75.744 g, 75.7.
        #expect(AlcoholStrength.grams(percent: 96, milliliters: 100) == 75.7)
        // A teaspoon of bitters (4.92892 ml) at 44.7 %: 2.20323 ml, × 0.789 = 1.73835 g, 1.7.
        #expect(AlcoholStrength.grams(percent: 44.7, milliliters: 4.92892) == 1.7)
    }

    @Test func halfAnAnswerCountsNoAlcohol() {
        for percent in [0, -5, 96.1, 150, Double.nan, Double.infinity] {
            #expect(AlcoholStrength.grams(percent: percent, milliliters: 330) == 0, "\(percent) %")
        }
        for volume in [0, -330, Double.nan, Double.infinity] {
            #expect(AlcoholStrength.grams(percent: 5, milliliters: volume) == 0, "\(volume) ml")
        }
    }

    // MARK: - The percent a person types

    @Test func thePercentBoundsAreAboveZeroToNinetySix() {
        #expect(AlcoholStrength.maxPercent == 96 && AlcoholStrength.minPercent == 0.1)
        for percent in [0.1, 0.5, 5, 12.5, 40, 95.9, 96] {
            #expect(AlcoholStrength.isValid(percent: percent), "\(percent)")
        }
        for percent in [0, -0.1, -40, 96.0001, 97, 100, Double.nan, Double.infinity] {
            #expect(!AlcoholStrength.isValid(percent: percent), "\(percent)")
        }
    }

    @Test func aTypedPercentReadsEitherDecimalSeparator() {
        for locale in [Self.english, Self.spain, Self.mexico] {
            #expect(AlcoholStrength.percent(typed: "5", locale: locale) == 5, "\(locale.identifier)")
            #expect(AlcoholStrength.percent(typed: "4,5", locale: locale) == 4.5, "\(locale.identifier)")
            #expect(AlcoholStrength.percent(typed: "4.5", locale: locale) == 4.5, "\(locale.identifier)")
            #expect(AlcoholStrength.percent(typed: " 12,5 ", locale: locale) == 12.5, "\(locale.identifier)")
            #expect(AlcoholStrength.percent(typed: "96", locale: locale) == 96, "\(locale.identifier)")
        }
        // To a tenth, as a label prints it: 0.05 rounds up to the smallest strength, 0.04 down to none.
        #expect(AlcoholStrength.percent(typed: "0.05", locale: Self.english) == 0.1)
        #expect(AlcoholStrength.percent(typed: "0.04", locale: Self.english) == nil)
        for text in ["", "  ", "0", "0,0", "96.1", "97", "150", "-5", "abc", "5%", "1e1", "nan"] {
            #expect(AlcoholStrength.percent(typed: text, locale: Self.english) == nil, "\(text)")
        }
    }

    // MARK: - Which amounts can be measured

    /// Every unit the row's menu offers, for 2 of it. A volume is its millilitres; a weight counts as
    /// the same number of millilitres (density 1); a count or a serving is neither.
    @Test func everyUnitTheRowOffersIsAVolumeAWeightOrNeither() {
        let expected: [RecipeUnit: Double?] = [
            .milligram: 0.002,      // 2 × 0.001 g
            .gram: 2,
            .kilogram: 2_000,
            .ounce: 56.699,         // 2 × 28.3495 g
            .pound: 907.184,        // 2 × 453.592 g
            .milliliter: 2,
            .fluidOunce: 59.147,    // 2 × 29.5735 ml
            .liter: 2_000,
            .cup: 473.176,          // 2 × 236.588 ml
            .tablespoon: 29.5736,   // 2 × 14.7868 ml
            .teaspoon: 9.85784,     // 2 × 4.92892 ml
            .glass: 709.764,        // 2 × 354.882 ml (12 US fl oz)
            .slice: nil, .piece: nil, .each: nil, .serving: nil,
        ]
        #expect(RecipeUnit.allCases.count == 16 && expected.count == 16, "a new unit needs its row here")
        for unit in RecipeUnit.allCases {
            let stated = expected[unit] ?? nil
            let measured = AlcoholStrength.milliliters(quantity: 2, unit: unit)
            let fromToken = AlcoholStrength.milliliters(quantity: 2, unitToken: unit.rawValue)
            #expect(measured == fromToken, "\(unit.rawValue): the stored token reads as the unit")
            if let stated {
                let value = measured ?? -1
                #expect(abs(value - stated) < 1e-9, "\(unit.rawValue): \(String(describing: measured))")
            } else {
                #expect(measured == nil, "\(unit.rawValue) is not a volume or a weight")
            }
        }
    }

    @Test func anAmountOutsideARecipeAmountIsNotMeasured() {
        #expect(AlcoholStrength.milliliters(quantity: 3, unit: .liter) == 3_000, "the conversion ceiling itself")
        #expect(AlcoholStrength.milliliters(quantity: 4, unit: .liter) == nil, "above RecipeConversionLimits.maxGrams")
        for quantity in [0, -1, Double.nan, Double.infinity] {
            #expect(AlcoholStrength.milliliters(quantity: quantity, unit: .milliliter) == nil, "\(quantity)")
        }
        // A word no unit table reads, as an imported line may carry.
        #expect(AlcoholStrength.milliliters(quantity: 2, unitToken: "clove") == nil)
        #expect(AlcoholStrength.milliliters(quantity: 2, unitToken: "") == nil)
        #expect(AlcoholStrength.milliliters(quantity: 2, unitToken: "cups") == AlcoholStrength.milliliters(quantity: 2, unit: .cup))
    }

    // MARK: - What a row shows

    @Test func theRowStateFollowsWhatTheRowCarriesAndCanMeasure() {
        func state(carries: Bool, measures: Bool, typing: Bool) -> AlcoholStrength.RowState {
            AlcoholStrength.rowState(carriesAlcohol: carries, canMeasure: measures, isTypingPercent: typing)
        }
        // No alcohol: the link only where a percent could be worked out.
        #expect(state(carries: false, measures: true, typing: false) == .offer)
        #expect(state(carries: false, measures: false, typing: false) == .hidden)
        // The field shows only while the amount can be measured.
        #expect(state(carries: false, measures: true, typing: true) == .typing)
        #expect(state(carries: true, measures: true, typing: true) == .typing)
        #expect(state(carries: false, measures: false, typing: true) == .hidden)
        // Alcohol and no field: "Alcohol counted", with "Change" only where a percent could be worked out.
        #expect(state(carries: true, measures: true, typing: false) == .counted(canChange: true))
        #expect(state(carries: true, measures: false, typing: false) == .counted(canChange: false))
        #expect(state(carries: true, measures: false, typing: true) == .counted(canChange: false))
    }

    @Test func aTypedPercentSetsTheRowsAlcoholFromItsAmount() {
        var row = Self.lager()
        #expect(row.canMeasureAlcohol && row.alcoholMilliliters == 330 && !row.carriesAlcohol)
        #expect(row.alcoholRowState(isTypingPercent: false) == .offer)
        #expect(row.macros.calories == 48, "4 × 1 + 4 × 11")

        // 330 ml at 5 % is 13.0 g (worked above).
        let counted = row.setAlcohol(percent: 5)
        #expect(counted && row.alcohol == 13.0 && row.carriesAlcohol)
        #expect(row.macros == Macros(protein: 1, carbs: 11, fat: 0, alcohol: 13))
        #expect(row.macros.calories == 139, "48 + 7 × 13")
        #expect(row.alcoholRowState(isTypingPercent: true) == .typing)
        #expect(row.alcoholRowState(isTypingPercent: false) == .counted(canChange: true))

        // The amount changes while the percent is in the field: 500 × 0.05 × 0.789 = 19.725 g, 19.7.
        row.quantity = 500
        let recounted = row.setAlcohol(percent: 5)
        #expect(recounted && row.alcohol == 19.7)
        // The unit changes: 500 fl oz would be 14,787 ml, more than a recipe amount converts, so the
        // row keeps what it had; 12 fl oz is 354.882 ml, × 0.05 × 0.789 = 14.0001 g, 14.0.
        row.unit = RecipeUnit.fluidOunce.rawValue
        let tooMuch = row.setAlcohol(percent: 5)
        #expect(!row.canMeasureAlcohol && !tooMuch && row.alcohol == 19.7)
        row.quantity = 12
        let aCan = row.setAlcohol(percent: 5)
        #expect(aCan && row.alcohol == 14.0)
    }

    @Test func aWeightCountsAsTheSameNumberOfMillilitres() {
        // 750 g of wine at 12.5 % reads as 750 ml: 74.0 g (worked above), 74 whole.
        var wine = ManualRecipeIngredientInput(name: "House red", quantity: 750, unit: RecipeUnit.gram.rawValue, carbs: 20)
        let counted = wine.setAlcohol(percent: 12.5)
        #expect(wine.alcoholMilliliters == 750 && counted)
        #expect(wine.alcohol == 74.0 && wine.macros == Macros(protein: 0, carbs: 20, fat: 0, alcohol: 74))
        #expect(wine.macros.calories == 598, "4 × 20 + 7 × 74")
    }

    @Test func anUnusablePercentOrAmountLeavesTheGramsTheRowHad() {
        var row = Self.lager()
        row.setAlcohol(percent: 5)
        for percent in [0, -5, 96.1, 150, Double.nan] {
            let counted = row.setAlcohol(percent: percent)
            #expect(!counted && row.alcohol == 13.0, "\(percent)")
        }
        // A serving, a count: nothing to multiply. The row still says what it carries, with no "Change".
        for unit in [RecipeUnit.serving, .each, .slice, .piece] {
            row.unit = unit.rawValue
            let counted = row.setAlcohol(percent: 40)
            #expect(!row.canMeasureAlcohol && row.alcoholMilliliters == nil, "\(unit.rawValue)")
            #expect(!counted && row.alcohol == 13.0, "\(unit.rawValue)")
            #expect(row.alcoholRowState(isTypingPercent: false) == .counted(canChange: false), "\(unit.rawValue)")
            #expect(row.alcoholRowState(isTypingPercent: true) == .counted(canChange: false), "\(unit.rawValue)")
        }
        // With none, such a row shows nothing about alcohol at all.
        let plain = ManualRecipeIngredientInput(name: "Mystery", quantity: 1, unit: RecipeUnit.serving.rawValue, protein: 3)
        #expect(plain.alcoholRowState(isTypingPercent: false) == .hidden)
        #expect(plain.alcoholRowState(isTypingPercent: true) == .hidden)
    }

    /// A row bound to a catalog food reads that food's own alcohol: it measures nothing and takes none.
    @Test func aBoundRowTakesNoPercent() {
        let wine = AlcoholCaloriesTests.wine()
        var bound = AlcoholHandMadeAndImportTests.boundLine(wine, grams: 750)
        let counted = bound.setAlcohol(percent: 12.5)
        #expect(!bound.canMeasureAlcohol && bound.alcoholMilliliters == nil)
        #expect(!counted && bound.alcohol == 0)
        #expect(bound.resolvedMacros(foodItems: [wine])?.alcohol == 75, "its food's, as before")
    }

    /// A catalog drink turned to "Manual" carries its alcohol already: the row says so, and the
    /// percent field opens only if the person asks to change it.
    @Test func aDrinkTurnedManualReadsAsCounted() {
        var row = AlcoholHandMadeAndImportTests.manualWineLine()
        #expect(row.alcohol == 75 && row.carriesAlcohol)
        #expect(row.alcoholRowState(isTypingPercent: false) == .counted(canChange: true))
        // A rename no longer clears it: the state is on the row, with "Remove".
        row.name = "Chicken stock"
        #expect(row.alcohol == 75)
        // "Change" to 14 %: 750 × 0.14 = 105 ml, × 0.789 = 82.845 g, 82.8.
        let changed = row.setAlcohol(percent: 14)
        #expect(changed && row.alcohol == 82.8)
    }

    @Test func removeStopsCountingAndBringsTheLinkBack() {
        var row = Self.lager()
        row.setAlcohol(percent: 5)
        row.removeAlcohol()
        #expect(row.alcohol == 0 && !row.carriesAlcohol)
        #expect(row.protein == 1 && row.carbs == 11, "the three typed grams stay")
        #expect(row.macros.calories == 48)
        #expect(row.alcoholRowState(isTypingPercent: false) == .offer)
    }

    // MARK: - The food a row mints

    @Test func theSavedFoodCountsSevenCaloriesAGram() throws {
        var foods: [FoodItem] = []
        var row = Self.lager()
        row.setAlcohol(percent: 5)
        let food = CustomIngredientUpsert.resolve(ingredient: row, in: &foods, verifiedAt: Self.savedAt)
        #expect(food.servingSize == 330 && food.servingUnit == "ml")
        // 13.0 g is 13 whole grams: 4 × 1 + 4 × 11 + 9 × 0 + 7 × 13 = 139.
        #expect(food.macros == Macros(protein: 1, carbs: 11, fat: 0, alcohol: 13))
        #expect(food.macros.calories == 4 * 1 + 4 * 11 + 9 * 0 + 7 * 13 && food.macros.calories == 139)
        #expect(try AlcoholCaloriesTests.sortedJSON(food).contains(#""alcohol":13"#))
    }

    /// A spirit is three zeros and its alcohol: the row can be saved, and its line is not one "without
    /// nutrition". 44 ml at 40 % is 13.9 g (worked above), 14 whole: 98 kcal.
    @Test func aSpiritIsAFoodOfItsAlcoholAlone() {
        var shot = ManualRecipeIngredientInput(name: "House vodka", quantity: 44, unit: RecipeUnit.milliliter.rawValue)
        #expect(RecipeNutritionGaps.rowsWithoutNutrition([shot]) == 1, "nothing typed yet")
        let counted = shot.setAlcohol(percent: 40)
        #expect(counted && shot.alcohol == 13.9 && shot.carriesAlcohol)
        #expect(RecipeNutritionGaps.rowsWithoutNutrition([shot]) == 0)
        var foods: [FoodItem] = []
        let food = CustomIngredientUpsert.resolve(ingredient: shot, in: &foods, verifiedAt: Self.savedAt)
        #expect(food.macros == Macros(protein: 0, carbs: 0, fat: 0, alcohol: 14))
        #expect(food.macros.calories == 98 && !food.isCustomIngredientWithoutNutrition)
    }

    /// Saved, reopened and saved again: the reopened row carries the food's whole grams and reads
    /// "Alcohol counted" (never a percent: 13 g in 330 ml would read back as 4.99 %). "Remove" then
    /// stores a food with no alcohol at all.
    @MainActor @Test func aReopenedRowReadsAsCountedAndRemoveClearsTheFood() throws {
        var foods: [FoodItem] = []
        var row = Self.lager()
        row.setAlcohol(percent: 5)
        let lines = CustomIngredientUpsert.recipeIngredients(from: [row], in: &foods, verifiedAt: Self.savedAt)
        var reopened = try #require(RecipeEditorInputs.inputs(for: lines, foodItems: foods).first)
        #expect(reopened.selectedFoodItemId == nil && reopened.quantity == 330 && reopened.unit == "ml")
        #expect(reopened.alcohol == 13 && reopened.alcoholRowState(isTypingPercent: false) == .counted(canChange: true))

        let again = CustomIngredientUpsert.recipeIngredients(from: [reopened], in: &foods, verifiedAt: Self.savedAt)
        #expect(foods.count == 1 && foods.first?.macros.calories == 139)
        #expect(again.map(\.foodItemId) == lines.map(\.foodItemId))

        reopened.removeAlcohol()
        _ = CustomIngredientUpsert.recipeIngredients(from: [reopened], in: &foods, verifiedAt: Self.savedAt)
        let cleared = try #require(foods.first)
        #expect(foods.count == 1 && cleared.macros == Macros(protein: 1, carbs: 11, fat: 0) && cleared.macros.calories == 48)
        #expect(!(try AlcoholCaloriesTests.sortedJSON(cleared)).contains("alcohol"))
    }

    // MARK: - The custom food editor, fixed at one serving

    @Test func theDrinkSizeStartsInTheRegionsUnit() {
        #expect(AlcoholStrength.drinkSizeUnits == [.milliliter, .fluidOunce])
        #expect(AlcoholStrength.defaultDrinkSizeUnit(locale: Self.english) == .fluidOunce)
        #expect(AlcoholStrength.defaultDrinkSizeUnit(locale: Self.spain) == .milliliter)
        #expect(AlcoholStrength.defaultDrinkSizeUnit(locale: Self.mexico) == .milliliter)
        #expect(AlcoholStrength.defaultDrinkSizeUnit(locale: Locale(identifier: "en_GB")) == .milliliter)
    }

    @Test func bothTheStrengthAndTheSizeAreNeeded() {
        func grams(_ percent: String, _ size: String, _ unit: RecipeUnit, _ locale: Locale? = nil) -> Double {
            AlcoholStrength.grams(typedPercent: percent, typedDrinkSize: size, unit: unit, locale: locale ?? Self.english)
        }
        #expect(grams("5", "330", .milliliter) == 13.0)
        // 1.5 US fl oz is 1.5 × 29.5735 = 44.36025 ml; × 0.40 = 17.7441 ml; × 0.789 = 14.0001 g, 14.0.
        #expect(grams("40", "1.5", .fluidOunce) == 14.0)
        // A 12 fl oz can at 4.5 %, typed with a comma: 354.882 × 0.045 = 15.96969 ml, × 0.789 = 12.6001 g, 12.6.
        #expect(grams("4,5", "12", .fluidOunce, Self.spain) == 12.6)
        // 330 ml at 4.5 %: 14.85 ml, × 0.789 = 11.71665 g, 11.7.
        #expect(grams("4,5", "330", .milliliter, Self.mexico) == 11.7)
        for (percent, size) in [("5", ""), ("", "330"), ("", ""), ("150", "330"), ("5", "0"), ("5", "abc"), ("0", "330")] {
            #expect(grams(percent, size, .milliliter) == 0, "\(percent) % of \(size)")
        }
        // A size no drink has: 3000 fl oz is 88,720 ml, and 3001 is past what the field reads.
        #expect(grams("5", "3000", .fluidOunce) == 0 && grams("5", "3001", .milliliter) == 0)
        #expect(AlcoholStrength.drinkSize(typed: "330", locale: Self.english) == 330)
        #expect(AlcoholStrength.drinkSize(typed: "11,2", locale: Self.spain) == 11.2)
        #expect(AlcoholStrength.drinkSize(typed: "0", locale: Self.english) == nil)
    }

    /// The editor's own state: nothing counts until the link is opened, a half answer holds the save
    /// (so a typed strength is never dropped without a word), and emptying both fields is the way back.
    @Test func theCustomFoodEntryCountsOnlyAWholeAnswer() {
        var entry = CustomFoodAlcoholEntry(isAdding: false, percentText: "5", sizeText: "330", sizeUnit: .milliliter)
        #expect(entry.grams == 0 && !entry.isIncomplete, "the link was never opened")
        entry.isAdding = true
        #expect(entry.grams == 13.0 && !entry.isIncomplete)
        entry.sizeText = ""
        #expect(entry.grams == 0 && entry.isIncomplete, "a percent with no size")
        entry.percentText = ""
        #expect(entry.grams == 0 && !entry.isIncomplete, "both empty: a food with no alcohol")
        entry.sizeText = "330"
        #expect(entry.grams == 0 && entry.isIncomplete, "a size with no percent")
        entry.percentText = "150"
        #expect(entry.grams == 0 && entry.isIncomplete, "a percent the field cannot take")
        entry.percentText = "40"
        entry.sizeText = "1.5"
        entry.sizeUnit = .fluidOunce
        #expect(entry.grams == 14.0 && !entry.isIncomplete)
    }

    /// The food the custom food editor builds: one serving carrying the drink's alcohol.
    @Test func theCustomFoodCarriesTheDrinksAlcohol() throws {
        let entry = CustomFoodAlcoholEntry(isAdding: true, percentText: "5", sizeText: "330", sizeUnit: .milliliter)
        let input = ManualRecipeIngredientInput(name: "House lager", quantity: 1, unit: RecipeUnit.serving.rawValue,
                                                protein: 1, carbs: 11, fat: 0, alcohol: entry.grams)
        var foods: [FoodItem] = []
        let food = CustomIngredientUpsert.resolve(ingredient: input, in: &foods, verifiedAt: Self.savedAt)
        #expect(food.servingSize == 1 && food.servingUnit == "serving")
        #expect(food.macros == Macros(protein: 1, carbs: 11, fat: 0, alcohol: 13) && food.macros.calories == 139)
        #expect(try AlcoholCaloriesTests.sortedJSON(food).contains(#""alcohol":13"#))
    }
}
