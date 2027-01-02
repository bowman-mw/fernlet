// LiftTempoStyle.swift
// FernletDomainCore
//
// Which half a lift begins with, and what its two halves are called (the owner's picks C and D, 2026-12-22). The tokens
// are FROZEN catalogue vocabulary: never shown. The catalogue's answers, and the words a plan uses for a half or an end,
// stay in FernletDomainModel (`LiftTempoStyle.swift`); the words on screen in `LiftTempoWords.swift`.

import Foundation

/// A word for the part of a rep being done.
public nonisolated enum LiftTempoWord: String, CaseIterable, Sendable {
    case down, up, pull, push, back, hold
}

/// How a lift's reps go.
public nonisolated struct LiftTempoStyle: Hashable, Sendable {
    /// The half a rep begins with. FROZEN tokens.
    public enum Start: String, CaseIterable, Sendable {
        case lowering, lifting
    }

    /// What the two halves are called. FROZEN tokens.
    public enum Words: String, CaseIterable, Sendable {
        /// Lowering is "Down", lifting "Up".
        case downUp
        /// Pulldowns and pushdowns: lowering the weight is "Up", lifting it "Down".
        case upDown
        /// Sideways: "Pull", then "Back".
        case pull
        /// Sideways: "Push", then "Back".
        case push
    }

    public let start: Start
    public let words: Words

    public init(start: Start, words: Words) {
        self.start = start
        self.words = words
    }

    /// A lift Fernlet doesn't know: "Down", then "Up".
    public static let unknown = LiftTempoStyle(start: .lowering, words: .downUp)

    /// The word for lowering the weight.
    public var loweringWord: LiftTempoWord {
        switch words {
        case .downUp: .down
        case .upDown: .up
        case .pull, .push: .back
        }
    }

    /// The word for lifting it.
    public var liftingWord: LiftTempoWord {
        switch words {
        case .downUp: .up
        case .upDown: .down
        case .pull: .pull
        case .push: .push
        }
    }
}
