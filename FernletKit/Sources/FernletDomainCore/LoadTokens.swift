// LoadTokens.swift
// FernletDomainCore
//
// The unit a load is in and how a lift felt: the two load tokens the run state carries as raw strings. The rest of
// the load types stay in FernletDomainModel (`WorkoutLoadModels.swift`).

import Foundation

/// The unit a load is logged and prescribed in. FROZEN tokens: they persist on `ExerciseResult`
/// rows and cross into the app-group run state as raw strings.
public nonisolated enum LoadUnit: String, Codable, CaseIterable, Sendable {
    case lb
    case kg

    /// Pounds in one kilogram, for comparing sessions of one lift logged in both units.
    public static let poundsPerKilogram = 2.20462

    /// `value`, given in `unit`, expressed in this unit.
    public func converted(_ value: Double, from unit: LoadUnit) -> Double {
        guard unit != self else { return value }
        return self == .lb ? value * Self.poundsPerKilogram : value / Self.poundsPerKilogram
    }
}

/// How a lift felt. No answer reads as `.good`. For a lift the person answers ``LastRepNote`` instead, which
/// counts as one of these; cardio is still asked it as it is.
/// FROZEN tokens (persisted on `ExerciseResult`, carried by the run state).
public nonisolated enum ExerciseEffort: String, Codable, CaseIterable, Sendable {
    case easy
    case good
    case tough

    /// Reps the lifter likely had left in the tank — what the max estimate adds back.
    public var repsInReserve: Double {
        switch self {
        case .easy: 3
        case .good: 2
        case .tough: 0
        }
    }
}
