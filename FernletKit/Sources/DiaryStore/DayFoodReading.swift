// DayFoodReading.swift
// DiaryStore
//
// What the richer food score reads for one day (owner's picks 2026-12-01): the day's energy,
// protein and fibre against their targets, and the food groups its foods cover. Built here and
// handed to `FernletScoring` as counts and ratios through
// ``DiaryStore/scoringInputs(for:journals:)``. The grams, the targets and the body profile behind
// them stop here. No number from this file is ever drawn.

import Foundation
import FernletFoundation
import FernletDomainModel
import FernletScoring
import LocalPersistence

extension DayScoringInputs {
    /// Whether a meal's macros are more than a guess from its name.
    ///
    /// A meal built from foods is; so is one whose numbers the person entered, reviewed or scanned.
    /// A meal typed by name and estimated from keywords is not, nor is a repeat of one, a recipe
    /// with no macros behind it, or a row whose stamp this build does not know. Such a meal counts
    /// as one that carries no data, so a day typed by name scores as it did before the richer
    /// score. Its micronutrients (which the keyword path fills from the catalog) are left out for
    /// the same reason.
    public static func carriesDetailedNutrition(_ meal: Meal) -> Bool {
        guard meal.componentSnapshots.isEmpty else { return true }
        switch meal.confidenceToken {
        case .reviewed, .corrected, .foodMatch, .recipe, .logged, .savedProduct, .scannedProduct,
             .scannedLabel, .suggestedFood:
            return true
        case .estimated, .roughEstimate, .repeated, .recipeNoMacros, nil:
            return false
        }
    }

    /// Whether at least half of `total` meals carry a part's data. Fewer than half: the part is unknown.
    static func atLeastHalf(_ count: Int, of total: Int) -> Bool {
        guard total > 0 else { return false }
        return count * 2 >= total
    }

    /// The food score's reading for a day's meals.
    ///
    /// - Protein and energy are known when at least half the meals carry detailed nutrition
    ///   (``carriesDetailedNutrition(_:)``); the figures are then the day's totals, as the Food rings
    ///   add them up. Energy also needs `energyTarget`.
    /// - Fibre is known when at least half the meals are detailed and carry a fibre figure.
    /// - The food groups are known when at least half the meals hold a food with a group stamp
    ///   (`MealComponentSnapshot.foodGroup`, stamped at logging time since 2026-12-01). A meal
    ///   logged before the stamp, or typed by name, holds none.
    ///
    /// - Parameters:
    ///   - meals: The day's meals.
    ///   - proteinTarget: The protein ring's target, in grams.
    ///   - fibreTarget: The fibre target, in grams.
    ///   - energyTarget: The energy target in kcal, nil while the energy reading is off.
    public static func foodReading(
        meals: [Meal], proteinTarget: Int, fibreTarget: Int, energyTarget: Int?
    ) -> FoodScoringReading {
        let scored = Array(meals.prefix(FernletLimits.maxMealsPerDay))
        guard !scored.isEmpty else { return FoodScoringReading() }
        let detailed = scored.filter(carriesDetailedNutrition)
        var reading = FoodScoringReading()
        if atLeastHalf(detailed.count, of: scored.count) {
            let totals = scored.reduce(into: MacroTotals()) { $0.add($1.macros) }
            if proteinTarget > 0 { reading.proteinToTarget = Double(totals.protein) / Double(proteinTarget) }
            if let energyTarget, energyTarget > 0 {
                reading.energyToTarget = Double(totals.calories) / Double(energyTarget)
            }
        }
        let withFibre = detailed.filter { $0.micronutrientSnapshot.fiber != nil }
        if atLeastHalf(withFibre.count, of: scored.count), fibreTarget > 0 {
            let fibre = withFibre.reduce(0.0) { $0 + ($1.micronutrientSnapshot.fiber ?? 0) }
            reading.fibreToTarget = fibre / Double(fibreTarget)
        }
        let groups: [Set<PlainFoodGroup>] = scored.map { meal in
            Set(meal.componentSnapshots.compactMap { $0.foodGroup })
        }
        if atLeastHalf(groups.filter { !$0.isEmpty }.count, of: scored.count) {
            let covered = groups.reduce(into: Set<PlainFoodGroup>()) { $0.formUnion($1) }
            reading.foodGroupCount = covered.count
            reading.hasVegetableOrFruit = covered.contains { $0.isProduce }
        }
        return reading
    }
}

extension DiaryStore {
    /// Whether the body profile behind the energy target is one somebody entered: saved once from
    /// the profile editor, different from the made-up defaults, or supplied by Apple Health on this
    /// device. Until then the food score's energy reading is off.
    public var bodyProfileIsKnown: Bool {
        settings.bodyProfileWasEntered || healthImportedBodyProfile != nil
    }

    /// The energy target the food score's "enough" part measures the day against, in kcal, or nil
    /// while the body profile was never entered (``bodyProfileIsKnown``).
    ///
    /// It is the calorie target the Food tab already works from, with one exception: under the
    /// Weight Management goal it is estimated maintenance, not the reduced target, so the score
    /// never rewards eating further under (owner's answer 2026-12-01). Never drawn.
    public var scoringEnergyTarget: Int? {
        guard bodyProfileIsKnown else { return nil }
        let effective = effectiveSettings
        return Self.energyTarget(for: effective, calorieTarget: NutritionTargetCalculator.targets(for: effective).calories)
    }

    /// Estimated maintenance under the Weight Management goal, else the Food tab's calorie target.
    private static func energyTarget(for settings: FernletSettings, calorieTarget: Int) -> Int {
        guard settings.selectedGoal == .weightManagement else { return calorieTarget }
        return NutritionTargetCalculator.maintenanceCalories(for: settings)
    }

    /// Records that the person saved their body profile from the profile editor, which turns the
    /// food score's energy reading on. Written once; a second call changes nothing.
    public func markBodyProfileSaved() {
        guard settings.bodyProfileSaved != true else { return }
        settings.bodyProfileSaved = true
    }

    /// The food score's reading for `targetDay`, against today's targets.
    ///
    /// The settings are copied once here: Home reads the live score on every draw.
    func foodScoringReading(for targetDay: FernletDay) -> FoodScoringReading {
        guard !targetDay.meals.isEmpty else { return FoodScoringReading() }
        let effective = effectiveSettings
        let targets = NutritionTargetCalculator.targets(for: effective)
        let energy = bodyProfileIsKnown ? Self.energyTarget(for: effective, calorieTarget: targets.calories) : nil
        return DayScoringInputs.foodReading(meals: targetDay.meals, proteinTarget: targets.protein,
                                            fibreTarget: targets.fiber, energyTarget: energy)
    }
}
