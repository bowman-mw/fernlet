// WalkLiveActivityController.swift
// Fernlet (app target only: REQUESTS the walk's Live Activity).
//
// The walk card's life (hike Live Activity step 4, 2026-12-31): it starts with a walk on the World map, follows
// the walk's readings through `WalkCardRule`, says "Walk done" for half an hour once the walk is over, and goes
// at once when what it shows is no longer the person's to see. The card itself is `WalkLiveActivity`; its numbers
// are `WalkCardState`. Nothing here ticks: the time runs by itself on the card, and there is no push.

import ActivityKit
import FernletFoundation
import Foundation

/// Where ``WalkLiveActivityController`` puts the walk card: the system's Live Activities in the app, a recorder in
/// tests.
@MainActor
protocol WalkActivitySink: AnyObject {
    /// Shows a new card in place of any walk card there is. Nothing when Live Activities are off.
    func show(_ attributes: WalkActivityAttributes, _ content: ActivityContent<WalkActivityAttributes.ContentState>)
    /// Redraws the card.
    func update(_ content: ActivityContent<WalkActivityAttributes.ContentState>)
    /// Ends the card with `content`, which stays on the Lock Screen until `leaves`.
    func finish(_ content: ActivityContent<WalkActivityAttributes.ContentState>, leaves: Date)
    /// Takes every walk card down now, a "Walk done" one too.
    func removeAll()
    /// Takes down the cards that still say a walk records; a "Walk done" card keeps its half hour.
    func removeWalking()
}

/// The walk card's start, updates and end, for ``FernletStore``'s map walks.
///
/// - **Start:** ``start(_:)`` with the walk, in a decoy too (a decoy's walk has its own card, owner's pick 10).
/// - **Update:** ``update(_:)`` with each reading; `WalkCardRule` decides which of them redraw the card.
/// - **End:** ``finish(_:)`` shows the logged numbers for `WalkCardRule.doneStays`, whether the person ended the walk
///   or it ended by itself. ``remove()`` takes the card down at once: a decoy's edge, delete everything, and a guided
///   run outdoors that takes over.
/// - **Launch:** ``removeOrphans(besides:)`` takes down a card an earlier launch left recording.
///
/// After ``remove()`` nothing is shown again until the next ``start(_:)``, even if the recorder goes on.
@MainActor
final class WalkLiveActivityController {
    /// Where the card goes.
    private let sink: any WalkActivitySink
    /// The time now; the system's redraws are paced by it, not by the readings' own times, which can arrive late.
    private let clock: () -> Date
    /// The person's locale, asked at each use.
    private let locale: () -> Locale
    /// The snapshot the card shows, when it was sent and its units; nil while no walk has a card.
    private var posted: (state: WalkActivityAttributes.ContentState, at: Date, imperial: Bool)?

    /// A controller over the system's Live Activities, unless given another sink, clock or locale.
    init(sink: any WalkActivitySink = SystemWalkActivitySink(), clock: @escaping () -> Date = { Date() },
         locale: @escaping () -> Locale = { Locale.current }) {
        self.sink = sink
        self.clock = clock
        self.locale = locale
    }

    /// Shows the card of the walk `recorder` just started; nothing when it records none.
    func start(_ recorder: WorldWalkRecorder) {
        guard let started = recorder.started else { return }
        let imperial = WorkoutMeasurementEntry.readsImperial(locale())
        let state = Self.snapshot(of: recorder)
        let now = clock()
        posted = (state, now, imperial)
        sink.show(WalkCardState.attributes(started: started, imperial: imperial), Self.content(state, posted: now))
    }

    /// Redraws the card from `recorder` when `WalkCardRule` says so.
    ///
    /// Within the rule's least gap nothing could be sent, so the line isn't measured at all: a long walk's has
    /// thousands of points, and readings come every few seconds.
    func update(_ recorder: WorldWalkRecorder) {
        guard recorder.isRecording, let shown = posted else { return }
        let now = clock()
        let waited = now.timeIntervalSince(shown.at)
        guard waited < 0 || waited >= WalkCardRule.minimumGap else { return }
        let next = Self.snapshot(of: recorder)
        guard WalkCardRule.shouldPost(next, over: shown.state, postedAt: shown.at, now: now, imperial: shown.imperial,
                                      locale: locale()) else { return }
        posted = (next, now, shown.imperial)
        sink.update(Self.content(next, posted: now))
    }

    /// Shows "Walk done" with `walk`'s logged numbers; a walk with nothing to log (nil) has its card taken down.
    /// Nothing when the walk has no card any more.
    func finish(_ walk: WorldWalkRecorder.Walk?) {
        guard posted != nil else { return }
        guard let walk else {
            remove()
            return
        }
        posted = nil
        let now = clock()
        sink.finish(Self.content(WalkCardState.done(walk), posted: now), leaves: now.addingTimeInterval(WalkCardRule.doneStays))
    }

    /// Takes the card down now, and any "Walk done" card with it.
    func remove() {
        posted = nil
        sink.removeAll()
    }

    /// Takes down a card an earlier launch left recording; nothing while `recorder` records, since the card is its.
    func removeOrphans(besides recorder: WorldWalkRecorder) {
        guard !recorder.isRecording else { return }
        posted = nil
        sink.removeWalking()
    }

    /// The card's snapshot of a walk that records.
    private static func snapshot(of recorder: WorldWalkRecorder) -> WalkActivityAttributes.ContentState {
        WalkCardState.walking(points: recorder.points, liveClimb: recorder.liveClimb, kind: recorder.kind)
    }

    /// `state` as the system takes it, stale when the rule says.
    private static func content(_ state: WalkActivityAttributes.ContentState,
                                posted: Date) -> ActivityContent<WalkActivityAttributes.ContentState> {
        ActivityContent(state: state, staleDate: WalkCardRule.staleDate(posted: posted, phase: state.phase))
    }
}

/// The system's Live Activities, and only the walk's kind of them: a workout's or a cook's card is never touched.
///
/// Each call lists the cards there are as it is made, so a card taken down never takes a later walk's with it.
@MainActor
final class SystemWalkActivitySink: WalkActivitySink {
    /// Nothing to set up. `nonisolated`, so it can be a default argument.
    nonisolated init() {}

    func show(_ attributes: WalkActivityAttributes, _ content: ActivityContent<WalkActivityAttributes.ContentState>) {
        LiveActivityStarter.start(WalkCardOpening(content: content), attributes: attributes)
    }

    func update(_ content: ActivityContent<WalkActivityAttributes.ContentState>) {
        for card in Activity<WalkActivityAttributes>.activities {
            Task { await card.update(content) }
        }
    }

    func finish(_ content: ActivityContent<WalkActivityAttributes.ContentState>, leaves: Date) {
        for card in Activity<WalkActivityAttributes>.activities {
            Task { await card.end(content, dismissalPolicy: .after(leaves)) }
        }
    }

    func removeAll() {
        for card in Activity<WalkActivityAttributes>.activities {
            Task { await card.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func removeWalking() {
        for card in Activity<WalkActivityAttributes>.activities where card.content.state.phase == .walking {
            Task { await card.end(nil, dismissalPolicy: .immediate) }
        }
    }
}

/// A walk card's first snapshot, as ``LiveActivityStarter`` asks for one.
private struct WalkCardOpening: LiveActivityRunReflectable {
    /// The walk's kind of Live Activity.
    typealias Attributes = WalkActivityAttributes
    /// The snapshot and its stale date.
    let content: ActivityContent<WalkActivityAttributes.ContentState>

    var contentState: WalkActivityAttributes.ContentState { content.state }
    /// A card opens with its walk, never at its end.
    var isTerminal: Bool { false }

    func staleDate(postedAt: Date) -> Date {
        content.staleDate ?? postedAt.addingTimeInterval(WalkCardRule.staleAfter)
    }
}
