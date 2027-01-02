// WorkoutPacingCueWords.swift
// FernletDomainModel
//
// The rest and switch cues as a screen draws them. The FROZEN text cues are in FernletDomainWire.

import Foundation

extension WorkoutPacingCue {
    /// ``rest(_:)`` as a screen draws it, in the app's language.
    public static func displayedRest(_ seconds: Int) -> String {
        " " + String(localized: "workoutPacing.restCue", defaultValue: "(rest \(bounded(rest: seconds)) s)", bundle: .module,
                     comment: "After an exercise in a workout plan: how long to rest between its sets. The argument is seconds, 0 to 900; 's' is the seconds symbol.")
    }

    /// ``change(_:)`` as a screen draws it, in the app's language.
    public static func displayedChange(_ seconds: Int) -> String {
        " " + String(localized: "workoutPacing.switchCue", defaultValue: "(switch \(bounded(change: seconds)) s)", bundle: .module,
                     comment: "After an exercise done as a superset in a workout plan: how long to take to move to the superset's next exercise. The argument is seconds, 0 to 30; 's' is the seconds symbol.")
    }
}
