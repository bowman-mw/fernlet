// WorkoutDropSetWords.swift
// FernletDomainModel
//
// The drop-set cue as a screen draws it. The type and its FROZEN text cue are in FernletDomainWire.

import Foundation

extension WorkoutDropSet {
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
}
