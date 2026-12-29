// WorkoutDropSet.swift
// FernletDomainModel
//
// Prescribed drop sets (the owner, 2026-12-21, with supersets): straight after a working set, with no
// break, the weight comes down and the lift goes on — "to failure" or for a number of reps. The owner's
// example hip superset: adduction 6-8, drop to half the weight and go to failure, switch to abduction 6-8,
// drop to half and go to failure, two or three rounds.
//
// A drop is part of its set, not a set of its own: the plan's set count, the progression and the
// harder-variation offer are unchanged, and the run logs it as the drop set the reps editor has always
// logged ("(did 8 @ 90, 11 @ 45)"). In plan TEXT it travels as a FROZEN English cue, " (drop set: 50%, to
// failure)", which a build without prescribed drops shows as a cue and the history parser drops.

import Foundation

/// A drop set prescribed after each working set of a lift: how far the weight comes down, and how long the
/// drop goes on.
public nonisolated struct WorkoutDropSet: Equatable, Sendable {

    /// The weight of the drop, as a percentage of the set's weight: 50 is "half the weight".
    public var weightPercent: Int
    /// The drop's reps; nil is "to failure".
    public var reps: Int?

    /// Creates a drop set, its weight kept within ``percentRange`` and its reps within 1…50.
    public init(weightPercent: Int = WorkoutDropSet.defaultPercent, reps: Int? = nil) {
        self.weightPercent = min(Self.percentRange.upperBound, max(Self.percentRange.lowerBound, weightPercent))
        self.reps = reps.map { min(50, max(1, $0)) }
    }

    /// Half the weight: the owner's own prescription.
    public static let defaultPercent = 50
    /// The weights a drop can be set to, as a percentage of the set's.
    public static let percentRange: ClosedRange<Int> = 30...90
    /// The editor's step between weights.
    public static let percentStep = 10
    /// Seconds a drop adds to its set: putting the lighter weight in hand and the reps, with no rest before it.
    public static let dropSeconds = 30

    /// The drop's weight from the set's: `percent` of it, rounded down to the gear's `step` and never below
    /// one step.
    public func weight(after setWeight: Double, step: Double) -> Double {
        let raw = setWeight * Double(weightPercent) / 100
        guard step > 0 else { return raw }
        return max(step, (raw / step).rounded(.down) * step)
    }

    // MARK: Text

    /// The cue's FROZEN word.
    static let cueWord = "drop set"
    /// The FROZEN "to failure".
    static let failureWord = "to failure"

    /// The cue after a lift's line: " (drop set: 50%, to failure)" or " (drop set: 50%, 8 reps)". FROZEN.
    public var cue: String {
        " (\(Self.cueWord): \(weightPercent)%, \(reps.map { "\($0) reps" } ?? Self.failureWord))"
    }

    /// The cue a screen draws, in the app's language.
    public var displayedCue: String {
        if let reps {
            return " " + String(localized: "workoutDropSet.cueReps", defaultValue: "(drop set: \(weightPercent)%, \(reps) reps)",
                                bundle: .module,
                                comment: "After an exercise in a workout plan: after each set, straight away and with no rest, lower the weight to the given percentage of it and do the given number of reps. Arguments: the percentage, then the reps.")
        }
        return " " + String(localized: "workoutDropSet.cueFailure", defaultValue: "(drop set: \(weightPercent)%, to failure)",
                            bundle: .module,
                            comment: "After an exercise in a workout plan: after each set, straight away and with no rest, lower the weight to the given percentage of it and keep going until no more reps can be done. The argument is the percentage.")
    }

    /// The written cue: "(drop set: 50%, to failure)" / "(drop set: 60%, 8 reps)", case and spaces loose.
    private static var cuePattern: Regex<(Substring, Substring, Substring?, Substring?)> {
        #/\(\s*drop\s*set\s*:\s*(\d{1,3})\s*%\s*,\s*(?:(to\s+failure)|(\d{1,2})\s*reps?)\s*\)/#.ignoresCase()
    }

    /// The drop set a plan line's cue prescribes, or nil.
    public static func prescribed(inLine line: String) -> WorkoutDropSet? {
        guard let match = line.firstMatch(of: cuePattern), let percent = Int(match.output.1) else { return nil }
        return WorkoutDropSet(weightPercent: percent, reps: match.output.3.flatMap { Int($0) })
    }

    /// `line` without its drop-set cue.
    public static func removingCue(_ line: String) -> String {
        guard let match = line.firstMatch(of: cuePattern) else { return line }
        var text = line
        text.removeSubrange(match.range)
        return text.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
    }
}
