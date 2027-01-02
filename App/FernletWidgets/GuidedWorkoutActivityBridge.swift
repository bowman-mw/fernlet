// GuidedWorkoutActivityBridge.swift
// FernletWidgets  —  compiled into BOTH the Fernlet app target AND the FernletWidgets extension.
//
// The one place that pushes a GuidedWorkoutRunState onto the live workout activity, shared by the app
// (in-app transitions) and the App Intents (Lock Screen buttons). Both run in the APP process, so
// enumerating `Activity<WorkoutActivityAttributes>.activities` and calling `update`/`end` is valid
// from either — and going through this single seam keeps the two drivers byte-for-byte consistent.
//
// Requesting a NEW activity stays app-only (WorkoutLiveActivityController), because only the app ever
// starts a workout; this bridge only ever updates or ends the one already on screen.

import ActivityKit
import Foundation

/// The single seam that reflects a ``GuidedWorkoutRunState`` onto the live workout activity —
/// updating it while the workout is live and ending it on `.done`.
///
/// Shared by both drivers that run in the APP process: the in-app guided sheet (via `FernletStore`)
/// and the App Intents (``GuidedWorkoutIntentRunner``, behind the Lock Screen buttons). Funneling
/// both through one namespace keeps their activity updates byte-for-byte consistent. It enumerates
/// ONLY `Activity<WorkoutActivityAttributes>`, so it never touches a live cooking activity.
/// Requesting a NEW activity is deliberately out of scope — only the app
/// (`WorkoutLiveActivityController`) ever starts a workout; this bridge only updates or ends what is
/// already on screen. Stateless enum of async statics; safe to call from any task.
enum GuidedWorkoutActivityBridge {

    /// Reflect the run state onto the live activity: update while the workout is live, end (immediate
    /// dismissal) once it reaches `.done`. No-op when nothing is on screen.
    static func sync(to state: GuidedWorkoutRunState) async {
        await sync(to: state, zone: nil)
    }

    /// Reflect the run state with the app's additions: the same update (or end) as ``sync(to:)``, with
    /// `zone` — the live heart-rate reading against the segment's target, from `GuidedZoneDirector` — in
    /// place of the run's talk-test zone (a nil `zone` keeps the run's own), and with `alert`, when there
    /// is one, making the card alert as the update lands (roadmap N118: the rest's end, sent by the app's
    /// own timer while a workout session keeps Fernlet running).
    ///
    /// App-only in practice: only the app process reads a heart rate or times a rest's end. The Lock Screen
    /// intents keep calling ``sync(to:)``, so a tap there shows the talk test until the app's next reading
    /// lands, and never alerts.
    static func sync(
        to state: GuidedWorkoutRunState,
        zone: WorkoutActivityAttributes.ContentState.Zone?,
        alert: AlertConfiguration? = nil
    ) async {
        guard !state.isTerminal else {
            await LiveActivityReflector.sync(to: state)
            return
        }
        let now = Date()
        let update = ActivityContent(state: content(for: state, zone: zone, at: now), staleDate: state.staleDate(postedAt: now))
        for activity in Activity<WorkoutActivityAttributes>.activities {
            await activity.update(update, alertConfiguration: alert)
        }
    }

    /// The snapshot posted for `state` at `now`: the run's own (``GuidedWorkoutRunState/contentState``),
    /// `zone` laid over its zone when there is one, and ``WorkoutActivityAttributes/ContentState/restIsOver``
    /// set once the rest's timer has run out. Every update goes through here, so whichever driver posts
    /// after the rest's end (the app's timer, a weight pick, a heart-rate reading) says the same thing.
    static func content(
        for state: GuidedWorkoutRunState,
        zone: WorkoutActivityAttributes.ContentState.Zone?,
        at now: Date
    ) -> WorkoutActivityAttributes.ContentState {
        var content = state.contentState
        if let zone { content.zone = zone }
        if state.isRestOver(at: now) { content.restIsOver = true }
        return content
    }

    /// End every live workout activity immediately (used on finish, abandon, and stale cleanup).
    static func end() async {
        await LiveActivityReflector.end(WorkoutActivityAttributes.self)
    }
}
