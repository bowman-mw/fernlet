//
//  WatchExerciseCatalog.swift
//  FernletWatch
//
//  The watch's answers to what the run's shared rules ask the exercise catalogue (2027-01-01). The watch app carries
//  no workout pack, so the catalogue it used to link was always empty: no exercise was known, and a name was only ever
//  its own stored name. These are those same answers, given without linking the domain model (about 5 MB a slice).
//  The iPhone's are in App/Fernlet/DeviceExerciseCatalog.swift, and only one of the two files is in each app.
//

import FernletDomainCore
import Foundation

/// The exercise catalogue as this device has it, for the run's rules both devices compile: on the watch, none.
nonisolated enum DeviceExerciseCatalog {
    /// What kind of training the exercise `name` is: nil, as the watch knows no exercise.
    static func modality(ofExerciseNamed name: String) -> ExerciseModality? {
        nil
    }

    /// Whether `name` is a lift done on an assisted machine, where the weight is help: by its own spelling alone.
    static func isAssistedLift(_ name: String) -> Bool {
        AssistedLiftNames.names.contains(ExerciseNameFolding.folded(name))
    }

    /// The cardio machine a plan line names by its stored name, or nil.
    static func cardioMachine(in line: String) -> String? {
        CardioMachineLine.machine(in: line, storedName: { $0 })
    }
}
