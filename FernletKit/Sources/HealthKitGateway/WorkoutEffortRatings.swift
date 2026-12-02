// WorkoutEffortRatings.swift
// HealthKitGateway
//
// The effort Apple Health holds for a workout (iOS 18 and later): the 1-to-10 rating the person gave
// it on Apple Watch or in Fitness, and the estimate Apple Watch works out for cardio workouts. Read
// for one purpose only (owner's pick 2026-12-01): to give a workout imported from Apple Health a
// level of light, moderate or hard (`HealthWorkoutLevel` in FernletDomainModel). The numbers are
// read on the device and never stored, shown, exported or synced.

import Foundation
import HealthKit

/// The effort ratings related to one workout sample. Either may be missing: Apple Watch estimates
/// only some cardio workouts, and nobody has to rate anything.
public nonisolated struct WorkoutEffortRatings: Equatable, Sendable {
    /// The person's own rating, 1 to 10.
    public var rating: Double?
    /// Apple Watch's estimate, 1 to 10.
    public var estimate: Double?

    public init(rating: Double? = nil, estimate: Double? = nil) {
        self.rating = rating
        self.estimate = estimate
    }

    /// Whether there is nothing here to read.
    public var isEmpty: Bool { rating == nil && estimate == nil }

    /// R3: the most workouts one read keeps ratings for. The read covers 30 days, so this is far
    /// above any real count.
    static let maximumWorkouts = 2_000
    /// R3: the most effort samples read for one workout. Fitness writes a new sample on each edit
    /// of a rating, so a workout can carry several.
    static let maximumSamplesPerWorkout = 64

    /// Ratings by workout sample UUID, from the relationships one query returned. Only ratings of
    /// the whole workout count: a relationship to one activity inside a multi-sport workout is
    /// left out, and so is a workout with nothing rated.
    static func byWorkout(_ relationships: [HKWorkoutEffortRelationship]) -> [UUID: WorkoutEffortRatings] {
        var ratings: [UUID: WorkoutEffortRatings] = [:]
        for relationship in relationships.prefix(maximumWorkouts) where relationship.activity == nil {
            let samples = (relationship.samples ?? []).prefix(maximumSamplesPerWorkout)
            let quantities = samples.compactMap { $0 as? HKQuantitySample }
            let found = WorkoutEffortRatings(
                rating: latestScore(in: quantities, of: .workoutEffortScore),
                estimate: latestScore(in: quantities, of: .estimatedWorkoutEffortScore))
            if !found.isEmpty { ratings[relationship.workout.uuid] = found }
        }
        return ratings
    }

    /// The most recent score of one effort type among a workout's samples, or nil. A sample whose
    /// unit is not an effort score is skipped: asking a quantity for a unit it cannot give raises.
    private static func latestScore(in samples: [HKQuantitySample], of identifier: HKQuantityTypeIdentifier) -> Double? {
        let unit = HKUnit.appleEffortScore()
        let matching = samples.filter {
            $0.quantityType.identifier == identifier.rawValue && $0.quantity.is(compatibleWith: unit)
        }
        guard let latest = matching.max(by: { $0.endDate < $1.endDate }) else { return nil }
        let score = latest.quantity.doubleValue(for: unit)
        return score.isFinite ? score : nil
    }
}
