// HealthWorkoutRecord.swift
// HealthKitGateway
//
// Everything one workout save hands Apple Health, worked out before HealthKit is touched (watch plan step 4,
// 2026-12-19).

import Foundation
import HealthKit
import FernletDomainModel

/// One workout as Apple Health is to keep it: what ``HealthKitStoreControlling/saveWorkout(_:)`` writes.
public struct HealthWorkoutRecord {
    /// The activity and whether it was indoors.
    public var configuration: HKWorkoutConfiguration
    /// When it began and ended, and the pauses between.
    public var span: HealthWorkoutSpan
    /// The energy and distance samples saved with it.
    public var samples: [HKSample]
    /// Fernlet's provenance keys, the climb, and the sync identifier.
    public var metadata: [String: Any]
    /// The 1 to 10 rating linked to it once it is saved; nil when the person gave none or has not granted it.
    public var effort: HKQuantitySample?

    public init(
        configuration: HKWorkoutConfiguration, span: HealthWorkoutSpan, samples: [HKSample],
        metadata: [String: Any], effort: HKQuantitySample? = nil
    ) {
        self.configuration = configuration
        self.span = span
        self.samples = samples
        self.metadata = metadata
        self.effort = effort
    }
}

/// When a logged workout ran, for its Apple Health copy.
///
/// The log is the authority on the length: the time between ``start`` and ``end`` less ``pauses`` is always the
/// logged minutes, also after the person corrected them. Worked back from the end, so a pause from before the
/// logged length is left out instead of stretching the workout.
public nonisolated struct HealthWorkoutSpan: Equatable, Sendable {
    /// When the workout began.
    public let start: Date
    /// When it ended, ``Workout/completedAt``.
    public let end: Date
    /// The pauses inside it, in order and never overlapping.
    public let pauses: [DateInterval]

    /// The span of `seconds` of exercise ending at `end`, with the `pauses` that fall in it.
    public init(end: Date, seconds: TimeInterval, pauses: [WorkoutPause] = []) {
        var left = max(0, seconds)
        var cursor = end
        var inside: [DateInterval] = []
        // R2: at most one pass over the row's pauses, themselves capped by `Workout.maxPauses`.
        for pause in pauses.prefix(Workout.maxPauses).sorted(by: { $0.startedAt > $1.startedAt }) {
            guard pause.seconds > 0, pause.endedAt < cursor else { continue }
            let active = cursor.timeIntervalSince(pause.endedAt)
            guard active < left else { break }
            left -= active
            inside.append(DateInterval(start: pause.startedAt, end: pause.endedAt))
            cursor = pause.startedAt
        }
        self.start = cursor.addingTimeInterval(-left)
        self.end = end
        self.pauses = inside.reversed()
    }

    /// The pause and resume marks Apple Health subtracts from the workout's length.
    var events: [HKWorkoutEvent] {
        pauses.flatMap { pause in
            [HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: pause.start, duration: 0), metadata: nil),
             HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: pause.end, duration: 0), metadata: nil)]
        }
    }
}

extension HealthKitService {
    /// The scale of Apple Health's effort rating, the same as Fernlet's slider.
    static let effortScale = 1...10

    /// The rating sample for `workout`, or nil when it has none on the scale.
    ///
    /// Carries the workout's id, so removing or correcting the workout finds it again
    /// (``deleteWorkout(fernletWorkoutID:)``).
    static func effortSample(for workout: Workout, span: HealthWorkoutSpan) -> HKQuantitySample? {
        guard let effort = workout.effort, effortScale.contains(effort) else { return nil }
        return HKQuantitySample(
            type: HKQuantityType(.workoutEffortScore),
            quantity: HKQuantity(unit: .appleEffortScore(), doubleValue: Double(effort)),
            start: span.start, end: span.end,
            metadata: ["fernlet.workoutID": workout.id.uuidString]
        )
    }

    /// The climb and descent Fernlet measured, under Apple Health's own metadata keys.
    static func elevationMetadata(for workout: Workout) -> [String: Any] {
        var metadata: [String: Any] = [:]
        if let up = workout.elevationGainMeters, up > 0 {
            metadata[HKMetadataKeyElevationAscended] = HKQuantity(unit: .meter(), doubleValue: up)
        }
        if let down = workout.elevationLossMeters, down > 0 {
            metadata[HKMetadataKeyElevationDescended] = HKQuantity(unit: .meter(), doubleValue: down)
        }
        return metadata
    }
}
