//
//  GuidedRunIntentCueArmer.swift
//  Fernlet
//
//  State-map risk `guided-workout-run#0` (owner, 2026-12-01): the rest-over alert after a Lock Screen
//  "Done set" when Fernlet was fully closed.
//
//  The background rest-end / hold-end notification belongs to `GuidedRunCueDirector`, which the store
//  owns and tells about every change of the run. A Lock Screen tap (a `LiveActivityIntent`) runs in the
//  app's process, writes the advanced run to the app group and posts
//  `.guidedWorkoutRunAdvancedByIntent`; the store observes that and reconciles, which re-arms the
//  director. But the store is built by the launch loader in the scene's first task, and its observer
//  is registered from ContentView at store-ready — neither happens when the system cold-launches
//  Fernlet in the background only to run the intent. Nothing then armed the alert, and the rest ended
//  in silence.
//
//  This armer is registered once from `FernletApp.init()`, which does run on such a launch, and
//  bridges that window: on the intent's post it reads the run file and replaces the pending cue by the
//  director's own rules (`GuidedRunCuePlan`), worded in the term of address the run saved at its
//  start (`GuidedWorkoutRunState.addressRaw`), since the profile is not loaded. Once the store has
//  wired its own observer (`FernletStore.activateWidgetBridge()`), it hands over and does nothing
//  more, so the director stays the one owner of the cue while the app is loaded.
//

import AppServices
import FernletUI
import Foundation

/// Arms the guided runner's background cue for a Lock Screen move made while the store is not loaded
/// (state-map risk `guided-workout-run#0`).
///
/// **Invariants**
///
/// - *Same rules as the director.* The cue is ``GuidedRunCuePlan/backgroundCues(for:)`` of the run on
///   disk, none when the person's switches are all off, with ``GuidedRunCuePlan/notificationSound(for:)``.
///   No run, a finished run or a working step without a hold cancels the pending cue.
/// - *Only until the store takes over.* After ``storeTookOver()`` every post is ignored: the store's
///   reconcile tells its director, which owns the cue from then on.
/// - *Never asks for permission.* `NotificationService.replaceWorkoutCues` schedules only when
///   notifications are already allowed.
///
/// **Concurrency:** main-actor. Each replacement is chained behind the previous one, so two quick taps
/// cannot land out of order on the notification center.
@MainActor
final class GuidedRunIntentCueArmer {
    /// Replaces the pending background cue: the cues, their sound file, and the term of address their
    /// bodies are worded in.
    typealias Scheduler = @MainActor ([NotificationService.WorkoutCue], String?, TermOfAddress) async -> Void

    /// The process's armer, registered from `FernletApp.init()` and handed over by the store.
    static let shared = GuidedRunIntentCueArmer()

    private let directory: URL?
    private let center: NotificationCenter
    private let preferences: @MainActor () -> FernletFeedbackPreferences
    private let schedule: Scheduler
    private var observer: NSObjectProtocol?
    private var scheduling: Task<Void, Never>?
    /// True once the store's own observer is wired; the armer then ignores every post.
    private(set) var handedOver = false

    /// Creates an armer. Every dependency is injectable; the defaults are production.
    ///
    /// - Parameters:
    ///   - directory: The app-group directory the run file is read from; nil is the real container.
    ///   - center: Where `.guidedWorkoutRunAdvancedByIntent` is observed.
    ///   - preferences: The person's cue switches, read at each post.
    ///   - schedule: Replaces the pending cue; nil is `NotificationService.replaceWorkoutCues`.
    init(
        directory: URL? = nil,
        center: NotificationCenter = .default,
        preferences: @escaping @MainActor () -> FernletFeedbackPreferences = { WorkoutCuePreferences.current() },
        schedule: Scheduler? = nil
    ) {
        self.directory = directory
        self.center = center
        self.preferences = preferences
        self.schedule = schedule ?? { cues, sound, address in
            await NotificationService.replaceWorkoutCues(cues, soundFileName: sound, addressing: address)
        }
    }

    /// The pending scheduling and the observer end with the armer (the memory wall's ML1).
    isolated deinit {
        scheduling?.cancel()
        if let observer { center.removeObserver(observer) }
    }

    /// Starts observing the intents' post. Idempotent.
    func register() {
        guard observer == nil else { return }
        observer = center.addObserver(forName: .guidedWorkoutRunAdvancedByIntent, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.armFromFile() }
        }
    }

    /// The store's own observer is wired: from now on its director owns the cue.
    func storeTookOver() {
        handedOver = true
    }

    /// Replaces the pending cue with the one the run on disk calls for — unless the store has taken
    /// over. Called on each intent post.
    func armFromFile() {
        guard !handedOver else { return }
        let run = GuidedWorkoutRunStateStore(directory: directory).read()
        let switches = preferences()
        let cues = switches.isSilent ? [] : GuidedRunCuePlan.backgroundCues(for: run)
        let sound = GuidedRunCuePlan.notificationSound(for: switches)
        let address = GuidedRunCuePlan.termOfAddress(token: run?.addressRaw)
        let previous = scheduling
        let schedule = schedule
        scheduling = Task {
            await previous?.value
            await schedule(cues, sound, address)
        }
    }

    /// Waits for every replacement started so far. A test seam.
    func settled() async {
        await scheduling?.value
    }
}

extension GuidedRunCuePlan {
    /// The frozen token a run saves for `address` (``GuidedWorkoutRunState/addressRaw``): feminine, or
    /// masculine for anything else, as an unanswered profile reads.
    static func addressToken(for address: TermOfAddress) -> String {
        address == .feminine ? GuidedWorkoutRunState.AddressToken.feminine : GuidedWorkoutRunState.AddressToken.masculine
    }

    /// The term of address a run's saved token stands for; masculine for none (a run saved before
    /// the token existed) or an unknown one.
    static func termOfAddress(token: String?) -> TermOfAddress {
        token == GuidedWorkoutRunState.AddressToken.feminine ? .feminine : .masculine
    }
}
