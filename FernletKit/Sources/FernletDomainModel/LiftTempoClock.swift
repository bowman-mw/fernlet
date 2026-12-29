// LiftTempoClock.swift
// FernletDomainModel
//
// Counts a lift's tempo through a set (the owner's picks B, C, E and H, 2026-12-22): five seconds to get into position,
// then rep after rep, each part in the order the lift really goes. After the last planned rep comes one longer tap, and
// the count carries on until the set is marked done.
//
// It only ever says where a rep at this tempo would be. Nothing here counts the reps done, and no count is logged.
// Pure: every moment comes from the caller, in whole seconds since the count began.

import Foundation

/// The clock of one set's tempo.
public nonisolated struct LiftTempoClock: Hashable, Sendable {
    /// One part of a rep. A part of 0 seconds has none.
    public struct Phase: Hashable, Sendable {
        /// Which part it is, whatever its word.
        public enum Kind: Hashable, Sendable { case lowering, lifting, hold }
        public let kind: Kind
        public let word: LiftTempoWord
        public let seconds: Int
    }

    /// What the wrist feels. The slow part always begins with the same tap whichever way the lift goes, and so does the
    /// fast one.
    public enum Tap: Hashable, Sendable {
        case lowering, lifting
        /// A pause beginning, or one more second of any part.
        case click
        /// The planned reps are done. It takes the place of the next rep's first tap, since two at once would run together.
        case plannedRepsDone
    }

    /// Where the count stands.
    public enum Moment: Hashable, Sendable {
        /// Getting into position, with this many seconds left.
        case ready(secondsLeft: Int)
        case counting(Count)
    }

    /// Where a rep stands.
    public struct Count: Hashable, Sendable {
        /// The rep, from 1. It goes past the planned ones.
        public let rep: Int
        public let word: LiftTempoWord
        /// The seconds left of the part, or nil for one that lasts a single second.
        public let secondsLeft: Int?
        /// The second of the rep, from 0: how many of its dots came before this one.
        public let second: Int
    }

    /// Seconds to get into position before the first rep, and after a pause: the same as before a hold.
    public static let leadInSeconds = WorkoutTimedSessions.stretchLeadInSeconds

    /// The rep's parts, in the order they are done.
    public let phases: [Phase]
    /// How many reps the set is planned for; nil when the plan gives no number ("AMRAP").
    public let plannedReps: Int?
    /// The rep the count begins at: 1, or the one a pause interrupted.
    public let firstRep: Int

    public init(tempo: LiftTempo, style: LiftTempoStyle, plannedReps: Int?, firstRep: Int = 1) {
        let lowering = [Phase(kind: .lowering, word: style.loweringWord, seconds: tempo.lowering.length),
                        Phase(kind: .hold, word: .hold, seconds: tempo.stretched)]
        let lifting = [Phase(kind: .lifting, word: style.liftingWord, seconds: tempo.lifting.length),
                       Phase(kind: .hold, word: .hold, seconds: tempo.top)]
        phases = (style.start == .lowering ? lowering + lifting : lifting + lowering).filter { $0.seconds > 0 }
        self.plannedReps = plannedReps.flatMap { $0 > 0 ? $0 : nil }
        self.firstRep = max(1, firstRep)
    }

    /// How long a rep is. At least one second: ``LiftTempo`` has a half that moves.
    public var secondsPerRep: Int { max(1, phases.reduce(0) { $0 + $1.seconds }) }

    /// Where the count stands `seconds` after it began.
    public func moment(at seconds: Int) -> Moment {
        let counted = seconds - Self.leadInSeconds
        guard counted >= 0, let place = place(ofSecond: counted % secondsPerRep) else {
            return .ready(secondsLeft: min(Self.leadInSeconds, max(1, -counted)))
        }
        return .counting(Count(rep: firstRep + counted / secondsPerRep, word: place.phase.word,
                               secondsLeft: place.phase.seconds > 1 ? place.phase.seconds - place.into : nil,
                               second: counted % secondsPerRep))
    }

    /// The tap due `seconds` after the count began, or nil while getting into position.
    public func tap(at seconds: Int) -> Tap? {
        let counted = seconds - Self.leadInSeconds
        guard counted >= 0, let place = place(ofSecond: counted % secondsPerRep) else { return nil }
        if counted > 0, counted % secondsPerRep == 0, let plannedReps, firstRep + counted / secondsPerRep == plannedReps + 1 {
            return .plannedRepsDone
        }
        guard place.into == 0 else { return .click }
        switch place.phase.kind {
        case .lowering: return .lowering
        case .lifting: return .lifting
        case .hold: return .click
        }
    }

    /// The rep the count is in, or the one it is about to begin, `seconds` after it began: where a pause takes it up again.
    public func rep(at seconds: Int) -> Int {
        if case .counting(let count) = moment(at: seconds) { return count.rep }
        return firstRep
    }

    /// The part the rep is in at its `second`, and how many seconds into it.
    private func place(ofSecond second: Int) -> (phase: Phase, into: Int)? {
        var before = 0
        for phase in phases {
            if second < before + phase.seconds { return (phase, second - before) }
            before += phase.seconds
        }
        return nil
    }
}
