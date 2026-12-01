// CookingLiveActivityIntents.swift
// FernletWidgets  —  compiled into BOTH the Fernlet app target AND the FernletWidgets extension.
//
// The interactive Live Activity "Next" button for cooking mode, plus the Siri / Shortcuts voice path
// for messy-hands cooking ("next step" / "repeat step"). A `LiveActivityIntent` runs in the APP's
// process — the widget renders the button, but the system executes `perform()` in the app (resuming or
// cold-launching it in the background as needed). So these advance the shared app-group CookingRunState
// and push it onto the activity directly, with NO dependency on any live in-app state: read the run
// from the group, apply the pure transition, write it back, and update/end the activity. The app
// reconciles that same file on its next foreground (FernletStore.reconcileCookingRunFromAppGroup) to
// keep the in-app cooking walker in step.
//
// A `LiveActivityIntent` is also an `AppIntent`, so these same two types are surfaced to Siri /
// Spotlight with natural phrasing via FernletShortcuts (the a75e839 App Intents pattern) — one type,
// two invocation surfaces (the Lock Screen button and the voice phrase).

import ActivityKit
import AppIntents
import Foundation

extension Notification.Name {
    /// Posted in the APP's process the instant a cooking App Intent (Live Activity "Next" / Siri "next
    /// step" / "repeat step") writes the advanced run to the app group. `LiveActivityIntent.perform`
    /// runs in-process but mutates only the file + activity — nothing tells `FernletStore`, so the in-app
    /// walker would only catch up on the next scenePhase `.active` reconcile, and an in-app "Next" landing
    /// before that reconcile writes stale in-memory state over the file, discarding the intent's advance.
    /// The store observes this to reconcile IMMEDIATELY after the write, closing that window. Harmless in
    /// the widget process (no observer there).
    static let cookingRunAdvancedByIntent = Notification.Name("MBO.Fernlet.cookingRunAdvancedByIntent")
}

/// "Next" — advances to the next step, or finishes the cook when already on the last step.
///
/// The exact pattern the guided workout uses for "Done set": mutate the shared app-group state,
/// reflect it onto the activity. Invoked by the Live Activity button and by "Hey Siri, next step in
/// Fernlet"; the system runs `perform()` in the app's process via ``CookingIntentRunner``.
struct NextCookingStepIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Next cooking step"
    static let description = IntentDescription("Moves to the next step of the recipe you're cooking.")
    // Advance in the background — no need to bring the app forward for a step transition.
    static let supportedModes: IntentModes = [.background]

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = await CookingIntentRunner.advance()
        return .result(dialog: CookingIntentRunner.advanceDialog(for: outcome))
    }
}

/// "Repeat step" — restarts the current step's passive timer without changing which step you're on.
///
/// The voice equivalent of tapping the in-app "Reset timer" and starting it again, so a cook whose
/// hands are busy can re-fire the countdown without touching the phone. A step with no timer changes
/// nothing and says so. Executed in the app's process via ``CookingIntentRunner``.
///
/// Both cooking intents return `ProvidesDialog` (state-map `cooking-run#3`, 2026-12-01): a Siri "next
/// step" that landed on no cook, a finished cook or a failed write used to sound exactly like success.
struct RepeatCookingStepIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Repeat cooking step"
    static let description = IntentDescription("Restarts the timer on the current cooking step.")
    static let supportedModes: IntentModes = [.background]

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = await CookingIntentRunner.repeatStep()
        return .result(dialog: CookingIntentRunner.repeatDialog(for: outcome))
    }
}

/// Shared transition applier for the two cooking intents.
///
/// Reads → mutates → writes the app-group run state via ``CookingRunStateStore``, posts
/// `.cookingRunAdvancedByIntent` so the in-app walker reconciles immediately, then reflects the
/// result onto the activity through ``CookingActivityBridge``. Guarded so a tap that races the app's
/// own transition — or one that lands after the cook finished — changes nothing.
///
/// Every entry point returns what it actually did, the guided runner's shape
/// (`GuidedWorkoutIntentRunner.Outcome`): a Lock Screen button can swallow a no-op, but the same
/// intents answer Siri, where a silent no-op is indistinguishable from success. The caller turns the
/// outcome into the spoken line (owner, 2026-12-01: "next step" reads the new step aloud).
enum CookingIntentRunner {

    /// What one "Next" actually did.
    enum AdvanceOutcome: Hashable {
        /// The cursor moved and was persisted: the new step's 1-based number, the step count, and
        /// its text, which Siri reads aloud.
        case advanced(stepNumber: Int, stepCount: Int, text: String)
        /// The last step was done: the cook is finished (the app then offers to log it).
        case finished(recipeName: String)
        /// No cooking run is in the app group.
        case noRunInProgress
        /// The run in the app group had already finished.
        case alreadyFinished(recipeName: String)
        /// The transition was computed but the app-group write did not land, so nothing moved.
        case notSaved
    }

    /// What one "Repeat step" actually did.
    enum RepeatOutcome: Hashable {
        /// The current step's timer restarted for its full length, in seconds.
        case restarted(seconds: Int)
        /// The current step has no timer, so nothing changed.
        case noTimer
        /// No cooking run is in the app group.
        case noRunInProgress
        /// The run in the app group had already finished.
        case alreadyFinished(recipeName: String)
        /// The restart was computed but the app-group write did not land.
        case notSaved
    }

    /// Advance the shared run one step (finishing it on the last step) and reflect the result onto
    /// the activity. Changes nothing when there is no run or it already finished.
    ///
    /// - Parameter directory: Defaults to nil → the real app-group container. A test passes a temp
    ///   dir so the intent path and the `FernletStore` under test share one isolated file, off the
    ///   process-wide real one.
    @discardableResult
    static func advance(directory: URL? = nil) async -> AdvanceOutcome {
        let store = CookingRunStateStore(directory: directory)
        guard var state = store.read() else { return .noRunInProgress }
        guard !state.isFinished else { return .alreadyFinished(recipeName: state.recipeName) }
        state.advance()
        guard await apply(state, store: store) else { return .notSaved }
        if state.isFinished { return .finished(recipeName: state.recipeName) }
        return .advanced(stepNumber: state.stepNumber, stepCount: state.stepCount, text: state.currentStepText)
    }

    /// Restart the current step's passive timer (no cursor movement) and reflect the result onto the
    /// activity. A step with no positive duration changes nothing and reports ``RepeatOutcome/noTimer``.
    ///
    /// - Parameter directory: Same test seam as ``advance(directory:)``.
    @discardableResult
    static func repeatStep(directory: URL? = nil) async -> RepeatOutcome {
        let store = CookingRunStateStore(directory: directory)
        guard var state = store.read() else { return .noRunInProgress }
        guard !state.isFinished else { return .alreadyFinished(recipeName: state.recipeName) }
        guard let seconds = state.currentStep?.durationSeconds, seconds > 0 else { return .noTimer }
        state.startTimer(now: Date())
        guard await apply(state, store: store) else { return .notSaved }
        return .restarted(seconds: seconds)
    }

    /// The spoken result of a "Next".
    ///
    /// `LocalizedStringResource` literals, so each line is harvested into the string catalog (a
    /// `String` first would freeze it in English). `nonisolated` for the reason on
    /// `GuidedWorkoutIntentRunner.markSetDoneDialog(for:)`: `perform()` is nonisolated and both
    /// targets default to the main actor; the function is a pure `switch`.
    nonisolated static func advanceDialog(for outcome: AdvanceOutcome) -> IntentDialog {
        switch outcome {
        case let .advanced(number, count, text):
            return IntentDialog(LocalizedStringResource(
                "Step \(number) of \(count): \(text)",
                comment: "Siri's reply to 'next step' while cooking: the new step's number, the step count, then the step's own words, read aloud."))
        case let .finished(name):
            return IntentDialog(LocalizedStringResource(
                "That was the last step. Open Fernlet to log \(name).",
                comment: "Siri's reply when 'next step' finished the cook. The name is the recipe's; cooking never logs on its own."))
        case .noRunInProgress:
            return "Nothing's cooking right now, so there's no step to move to."
        case let .alreadyFinished(name):
            return Self.alreadyFinishedDialog(name)
        case .notSaved:
            return Self.notSavedDialog
        }
    }

    /// The spoken result of a "Repeat step". `nonisolated` for the reason on ``advanceDialog(for:)``.
    nonisolated static func repeatDialog(for outcome: RepeatOutcome) -> IntentDialog {
        switch outcome {
        case let .restarted(seconds):
            let length = Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
            return IntentDialog(LocalizedStringResource(
                "Timer restarted: \(length).",
                comment: "Siri's reply to 'repeat step' while cooking: the step's timer started again. The value is its length in words, e.g. '5 minutes'."))
        case .noTimer:
            return "This step has no timer to restart."
        case .noRunInProgress:
            return "Nothing's cooking right now, so there's no timer to restart."
        case let .alreadyFinished(name):
            return Self.alreadyFinishedDialog(name)
        case .notSaved:
            return Self.notSavedDialog
        }
    }

    /// "Next" or "Repeat step" spoken after the cook finished.
    private nonisolated static func alreadyFinishedDialog(_ name: String) -> IntentDialog {
        IntentDialog(LocalizedStringResource(
            "\(name) is already done. Open Fernlet to log it.",
            comment: "Siri's reply to a cooking command after the cook finished. The name is the recipe's."))
    }

    /// Either cooking command when the app-group write did not land.
    private nonisolated static var notSavedDialog: IntentDialog {
        "Couldn't update your cooking just now. Please try again in a moment."
    }

    /// Persists `state` and reflects it; false when the write did not land.
    private static func apply(_ state: CookingRunState, store: CookingRunStateStore) async -> Bool {
        // Persist first so a foreground reconcile that races the activity update still sees the new
        // state. On a finish the file is kept (marked `finished`) so the app can offer to log the
        // cook (`FernletStore.finishedCookingRunAwaitingLog`) and end any lingering activity.
        // R7: the file IS the shared truth. If the write did not land, do not tell the app to
        // reconcile to a state it cannot read, and leave the activity showing the step that is
        // genuinely on disk — the store has already logged the failure.
        guard store.write(state) else { return false }
        // Signal the app (same process) to reconcile its in-memory walker NOW that the file is durable,
        // rather than waiting for the next scenePhase round-trip — see `.cookingRunAdvancedByIntent`.
        NotificationCenter.default.post(name: .cookingRunAdvancedByIntent, object: nil)
        await CookingActivityBridge.sync(to: state)
        return true
    }
}
