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
///
/// Two things on the card are never in the run state, because they are never written to its app-group file: the live
/// heart-rate cue and, outdoors, the distance and climb. The app hands both over with each update
/// (``sync(to:zone:outdoor:)``); a Lock Screen button's update asks the app's memory for the distance and climb
/// (``GuidedWorkoutCardMemory``), so a tap there never takes them off the card.
enum GuidedWorkoutActivityBridge {

    /// Reflect the run state onto the live activity: update while the workout is live, end (immediate
    /// dismissal) once it reaches `.done`. No-op when nothing is on screen.
    ///
    /// The Lock Screen intents' update. It carries the distance and climb of a workout outdoors as the app's memory
    /// has them for `state` at this moment (``GuidedWorkoutCardMemory``), and the run's own zone (the talk test): only
    /// the app's next reading brings a live heart rate back.
    static func sync(to state: GuidedWorkoutRunState) async {
        await sync(to: state, zone: nil, outdoor: GuidedWorkoutCardMemory.shared.outdoor?(state))
    }

    /// Reflect the run state with what only the app holds laid over it: the same update (or end) as
    /// ``sync(to:)``, with `zone` (the live heart-rate reading against the segment's target, from
    /// `GuidedZoneDirector`) in place of the run's talk-test zone, with `outdoor` (how far a workout outdoors has
    /// gone and climbed, `FernletStore.guidedOutdoorNumbers(for:)`), and with `alert`, when there is one, making
    /// the card alert as the update lands (roadmap N118: the rest's end, sent by the app's own timer while a
    /// workout session keeps Fernlet running). A nil `zone` keeps the run's own; a nil `outdoor` shows no distance.
    ///
    /// App-only in practice: only the app process reads a heart rate or a location, or times a rest's end. The
    /// Lock Screen intents keep calling ``sync(to:)``, so a tap there shows the talk test until the app's next
    /// reading lands, and never alerts.
    static func sync(
        to state: GuidedWorkoutRunState,
        zone: WorkoutActivityAttributes.ContentState.Zone?,
        outdoor: WorkoutActivityAttributes.ContentState.Outdoor?,
        alert: AlertConfiguration? = nil
    ) async {
        guard !state.isTerminal else {
            await LiveActivityReflector.sync(to: state)
            return
        }
        let now = Date()
        let update = ActivityContent(state: content(for: state, zone: zone, outdoor: outdoor, at: now),
                                     staleDate: state.staleDate(postedAt: now))
        for activity in Activity<WorkoutActivityAttributes>.activities {
            await activity.update(update, alertConfiguration: alert)
        }
    }

    /// The snapshot posted for `state` at `now`: ``snapshot(of:zone:outdoor:)``, with
    /// ``WorkoutActivityAttributes/ContentState/restIsOver`` set once the rest's timer has run out. Every update
    /// goes through here, so whichever driver posts after the rest's end (the app's timer, a weight pick, a
    /// heart-rate reading, a new distance) says the same thing.
    static func content(
        for state: GuidedWorkoutRunState,
        zone: WorkoutActivityAttributes.ContentState.Zone?,
        outdoor: WorkoutActivityAttributes.ContentState.Outdoor? = nil,
        at now: Date
    ) -> WorkoutActivityAttributes.ContentState {
        var content = snapshot(of: state, zone: zone, outdoor: outdoor)
        if state.isRestOver(at: now) { content.restIsOver = true }
        return content
    }

    /// The card's snapshot of `state` with `zone` and `outdoor` laid over it, before the clock is asked. Pure. Only
    /// a distance that can be drawn is carried, so a card without one has no `outdoor` key at all.
    static func snapshot(of state: GuidedWorkoutRunState, zone: WorkoutActivityAttributes.ContentState.Zone?,
                         outdoor: WorkoutActivityAttributes.ContentState.Outdoor?) -> WorkoutActivityAttributes.ContentState {
        var content = state.contentState
        if let zone { content.zone = zone }
        content.outdoor = outdoor?.isDrawn == true ? outdoor : nil
        return content
    }

    /// End every live workout activity immediately (used on finish, abandon, and stale cleanup).
    static func end() async {
        await LiveActivityReflector.end(WorkoutActivityAttributes.self)
    }
}

/// The way from a Lock Screen button's update to the numbers that only the app's memory holds.
///
/// A guided workout outdoors' distance and climb are never in the run's app-group file, in UserDefaults or on disk,
/// so the intents, which read the run from that file, cannot carry them. They run in the app's process, though: the
/// store lends this its reader once (`FernletStore.lendGuidedCardNumbers(to:)`), and ``GuidedWorkoutActivityBridge``
/// asks it at each of their updates. Nothing is kept here but that closure. It is nil in the widget extension and
/// before the store is ready, and the card then shows no distance until the app's next update.
@MainActor
final class GuidedWorkoutCardMemory {
    /// The one the Lock Screen intents ask.
    static let shared = GuidedWorkoutCardMemory()

    /// How far the workout outdoors has gone and climbed, for the run as the button left it; nil when the card
    /// should show no distance.
    var outdoor: (@MainActor (GuidedWorkoutRunState) -> WorkoutRunOutdoor?)?

    /// A memory nobody has lent anything to.
    init() {}
}
