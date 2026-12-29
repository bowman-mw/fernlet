// AlcoholLabelAndBarcodeTests.swift
// FernletTests
//
// Alcohol counts toward calories (`AlcoholCaloriesTests`, the owner's decision, 2026-11-30), and it is
// never shown. Two readers still lost it, and each is held here.
//
// 1. The label check. It compared a label's calories with 4/4/9 of its grams and nothing else, so a
//    beer (150 kcal beside 13 g of carbohydrate) was told "These numbers don't add up". It now counts
//    the alcohol a record is KNOWN to carry (`NutritionFacts.alcohol`, 7 kcal a gram) in every energy
//    target. It never works alcohol out of the calories by itself: for a record with none,
//    `NutritionPlausibility.alcoholGramsExplainingEnergy` only proposes a figure, for the scan
//    screen's question "Is this an alcoholic drink?", and proposes nothing when the gap has another
//    explanation or the answer would not fit in the serving.
// 2. Open Food Facts. A record states a drink's strength (`alcohol_100g`, in % vol, repeated
//    unscaled as `alcohol_serving`). It was not read, so a 250 ml lager stating 112 kcal was saved at
//    36. `OpenFoodFactsProduct.alcoholGrams` is millilitres × strength ÷ 100 × 0.789, held under the
//    record's own calories, and it rides on the saved food and into the review gate's facts.
//
// Every expected number is worked by hand in the comment beside it. The four drinks are the records
// measured on 2026-11-30 (stated kcal per 100 ml, the 4/4/9 figure, the strength); the split of each
// 4/4/9 figure between carbohydrate and protein is filled in here, not copied from the record.

import Foundation
import Testing
import AppServices
import FernletDomainModel
@testable import Fernlet

struct AlcoholLabelAndBarcodeTests {

    // MARK: - Fixtures

    /// The real beer label of the findings note: 150 kcal, 2 g protein, 13 g carbohydrate, 0 g fat.
    /// 4/4/9 gives 8 + 52 + 0 = 60 (the general target); with no fibre or sugars line the whole
    /// carbohydrate figure sits in the low-energy bucket, 8 + 2 × 13 = 34 (the low target).
    static func beerLabel(calories: Double? = 150, alcohol: Double = 0) -> NutritionFacts {
        NutritionFacts(calories: calories, protein: 2, carbs: 13, fat: 0, alcohol: alcohol)
    }

    /// A spirit's label: 97 kcal and a reported zero for each macro. Both targets are 0.
    static func spiritLabel(alcohol: Double = 0) -> NutritionFacts {
        NutritionFacts(calories: 97, protein: 0, carbs: 0, fat: 0, alcohol: alcohol)
    }

    /// 1664, per 100 ml and no serving: 45 kcal stated, 3.6 g carbohydrate (4/4/9 "14"), 5.5 % vol.
    /// `alcohol` is spliced in as written, so a test can state it as a number, a string, or leave
    /// the pair of keys out with `nil`.
    static func lagerPer100JSON(alcohol: String? = "5.5", statesEnergy: Bool = true) -> String {
        let strength = alcohol.map { "\"alcohol_100g\":\($0),\"alcohol_serving\":\($0)," } ?? ""
        let energy = statesEnergy ? "\"energy-kcal_100g\":45," : ""
        return """
        {"status":"success","product":{"brands":"1664","product_name":"1664 Blonde","serving_quantity_unit":"ml",
         "nutriments":{\(strength)\(energy)"carbohydrates_100g":3.6,"fat_100g":0,"proteins_100g":0}}}
        """
    }

    /// The same lager by its 250 ml bottle: 112 kcal stated, 9 g carbohydrate (the "about 36" kcal
    /// the food was saved at before), and the SAME 5.5 under both alcohol keys.
    static let lagerBottleJSON = #"""
    {"status":"success","product":{"brands":"1664","product_name":"1664 Blonde","serving_size":"25 cl","serving_quantity":250,
     "serving_quantity_unit":"ml",
     "nutriments":{"alcohol":5.5,"alcohol_100g":5.5,"alcohol_serving":5.5,"alcohol_unit":"% vol","alcohol_value":5.5,
      "carbohydrates_100g":3.6,"carbohydrates_serving":9,"energy-kcal_100g":45,"energy-kcal_serving":112,
      "fat_100g":0,"fat_serving":0,"proteins_100g":0,"proteins_serving":0}}}
    """#

    /// Heineken by its 330 ml bottle (42 kcal and "13" of 4/4/9 per 100 ml, 5 % vol), with every
    /// number served as a string, as Open Food Facts sometimes does: 139 kcal, 10.6 g carbohydrate.
    static let pilsnerBottleJSON = #"""
    {"status":"success","product":{"brands":"Heineken","product_name":"Heineken","serving_size":"330 ml","serving_quantity":"330",
     "serving_quantity_unit":"ml",
     "nutriments":{"alcohol_100g":"5","alcohol_serving":"5","carbohydrates_serving":"10.6","energy-kcal_serving":"139",
      "fat_serving":"0","proteins_serving":"0"}}}
    """#

    /// Leffe Blonde per 100 ml: 58 kcal stated, 5 g carbohydrate and 0.7 g protein (4/4/9 "23"),
    /// 6.6 % vol.
    static let abbeyBeerJSON = #"""
    {"status":"success","product":{"brands":"Leffe","product_name":"Leffe Blonde","serving_quantity_unit":"ml",
     "nutriments":{"alcohol_100g":6.6,"carbohydrates_100g":5,"energy-kcal_100g":58,"fat_100g":0,"proteins_100g":0.7}}}
    """#

    /// Glenfiddich 12 per 100: 224 kcal stated, nothing from 4/4/9, 40 % vol. The record names no
    /// serving unit, so its basis is 100 g, which counts as 100 ml.
    static let whiskyJSON = #"""
    {"status":"success","product":{"brands":"Glenfiddich","product_name":"Glenfiddich 12",
     "nutriments":{"alcohol_100g":40,"carbohydrates_100g":0,"energy-kcal_100g":224,"fat_100g":0,"proteins_100g":0}}}
    """#

    static func product(_ json: String) throws -> OpenFoodFactsProduct {
        try OpenFoodFactsLookupTests.product(json, code: OpenFoodFactsLookupTests.clifCode)
    }

    static func food(_ product: OpenFoodFactsProduct) throws -> FoodItem {
        try #require(product.foodItem(named: "A drink", verifiedAt: Date(timeIntervalSince1970: 1_779_588_000)))
    }

    // MARK: - (1) The label check: a record without alcohol is checked exactly as before

    @Test func aRecordWithoutAlcoholIsCheckedExactlyAsBefore() {
        // The lost-decimal-point case `NutritionPlausibilityTests` pins: targets 480 and 580, and a
        // finding at the nearer one with a 30 kcal tolerance.
        let facts = NutritionFacts(calories: 300, protein: 50, carbs: 50, fat: 20)
        #expect(facts.alcohol == 0)
        #expect(facts.alcoholEnergyKcal == 0)
        #expect(facts == NutritionFacts(calories: 300, protein: 50, carbs: 50, fat: 20, alcohol: 0))
        #expect(NutritionPlausibility.energyTargets(for: facts) == [480, 580])
        #expect(NutritionPlausibility.checkEnergyMatchesMacros(facts)
            == [.caloriesDisagreeWithMacros(declared: 300, nearestTarget: 480, tolerance: 30)])

        // The record that may be European keeps its three targets (193, 281 and 281 + 2 × 26 = 333).
        let european = NutritionFacts(
            calories: 333, protein: 13, carbs: 46, fat: 5, fiber: 26, sugar: 2, carbsMayExcludeFiber: true)
        #expect(NutritionPlausibility.energyTargets(for: european) == [193, 281, 333])
        #expect(NutritionPlausibility.checkEnergyMatchesMacros(european).isEmpty)
    }

    @Test func alcoholThatIsNotAnAmountCountsAsNone() {
        for bad in [-5.0, -Double.infinity, Double.infinity, Double.nan] {
            let facts = NutritionFacts(calories: 300, protein: 50, carbs: 50, fat: 20, alcohol: bad)
            #expect(facts.alcohol == 0, "\(bad)")
            #expect(NutritionPlausibility.energyTargets(for: facts) == [480, 580], "\(bad)")
        }
        // Written after the initializer ran, a bad value is still never counted: it cannot take
        // energy off the targets or make them unreadable.
        var late = NutritionFacts(calories: 300, protein: 50, carbs: 50, fat: 20)
        for bad in [-5.0, Double.infinity, Double.nan] {
            late.alcohol = bad
            #expect(late.alcoholEnergyKcal == 0, "\(bad)")
            #expect(NutritionPlausibility.energyTargets(for: late) == [480, 580], "\(bad)")
        }
    }

    @Test func theToleranceIsTheChecksOwnInOnePlace() {
        // max(10 % of 300, 5 + 0.5 × (4 + 4 + 9)) = max(30, 13.5) = 30.
        #expect(NutritionPlausibility.energyToleranceKcal(
            declaredCalories: 300, protein: 50, carbs: 50, fat: 20) == 30)
        // max(10 % of 60, 5 + 4 × 0.5 + 4 × 0.5 + 9 × 0.25) = max(6, 11.25) = 11.25.
        #expect(NutritionPlausibility.energyToleranceKcal(
            declaredCalories: 60, protein: 5, carbs: 5, fat: 1) == 11.25)
        // At or under 50 kcal the calorie figure rounds to 5s: 2.5 + 2 + 2 + 2.25 = 8.75, the least
        // the tolerance can ever be.
        #expect(NutritionPlausibility.energyToleranceKcal(
            declaredCalories: 10, protein: 0, carbs: 0, fat: 0) == 8.75)
        #expect(NutritionPlausibility.ethanolGramsPerMilliliter == 0.789)
    }

    // MARK: - (1) A food that carries its alcohol passes

    @Test func aBeerThatCarriesItsAlcoholPassesTheEnergyCheck() {
        // Without alcohol: 150 kcal against targets 34 and 60, tolerance max(15, 11.25) = 15.
        #expect(NutritionPlausibility.energyTargets(for: Self.beerLabel()) == [34, 60])
        #expect(NutritionPlausibility.checkEnergyMatchesMacros(Self.beerLabel()).count == 1)

        // 13 g of alcohol is 7 × 13 = 91 kcal on every target: 34 + 91 = 125 and 60 + 91 = 151.
        // 150 is 1 kcal from 151.
        let counted = Self.beerLabel(alcohol: 13)
        #expect(counted.alcoholEnergyKcal == 91)
        #expect(NutritionPlausibility.energyTargets(for: counted) == [125, 151])
        #expect(NutritionPlausibility.checkEnergyMatchesMacros(counted).isEmpty)
        #expect(NutritionPlausibility.report(for: counted, completeness: .notApplicable) == .clean)

        // The true figure, 14 g: 60 + 98 = 158, and 150 is 8 kcal from it, inside 15.
        #expect(NutritionPlausibility.checkEnergyMatchesMacros(Self.beerLabel(alcohol: 14)).isEmpty)
    }

    @Test func alcoholMovesTheWindowsAndDoesNotWidenThem() {
        // A record that carries 13 g of alcohol but states only the 60 kcal of its grams is 65 kcal
        // under the low target (125) with a tolerance of max(6, 11.25) = 11.25: still a finding.
        #expect(NutritionPlausibility.checkEnergyMatchesMacros(Self.beerLabel(calories: 60, alcohol: 13)).count == 1)
        // And one tenfold out (1500 against 151, tolerance 150) still fires.
        #expect(NutritionPlausibility.checkEnergyMatchesMacros(Self.beerLabel(calories: 1_500, alcohol: 13)).count == 1)

        // The third, European target is built on the general one, so it moves with it: the hull
        // case (40 g carbohydrate, 30 g fibre: 80, 160, 220) plus 7 × 10 = 70 on each.
        var european = NutritionFacts(
            calories: 290, protein: 0, carbs: 40, fat: 0, fiber: 30, carbsMayExcludeFiber: true, alcohol: 10)
        #expect(NutritionPlausibility.energyTargets(for: european) == [150, 230, 290])
        // The gaps between the targets are as wide as they were: 190 (between 150 and 230, 40 from
        // each, tolerance max(19, 11.25) = 19) is still neither calculation.
        european.calories = 190
        #expect(NutritionPlausibility.checkEnergyMatchesMacros(european).count == 1)
    }

    @Test func aSpiritIsNotAFoodWhereEverythingIsZero() {
        // 0 g of protein, carbohydrate and fat with nothing else reported is the all-zero finding...
        let empty = NutritionFacts(protein: 0, carbs: 0, fat: 0)
        #expect(NutritionPlausibility.checkNotAllZero(empty, exemption: .none) == [.allReportedValuesZero])
        // ...unless the food carries alcohol, which does count toward the day.
        let spirit = NutritionFacts(protein: 0, carbs: 0, fat: 0, alcohol: 14)
        #expect(NutritionPlausibility.checkNotAllZero(spirit, exemption: .none).isEmpty)
        #expect(NutritionPlausibility.report(for: spirit, completeness: .notApplicable) == .clean)
    }

    @Test func aStoredFoodsAlcoholReachesTheCheck() {
        // A glass of wine as the catalog stores it: 4 g carbohydrate and 15 g alcohol, 16 + 105 =
        // 121 kcal. Checked against a declared 121 it passes; the same grams without the alcohol
        // (targets 8 and 16, tolerance max(12.1, 11.25) = 12.1) do not.
        let wine = Macros(protein: 0, carbs: 4, fat: 0, alcohol: 15)
        let facts = NutritionFacts(macros: wine, micronutrients: Micronutrients(), declaredCalories: 121)
        #expect(facts.alcohol == 15)
        #expect(NutritionPlausibility.energyTargets(for: facts) == [113, 121])
        #expect(NutritionPlausibility.checkEnergyMatchesMacros(facts).isEmpty)
        let noAlcohol = NutritionFacts(
            macros: Macros(protein: 0, carbs: 4, fat: 0), micronutrients: Micronutrients(), declaredCalories: 121)
        #expect(noAlcohol.alcohol == 0)
        #expect(NutritionPlausibility.checkEnergyMatchesMacros(noAlcohol).count == 1)

        // A spirit stored as whole grams, with no declared calories: nothing to report.
        let vodka = NutritionFacts(
            macros: Macros(protein: 0, carbs: 0, fat: 0, alcohol: 14), micronutrients: Micronutrients())
        #expect(NutritionPlausibility.report(for: vodka, completeness: .notApplicable) == .clean)

        // The full-precision adapter carries the alcohol riding with the typed grams.
        let typed = NutritionFacts(
            preciseMacros: PreciseMacros(protein: 0, carbs: 0.4, fat: 0, alcohol: 14.2),
            micronutrients: Micronutrients())
        #expect(typed.alcohol == 14.2)
    }

    // MARK: - (1) The figure the question proposes

    @Test func theBeerLabelsGapIsThirteenGrams() {
        // 150 − 60 (the highest target) = 90 kcal, past the tolerance of 15; 90 ÷ 7 = 12.86 → 13.
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(Self.beerLabel()) == 13)
        // A 355 ml can holds 355 × 0.789 = 280 g of pure alcohol, so 13 g fits.
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(Self.beerLabel(), servingMilliliters: 355) == 13)
    }

    @Test func aSpiritWithNoMacrosAtAllIsFourteenGrams() {
        // Both targets are 0, so the gap is the whole 97 kcal, past max(9.7, 5 + 2 + 2 + 2.25) =
        // 11.25; 97 ÷ 7 = 13.86 → 14. A 44 ml shot holds 44 × 0.789 = 34.7 g.
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(Self.spiritLabel()) == 14)
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(Self.spiritLabel(), servingMilliliters: 44) == 14)
    }

    @Test func addingTheProposedGramsAlwaysSatisfiesTheCheck() {
        // The promise the scan screen leans on: "Yes" must end the warning. Rounding to a whole
        // gram leaves at most 3.5 kcal, and the tolerance is never under 8.75.
        var asked = 0
        for calories in stride(from: 20.0, through: 900.0, by: 7.0) {
            for base in [Self.beerLabel(calories: calories),
                         NutritionFacts(calories: calories, protein: 0, carbs: 0, fat: 0),
                         NutritionFacts(calories: calories, protein: 1, carbs: 22, fat: 6, fiber: 3, sugar: 18),
                         NutritionFacts(calories: calories, protein: 2, carbs: 13, fat: 0, fiber: 5,
                                        carbsMayExcludeFiber: true)] {
                guard let grams = NutritionPlausibility.alcoholGramsExplainingEnergy(base) else { continue }
                asked += 1
                #expect(grams >= 1)
                #expect(!NutritionPlausibility.checkEnergyMatchesMacros(base).isEmpty,
                        "the question is only asked where the check fails (\(calories) kcal)")
                var answered = base
                answered.alcohol = Double(grams)
                #expect(NutritionPlausibility.checkEnergyMatchesMacros(answered).isEmpty,
                        "\(grams) g on \(calories) kcal")
                #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(answered) == nil,
                        "a record that carries alcohol is not asked again")
            }
        }
        #expect(asked > 100, "the sweep must actually reach the question")
    }

    @Test func noFigureIsProposedWhenTheGapIsWithinTheTolerance() {
        // 70 kcal is 10 over the 60 of the grams, inside max(7, 11.25) = 11.25: the check passes,
        // and rounding explains the gap as well as alcohol would.
        #expect(NutritionPlausibility.checkEnergyMatchesMacros(Self.beerLabel(calories: 70)).isEmpty)
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(Self.beerLabel(calories: 70)) == nil)
        // 72 kcal is 12 over, past 11.25: 12 ÷ 7 = 1.71 → 2 g.
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(Self.beerLabel(calories: 72)) == 2)
    }

    @Test func noFigureIsProposedWhenTheCaloriesAreNotAboveTheGrams() {
        // 10 kcal against targets 34 and 60 (tolerance 8.75): the check fails, on the LOW side.
        #expect(NutritionPlausibility.checkEnergyMatchesMacros(Self.beerLabel(calories: 10)).count == 1)
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(Self.beerLabel(calories: 10)) == nil)
        // 47 kcal sits between the two targets, 13 from each (tolerance 8.75): a finding, and still
        // not above the highest.
        #expect(NutritionPlausibility.checkEnergyMatchesMacros(Self.beerLabel(calories: 47)).count == 1)
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(Self.beerLabel(calories: 47)) == nil)
    }

    @Test func noFigureIsProposedFromAnIncompleteOrUnreadableRecord() {
        // No calories: there is no gap to measure.
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(Self.beerLabel(calories: nil)) == nil)
        // A macro the scanner never read is not a zero, so the grams' energy is unknown.
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(
            NutritionFacts(calories: 150, protein: 2, carbs: 13)) == nil)
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(NutritionFacts(calories: 97)) == nil)
        // A negative or non-finite value has already failed the most basic check.
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(
            NutritionFacts(calories: 150, protein: -2, carbs: 13, fat: 0)) == nil)
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(
            NutritionFacts(calories: Double.infinity, protein: 2, carbs: 13, fat: 0)) == nil)
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(
            NutritionFacts(calories: 150, protein: 2, carbs: 13, fat: 0, sodium: -1)) == nil)
    }

    @Test func noFigureIsProposedForARecordThatAlreadyCarriesAlcohol() {
        // 5 g counted: targets 34 + 35 = 69 and 60 + 35 = 95. 150 is still 55 over (tolerance 15),
        // which is now a contradiction for the ordinary warning, not a second question.
        let partly = Self.beerLabel(alcohol: 5)
        #expect(NutritionPlausibility.checkEnergyMatchesMacros(partly).count == 1)
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(partly) == nil)
    }

    @Test func noFigureIsProposedThatWouldNotFitInTheServing() {
        // 13 g of alcohol needs 13 ÷ 0.789 = 16.5 ml of pure alcohol. A 15 ml serving holds
        // 15 × 0.789 = 11.8 g: a misread, not a drink. 17 ml holds 13.4 g, so 13 fits.
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(Self.beerLabel(), servingMilliliters: 15) == nil)
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(Self.beerLabel(), servingMilliliters: 17) == 13)
        // A size that is not a positive number is an unknown size, and the fit is not tested.
        for unknown in [0.0, -30.0, Double.nan, Double.infinity] {
            #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(
                Self.beerLabel(), servingMilliliters: unknown) == 13, "\(unknown)")
        }
    }

    @Test func fibreIsTakenOffBeforeAnythingIsCalledAlcohol() {
        // Wasa Fibres per 100 g: 333 kcal, and 4/4/9 gives 52 + 184 + 45 = 281. On a record that may
        // be European the highest target is 281 + 2 × 26 = 333: no gap, no question.
        let european = NutritionFacts(
            calories: 333, protein: 13, carbs: 46, fat: 5, fiber: 26, sugar: 2, carbsMayExcludeFiber: true)
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(european) == nil)
        // The same numbers off a US panel have no fibre target: 333 − 281 = 52, past the tolerance
        // of max(33.3, 13.5) = 33.3, and 52 ÷ 7 = 7.43 → 7. (Why the question needs a person: this
        // crispbread is not a drink.)
        var asUSPanel = european
        asUSPanel.carbsMayExcludeFiber = false
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(asUSPanel) == 7)

        // Fibre explaining only part of the gap: 160 kcal, 2 g protein, 13 g carbohydrate, 5 g
        // fibre. The highest target is 60 + 2 × 5 = 70, so the gap is 90 and 90 ÷ 7 = 12.86 → 13;
        // measured from the 60 of 4/4/9 it would have been 100 ÷ 7 = 14.29 → 14.
        let partly = NutritionFacts(
            calories: 160, protein: 2, carbs: 13, fat: 0, fiber: 5, carbsMayExcludeFiber: true)
        #expect(NutritionPlausibility.energyTargets(for: partly) == [34, 60, 70])
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(partly) == 13)
        var unflagged = partly
        unflagged.carbsMayExcludeFiber = false
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(unflagged) == 14)
    }

    // MARK: - (2) Open Food Facts: the stated strength

    @Test func aRecordWithNoStrengthIsExactlyAsBefore() throws {
        let clif = try Self.product(OpenFoodFactsLookupTests.clifJSON)
        #expect(clif.alcoholStrengthPercent == nil)
        #expect(clif.alcoholGrams == 0)
        #expect(try Self.food(clif).macros == Macros(protein: 10, carbs: 43, fat: 6, fiber: 5))
        #expect(try #require(clif.nutritionFacts).alcohol == 0)

        // The lager with its alcohol keys left out: 3.6 g of carbohydrate rounds to 4, and nothing
        // is made of the 45 − 16 = 29 kcal the grams do not explain.
        let unstated = try Self.product(Self.lagerPer100JSON(alcohol: nil))
        #expect(unstated.alcoholStrengthPercent == nil)
        #expect(unstated.alcoholGrams == 0)
        #expect(try Self.food(unstated).macros == Macros(protein: 0, carbs: 4, fat: 0))
    }

    @Test func aLagerPer100MillilitresCarriesItsAlcohol() throws {
        let lager = try Self.product(Self.lagerPer100JSON())
        #expect(lager.basis == .per100(unit: "ml"))
        #expect(lager.alcoholStrengthPercent == 5.5)
        #expect(lager.servingMilliliters == 100)
        // 100 ml × 5.5 ÷ 100 × 0.789 = 4.34 → 4 g. The ceiling is not reached: tolerance
        // max(4.5, 2.5 + 2 + 2 + 2.25) = 8.75, so (45 + 8.75 − 16) ÷ 7 = 5.39 → 5.
        #expect(lager.alcoholGrams == 4)
        let food = try Self.food(lager)
        #expect(food.macros == Macros(protein: 0, carbs: 4, fat: 0, alcohol: 4))
        #expect(food.macros.calories == 44)                  // 16 + 28, against 45 stated
        #expect(food.servingSize == 100 && food.servingUnit == RecipeUnit.milliliter.rawValue)
    }

    @Test func theServingsStrengthIsThePercentAndIsNeverScaled() throws {
        let bottle = try Self.product(Self.lagerBottleJSON)
        #expect(bottle.basis == .perServing(label: "25 cl", quantity: 250, unit: "ml"))
        // `alcohol_serving` is 5.5 like `alcohol_100g`: the strength, not 2.5 times it and not grams.
        #expect(bottle.alcoholStrengthPercent == 5.5)
        #expect(bottle.servingMilliliters == 250)
        // 250 ml × 5.5 ÷ 100 × 0.789 = 10.85 → 11 g. Ceiling: tolerance max(11.2, 11.25) = 11.25,
        // (112 + 11.25 − 36) ÷ 7 = 12.46 → 12, not reached.
        #expect(bottle.alcoholGrams == 11)
        let food = try Self.food(bottle)
        #expect(food.macros == Macros(protein: 0, carbs: 9, fat: 0, alcohol: 11))
        #expect(food.macros.calories == 113)                 // 36 + 77, against 112 stated (36 before)
        #expect(food.servingSize == 250 && food.servingUnit == RecipeUnit.milliliter.rawValue)

        // A record that carries the percent under `alcohol_serving` alone reads the same.
        let servingOnly = try Self.product(Self.lagerBottleJSON
            .replacingOccurrences(of: #""alcohol_100g":5.5,"#, with: ""))
        #expect(servingOnly.alcoholStrengthPercent == 5.5)
        #expect(servingOnly.alcoholGrams == 11)
        // And `alcohol_100g` wins where the two disagree.
        let disagreeing = try Self.product(Self.lagerBottleJSON
            .replacingOccurrences(of: #""alcohol_serving":5.5,"#, with: #""alcohol_serving":13.75,"#))
        #expect(disagreeing.alcoholStrengthPercent == 5.5)
        // The bare `alcohol` and `alcohol_value` keys are not read at all.
        let bareOnly = try Self.product(Self.lagerBottleJSON
            .replacingOccurrences(of: #""alcohol_100g":5.5,"alcohol_serving":5.5,"#, with: ""))
        #expect(bareOnly.alcoholStrengthPercent == nil)
        #expect(bareOnly.alcoholGrams == 0)
    }

    @Test func aStrengthServedAsAStringIsRead() throws {
        let pilsner = try Self.product(Self.pilsnerBottleJSON)
        #expect(pilsner.basis == .perServing(label: "330 ml", quantity: 330, unit: "ml"))
        #expect(pilsner.alcoholStrengthPercent == 5)
        // 330 ml × 5 ÷ 100 × 0.789 = 13.02 → 13 g. 10.6 g of carbohydrate rounds to 11 (44 kcal).
        // Ceiling: tolerance max(13.9, 11.25) = 13.9, (139 + 13.9 − 44) ÷ 7 = 15.56 → 15.
        #expect(pilsner.alcoholGrams == 13)
        let food = try Self.food(pilsner)
        #expect(food.macros == Macros(protein: 0, carbs: 11, fat: 0, alcohol: 13))
        #expect(food.macros.calories == 135)                 // 44 + 91, against 139 stated
    }

    @Test func aStrongerBeerAndAWhiskyPer100() throws {
        let abbey = try Self.product(Self.abbeyBeerJSON)
        #expect(abbey.alcoholStrengthPercent == 6.6)
        // 100 × 6.6 ÷ 100 × 0.789 = 5.21 → 5 g. 0.7 g protein rounds to 1: 4 + 20 = 24 kcal of
        // grams. Ceiling: (58 + 11.25 − 24) ÷ 7 = 6.46 → 6.
        #expect(abbey.alcoholGrams == 5)
        #expect(try Self.food(abbey).macros == Macros(protein: 1, carbs: 5, fat: 0, alcohol: 5))
        #expect(try Self.food(abbey).macros.calories == 59)  // 24 + 35, against 58 stated

        let whisky = try Self.product(Self.whiskyJSON)
        // No serving unit, so the basis is 100 g, counted as 100 ml.
        #expect(whisky.basis == .per100(unit: "g"))
        #expect(whisky.servingMilliliters == 100)
        #expect(whisky.alcoholStrengthPercent == 40)
        // 100 × 40 ÷ 100 × 0.789 = 31.56 → 32 g. Ceiling: tolerance max(22.4, 11.25) = 22.4,
        // (224 + 22.4 − 0) ÷ 7 = 35.2 → 35.
        #expect(whisky.alcoholGrams == 32)
        let food = try Self.food(whisky)
        #expect(food.macros == Macros(protein: 0, carbs: 0, fat: 0, alcohol: 32))
        #expect(food.macros.calories == 224)                 // 7 × 32, exactly the stated figure
        #expect(food.servingSize == 100 && food.servingUnit == RecipeUnit.gram.rawValue)
    }

    @Test func everySavedDrinkLandsWithinFivePercentOfItsStatedCalories() throws {
        let drinks: [(json: String, statedKcal: Double)] = [
            (Self.lagerPer100JSON(), 45), (Self.lagerBottleJSON, 112), (Self.pilsnerBottleJSON, 139),
            (Self.abbeyBeerJSON, 58), (Self.whiskyJSON, 224),
        ]
        for drink in drinks {
            let product = try Self.product(drink.json)
            let saved = Double(try Self.food(product).macros.calories)
            // 44/45, 113/112, 135/139, 59/58, 224/224: the widest is 4 kcal in 139, 2.9 %.
            #expect(abs(saved - drink.statedKcal) <= 0.05 * drink.statedKcal, "\(product.productName ?? "?")")
        }
    }

    @Test func aStrengthOutsideWhatADrinkCanBeIsNotStated() throws {
        // Zero is an alcohol-free drink; above 96 % vol nothing exists; a negative, a boolean or
        // text is not a strength.
        for bad in ["0", "0.0", "\"0\"", "-5", "96.5", "120", "5500", "true", "\"strong\"", "\"5,5\"", "null"] {
            let product = try Self.product(Self.lagerPer100JSON(alcohol: bad))
            #expect(product.alcoholStrengthPercent == nil, "\(bad)")
            #expect(product.alcoholGrams == 0, "\(bad)")
            #expect(try Self.food(product).macros == Macros(protein: 0, carbs: 4, fat: 0), "\(bad)")
        }
        // The edges that are a strength: a 0.5 % "alcohol-free" beer and rectified spirit.
        #expect(try Self.product(Self.lagerPer100JSON(alcohol: "0.5")).alcoholStrengthPercent == 0.5)
        #expect(try Self.product(Self.lagerPer100JSON(alcohol: "96")).alcoholStrengthPercent == 96)
        #expect(try Self.product(Self.lagerPer100JSON(alcohol: "\" 4.6 \"")).alcoholStrengthPercent == 4.6)
        // 100 ml × 0.5 ÷ 100 × 0.789 = 0.39 g, which is no whole gram.
        #expect(try Self.product(Self.lagerPer100JSON(alcohol: "0.5")).alcoholGrams == 0)
    }

    // MARK: - (2) The ceiling

    @Test func aMistypedStrengthCannotInventCalories() throws {
        // 5.5 entered as 55: 100 × 55 ÷ 100 × 0.789 = 43.4 → 43 g, which would be 301 kcal of
        // alcohol in a drink that states 45 in all. The record's own energy holds it:
        // (45 + 8.75 − 16) ÷ 7 = 5.39 → 5 g.
        let slipped = try Self.product(Self.lagerPer100JSON(alcohol: "55"))
        #expect(slipped.alcoholStrengthPercent == 55)
        #expect(slipped.alcoholGrams == 5)
        let food = try Self.food(slipped)
        #expect(food.macros == Macros(protein: 0, carbs: 4, fat: 0, alcohol: 5))
        // 16 + 35 = 51 kcal, 6 over the stated 45 and inside the tolerance of 8.75, so the gate
        // has nothing to say about it.
        #expect(food.macros.calories == 51)
        let slippedFacts = try #require(slipped.nutritionFacts)
        #expect(slippedFacts.alcohol == 5)
        #expect(NutritionPlausibility.checkEnergyMatchesMacros(slippedFacts).isEmpty)

        // A record that states no energy has no ceiling to give: the strength is used as it is.
        let noEnergy = try Self.product(Self.lagerPer100JSON(alcohol: "55", statesEnergy: false))
        #expect(noEnergy.calories == nil)
        #expect(noEnergy.alcoholGrams == 43)
        #expect(try Self.product(Self.lagerPer100JSON(statesEnergy: false)).alcoholGrams == 4)
    }

    @Test func theCeilingIsTheStatedCaloriesPlusTheChecksTolerance() {
        typealias Product = OpenFoodFactsProduct
        // The 250 ml lager: (112 + 11.25 − 36) ÷ 7 = 12.46 → 12.
        #expect(Product.alcoholWithinStatedCalories(estimate: 11, statedCalories: 112, protein: 0, carbs: 9, fat: 0) == 11)
        #expect(Product.alcoholWithinStatedCalories(estimate: 12, statedCalories: 112, protein: 0, carbs: 9, fat: 0) == 12)
        #expect(Product.alcoholWithinStatedCalories(estimate: 40, statedCalories: 112, protein: 0, carbs: 9, fat: 0) == 12)
        // Calories already under the macros: 25 g protein is 100 kcal against 92 stated, tolerance
        // max(9.2, 11.25) = 11.25. (92 + 11.25 − 100) ÷ 7 = 0.46 → 0: adding even one gram would
        // lift the grams' energy to 107, past 92 + 11.25, and make a passing record warn.
        #expect(Product.alcoholWithinStatedCalories(estimate: 10, statedCalories: 92, protein: 25, carbs: 0, fat: 0) == 0)
        // Further under still (60 stated): nothing left at all, and never a negative figure.
        #expect(Product.alcoholWithinStatedCalories(estimate: 10, statedCalories: 60, protein: 25, carbs: 0, fat: 0) == 0)
        // No stated energy, or one that is not a number: the estimate as it is.
        #expect(Product.alcoholWithinStatedCalories(estimate: 10, statedCalories: nil, protein: 25, carbs: 0, fat: 0) == 10)
        #expect(Product.alcoholWithinStatedCalories(estimate: 10, statedCalories: Double.nan, protein: 25, carbs: 0, fat: 0) == 10)
        #expect(Product.alcoholWithinStatedCalories(estimate: -3, statedCalories: nil, protein: 0, carbs: 0, fat: 0) == 0)
        // Record-sized numbers cannot trap the arithmetic.
        #expect(Product.alcoholWithinStatedCalories(
            estimate: Int(Int32.max), statedCalories: 1e300, protein: Int(Int32.max), carbs: 0, fat: 0) == Int(Int32.max))
    }

    @Test func aServingOfUnknownSizeGetsNoAlcoholFromTheStrength() throws {
        // Per-serving values with no `serving_quantity`: there is no volume to multiply by.
        let json = Self.lagerBottleJSON.replacingOccurrences(of: #""serving_quantity":250,"#, with: "")
        let product = try Self.product(json)
        #expect(product.basis == .perServing(label: "25 cl", quantity: nil, unit: "ml"))
        #expect(product.alcoholStrengthPercent == 5.5)
        #expect(product.servingMilliliters == nil)
        #expect(product.alcoholGrams == 0)
        // The question is still there to ask: 112 − 36 = 76 kcal, past 11.25, 76 ÷ 7 = 10.86 → 11.
        let facts = try #require(product.nutritionFacts)
        #expect(facts.alcohol == 0)
        #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(
            facts, servingMilliliters: product.servingMilliliters) == 11)
    }

    // MARK: - (2) What the review screen reads

    @Test func theGatesFactsCarryTheAlcoholAndOtherwiseMatchTheScanModel() throws {
        for json in [Self.lagerPer100JSON(), Self.lagerBottleJSON, Self.pilsnerBottleJSON, Self.abbeyBeerJSON,
                     Self.whiskyJSON, OpenFoodFactsLookupTests.clifJSON, OpenFoodFactsLookupTests.nutellaJSON] {
            let product = try Self.product(json)
            let facts = try #require(product.nutritionFacts)
            #expect(facts.alcohol == Double(product.alcoholGrams))
            // Everything but the alcohol is what the naming screen's scan model already says.
            var factsWithoutAlcohol = facts
            factsWithoutAlcohol.alcohol = 0
            var scanFacts = try #require(product.labelResult()).nutritionFacts
            scanFacts.alcohol = 0
            #expect(factsWithoutAlcohol == scanFacts, "\(product.productName ?? "?")")
        }
        // No usable nutrition: no facts, like `labelResult()`.
        let empty = try Self.product(#"{"status":"success","product":{"product_name":"Mystery","nutriments":{"alcohol_100g":5}}}"#)
        #expect(empty.nutritionFacts == nil)
        #expect(empty.alcoholStrengthPercent == nil, "nothing is read without a basis")
        #expect(empty.alcoholGrams == 0)
    }

    @Test func aDrinkWithAStatedStrengthPassesTheGateAndIsNotAskedAbout() throws {
        for json in [Self.lagerPer100JSON(), Self.lagerBottleJSON, Self.pilsnerBottleJSON, Self.abbeyBeerJSON,
                     Self.whiskyJSON] {
            let product = try Self.product(json)
            let facts = try #require(product.nutritionFacts)
            // 44 against 45, 113 against 112, 135 against 139, 59 against 58, 224 against 224.
            #expect(NutritionPlausibility.report(for: facts).contradictions.isEmpty, "\(product.productName ?? "?")")
            #expect(NutritionPlausibility.alcoholGramsExplainingEnergy(
                facts, servingMilliliters: product.servingMilliliters) == nil)
            // The same record without its alcohol is the warning the screen used to show.
            var before = facts
            before.alcohol = 0
            #expect(NutritionPlausibility.checkEnergyMatchesMacros(before).count == 1, "\(product.productName ?? "?")")
        }
    }

    @Test func aConfirmedFigureReplacesTheRecordsOwnOnTheSavedFood() throws {
        let when = Date(timeIntervalSince1970: 1_779_588_000)
        // A record with no strength whose calories the person confirmed are a drink's.
        let unstated = try Self.product(Self.lagerPer100JSON(alcohol: nil))
        let unstatedFacts = try #require(unstated.nutritionFacts)
        let proposed = try #require(NutritionPlausibility.alcoholGramsExplainingEnergy(
            unstatedFacts, servingMilliliters: unstated.servingMilliliters))
        #expect(proposed == 4)                               // (45 − 16) ÷ 7 = 4.14 → 4, past 8.75
        let confirmed = try #require(unstated.foodItem(named: "Lager", verifiedAt: when, confirmedAlcoholGrams: proposed))
        #expect(confirmed.macros == Macros(protein: 0, carbs: 4, fat: 0, alcohol: 4))
        #expect(confirmed.source == .openFoodFacts)

        // Given for a record that states a strength, it replaces that figure; nil keeps it.
        let bottle = try Self.product(Self.lagerBottleJSON)
        #expect(bottle.foodItem(named: "Lager", verifiedAt: when, confirmedAlcoholGrams: 14)?.macros.alcohol == 14)
        #expect(bottle.foodItem(named: "Lager", verifiedAt: when, confirmedAlcoholGrams: nil)?.macros.alcohol == 11)
        #expect(bottle.foodItem(named: "Lager", verifiedAt: when, confirmedAlcoholGrams: -2)?.macros.alcohol == 0)
    }
}
