// WorkoutLastRep.swift
// FernletDomainModel
//
// "How was the last rep?" (owner, 2026-12-22): one optional tap after a lift's last working set, shown
// back the next time the lift is done. It took the place of the lift's Easy / Good / Tough question, so
// each answer also counts as one of those for ``WorkoutLoadEngine``: the note itself never raises a weight.

import Foundation

/// How a lift's last rep went, and for a rep that did not go up, how far it got.
/// FROZEN tokens (persisted on ``ExerciseResult``, carried by the run state).
public nonisolated enum LastRepNote: String, Codable, CaseIterable, Sendable {
    case easy
    case clean
    case slow
    /// The rep after the last finished one was tried and did not go up; how far it got was not said.
    case missed
    case missedBarely
    case missedHalfway
    case missedAlmost

    /// The answers the question offers, in order.
    public static let answers: [LastRepNote] = [.easy, .clean, .slow, .missed]
    /// How far a missed rep got, least first: the second, optional tap.
    public static let reaches: [LastRepNote] = [.missedBarely, .missedHalfway, .missedAlmost]

    /// The effort answer this one counts as, for the engine and for a build that does not know the note.
    public var effort: ExerciseEffort {
        switch self {
        case .easy: .easy
        case .clean: .good
        case .slow, .missed, .missedBarely, .missedHalfway, .missedAlmost: .tough
        }
    }

    /// The rep after the last finished one was tried and did not go up.
    public var isMiss: Bool { answer == .missed }

    /// The answer of ``answers`` this note belongs to: a miss, however far it got, is ``missed``.
    public var answer: LastRepNote {
        switch self {
        case .easy, .clean, .slow: self
        case .missed, .missedBarely, .missedHalfway, .missedAlmost: .missed
        }
    }

    /// How far a missed rep got, 0 the least; nil when it was not said, and for a rep that went up.
    public var reach: Int? { Self.reaches.firstIndex(of: self) }

    /// How the Edit sheet shows an answer given before the note existed. Never stored for it.
    static func standing(for effort: ExerciseEffort) -> LastRepNote {
        switch effort {
        case .easy: .easy
        case .good: .clean
        case .tough: .slow
        }
    }
}

extension ExerciseResult {
    /// The last-rep note. Nil when there is none, for a token only a newer build knows, and when the effort
    /// was changed since by a build that does not know the note: the later answer wins.
    public var lastRep: LastRepNote? {
        guard let note = lastRepToken.flatMap(LastRepNote.init(rawValue:)), note.effort == effort else { return nil }
        return note
    }

    /// The answer an edit starts from: the note, else what an older Easy / Good / Tough shows as.
    public var shownLastRep: LastRepNote? { lastRep ?? effort.map(LastRepNote.standing(for:)) }

    /// Answers "How was the last rep?", with the effort it counts as; nil clears both.
    public mutating func answerLastRep(_ note: LastRepNote?) {
        lastRepToken = note?.rawValue
        effortToken = note?.effort.rawValue
    }

    /// Records `reps` for the last set, every other set as it was. A planned drop after it is not a set.
    public mutating func recordLastSet(reps: Int) {
        var sets = loggedSets
        guard let last = sets.lastIndex(where: { !$0.isPlannedDrop }) else { return }
        sets[last].reps = reps
        record(sets, unit: unit)
    }
}

/// One session's sets of a lift with its last-rep note: what "Last time: 40 lb × 6, rep 7 got halfway"
/// says, and what two sessions are compared by.
public nonisolated struct LastRepSession: Equatable, Sendable {
    /// Each set's reps, never empty.
    public let reps: [Int]
    /// Each set's weight, lined up with ``reps``; nil for an unloaded lift.
    public let weights: [Double]?
    public let unit: LoadUnit?
    public let note: LastRepNote?

    /// Nil without a set. Weights that do not line up with the reps are left out.
    public init?(reps: [Int], weights: [Double]?, unit: LoadUnit?, note: LastRepNote?) {
        guard !reps.isEmpty else { return nil }
        self.reps = Array(reps.prefix(ExerciseResult.maxSets))
        self.weights = weights?.count == reps.count ? weights.map { Array($0.prefix(ExerciseResult.maxSets)) } : nil
        self.unit = unit
        self.note = note
    }

    public init?(_ result: ExerciseResult) {
        let sets = result.ownSets
        let weights = sets.compactMap(\.weight)
        self.init(reps: sets.map(\.reps), weights: weights.isEmpty ? nil : weights, unit: result.unit, note: result.lastRep)
    }

    public init?(_ exposure: LiftExposure) {
        let reps = exposure.repsPerSet
        let weights = exposure.setWeights ?? exposure.weight.map { Array(repeating: $0, count: reps.count) }
        self.init(reps: reps, weights: weights, unit: exposure.unit, note: exposure.lastRep)
    }

    /// The last set's reps, and its weight.
    public var lastReps: Int { reps.last ?? 0 }
    public var lastWeight: Double? { weights?.last }
    /// The rep after the last finished one: the one a miss is about.
    public var nextRep: Int { lastReps + 1 }
}

/// What this session's last rep says against last time's.
public nonisolated enum LastRepComparison: Equatable, Sendable {
    /// Last time has no note, or was done with other sets or weights.
    case nothingToCompare
    /// The same work, and no better, or not clearly so. Nothing is said about it.
    case notBetter
    case cleaner
    case easier
    /// The same rep was missed, and got further.
    case gotFurther(rep: Int)
    /// The rep missed last time went up.
    case gotRep(Int)

    /// Whether it is said as progress.
    public var isProgress: Bool { self != .nothingToCompare && self != .notBetter }

    /// Compares `now` with `last`, the lift's session before it. Only the same number of sets at the same
    /// weights compares; then either the reps match and the last rep went better, or the rep missed last
    /// time went up with no other set short of last time's. A slow rep and a missed one are never ranked:
    /// neither is clearly better.
    public init(_ now: LastRepSession, since last: LastRepSession?) {
        self = .nothingToCompare
        guard let last, let before = last.note, let note = now.note, Self.sameWeights(now, last) else { return }
        self = .notBetter
        let earlierHeld = zip(now.reps.dropLast(), last.reps.dropLast()).allSatisfy { $0 >= $1 }
        if before.isMiss, now.lastReps >= last.nextRep, earlierHeld {
            self = .gotRep(last.nextRep)
        } else if now.reps == last.reps {
            self = Self.better(note, than: before, rep: last.nextRep)
        }
    }

    private static func better(_ note: LastRepNote, than before: LastRepNote, rep: Int) -> LastRepComparison {
        if let reach = note.reach, let reached = before.reach { return reach > reached ? .gotFurther(rep: rep) : .notBetter }
        switch (before, note) {
        case (.slow, .clean): return .cleaner
        case (.slow, .easy), (.clean, .easy): return .easier
        default: return .notBetter
        }
    }

    /// As many sets, each at the same weight (in either unit), or both with no load.
    private static func sameWeights(_ now: LastRepSession, _ last: LastRepSession) -> Bool {
        guard now.reps.count == last.reps.count else { return false }
        guard let weights = now.weights, let before = last.weights else { return now.weights == nil && last.weights == nil }
        let unit = now.unit ?? last.unit ?? .lb
        return zip(weights, before).allSatisfy {
            abs($0 - unit.converted($1, from: last.unit ?? unit)) <= WorkoutLoadEngine.weightTolerance
        }
    }
}
