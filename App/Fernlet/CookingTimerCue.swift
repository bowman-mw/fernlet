//
//  CookingTimerCue.swift
//  Fernlet
//
//  The cooking step timer's background cue (state-map `cooking-run#2`, owner pick 2026-12-01).
//
//  The cooking screen signals a timer's end itself (haptic, the optional chime, a VoiceOver line), but
//  only from a view `Task` that cannot run while Fernlet is suspended, and the Live Activity just
//  shows 0:00 — so a phone locked on the counter stayed silent. The guided workout solved the same
//  problem with one pending local notification (`GuidedRunCues.swift`); this is its cooking twin:
//  the store reports every change of the run, and the scheduler keeps one "Timer's up" pending for the
//  running step timer's end. It never asks for permission. While the cooking screen is open its own
//  signal plays, and the delegate keeps the banner away (`FernletNotificationDelegate`).
//

import Foundation
import FernletUI
import FernletDomainModel

/// The cue's rules as pure functions of the run: when the background cue fires, and which sound it
/// carries. No clock, no store — checked in `CookingFoodStateGapsTests`.
enum CookingTimerCuePlan {
    /// The longest step timer a cue is filed for: the step's own ceiling (`RecipeStep.maxDurationSeconds`,
    /// two days since step tags), applied again to the app-group run state (written by the app AND the
    /// intents) so an absurd window files nothing.
    static let maxTimerWindow = TimeInterval(RecipeStep.maxDurationSeconds)

    /// When the background cue should fire for `run` at `now`: the running step timer's end, to the
    /// whole second, or nil when there is no live run, no timer, an inverted or non-finite window, an
    /// end already past, or a window past ``maxTimerWindow``.
    ///
    /// To the second (rounded down) because the app-group file stores dates to the second: the same
    /// timer read back by a reconcile must give the same date, or every reconcile would re-file the cue.
    static func fireDate(for run: CookingRunState?, now: Date) -> Date? {
        guard let run, !run.isFinished, let start = run.timerStartedAt, let end = run.timerEndsAt,
              start <= end, end.timeIntervalSinceReferenceDate.isFinite else { return nil }
        let remaining = end.timeIntervalSince(now)
        guard remaining > 0, remaining <= maxTimerWindow else { return nil }
        return Date(timeIntervalSinceReferenceDate: end.timeIntervalSinceReferenceDate.rounded(.down))
    }

    /// The sound the cue carries under the cooking switches: the in-app chime when "Timer sound" is
    /// on, the silent file when only haptics are (the system's notification haptic still plays), and
    /// nil when both are off — the same rule as the workout cue.
    static func notificationSound(for preferences: FernletFeedbackPreferences) -> String? {
        if preferences.soundsEnabled { return FernletSound.chime.fileName }
        return preferences.allowsHaptic(for: .timerEnded) ? GuidedRunCuePlan.silentNotificationSound : nil
    }
}

/// Keeps the cooking timer's one background notification in step with the run.
///
/// Owned by `FernletStore` (`cookingTimerCue`) and told about EVERY assignment of
/// `cookingRunState` — an in-app Start timer, a Siri "repeat step" reconcile, Next, Back, a finish,
/// Close, the wipe — through ``runChanged(to:)``.
///
/// **Invariants**
///
/// - *Only a running step timer files a cue.* Anything else cancels it (``CookingTimerCuePlan``).
/// - *The switches, then the system's.* Both cooking channels off ("Timer sound" off, app-wide
///   haptics off) files nothing, as the workout cue does.
/// - *Unchanged plan, no call.* A run change that keeps the same end and sound leaves the notification
///   center alone; the first change always runs, so a cue a previous process left pending is replaced.
/// - *In order.* Each replacement waits for the one before, so two quick moves can't land reversed.
@MainActor
final class CookingTimerCueScheduler {
    /// Replaces the pending cue: when it fires (nil removes it) and the sound file it carries.
    typealias Schedule = @MainActor (Date?, String?) async -> Void

    /// One request to the notification center, compared so an unchanged run does not repeat it.
    private struct Plan: Equatable {
        /// When the cue fires, or nil for none.
        let fireAt: Date?
        /// The sound it carries.
        let sound: String?
    }

    private let schedule: Schedule
    private let preferences: @MainActor () -> FernletFeedbackPreferences
    private let now: @MainActor () -> Date
    /// What the notification center was last asked; nil until the first change.
    private var scheduledPlan: Plan?
    private var scheduling: Task<Void, Never>?

    /// Creates a scheduler.
    ///
    /// - Parameters:
    ///   - schedule: Replaces the pending cue. Required: the cue's body is resolved for the user's term
    ///     of address, which only the store has.
    ///   - preferences: The cooking switches, read at every change (``CookingCuePreferences``).
    ///   - now: The clock.
    init(
        schedule: @escaping Schedule,
        preferences: @escaping @MainActor () -> FernletFeedbackPreferences = { CookingCuePreferences.current() },
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.schedule = schedule
        self.preferences = preferences
        self.now = now
    }

    /// Pending scheduling ends with the scheduler (the memory wall's ML1).
    isolated deinit {
        scheduling?.cancel()
    }

    /// The run changed (or went away): replace the background cue when what it should hold changed.
    func runChanged(to run: CookingRunState?) {
        let switches = preferences()
        let fireAt = switches.isSilent ? nil : CookingTimerCuePlan.fireDate(for: run, now: now())
        let plan = Plan(fireAt: fireAt, sound: CookingTimerCuePlan.notificationSound(for: switches))
        guard plan != scheduledPlan else { return }
        scheduledPlan = plan
        let previous = scheduling
        let schedule = schedule
        scheduling = Task {
            await previous?.value
            await schedule(plan.fireAt, plan.sound)
        }
    }

    /// Waits for every replacement started so far. A test seam.
    func settled() async {
        await scheduling?.value
    }
}
