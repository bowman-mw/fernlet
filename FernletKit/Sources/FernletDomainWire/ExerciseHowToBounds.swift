// ExerciseHowToBounds.swift
// FernletDomainWire
//
// How many how-to steps an exercise keeps and how long each may be. A coach plan's decode holds a new
// exercise's steps to these bounds, and `ExerciseTarget` and `ExerciseHowToCatalog` in FernletDomainModel
// forward to them, so the numbers are declared once.

import Foundation

/// The bounds on an exercise's how-to steps, and the rule that holds a list to them.
public nonisolated enum ExerciseHowToBounds {
    /// The most steps a how-to keeps: a bundled how-to's own ceiling.
    public static let maxSteps = 5
    /// The longest one step may be; the rest is cut.
    public static let maxStepCharacters = 240

    /// `steps` trimmed, blanks dropped, and held to ``maxSteps`` and ``maxStepCharacters``
    /// (R3: they arrive in pasted text and ride the synced settings).
    public static func bounded(_ steps: [String]) -> [String] {
        steps.prefix(maxSteps * 4)
            .map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxStepCharacters)) }
            .filter { !$0.isEmpty }
            .prefix(maxSteps)
            .map { $0 }
    }
}
