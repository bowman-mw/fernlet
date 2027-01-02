//
//  MessagesCardExerciseCatalog.swift
//  FernletMessagesExtension
//
//  The iMessage app's answer to what a shared workout's lines ask the exercise catalogue (2027-01-01).
//  FernletMessagesCard.swift is compiled into the iMessage app and into Fernlet. The iMessage app carries no workout
//  pack, so the catalogue it used to link was always empty and knew no exercise. This is that same answer, given
//  without linking the domain model (about 5 MB a slice). Fernlet's is in App/Fernlet/MessagesCardExerciseCatalog.swift,
//  and only one of the two files is in each target.
//

import Foundation

/// The exercise catalogue as this process has it, for the card both targets compile: in the iMessage app, none.
nonisolated enum MessagesCardExerciseCatalog {
    /// Whether `name` is an exercise the catalogue knows: never, as the iMessage app knows no exercise.
    static func knows(_ name: String) -> Bool {
        false
    }
}
