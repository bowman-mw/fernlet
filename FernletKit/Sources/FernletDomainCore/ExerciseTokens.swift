// ExerciseTokens.swift
// FernletDomainCore
//
// Two of the exercise catalog's token sets: the gear a lift needs and the kind of training it is. Their names on screen
// stay in FernletDomainModel (`WorkoutModels.swift`, `ExerciseTraitNames.swift`).

import Foundation

/// The coarse equipment capability the planning engine reasons about.
///
/// User-facing granular gear (`GymEquipment`) maps down onto these; the safety filter checks
/// that a `WorkoutLocation` has an exercise's capability before it can be prescribed.
public nonisolated enum Equipment: String, Codable, CaseIterable, Identifiable, Sendable {
    case barbell
    case dumbbell
    case machine
    case cable
    case bodyweight
    case kettlebell
    case band
    case bench
    case cardio
    case none

    public var id: String { rawValue }
}

/// What kind of training an exercise is.
///
/// Slot-filled strength sessions draw only `.strength` rows. Explosive jumps and throws
/// (`.power`), conditioning moves (`.cardio`), stretches (`.mobility`) and balance drills belong
/// to a session's warm-up, activation and cardio blocks instead, so a box jump can no longer fill a
/// squat slot at 3 × 12. FROZEN tokens (catalog JSON vocabulary); a row without the key is
/// `.strength`.
public nonisolated enum ExerciseModality: String, Codable, CaseIterable, Sendable {
    case strength
    case power
    case cardio
    case mobility
    case balance
}
