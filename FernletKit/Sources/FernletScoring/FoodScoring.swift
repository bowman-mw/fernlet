// FoodScoring.swift
// FernletScoring
//
// The richer food score (owner's picks 2026-12-01, "rebalanced", "enough also counts the energy
// target" and "variety by food groups"): eating enough earns up to 0.75, and protein, variety and
// plants earn the other 0.25. The earlier formula (meals logged: 0.40 / 0.75 / 0.90) stays in
// `Scoring.swift` as the reading the period bridge compares across cycle phases.
//
// Only counts and ratios arrive here. The grams, the targets, the body profile behind them and the
// food catalog stay with the caller: this module sits below the S3 wall and is imported on both
// sides of it. Nothing in this file is ever drawn.

import Foundation

/// What the richer food score reads beyond the number of meals.
///
/// Passing one to `computeBreakdown` turns the richer food score on for that call. Leaving it out
/// (the default, nil) is "no change": the food part is the earlier formula, byte for byte, and the
/// breakdown carries no extra entry.
///
/// Every field is optional, and nil means "not known". A part is unknown when fewer than half the
/// day's meals carry the data it needs (the caller decides that), and an unknown part counts as
/// ``FernletScoring/unknownFoodPartCredit``, so a day typed by name scores exactly what it did under
/// the earlier formula.
public struct FoodScoringReading: Equatable, Sendable {
    /// The day's energy ÷ the energy target (maintenance, for the weight-management goal). Nil turns
    /// the energy reading off, and "enough" is then the meals logged alone: the caller passes nil
    /// until a body profile has been saved once or Apple Health supplied one.
    public var energyToTarget: Double?
    /// The day's protein ÷ the protein ring's target.
    public var proteinToTarget: Double?
    /// How many of the six plain food groups the day's foods cover.
    public var foodGroupCount: Int?
    /// The day's fibre ÷ the fibre target.
    public var fibreToTarget: Double?
    /// Whether a vegetable or a fruit was in the day.
    public var hasVegetableOrFruit: Bool?

    /// Creates a reading. With no arguments every part is unknown.
    public init(
        energyToTarget: Double? = nil, proteinToTarget: Double? = nil, foodGroupCount: Int? = nil,
        fibreToTarget: Double? = nil, hasVegetableOrFruit: Bool? = nil
    ) {
        self.energyToTarget = energyToTarget
        self.proteinToTarget = proteinToTarget
        self.foodGroupCount = foodGroupCount
        self.fibreToTarget = fibreToTarget
        self.hasVegetableOrFruit = hasVegetableOrFruit
    }
}

extension FernletScoring {
    /// The key of the breakdown's unweighted reading of the earlier food formula (meals logged plus
    /// the micronutrient nudge), present whenever the richer food score made the `"meal"` part. The
    /// app's period bridge reads it in place of `"meal"`, so the cycle-phase comparison never mixes
    /// two scales; it never enters the overall score.
    public static let legacyMealComponentKey = "legacyMeal"

    /// What an unknown part counts as. 0.25 × 0.6 = 0.15 is the gap between the two meal ladders
    /// (0.40 − 0.25, 0.75 − 0.60, 0.90 − 0.75), which is why a day typed by name scores as before.
    public static let unknownFoodPartCredit: Double = 0.6
    /// The most "enough" can earn.
    public static let enoughFoodWeight: Double = 0.75
    /// The share of the energy target that counts as enough.
    public static let enoughEnergyShare: Double = 0.70
    /// The share of the protein and fibre targets that is a full mark.
    public static let fullRingShare: Double = 0.80
    /// What protein can earn.
    public static let proteinFoodWeight: Double = 0.10
    /// What variety can earn.
    public static let varietyFoodWeight: Double = 0.08
    /// What plants and fibre can earn.
    public static let plantsFoodWeight: Double = 0.07
    /// The number of food groups that is a full variety mark.
    public static let fullVarietyGroupCount: Double = 4

    /// The earlier meal ladder: 1 meal 0.40, 2 meals 0.75, 3 or more 0.90, none 0.
    public static func earlierMealLadderScore(mealCount: Int) -> Double {
        min(mealCount >= 3 ? 0.9 : mealCount >= 2 ? 0.75 : Double(mealCount) * 0.4, 1)
    }

    /// A ratio as a 0 to 1 part: `ratio ÷ fullAt`, capped at 1. A ratio that is not a number, or is
    /// below zero, is 0. Going over the mark changes nothing.
    static func cappedFoodPart(_ ratio: Double, fullAt: Double) -> Double {
        guard ratio.isFinite, ratio > 0, fullAt > 0 else { return 0 }
        return min(ratio / fullAt, 1)
    }

    /// "Enough", 0 to 0.75: whichever is higher of the meals logged (1 meal 0.25, 2 meals 0.60, 3 or
    /// more 0.75) and 0.75 × (the day's energy ÷ 70% of the energy target, capped at 1). Eating less
    /// never scores below the meals reading, and going over changes nothing.
    public static func enoughFoodScore(mealCount: Int, energyToTarget: Double?) -> Double {
        guard mealCount > 0 else { return 0 }
        let meals = mealCount >= 3 ? 0.75 : mealCount >= 2 ? 0.60 : 0.25
        guard let energyToTarget else { return meals }
        return max(meals, enoughFoodWeight * cappedFoodPart(energyToTarget, fullAt: enoughEnergyShare))
    }

    /// The protein part, 0 to 1: the day's protein ÷ 80% of the protein ring's target, capped. Nil
    /// when protein is unknown.
    public static func proteinFoodPart(_ reading: FoodScoringReading) -> Double? {
        reading.proteinToTarget.map { cappedFoodPart($0, fullAt: fullRingShare) }
    }

    /// The variety part, 0 to 1: distinct food groups ÷ 4, capped. Nil when the groups are unknown.
    public static func varietyFoodPart(_ reading: FoodScoringReading) -> Double? {
        reading.foodGroupCount.map { cappedFoodPart(Double($0), fullAt: fullVarietyGroupCount) }
    }

    /// The plants and fibre part, 0 to 1: the average of "fibre ÷ 80% of the fibre target, capped"
    /// and "a vegetable or a fruit was in the day" (1 or 0). When one of the two is unknown, the
    /// other alone. Nil when both are.
    public static func plantsFoodPart(_ reading: FoodScoringReading) -> Double? {
        let fibre = reading.fibreToTarget.map { cappedFoodPart($0, fullAt: fullRingShare) }
        let produce = reading.hasVegetableOrFruit.map { $0 ? 1.0 : 0.0 }
        guard let fibre else { return produce }
        guard let produce else { return fibre }
        return (fibre + produce) / 2
    }

    /// The richer food score before the micronutrient nudge, 0 to 1 (owner's picks 2026-12-01).
    ///
    /// ``enoughFoodScore(mealCount:energyToTarget:)`` (up to 0.75) plus quality (up to 0.25):
    /// protein 0.10, variety 0.08, plants and fibre 0.07. An unknown part counts as 0.6. A day with
    /// no meal is 0.
    ///
    /// A day with every part unknown and no energy reading is the earlier ladder itself
    /// (``earlierMealLadderScore(mealCount:)``), not a sum that rounds to it, so a day typed by name
    /// keeps its score to the last bit.
    ///
    /// - Parameters:
    ///   - mealCount: Meals logged on the day.
    ///   - reading: The day's ratios and counts.
    public static func richerFoodScore(mealCount: Int, reading: FoodScoringReading) -> Double {
        guard mealCount > 0 else { return 0 }
        guard reading != FoodScoringReading() else { return earlierMealLadderScore(mealCount: mealCount) }
        let enough = enoughFoodScore(mealCount: mealCount, energyToTarget: reading.energyToTarget)
        let quality = proteinFoodWeight * (proteinFoodPart(reading) ?? unknownFoodPartCredit)
            + varietyFoodWeight * (varietyFoodPart(reading) ?? unknownFoodPartCredit)
            + plantsFoodWeight * (plantsFoodPart(reading) ?? unknownFoodPartCredit)
        return min(max(enough + quality, 0), 1)
    }
}
