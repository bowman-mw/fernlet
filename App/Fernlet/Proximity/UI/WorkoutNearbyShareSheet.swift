//
//  WorkoutNearbyShareSheet.swift
//  Fernlet
//
//  Sending a finished workout to someone nearby (2026-12-12).
//

import FernletExchange
import SwiftUI

/// The nearby sheet for a finished workout: the recipe's approved one (``ProximityRecipeShareSheet``) on
/// the workout lane's own radio, which only a Fernlet that can take a workout advertises. Present it with
/// `.sheet(item:)`: it sends the packet it was opened with.
struct WorkoutNearbyShareSheet: View {
    private let store: FernletStore
    @State private var draft: ProximityWorkoutShareDraft

    /// The sheet for `packet`.
    ///
    /// - Parameters:
    ///   - title: The workout's name as this phone shows it.
    ///   - packet: What is sent, the weights in it only when the sender included them.
    ///   - store: The app's store.
    init(title: String, packet: WorkoutPlanExchangePacket, store: FernletStore) {
        self.store = store
        _draft = State(initialValue: ProximityWorkoutShareDraft(title: title, packet: packet))
    }

    var body: some View {
        ProximityRecipeShareSheet(workout: draft, store: store)
    }
}
