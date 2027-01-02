// SharedWorkoutLimits.swift
// FernletDomainWire
//
// Two bounds a shared workout's packet is checked against. `WorkoutPlanRun.maximumLines` and
// `ExerciseResult.maxWeight` in FernletDomainModel forward to them, so each number is declared once.

import Foundation

/// The bounds a shared workout is held to where it is read: how many lines it may have, and how heavy a
/// weight sent beside a line may be.
public nonisolated enum SharedWorkoutLimits {
    /// The most lines a plan may have and still be guided. A longer plan is logged, not guided, so a
    /// run never leaves one of its lines out.
    public static let maximumLines = 60
    /// The heaviest a logged set may be, in either unit. Above it a stored weight list is corrupt and
    /// reads as absent.
    public static let maxWeight = 5_000.0
}
