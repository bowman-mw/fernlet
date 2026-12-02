// HealthWorkoutLevel.swift
// FernletDomainModel
//
// How hard an Apple Health workout was, as light / moderate / hard (owner's pick 2026-12-01,
// "option 3"). A workout another app saved to Apple Health arrives with no level of its own, so the
// import used to stamp every one "moderate". This file turns what Apple Health does say about the
// session into a level: the effort rating first, then, for cardio-type workouts, the energy it took.
// Pure arithmetic over plain numbers, so it is tested without a Health store. The numbers read here
// are never stored: the import row keeps only the level and which reading gave it.

import Foundation

/// Which Apple Health reading gave an imported workout its level.
///
/// The raw values are persisted tokens on the device-local import row (``Workout/healthLevelSource``):
/// never rename one. They are never drawn.
public nonisolated enum HealthWorkoutLevelSource: String, Codable, Sendable, CaseIterable {
    /// Whether the level came from an effort rating (the person's or the watch's), not from energy.
    public var isEffort: Bool { self == .effortRating || self == .estimatedEffort }

    /// The effort the person rated the workout themselves (1 to 10).
    case effortRating
    /// The effort Apple Watch estimated for the workout (1 to 10).
    case estimatedEffort
    /// The average METs written on the workout sample.
    case averageMETs
    /// Active energy over body weight and time, when the sample carries no METs figure.
    case energyPerWeight
}

/// What Apple Health says about how hard one imported workout was. Every field is optional: a
/// missing one is simply not read, and a workout nothing can be read for keeps no level.
public nonisolated struct HealthWorkoutLevelReading: Equatable, Sendable {
    /// The person's own effort rating, 1 to 10.
    public var effortRating: Double?
    /// Apple Watch's estimated effort, 1 to 10.
    public var estimatedEffort: Double?
    /// Average METs (kcal per kg per hour) from the sample's metadata.
    public var averageMETs: Double?
    /// Active energy for the whole workout, in kilocalories.
    public var activeEnergyKilocalories: Double?
    /// The workout's length in minutes.
    public var durationMinutes: Double?
    /// The person's weight in kilograms, typed in Fernlet or imported from Apple Health.
    public var bodyWeightKilograms: Double?
    /// Whether energy says anything about this kind of workout (``WorkoutActivityType/levelReadsFromEnergy``).
    public var energySpeaksForIt: Bool

    public init(
        effortRating: Double? = nil, estimatedEffort: Double? = nil, averageMETs: Double? = nil,
        activeEnergyKilocalories: Double? = nil, durationMinutes: Double? = nil,
        bodyWeightKilograms: Double? = nil, energySpeaksForIt: Bool
    ) {
        self.effortRating = effortRating
        self.estimatedEffort = estimatedEffort
        self.averageMETs = averageMETs
        self.activeEnergyKilocalories = activeEnergyKilocalories
        self.durationMinutes = durationMinutes
        self.bodyWeightKilograms = bodyWeightKilograms
        self.energySpeaksForIt = energySpeaksForIt
    }
}

/// The level Apple Health's readings gave one imported workout, and which reading spoke.
public nonisolated struct MeasuredHealthWorkoutLevel: Equatable, Sendable {
    public var level: WorkoutIntensity
    public var source: HealthWorkoutLevelSource

    public init(level: WorkoutIntensity, source: HealthWorkoutLevelSource) {
        self.level = level
        self.source = source
    }
}

/// The level an Apple Health reading gives a workout, and the bands behind it.
public nonisolated enum HealthWorkoutLevel {
    /// Effort ratings Apple Health holds: 1 (easy) to 10 (all out).
    public static let effortRange: ClosedRange<Double> = 1...10
    /// The lowest "moderate" and the lowest "hard" effort rating: 1–3 light, 4–6 moderate, 7–10 hard.
    public static let moderateEffort: Double = 4
    public static let hardEffort: Double = 7
    /// METs a workout can plausibly average. Anything outside is not read: the figure rides in
    /// metadata any app can write.
    public static let metsRange: ClosedRange<Double> = 1...25
    /// The public-health bands: under 3 light, 3 to under 6 moderate, 6 or more hard (vigorous).
    public static let moderateMETs: Double = 3
    public static let hardMETs: Double = 6
    /// The shortest workout the energy fallback is worked out for, in minutes: over a shorter one a
    /// rounding error in the energy becomes a large error in the rate.
    public static let minimumEnergyMinutes: Double = 5
    /// Body weights the energy fallback accepts, in kilograms.
    public static let bodyWeightRange: ClosedRange<Double> = 25...350

    /// The level a reading gives, and which part of it spoke. In order: the person's own effort
    /// rating, the watch's estimate, then (only for a workout energy speaks for) the METs on the
    /// sample, then active energy over weight and time. nil when none of them can be read.
    public static func level(from reading: HealthWorkoutLevelReading) -> MeasuredHealthWorkoutLevel? {
        if let level = reading.effortRating.flatMap(level(forEffort:)) {
            return MeasuredHealthWorkoutLevel(level: level, source: .effortRating)
        }
        if let level = reading.estimatedEffort.flatMap(level(forEffort:)) {
            return MeasuredHealthWorkoutLevel(level: level, source: .estimatedEffort)
        }
        guard reading.energySpeaksForIt else { return nil }
        if let level = reading.averageMETs.flatMap(level(forMETs:)) {
            return MeasuredHealthWorkoutLevel(level: level, source: .averageMETs)
        }
        let estimated = estimatedMETs(activeEnergyKilocalories: reading.activeEnergyKilocalories,
                                      durationMinutes: reading.durationMinutes,
                                      bodyWeightKilograms: reading.bodyWeightKilograms)
        return estimated.flatMap(level(forMETs:)).map { MeasuredHealthWorkoutLevel(level: $0, source: .energyPerWeight) }
    }

    /// An effort rating's level: 1–3 light, 4–6 moderate, 7–10 hard, read to the nearest whole
    /// number. nil outside 1 to 10 (Apple Health also holds 0, for a workout left unrated).
    public static func level(forEffort effort: Double) -> WorkoutIntensity? {
        guard effort.isFinite else { return nil }
        let rating = effort.rounded()
        guard effortRange.contains(rating) else { return nil }
        if rating >= hardEffort { return .hard }
        return rating >= moderateEffort ? .moderate : .light
    }

    /// An average METs figure's level: under 3 light, 3 to under 6 moderate, 6 or more hard. nil
    /// outside ``metsRange``.
    public static func level(forMETs mets: Double) -> WorkoutIntensity? {
        guard mets.isFinite, metsRange.contains(mets) else { return nil }
        if mets >= hardMETs { return .hard }
        return mets >= moderateMETs ? .moderate : .light
    }

    /// Average METs from active energy: kilocalories over kilograms and hours, plus the 1 MET of
    /// resting energy that "active" leaves out. nil when a figure is missing or out of range.
    public static func estimatedMETs(
        activeEnergyKilocalories: Double?, durationMinutes: Double?, bodyWeightKilograms: Double?
    ) -> Double? {
        guard let energy = activeEnergyKilocalories, energy.isFinite, energy > 0,
              let minutes = durationMinutes, minutes.isFinite, minutes >= minimumEnergyMinutes,
              let weight = bodyWeightKilograms, weight.isFinite, bodyWeightRange.contains(weight) else { return nil }
        let mets = energy / (weight * (minutes / 60)) + 1
        return mets.isFinite ? mets : nil
    }
}

public extension WorkoutActivityType {
    /// Whether the energy a workout took says how hard it was. It does for cardio-type activities.
    /// It does not for strength-type ones, which average 3 to 5 METs even when the training is hard,
    /// nor for "Other", which can be anything: those take a level only from an effort rating.
    var levelReadsFromEnergy: Bool {
        switch self {
        case .traditionalStrengthTraining, .functionalStrengthTraining, .coreTraining, .crossTraining, .other:
            false
        default:
            true
        }
    }
}
