//
//  GuidedRunReopen.swift
//  Fernlet
//
//  Puts the guided workout runner back on screen after iOS closed Fernlet mid-workout (owner,
//  2026-12-13: "the app closes out in the background while waiting for the rest time to finish").
//  The run itself always survived, in the app group; only the screen showing it was lost, because it
//  is view state. `ContentView` asks here once per launch, and whenever the workout's Lock Screen card
//  or its rest-over notification is tapped.
//

import SwiftUI
import FernletDomainModel

/// When the runner opens without a tap on "Resume workout".
///
/// Checked in `GuidedRunReopenTests`.
enum GuidedRunReopen {
    /// How long after the run's last move a launch still opens the runner by itself. Longer than any
    /// rest the runner allows; past it the person has most likely left the gym, so the Resume card
    /// waits for them instead of a full-screen workout.
    static let window: TimeInterval = 60 * 60

    /// Whether a fresh launch puts `run` back on screen: a live run moved within ``window``, not one
    /// the person closed for now, and never in a decoy session.
    static func opensAtLaunch(_ run: GuidedWorkoutRunState?, now: Date, isDecoy: Bool) -> Bool {
        guard let run, !run.isDone, run.closedForNow != true, !isDecoy else { return false }
        let lastMove = max(run.updatedAt, run.restEndsAt ?? run.updatedAt)
        return now.timeIntervalSince(lastMove) <= window
    }
}

extension FernletStore {
    /// The runner closed with "Close for now": the run goes on and its Resume card brings it back, but
    /// no launch opens it again by itself.
    func closeGuidedRunForNow() {
        editGuidedRun { $0.closedForNow = true }
    }

    /// The runner is on screen, so an earlier "Close for now" no longer stands.
    func guidedRunnerOpened() {
        guard guidedRunState?.closedForNow == true else { return }
        editGuidedRun { $0.closedForNow = nil }
    }

    /// The session to put back on screen now, or nil when nothing should open: the run as the app-group
    /// file has it, already showing or not. `tapped` is a tap on the run's own card, which always opens
    /// a live run; a launch follows ``GuidedRunReopen/opensAtLaunch(_:now:isDecoy:)``.
    func guidedSessionToReopen(tapped: Bool, now: Date = Date()) -> WorkoutProgram.SessionSuggestion? {
        reconcileGuidedRunFromAppGroup()
        guard !guidedRunCues.runnerOnScreen,
              tapped || GuidedRunReopen.opensAtLaunch(guidedRunState, now: now, isDecoy: duressSessionActive) else {
            return nil
        }
        return guidedSessionForResume()
    }
}

/// The runner over the whole app for a workout put back on screen, presented by the root.
struct ReopenedWorkoutCover: ViewModifier {
    var store: FernletStore
    @Binding var session: WorkoutProgram.SessionSuggestion?
    /// Runs once the runner has closed, so what waited behind it can open.
    let onClosed: () -> Void

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $session, onDismiss: onClosed) { session in
            GuidedWorkoutSheet(store: store, session: session, sessionsRemain: store.worldGuidedSessionsRemain(after: session))
        }
    }
}
