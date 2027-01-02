// ExerciseNames.swift
// FernletDomainCore
//
// The two pieces of exercise-name matching that need no catalog: the spelling two names are compared by, and the
// assisted lifts' frozen names. `WorkoutExerciseCatalog.foldedName(_:)` and `WorkoutAssistedLifts.names` in
// FernletDomainModel are these, by their older names; everything that reads the catalog stays there.

import Foundation

/// The spelling two exercise names are compared by.
public nonisolated enum ExerciseNameFolding {
    /// `name` trimmed, lowercased, its spacing collapsed. Reads no catalog.
    public static func folded(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }
}

/// The lifts done on an assisted machine, where the weight is help.
public nonisolated enum AssistedLiftNames {
    /// The assisted lifts, folded. FROZEN tokens: they match the catalogue's own frozen names (the workout pack's
    /// `Exercises-v1.json`), which logged rows are saved under.
    public static let names: Set<String> = ["assisted pull-up", "assisted dip"]
}
