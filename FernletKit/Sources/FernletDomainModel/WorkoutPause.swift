// WorkoutPause.swift
// FernletDomainModel
//
// A pause in a logged workout, kept so the Apple Health copy can leave it out of the workout's length
// (watch plan step 4, owner-approved 2026-12-19).

import Foundation

/// One pause in a guided workout: when it began and how long it lasted.
///
/// Persisted on ``Workout/pauses``, so it syncs. It is the person's own tap, nothing read from Apple Health.
public nonisolated struct WorkoutPause: Codable, Equatable, Sendable {
    /// The longest pause kept, in seconds (a day). A longer one is corrupt.
    public static let maxSeconds = 86_400

    /// When the pause began.
    public var startedAt: Date
    /// How long it lasted, in whole seconds.
    public var seconds: Int

    public init(startedAt: Date, seconds: Int) {
        self.startedAt = startedAt
        self.seconds = seconds
    }

    /// When the workout went on.
    public var endedAt: Date { startedAt.addingTimeInterval(TimeInterval(seconds)) }
}
