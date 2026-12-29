// LiftTempoStyle.swift
// FernletDomainModel
//
// Which half a lift begins with, and what its two halves are called (the owner's picks C and D, 2026-12-22). A tempo is
// always written lowering first, but a deadlift begins by going up, on a lat pulldown the slow half is the one going up,
// and on a cable row nothing goes up or down.
//
// Every lift of the workout pack's `Exercises-v1.json` that is counted in reps carries both answers (`tempoStart`,
// `tempoWords`), since its movement pattern doesn't say. A lift with no answer, a person's or a coach's own, begins with
// "Down". `LiftTempoTests` fails on a bundled lift without one, and the pack's validator on a token it does not know
// (`Scripts/workout-pack/tokens.json`). The tokens are FROZEN catalogue vocabulary: never shown.

import Foundation
import FernletFoundation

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

    /// The half a plan means by a direction ("3 seconds down"), on this lift. Nil for a word that is no direction.
    func half(ofDirection word: String) -> Start? {
        switch word {
        case "down": words == .upDown ? .lifting : .lowering
        case "up": words == .upDown ? .lowering : .lifting
        case "back", "return", "returning": words == .pull || words == .push ? .lowering : nil
        case "pull", "pulling": words == .pull || words == .upDown ? .lifting : nil
        case "push", "pushing", "press", "pressing": words == .push || words == .downUp ? .lifting : nil
        default: nil
        }
    }

    /// Where a pause is on this lift.
    enum End { case stretched, top }

    /// The end of the rep a plan means by a place ("at the bottom"). On a pulldown the bottom is where the weight is up.
    func end(ofPlace word: String) -> End? {
        switch word {
        case "bottom": words == .upDown ? .top : .stretched
        case "top": words == .upDown ? .stretched : .top
        case "stretch", "stretched": .stretched
        case "contraction", "contracted", "peak", "lockout": .top
        default: nil
        }
    }
}

// MARK: - The catalogue's answers

extension WorkoutExerciseCatalog {
    /// The served pack's lifts' styles, keyed by ``normalizedName(_:)``. Computed once; empty where the hosting bundle
    /// carries no pack, as ``baseExercises`` is.
    private static let bundledTempoStyles: [String: LiftTempoStyle] = loadTempoStyles()

    /// How the lift `name` goes, or ``LiftTempoStyle/unknown``.
    public static func tempoStyle(for name: String) -> LiftTempoStyle {
        bundledTempoStyles[normalizedName(name)] ?? .unknown
    }

    /// Whether a tempo can be counted on an exercise (the owner's pick H): a lift counted in reps, and one the catalogue
    /// doesn't know. Never cardio, a stretch, balance work or a hold.
    public static func takesTempo(_ target: ExerciseTarget?) -> Bool {
        guard let target else { return true }
        return target.measure != .seconds && (target.modality == .strength || target.modality == .power)
    }

    /// The part of a catalogue row this file reads. ``ExerciseTarget`` decodes the rest of the same row and ignores these
    /// keys, so its persisted shape is unchanged.
    private struct TempoRow: Decodable {
        let name: String
        let tempoStart: String?
        let tempoWords: String?
    }

    /// The name → style table for the catalogue's JSON. A row without both answers has no style.
    static func tempoStyleTable(from data: Data) throws -> [String: LiftTempoStyle] {
        var table: [String: LiftTempoStyle] = [:]
        for row in try JSONDecoder().decode([TempoRow].self, from: data) {
            guard let start = row.tempoStart.flatMap(LiftTempoStyle.Start.init(rawValue:)),
                  let words = row.tempoWords.flatMap(LiftTempoStyle.Words.init(rawValue:)) else { continue }
            table[normalizedName(row.name)] = LiftTempoStyle(start: start, words: words)
        }
        return table
    }

    private static func loadTempoStyles() -> [String: LiftTempoStyle] {
        // The workout pack's catalog rows, already checked whole by `WorkoutPack`, as for the area loads. No pack
        // leaves every lift beginning with "Down".
        guard let data = WorkoutPack.served?.exercisesData else { return [:] }
        do {
            return try tempoStyleTable(from: data)
        } catch {
            FernletAuditLog.log("workout.catalog.tempoStyles.failed", context: ["error": error.localizedDescription])
            return [:]
        }
    }
}
