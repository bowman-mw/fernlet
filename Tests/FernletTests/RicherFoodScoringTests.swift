//
//  RicherFoodScoringTests.swift
//  FernletTests
//
//  Richer scoring, part 3 (owner's picks 2026-12-01): the rebalanced food score. Eating enough earns
//  up to 0.75 (the meals logged, or the day's energy against 70% of the energy target, whichever is
//  higher) and protein, variety and plants earn the other 0.25. Nothing was checked against real
//  days before this shipped (the owner picked "ship straight away"), so every row of the plan's Food
//  table and of its "Whole days under the picks" table is a case here. What the app passes these
//  formulas is pinned in `RicherScoringInputsTests`.
//

import Foundation
import Testing
import FernletDomainModel
import FernletScoring

struct RicherFoodScoringTests {

    // MARK: - The plan's Food table

    /// One row of the Food table in the richer-scoring plan. The reading holds ratios to the
    /// targets: a part is the ratio ÷ 0.8 (protein, fibre) or the groups ÷ 4, capped at 1.
    struct FoodDay {
        var label: String
        var meals: Int
        var reading: FoodScoringReading
        /// The earlier formula, the picked one (option B) exactly, and as the table prints it.
        var earlier: Double
        var richer: Double
        var richerPrinted: Double
    }

    /// Protein ring full, four food groups, fibre at its mark and produce in the day.
    static let strong = FoodScoringReading(proteinToTarget: 1.0, foodGroupCount: 4, fibreToTarget: 0.8, hasVegetableOrFruit: true)
    /// Protein part 0.3 (0.24 of the target), one food group, no fibre and no produce.
    static let thin = FoodScoringReading(proteinToTarget: 0.24, foodGroupCount: 1, fibreToTarget: 0, hasVegetableOrFruit: false)

    static let table: [FoodDay] = [
        FoodDay(label: "3 meals, typed by name only", meals: 3, reading: FoodScoringReading(),
                earlier: 0.90, richer: 0.90, richerPrinted: 0.90),
        FoodDay(label: "3 catalog meals: protein ring full, 4 food groups, plenty of plants", meals: 3, reading: strong,
                earlier: 0.90, richer: 1.00, richerPrinted: 1.00),
        FoodDay(label: "3 catalog meals: low protein, 1 food group, no plants", meals: 3, reading: thin,
                earlier: 0.90, richer: 0.80, richerPrinted: 0.80),
        // Protein full, three groups (0.75), plants full: 0.60 + 0.10 + 0.06 + 0.07.
        FoodDay(label: "2 meals, both strong", meals: 2,
                reading: FoodScoringReading(proteinToTarget: 0.8, foodGroupCount: 3, fibreToTarget: 0.8, hasVegetableOrFruit: true),
                earlier: 0.75, richer: 0.83, richerPrinted: 0.83),
        FoodDay(label: "2 meals, typed by name only", meals: 2, reading: FoodScoringReading(),
                earlier: 0.75, richer: 0.75, richerPrinted: 0.75),
        // Protein part 0.6, two groups (0.5), produce but no fibre (0.5): 0.25 + 0.06 + 0.04 + 0.035.
        FoodDay(label: "1 meal, strong", meals: 1,
                reading: FoodScoringReading(proteinToTarget: 0.48, foodGroupCount: 2, fibreToTarget: 0, hasVegetableOrFruit: true),
                earlier: 0.40, richer: 0.385, richerPrinted: 0.39),
        FoodDay(label: "1 meal, typed by name only", meals: 1, reading: FoodScoringReading(),
                earlier: 0.40, richer: 0.40, richerPrinted: 0.40),
        FoodDay(label: "Nothing logged", meals: 0, reading: FoodScoringReading(),
                earlier: 0, richer: 0, richerPrinted: 0)
    ]

    /// A figure the table prints to two decimals: within half a hundredth of the exact value.
    private static func prints(_ value: Double, as printed: Double) -> Bool {
        abs(value - printed) <= 0.005 + 1e-9
    }

    @Test func everyRowOfThePlansFoodTable() {
        #expect(Self.table.count == 8)
        for day in Self.table {
            let earlier = FernletScoring.earlierMealLadderScore(mealCount: day.meals)
            let richer = FernletScoring.richerFoodScore(mealCount: day.meals, reading: day.reading)
            #expect(earlier == day.earlier, "\(day.label): the earlier formula gives \(earlier)")
            #expect(abs(richer - day.richer) < 1e-9, "\(day.label): the richer score is \(richer)")
            #expect(Self.prints(richer, as: day.richerPrinted), "\(day.label)")
        }
    }

    /// The same rows through `computeBreakdown`: the reading makes the meal part the richer score and
    /// adds the earlier formula as the unweighted entry; without it nothing at all changes.
    @Test func theBreakdownCarriesBothReadings() {
        for day in Self.table { Self.checkBreakdown(day) }
    }

    private static func checkBreakdown(_ day: FoodDay) {
        let weights = GoalWeights.forGoal(.weightManagement)
        func breakdown(_ reading: FoodScoringReading?) -> ScoreBreakdown {
            FernletScoring.computeBreakdown(
                journalTag: .good, mealCount: day.meals, workoutCount: 1, sleepQuality: .good,
                bottleCount: 6, hydrationTarget: 8, hygiene: [.teethAM, .shower], weights: weights,
                foodReading: reading)
        }
        let original = FernletScoring.computeBreakdown(
            journalTag: .good, mealCount: day.meals, workoutCount: 1, sleepQuality: .good,
            bottleCount: 6, hydrationTarget: 8, hygiene: [.teethAM, .shower], weights: weights)
        let unchanged = breakdown(nil)
        #expect(unchanged == original, "\(day.label)")
        #expect(unchanged.components[FernletScoring.legacyMealComponentKey] == nil, "\(day.label)")
        #expect(unchanged.components["meal"] == day.earlier, "\(day.label)")

        let richer = breakdown(day.reading)
        #expect(abs((richer.components["meal"] ?? -1) - day.richer) < 1e-9, "\(day.label)")
        #expect(richer.components[FernletScoring.legacyMealComponentKey] == day.earlier, "\(day.label)")
        #expect(richer.components[FernletScoring.legacyWorkoutComponentKey] == nil, "\(day.label)")
        // The unweighted entry never enters the overall: only the meal part's change does.
        let change = (day.richer - day.earlier) * richer.appliedWeights.mealWeight
        #expect(abs(richer.overall - (original.overall + change)) < 1e-9, "\(day.label)")
        var others = richer.components
        others[FernletScoring.legacyMealComponentKey] = nil
        others["meal"] = original.components["meal"]
        #expect(others == original.components, "\(day.label)")
    }

    // MARK: - Unknown counts as before

    /// A day with nothing known (typed by name) is the earlier ladder to the last bit, with the
    /// micronutrient nudge still on top, so the overall score is the earlier one exactly.
    @Test func aDayWithNothingKnownScoresExactlyAsBefore() {
        for meals in 0...6 {
            #expect(FernletScoring.richerFoodScore(mealCount: meals, reading: FoodScoringReading())
                    == FernletScoring.earlierMealLadderScore(mealCount: meals), "\(meals) meals")
        }
        #expect(FernletScoring.earlierMealLadderScore(mealCount: 1) == 0.40)
        #expect(FernletScoring.earlierMealLadderScore(mealCount: 2) == 0.75)
        #expect(FernletScoring.earlierMealLadderScore(mealCount: 3) == 0.90)
        #expect(FernletScoring.earlierMealLadderScore(mealCount: 9) == 0.90)
        let covered = (0..<4).map {
            NutrientGap(nutrientKey: "n\($0)", nutrientName: "N\($0)", unit: "mg", windowDays: 7,
                        coverageRatio: 0.9, dataCoverageRatio: 0.9, status: .covered)
        }
        for goal in GoalType.allCases {
            for meals in 0...4 {
                let weights = GoalWeights.forGoal(goal)
                let before = FernletScoring.computeBreakdown(
                    journalTag: .neutral, mealCount: meals, workoutCount: 0, sleepQuality: .ok, bottleCount: 4,
                    hydrationTarget: 8, hygiene: [.shower], weights: weights, nutrientGaps: covered,
                    micronutrientDataCoverageRatio: 1)
                let after = FernletScoring.computeBreakdown(
                    journalTag: .neutral, mealCount: meals, workoutCount: 0, sleepQuality: .ok, bottleCount: 4,
                    hydrationTarget: 8, hygiene: [.shower], weights: weights, nutrientGaps: covered,
                    micronutrientDataCoverageRatio: 1, foodReading: FoodScoringReading())
                #expect(after.overall == before.overall, "\(goal) \(meals)")
                #expect(after.components["meal"] == before.components["meal"], "\(goal) \(meals)")
                #expect(after.components[FernletScoring.legacyMealComponentKey] == before.components["meal"])
            }
        }
    }

    /// An unknown part counts as 0.6, whichever part it is and whatever else is known.
    @Test func anUnknownPartCountsAsSixTenths() {
        #expect(FernletScoring.unknownFoodPartCredit == 0.6)
        // Only protein known, at its mark: 0.75 + 0.10 + 0.6 × (0.08 + 0.07).
        let proteinOnly = FoodScoringReading(proteinToTarget: 0.8)
        #expect(abs(FernletScoring.richerFoodScore(mealCount: 3, reading: proteinOnly) - 0.94) < 1e-9)
        // Only the food groups known, one group and no produce: 0.75 + 0.06 + 0.02 + 0.
        let groupsOnly = FoodScoringReading(foodGroupCount: 1, hasVegetableOrFruit: false)
        #expect(abs(FernletScoring.richerFoodScore(mealCount: 3, reading: groupsOnly) - 0.83) < 1e-9)
        // Only fibre known, at half its mark: 0.75 + 0.06 + 0.048 + 0.07 × 0.5.
        let fibreOnly = FoodScoringReading(fibreToTarget: 0.4)
        #expect(abs(FernletScoring.richerFoodScore(mealCount: 3, reading: fibreOnly) - 0.893) < 1e-9)
        #expect(FernletScoring.proteinFoodPart(FoodScoringReading()) == nil)
        #expect(FernletScoring.varietyFoodPart(FoodScoringReading()) == nil)
        #expect(FernletScoring.plantsFoodPart(FoodScoringReading()) == nil)
    }

    // MARK: - The parts

    @Test func proteinIsFullAtFourFifthsOfTheRing() {
        func part(_ ratio: Double) -> Double? { FernletScoring.proteinFoodPart(FoodScoringReading(proteinToTarget: ratio)) }
        #expect(part(0) == 0)
        #expect(abs((part(0.4) ?? -1) - 0.5) < 1e-12)
        #expect(part(0.8) == 1)
        #expect(part(1.0) == 1)
        #expect(part(3.0) == 1, "going over changes nothing")
        #expect(part(-1) == 0)
        #expect(part(.nan) == 0)
        #expect(FernletScoring.fullRingShare == 0.80)
        #expect(FernletScoring.proteinFoodWeight == 0.10)
    }

    @Test func varietyIsFullAtFourFoodGroups() {
        func part(_ groups: Int) -> Double? { FernletScoring.varietyFoodPart(FoodScoringReading(foodGroupCount: groups)) }
        #expect(part(0) == 0)
        #expect(part(1) == 0.25)
        #expect(part(2) == 0.5)
        #expect(part(3) == 0.75)
        #expect(part(4) == 1)
        #expect(part(6) == 1)
        #expect(FernletScoring.varietyFoodWeight == 0.08)
        #expect(PlainFoodGroup.allCases.count == 6)
    }

    @Test func plantsAverageFibreAndProduce() {
        func part(_ fibre: Double?, _ produce: Bool?) -> Double? {
            FernletScoring.plantsFoodPart(FoodScoringReading(fibreToTarget: fibre, hasVegetableOrFruit: produce))
        }
        #expect(part(0.8, true) == 1)
        #expect(part(0.8, false) == 0.5)
        #expect(part(0, true) == 0.5)
        #expect(part(0, false) == 0)
        #expect(abs((part(0.4, true) ?? -1) - 0.75) < 1e-12)
        // Fibre unknown: the produce reading alone. Produce unknown: the fibre reading alone.
        #expect(part(nil, true) == 1)
        #expect(part(nil, false) == 0)
        #expect(part(0.8, nil) == 1)
        #expect(abs((part(0.2, nil) ?? -1) - 0.25) < 1e-12)
        #expect(part(nil, nil) == nil)
        #expect(FernletScoring.plantsFoodWeight == 0.07)
    }

    // MARK: - Enough

    @Test func enoughIsTheHigherOfTheMealsAndTheEnergyReading() {
        func enough(_ meals: Int, _ energy: Double?) -> Double {
            FernletScoring.enoughFoodScore(mealCount: meals, energyToTarget: energy)
        }
        // The meals reading alone while the energy reading is off.
        #expect(enough(0, nil) == 0)
        #expect(enough(1, nil) == 0.25)
        #expect(enough(2, nil) == 0.60)
        #expect(enough(3, nil) == 0.75)
        #expect(enough(7, nil) == 0.75)
        // One meal that reaches 70% of the energy target is a full "enough".
        #expect(abs(enough(1, 0.70) - 0.75) < 1e-12)
        #expect(abs(enough(1, 0.35) - 0.375) < 1e-12)
        // Eating less never scores below the meals reading.
        #expect(enough(1, 0.10) == 0.25)
        #expect(enough(2, 0.50) == 0.60)
        #expect(enough(3, 0.05) == 0.75)
        // Going over changes nothing.
        #expect(enough(1, 1.0) == 0.75)
        #expect(enough(1, 4.0) == 0.75)
        #expect(enough(3, 4.0) == 0.75)
        // No meal is no food, whatever the energy says; a figure that is not a number reads as none.
        #expect(enough(0, 1.0) == 0)
        #expect(enough(1, .nan) == 0.25)
        #expect(enough(1, -2) == 0.25)
        #expect(FernletScoring.enoughEnergyShare == 0.70)
        #expect(FernletScoring.enoughFoodWeight == 0.75)
    }

    /// One large meal that reaches the mark, typed in detail: 0.75 + the quality parts.
    @Test func oneLargeMealCanBeEnough() {
        let reading = FoodScoringReading(energyToTarget: 0.72, proteinToTarget: 0.8, foodGroupCount: 4,
                                         fibreToTarget: 0.8, hasVegetableOrFruit: true)
        #expect(abs(FernletScoring.richerFoodScore(mealCount: 1, reading: reading) - 1.0) < 1e-9)
        var withoutEnergy = reading
        withoutEnergy.energyToTarget = nil
        #expect(abs(FernletScoring.richerFoodScore(mealCount: 1, reading: withoutEnergy) - 0.50) < 1e-9)
    }

    // MARK: - More never lowers

    /// More protein, more food groups, more fibre, more energy or one more meal never lowers the food
    /// score, whatever else is known or unknown.
    @Test func moreNeverLowers() {
        let ratios: [Double?] = [nil, 0, 0.2, 0.5, 0.8, 1.2, 3]
        let groups: [Int?] = [nil, 0, 1, 2, 4, 6]
        let produce: [Bool?] = [nil, false, true]
        var checked = 0
        func score(_ meals: Int, _ energy: Double?, _ protein: Double?, _ count: Int?, _ fibre: Double?, _ hasProduce: Bool?) -> Double {
            FernletScoring.richerFoodScore(mealCount: meals, reading: FoodScoringReading(
                energyToTarget: energy, proteinToTarget: protein, foodGroupCount: count,
                fibreToTarget: fibre, hasVegetableOrFruit: hasProduce))
        }
        for meals in 1...4 {
            for energy in ratios {
                for protein in ratios {
                    for count in groups {
                        for fibre in ratios {
                            for hasProduce in produce {
                                let base = score(meals, energy, protein, count, fibre, hasProduce)
                                #expect(base >= 0 && base <= 1)
                                if let energy { #expect(score(meals, energy + 0.1, protein, count, fibre, hasProduce) >= base) }
                                if let protein { #expect(score(meals, energy, protein + 0.1, count, fibre, hasProduce) >= base) }
                                if let count { #expect(score(meals, energy, protein, count + 1, fibre, hasProduce) >= base) }
                                if let fibre { #expect(score(meals, energy, protein, count, fibre + 0.1, hasProduce) >= base) }
                                if hasProduce == false { #expect(score(meals, energy, protein, count, fibre, true) >= base) }
                                #expect(score(meals + 1, energy, protein, count, fibre, hasProduce) >= base - 1e-12)
                                checked += 1
                            }
                        }
                    }
                }
            }
        }
        #expect(checked == 4 * 7 * 7 * 6 * 7 * 3)
    }

    // MARK: - The micronutrient nudge

    /// The nudge is unchanged and still applies on top of the richer score, inside 0...1.
    @Test func theMicronutrientNudgeStillAppliesOnTop() {
        func gaps(_ status: NutrientGapStatus, _ count: Int) -> [NutrientGap] {
            (0..<count).map {
                NutrientGap(nutrientKey: "n\($0)", nutrientName: "N\($0)", unit: "mg", windowDays: 7,
                            coverageRatio: status == .covered ? 0.9 : 0.2, dataCoverageRatio: 0.9, status: status)
            }
        }
        func meal(_ reading: FoodScoringReading, _ nudge: [NutrientGap]) -> Double {
            FernletScoring.computeBreakdown(
                journalTag: nil, mealCount: 3, workoutCount: 0, sleepQuality: nil, bottleCount: 0, hydrationTarget: 8,
                hygiene: [], weights: GoalWeights.forGoal(.wellness), nutrientGaps: nudge,
                micronutrientDataCoverageRatio: 1, foodReading: reading).components["meal"] ?? -1
        }
        #expect(abs(meal(Self.thin, []) - 0.80) < 1e-9)
        #expect(abs(meal(Self.thin, gaps(.covered, 4)) - 0.83) < 1e-9)
        #expect(abs(meal(Self.thin, gaps(.gap, 5)) - 0.75) < 1e-9)
        #expect(meal(Self.strong, gaps(.covered, 4)) == 1.0, "capped at 1")
        #expect(abs(meal(Self.strong, gaps(.gap, 2)) - 0.97) < 1e-9)
    }

    // MARK: - Whole days under the picks

    /// One row of the plan's "Whole days under the picks" table: journal written, 6 of 8 water, 3 of
    /// 5 care. "Today" is every part on its earlier formula; "picked" is food B, exercise B, sleep A.
    struct WholeDay {
        var label: String
        var goal: GoalType
        var meals: Int
        var food: FoodScoringReading
        var workouts: Int
        var exercise: ExerciseScoringReading
        var quality: SleepQuality?
        var hours: Double?
        /// Deep and REM shares, nil for a night with no stages.
        var stageShares: (deep: Double, rem: Double)?
        var today: Double
        var todayPrinted: Int
        var picked: Double
        var pickedPrinted: Int
        var pickedBand: CompanionState

        var stages: SleepStagesData? {
            guard let stageShares, let hours else { return nil }
            let total = hours * 60
            return SleepStagesData(deepMinutes: total * stageShares.deep, coreMinutes: total * (1 - stageShares.deep - stageShares.rem),
                                   remMinutes: total * stageShares.rem, awakeMinutes: 20, totalAsleepMinutes: total)
        }
    }

    static let wholeDays: [WholeDay] = [
        WholeDay(label: "Strength goal: rest day after two hard sessions, 3 strong catalog meals, rated good",
                 goal: .strength, meals: 3, food: strong, workouts: 0,
                 exercise: ExerciseScoringReading(dayCall: .earnedRest, goalFamily: .training),
                 quality: .good, hours: nil, stageShares: nil,
                 today: 0.736, todayPrinted: 74, picked: 0.876, pickedPrinted: 88, pickedBand: .thriving),
        WholeDay(label: "Strength goal: light 30-minute session on a day that called for hard, 3 thin catalog meals, rated good",
                 goal: .strength, meals: 3, food: thin, workouts: 1,
                 exercise: ExerciseScoringReading(dayCall: .hard, goalFamily: .training,
                                                  sessions: [ExerciseSessionReading(level: .light, minutes: 30)]),
                 quality: .good, hours: nil, stageShares: nil,
                 today: 0.862, todayPrinted: 86, picked: 0.806, pickedPrinted: 81, pickedBand: .thriving),
        WholeDay(label: "Wellness: 8-minute logged session, 3 meals by name, watch tracked 8 h with no rating",
                 goal: .wellness, meals: 3, food: FoodScoringReading(), workouts: 1,
                 exercise: ExerciseScoringReading(dayCall: .moderate, goalFamily: .general,
                                                  sessions: [ExerciseSessionReading(level: .moderate, minutes: 8)]),
                 quality: nil, hours: 8, stageShares: (0.16, 0.22),
                 today: 0.8496, todayPrinted: 85, picked: 0.844, pickedPrinted: 84, pickedBand: .thriving),
        WholeDay(label: "Wellness: 1 meal by name, no session, rated poor, nothing tracked",
                 goal: .wellness, meals: 1, food: FoodScoringReading(), workouts: 0,
                 exercise: ExerciseScoringReading(dayCall: .moderate, goalFamily: .general),
                 quality: .poor, hours: nil, stageShares: nil,
                 today: 0.564, todayPrinted: 56, picked: 0.564, pickedPrinted: 56, pickedBand: .okay),
        WholeDay(label: "Wellness: everything strong (session fits, 3 strong meals, rated good 7.5 h)",
                 goal: .wellness, meals: 3, food: strong, workouts: 1,
                 exercise: ExerciseScoringReading(dayCall: .moderate, goalFamily: .general,
                                                  sessions: [ExerciseSessionReading(level: .moderate, minutes: 40)]),
                 quality: .good, hours: 7.5, stageShares: (0.15, 0.21),
                 today: 0.8804, todayPrinted: 88, picked: 0.9204, pickedPrinted: 92, pickedBand: .thriving)
    ]

    @Test func everyRowOfTheWholeDaysTable() {
        #expect(Self.wholeDays.count == 5)
        for day in Self.wholeDays { Self.checkWholeDay(day) }
    }

    private static func checkWholeDay(_ day: WholeDay) {
        let weights = GoalWeights.forGoal(day.goal)
        let today = FernletScoring.computeBreakdown(
            journalTag: .good, mealCount: day.meals, workoutCount: day.workouts, sleepQuality: day.quality,
            bottleCount: 6, hydrationTarget: 8, hygiene: [], hygieneTaskCount: 5, completedPersonalCareTaskCount: 3,
            weights: weights, sleepHours: day.hours, sleepStages: day.stages)
        let picked = FernletScoring.computeBreakdown(
            journalTag: .good, mealCount: day.meals, workoutCount: day.workouts, sleepQuality: day.quality,
            bottleCount: 6, hydrationTarget: 8, hygiene: [], hygieneTaskCount: 5, completedPersonalCareTaskCount: 3,
            weights: weights, sleepHours: day.hours, sleepStages: day.stages,
            sleepReading: SleepScoringReading(), foodReading: day.food, exerciseReading: day.exercise)
        #expect(abs(today.overall - day.today) < 1e-9, "\(day.label): today \(today.overall)")
        #expect(Int((today.overall * 100).rounded()) == day.todayPrinted, "\(day.label)")
        #expect(abs(picked.overall - day.picked) < 1e-9, "\(day.label): picked \(picked.overall)")
        #expect(Int((picked.overall * 100).rounded()) == day.pickedPrinted, "\(day.label)")
        #expect(FernletScoring.state(for: picked.overall) == day.pickedBand, "\(day.label)")
        // The three unweighted readings ride along and add up to the earlier day.
        #expect(picked.components[FernletScoring.legacyMealComponentKey] == today.components["meal"], "\(day.label)")
        #expect(picked.components[FernletScoring.legacyWorkoutComponentKey] == today.components["workout"], "\(day.label)")
        #expect(picked.components[FernletScoring.legacySleepComponentKey] == today.components["sleep"], "\(day.label)")
    }

    // MARK: - Frozen tokens

    @Test func theKeysAndTokensAreFrozen() {
        #expect(FernletScoring.legacyMealComponentKey == "legacyMeal")
        #expect(FernletScoring.formulaVersion == 3)
        #expect(PlainFoodGroup.allCases.map(\.rawValue) == ["vegetables", "fruit", "grains", "proteinFoods", "dairy", "beansAndNuts"])
        #expect(PlainFoodGroup.allCases.filter(\.isProduce) == [.vegetables, .fruit])
    }
}
