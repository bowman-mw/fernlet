//
//  ReceivedWorkoutShareReview.swift
//  Fernlet
//
//  A workout that arrived from someone nearby, opened for review over any page (2026-12-12).
//

import FernletExchange
import FernletSocial
import FernletUI
import SwiftUI

/// Presents the workouts waiting on the store's workout-share manager, one at a time, as `ContentView`
/// presents a waiting recipe: held back while another root sheet is up, and never in place of one.
///
/// The share on screen is remembered by id (``shownShareID``), so closing a review drops that share and
/// not the one behind it, and a recipe arriving meanwhile waits instead of taking its place.
struct WorkoutShareReviewHost: ViewModifier {
    let store: FernletStore
    /// Whether a root sheet that goes first is up.
    let isHeldBack: Bool
    /// The share whose review is on screen.
    @Binding var shownShareID: UUID?
    /// Runs once a review has closed.
    let onDismiss: () -> Void

    func body(content: Content) -> some View {
        content.sheet(item: waitingShare, onDismiss: handleDismiss) { share in
            ReceivedWorkoutShareReview(share: share, store: store)
                .onAppear { shownShareID = share.id }
                .fernletSheet()
                .worldDesignLanguage()
        }
    }

    /// The share to review now. A waiting recipe goes first unless a workout is already on screen.
    private var waitingShare: Binding<PendingProximityWorkoutShare?> {
        Binding(
            get: {
                guard !isHeldBack,
                      shownShareID != nil || store.recipeShareManager.pendingRecipeShares.isEmpty else { return nil }
                // While one is on screen it is the only answer, so the next waits for this sheet to close.
                let waiting = store.recipeShareManager.pendingWorkoutShares
                guard let shown = shownShareID else { return waiting.first }
                return waiting.first { $0.id == shown }
            },
            set: { newValue in
                // SwiftUI also writes nil when another sheet suppresses this one. Only the person's own
                // swipe, with nothing holding it back, drops the share.
                guard newValue == nil, !isHeldBack, let shown = shownShareID else { return }
                store.recipeShareManager.dismissWorkoutShare(id: shown)
            }
        )
    }

    private func handleDismiss() {
        shownShareID = nil
        onDismiss()
    }
}

/// One received workout in the friend's review. The share stays queued while the "added" line shows, since
/// the sheet is presented off the queue, and leaves it when the review closes or goes away.
private struct ReceivedWorkoutShareReview: View {
    let share: PendingProximityWorkoutShare
    let store: FernletStore
    /// Read once: the packet was checked when it arrived, and reading it checks its hash again.
    @State private var packet: WorkoutPlanExchangePacket?
    @State private var wasAdded = false

    init(share: PendingProximityWorkoutShare, store: FernletStore) {
        self.share = share
        self.store = store
        _packet = State(initialValue: FernletStore.sharedWorkoutPacket(in: share))
    }

    var body: some View {
        if let packet {
            let sender = store.receivedShareSender(of: share)
            FriendWorkoutReviewSheet(
                packet: packet, suggestedDayKey: nil, sender: sender, store: store,
                onAdded: {
                    wasAdded = true
                    return true
                },
                onClosed: drop,
                onBlock: { store.blockProximityPeer(signingPublicKey: $0, shownName: sender.name) }
            )
            // Added, then covered by another sheet before it closed: it must not come back to be added twice.
            .onDisappear { if wasAdded { drop() } }
        } else {
            Color.clear.onAppear(perform: drop)
        }
    }

    private func drop() {
        store.recipeShareManager.dismissWorkoutShare(id: share.id)
    }
}
