//
//  DeviceExerciseCatalog.swift
//  Fernlet
//
//  The iPhone's answers to what the run's shared rules ask the exercise catalogue (2027-01-01). The rules
//  (WatchRunMoves.swift, GuidedRunHeartRate.swift, GuidedOutdoorMeasure.swift) are compiled into the iPhone app and the
//  Apple Watch app. The watch carries no workout pack, so it links no catalogue and answers from
//  App/FernletWatch/WatchExerciseCatalog.swift instead; here each answer is the catalogue's own, as before.
//

import FernletDomainModel
import Foundation

/// The exercise catalogue as this device has it, for the run's rules both devices compile.
nonisolated enum DeviceExerciseCatalog {
    /// What kind of training the exercise `name` is, or nil for one the catalogue doesn't know.
    static func modality(ofExerciseNamed name: String) -> ExerciseModality? {
        WorkoutExerciseCatalog.exercise(named: name)?.modality
    }

    /// Whether `name` is a lift done on an assisted machine, where the weight is help.
    static func isAssistedLift(_ name: String) -> Bool {
        WorkoutAssistedLifts.contains(name)
    }

    /// The cardio machine a plan line names, or nil.
    static func cardioMachine(in line: String) -> String? {
        WorkoutCardioMachines.machine(in: line)
    }
}
