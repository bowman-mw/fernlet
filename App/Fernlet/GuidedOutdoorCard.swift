//
//  GuidedOutdoorCard.swift
//  Fernlet
//
//  A guided workout outdoors on its Live Activity (hike Live Activity step 6, 2027-01-01): how far it has gone and
//  climbed, beside the part being done. The numbers are the runner's own (`FernletStore.guidedOutdoorProgress`, the
//  director's settled climb) and are on the card exactly when the runner's distance line has a distance.
//
//  They live in memory only: in `GuidedOutdoorDirector` and its recorder. Nothing here writes them to the run's
//  app-group file, to UserDefaults or to disk, and the card never carries a place, a name or a piece of the line.
//  The card is `WorkoutLiveActivity`; its update is `GuidedWorkoutActivityBridge`.
//

import Foundation

/// The rules for a guided workout outdoors' numbers on its card, all pure: what the card carries, the words it shows
/// for them, and when a new reading may redraw it.
///
/// The words are the walk card's (``WalkCardText``) and the pacing is the walk card's (``WalkCardRule/minimumGap``),
/// so the two cards read alike and are redrawn alike.
enum GuidedOutdoorCardRule {
    /// What the card carries for the runner's `progress`: the metres so far, the settled `climb` (nil until the
    /// heights can be trusted; never a descent) and the units. Nil unless the runner's distance line has a distance:
    /// indoors, before the first good reading, with Precise Location off, off a measured part, and with no trace.
    ///
    /// A number that is not finite is never shown: such a distance carries nothing, such a climb (or one below zero)
    /// is left out.
    static func numbers(progress: GuidedOutdoorProgress?, climb: Double?, imperial: Bool) -> WorkoutRunOutdoor? {
        guard case .metres(let metres)? = progress, metres.isFinite else { return nil }
        let up = climb.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        return WorkoutRunOutdoor(metres: max(metres, 0), up: up, imperial: imperial)
    }

    /// Everything of `numbers` a person can read on the card, in one fixed order: the distance and the climb as
    /// ``WalkCardText`` words them ("" for a climb not known yet). Empty when the card shows no distance.
    static func shown(_ numbers: WorkoutRunOutdoor?, locale: Locale) -> [String] {
        guard let numbers, let metres = numbers.metres else { return [] }
        let imperial = numbers.imperial ?? false
        return [WalkCardText.distance(metres: metres, imperial: imperial, locale: locale),
                WalkCardText.height(metres: numbers.up, imperial: imperial, locale: locale) ?? ""]
    }

    /// Whether a new reading alone should redraw the card with `next`, given the numbers the card shows now (`shown`)
    /// and when a reading last redrew it (`postedAt`, nil for never).
    ///
    /// Only when a text the card shows would change, and no sooner than ``WalkCardRule/minimumGap`` after the last
    /// redraw a reading caused. Numbers that go (the trace was dropped, Precise Location went) are never held back. A
    /// clock that went backwards does not hold a redraw.
    static func shouldPost(_ next: WorkoutRunOutdoor?, over shown: WorkoutRunOutdoor?, postedAt: Date?, now: Date,
                           locale: Locale) -> Bool {
        let words = Self.shown(next, locale: locale)
        guard words != Self.shown(shown, locale: locale) else { return false }
        guard !words.isEmpty, let postedAt else { return true }
        let waited = now.timeIntervalSince(postedAt)
        return waited < 0 || waited >= WalkCardRule.minimumGap
    }
}

/// Remembers what the workout card last showed of a workout outdoors, and when a reading last redrew it, so readings
/// redraw it by ``GuidedOutdoorCardRule`` and no more often.
///
/// In memory only, like the numbers themselves. Moves of the run (a set, a part, pause, resume) are not paced: they
/// redraw the card at once and only report here what they sent (``sent(_:)``).
@MainActor
final class GuidedOutdoorCardPacer {
    /// The time now; redraws are paced by it, not by the readings' own times, which can arrive late.
    private let clock: () -> Date
    /// The person's locale, asked at each use.
    private let locale: () -> Locale
    /// The numbers the last update of the card carried; nil when it showed no distance.
    private(set) var shown: WorkoutRunOutdoor?
    /// When a reading last redrew the card; nil before the first, and again once the card shows no distance.
    private(set) var readingPostedAt: Date?

    /// A pacer on the system's clock and locale, unless given others.
    init(clock: @escaping () -> Date = { Date() }, locale: @escaping () -> Locale = { Locale.current }) {
        self.clock = clock
        self.locale = locale
    }

    /// An update of the card went out with `numbers`, whatever caused it. With no distance on the card the next
    /// first distance is not held back.
    func sent(_ numbers: WorkoutRunOutdoor?) {
        shown = numbers
        if numbers?.isDrawn != true { readingPostedAt = nil }
    }

    /// Whether a new reading should redraw the card with `next` now (``GuidedOutdoorCardRule/shouldPost(_:over:postedAt:now:locale:)``).
    /// A yes counts as that redraw: the next is paced from it.
    func readingRedraws(_ next: WorkoutRunOutdoor?) -> Bool {
        let now = clock()
        guard GuidedOutdoorCardRule.shouldPost(next, over: shown, postedAt: readingPostedAt, now: now,
                                               locale: locale()) else { return false }
        readingPostedAt = now
        return true
    }
}

extension FernletStore {
    /// How far the guided workout outdoors `state` has gone and climbed, as its card carries it now: the runner's own
    /// distance (``guidedOutdoorProgress(for:)``), the director's settled climb, and the app's units
    /// (``WorkoutMeasurementEntry/usesImperial``).
    ///
    /// Nil whenever the runner's distance line has no distance, and always for a run that is done or that the Apple
    /// Watch carries. Reading it never starts location and writes nothing.
    func guidedOutdoorNumbers(for state: GuidedWorkoutRunState) -> WorkoutRunOutdoor? {
        guard !state.isDone, !state.isCarriedByWatch else { return nil }
        return GuidedOutdoorCardRule.numbers(progress: guidedOutdoorProgress(for: state), climb: guidedOutdoor.climbed,
                                             imperial: WorkoutMeasurementEntry.usesImperial)
    }

    /// ``guidedOutdoorNumbers(for:)`` for an update of the card that is about to go out, which the pacer is told of.
    func takeGuidedOutdoorNumbers(for state: GuidedWorkoutRunState) -> WorkoutRunOutdoor? {
        let numbers = guidedOutdoorNumbers(for: state)
        guidedOutdoorCard.sent(numbers)
        return numbers
    }

    /// A reading came, or the trace or the permission went, with no move of the run: redraws the card when
    /// ``GuidedOutdoorCardRule`` says so. Nothing for a run indoors, one that is done, and one the Apple Watch carries.
    func guidedOutdoorCardMayHaveChanged() {
        guard let state = guidedRunState, state.outdoor != nil, !state.isDone, !state.isCarriedByWatch else { return }
        guard guidedOutdoorCard.readingRedraws(guidedOutdoorNumbers(for: state)) else { return }
        syncGuidedCard(state)
    }

    /// Lends `memory` this store's reader, so a Lock Screen button's update carries the distance and climb too. Called
    /// once the store is ready (``activateWidgetBridge()``); the closure holds the store weakly. With no `memory`
    /// given it is the one the intents ask (``GuidedWorkoutCardMemory/shared``).
    func lendGuidedCardNumbers(to memory: GuidedWorkoutCardMemory? = nil) {
        let memory = memory ?? .shared
        memory.outdoor = { [weak self] state in self?.takeGuidedOutdoorNumbers(for: state) }
    }
}
