//
//  MessagesCardExerciseCatalog.swift
//  Fernlet
//
//  Fernlet's answer to what a shared workout's lines ask the exercise catalogue (2027-01-01).
//  FernletMessagesCard.swift is compiled into Fernlet and into the iMessage app. The iMessage app carries no workout
//  pack and links no catalogue, so it answers from App/FernletMessagesExtension/MessagesCardExerciseCatalog.swift;
//  here the answer is the catalogue's own, as before.
//

import FernletDomainModel
import Foundation

/// The exercise catalogue as this process has it, for the card both targets compile.
nonisolated enum MessagesCardExerciseCatalog {
    /// Whether `name` is an exercise the catalogue knows, so a number written after it is part of its name.
    static func knows(_ name: String) -> Bool {
        WorkoutExerciseCatalog.exercise(named: name) != nil
    }
}
