// PlannedWorkoutCoach.swift
// FernletDomainModel
//
// What a planned workout remembers of the coach whose plan it came from (2026-12-24): which coach, and what
// they call its exercises. A plan's line keeps Fernlet's own name for an exercise, because that name is the
// key to its history, its animation and the safety check; the coach's name for it is kept here and only drawn.

import Foundation

/// The coach a planned workout came from, and their names for its exercises.
///
/// **The coach is a UUID, never a name.** Coaches rename themselves, so nothing stored may find one by what
/// they are called: ``id`` is the plan's ``CoachPlan/coachID``, and a screen that wants the coach's name looks
/// it up by that.
///
/// Synced with its planned workout as one optional key. A build from before it ignores the key, draws
/// Fernlet's names, and drops it if it saves the day again.
public nonisolated struct PlannedWorkoutCoach: Codable, Equatable, Sendable {
    /// The coach's stable id; nil when the plan gave none (a pasted plan).
    public var id: UUID?
    /// The coach's name for an exercise, by the name Fernlet stores for it. Only those that differ.
    public var exerciseNames: [String: String]

    /// Creates a coach's record; nil when it would say nothing.
    public init?(id: UUID?, exerciseNames: [String: String] = [:]) {
        guard id != nil || !exerciseNames.isEmpty else { return nil }
        self.id = id
        self.exerciseNames = exerciseNames
    }

    /// The record for a workout of `exercises` from the coach `id`. An exercise named two ways in one workout
    /// keeps the first.
    public init?(id: UUID?, exercises: [CoachExercise]) {
        let named = exercises.prefix(CoachPlanLimits.maxExercisesPerSession).compactMap { exercise in
            exercise.coachName.map { (exercise.name, $0) }
        }
        self.init(id: id, exerciseNames: Dictionary(named, uniquingKeysWith: { first, _ in first }))
    }

    /// A plan's `line` with the coach's name for its exercise in place of the stored one, or nil when the coach
    /// has none for it. Display only: the stored line keeps Fernlet's name.
    public func drawnLine(_ line: String) -> String? {
        let named = exerciseNames.first { line.hasPrefix("\($0.key) - ") }
        return named.map { Self.line(line, naming: $0.key, as: $0.value) }
    }

    /// `line` with `drawn` in place of the stored name `stored` it starts with; unchanged when it starts with
    /// anything else.
    public static func line(_ line: String, naming stored: String, as drawn: String) -> String {
        guard line.hasPrefix("\(stored) - ") else { return line }
        return drawn + line.dropFirst(stored.count)
    }
}
