// HoldLeadIn.swift
// FernletDomainCore
//
// The runner's "get into position" lead-in. `WorkoutTimedSessions.stretchLeadInSeconds` in FernletDomainModel is this
// number, by its older name, and a lift's tempo count (``LiftTempoClock/leadInSeconds``) begins with the same one.

import Foundation

/// The seconds a person is given to get into position before a hold or a counted rep.
public nonisolated enum HoldLeadIn {
    /// The lead-in, in seconds.
    public static let seconds = 5
}
