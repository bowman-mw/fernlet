// LastRepNote.swift
// FernletDomainCore
//
// "How was the last rep?" (owner, 2026-12-22): the answer's tokens. What an older Easy / Good / Tough shows as, and the
// note on a logged lift, stay in FernletDomainModel (`WorkoutLastRep.swift`).

import Foundation

/// How a lift's last rep went, and for a rep that did not go up, how far it got.
/// FROZEN tokens (persisted on `ExerciseResult`, carried by the run state).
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
}
