//
//  GuidedRestAlerts.swift
//  Fernlet
//
//  The workout card alerts at a rest's end (roadmap N118, owner 2026-12-30: the "Rest's over" banner
//  opens the app, which is slow; the Live Activity card should alert instead).
//
//  A Live Activity alert rides an update, and a suspended app can send none. The owner's phone trial
//  (2027-01-01) settled how: while an iPhone workout session runs, iOS keeps Fernlet running with the
//  phone locked, on the Home Screen and inside other apps, and a timer in the app fired on time; with no
//  session the app was gone a few seconds after locking. Apple documents that background running only
//  for the watch, so the banner stays as the fallback everywhere.
//
//  - ``GuidedRestAlertDirector`` holds the gateway session's keep-awake claim for the length of a guided
//    workout this iPhone carries. The claim reads nothing and saves nothing: the session's workout is
//    always discarded, and heart rate is collected only under the zone director's own claim on the same
//    session (`HealthKitLiveHeartRateSource`, the one file that runs a session).
//  - The timer is the cue director's (`GuidedRunCues.swift`): it is re-armed on every change of the run,
//    so "Start next set" and −15 s / +15 s move it, and at the rest's end it posts the alerting update
//    and withdraws the banner's backstop.
//  - Never beside a workout the Apple Watch carries: the store hands both directors no run then.
//
//  The session starts only by the person's leave: "Heart rate during workouts" on and Fernlet's workout
//  sharing with Apple Health on — the same leave the heart-rate session has always needed. Without it,
//  with Live Activities off, or when the session is refused or fails, the banner is the cue, as before.
//

import ActivityKit
import Foundation
import AppServices
import FernletDomainModel
import FernletUI
import HealthKitGateway
import UIKit

/// The session that keeps the app running through a guided workout, as the rest alert needs it: one
/// claim, reading nothing.
///
/// The gateway's `HealthKitLiveHeartRateSource` is the production conformer; tests inject a fake.
/// Main-actor, like the director.
@MainActor
protocol RestAlertSessionSource: AnyObject {
    /// Whether this device has a Health store at all.
    var isAvailable: Bool { get }

    /// Takes the keep-awake claim on a session of `activity`, calling `onEnded` if the session stops by
    /// itself. Returns whether a session now runs.
    func keepAwake(activity: WorkoutActivityType, onEnded: @escaping @MainActor () -> Void) async -> Bool

    /// Lets go of the claim. Safe to call with nothing held.
    func stopKeepingAwake()
}

/// The gateway's HealthKit session is the production source.
extension HealthKitLiveHeartRateSource: RestAlertSessionSource {}

/// The rest alert's rules as pure functions.
enum GuidedRestAlertPlan {
    /// Whether `run` wants the keep-awake session: a live run (paused or not), a cue switch on (an alert
    /// with neither sound nor haptic would be nothing), Live Activities allowed, the person's "Heart rate
    /// during workouts" switch on, and Fernlet allowed to share workouts with Apple Health.
    /// `sharingAllowed` is asked last, and only when everything else holds — it reads the keychain-backed
    /// switches.
    static func wantsSession(
        run: GuidedWorkoutRunState?,
        cuesOn: Bool,
        cardsAllowed: Bool,
        switchOn: Bool,
        sourceAvailable: Bool,
        sharingAllowed: @MainActor () -> Bool
    ) -> Bool {
        guard let run, run.isWorking || run.isResting, cuesOn, cardsAllowed, switchOn, sourceAvailable else {
            return false
        }
        return sharingAllowed()
    }

    /// The card's alert for `card`, or nil for a quiet update: the banner's own two lines
    /// (`NotificationService.restEndedWords(addressing:)`), already in the person's language and term of
    /// address, so the card and the banner never say different things. The lines are handed over as they
    /// read, not as catalog keys: the string catalog already holds them under the notification's keys.
    static func alert(for card: GuidedRestEndCard, addressing address: TermOfAddress) -> AlertConfiguration? {
        guard case .alert(let sound) = card else { return nil }
        let words = NotificationService.restEndedWords(addressing: address)
        return AlertConfiguration(
            title: LocalizedStringResource(String.LocalizationValue(words.title)),
            body: LocalizedStringResource(String.LocalizationValue(words.body)),
            sound: .named(sound))
    }
}

/// Keeps Fernlet running through a guided workout so the workout card can alert at a rest's end: takes
/// the session's keep-awake claim as a run starts and lets it go the moment the run finishes, is
/// abandoned, is cleared or moves to the Apple Watch.
///
/// Owned by `FernletStore` (`guidedRestAlerts`) and told about every change of the run through
/// ``runChanged(to:)``, beside the cue and zone directors. The cue director asks ``isCovering`` at each
/// rest's end and is told through `coverChanged` when the answer moves.
///
/// **Invariants**
/// - *Only by the person's leave.* No claim without the "Heart rate during workouts" switch and Fernlet's
///   workout sharing (``GuidedRestAlertPlan/wantsSession(run:cuesOn:cardsAllowed:switchOn:sourceAvailable:sharingAllowed:)``).
/// - *Only for the length of the workout.* Claimed on a live run, let go when there is none.
/// - *Reads and saves nothing.* The claim collects no data; the gateway discards the session's workout.
/// - *Silent fallback.* A session that is refused or fails is not retried in that run; ``isCovering``
///   turns false and the banner is the cue again.
///
/// **Concurrency:** main-actor. One `Task` carries a start in flight; a stop that lands first bumps
/// ``generation`` so the start lets its claim go as it lands.
@MainActor
final class GuidedRestAlertDirector {
    private let source: any RestAlertSessionSource
    private let cuePreferences: @MainActor () -> FernletFeedbackPreferences
    private let switches: @MainActor () -> WorkoutZonePreferences
    private let sharingAllowed: @MainActor () -> Bool
    private let cardsAllowed: @MainActor () -> Bool
    private let isAppActive: @MainActor () -> Bool
    private let coverChanged: @MainActor () -> Void

    /// The run as of the last ``runChanged(to:)``.
    private var run: GuidedWorkoutRunState?
    /// Whether the session runs under this director's claim, so a rest's end can alert on the card.
    private(set) var isCovering = false
    /// A start in flight; no second start begins while it runs.
    private var startTask: Task<Void, Never>?
    /// Bumped by every stop, so a start that lands after it knows it is no longer wanted.
    private var generation = 0
    /// The run whose session was refused or failed: not retried until another run.
    private var failedRunID: UUID?

    /// Creates a director. Every dependency is injectable.
    ///
    /// - Parameters:
    ///   - source: The session; the store hands over the one the zone director reads heart rate from.
    ///   - cuePreferences: The runner's haptics and sounds switches.
    ///   - switches: The person's heart-rate switches.
    ///   - sharingAllowed: Whether Fernlet may share workouts with Apple Health right now.
    ///   - cardsAllowed: Whether Live Activities are allowed.
    ///   - isAppActive: Whether the app is in front; a session starts only then.
    ///   - coverChanged: Told when ``isCovering`` moves.
    init(
        source: any RestAlertSessionSource,
        cuePreferences: @escaping @MainActor () -> FernletFeedbackPreferences = { WorkoutCuePreferences.current() },
        switches: @escaping @MainActor () -> WorkoutZonePreferences = { WorkoutZonePreferences.current() },
        sharingAllowed: @escaping @MainActor () -> Bool,
        cardsAllowed: @escaping @MainActor () -> Bool = { ActivityAuthorizationInfo().areActivitiesEnabled },
        isAppActive: @escaping @MainActor () -> Bool = { UIApplication.shared.applicationState == .active },
        coverChanged: @escaping @MainActor () -> Void
    ) {
        self.source = source
        self.cuePreferences = cuePreferences
        self.switches = switches
        self.sharingAllowed = sharingAllowed
        self.cardsAllowed = cardsAllowed
        self.isAppActive = isAppActive
        self.coverChanged = coverChanged
    }

    /// The start in flight ends with the director (the memory wall's ML1).
    isolated deinit {
        startTask?.cancel()
    }

    /// The run changed (or went away): take or let go of the session's claim.
    ///
    /// A claim is TAKEN only with the app in front, for the zone director's reason: a Lock Screen tap can
    /// wake Fernlet in the background, and a session refused there would count as failed for the rest of
    /// the run. A held claim carries on in the background; that is its whole point.
    func runChanged(to state: GuidedWorkoutRunState?) {
        run = state
        let wanted = GuidedRestAlertPlan.wantsSession(
            run: state, cuesOn: !cuePreferences().isSilent, cardsAllowed: cardsAllowed(),
            switchOn: switches().liveHeartRate && failedRunID != state?.sessionID,
            sourceAvailable: source.isAvailable, sharingAllowed: sharingAllowed)
        if !wanted {
            stopSession()
        } else if isAppActive() {
            startIfNeeded(for: state)
        }
    }

    /// The person changed a switch the claim stands on: the run under way follows it from here.
    func switchesChanged() {
        runChanged(to: run)
    }

    /// Waits for a start in flight to land. A test seam, like the zone director's.
    func sessionStartSettled() async {
        await startTask?.value
    }

    /// The session stopped by itself: no retry in this run, and the banner is the cue again.
    func sessionEnded() {
        guard isCovering else { return }
        failedRunID = run?.sessionID
        setCovering(false)
    }

    /// Takes the claim for `state` unless it is held or being taken.
    private func startIfNeeded(for state: GuidedWorkoutRunState?) {
        guard let state, !isCovering, startTask == nil else { return }
        let ticket = generation
        let activity = GuidedZonePlan.sessionActivity(for: state)
        // The wait holds the source, not the director: a director let go mid-start is not pinned by it
        // (the memory wall), and the claim that lands afterwards is let go at once.
        let source = source
        startTask = Task { [weak self] in
            let began = await source.keepAwake(
                activity: activity, onEnded: { [weak self] in self?.sessionEnded() })
            guard let self else {
                if began { source.stopKeepingAwake() }
                return
            }
            self.startFinished(began: began, ticket: ticket)
        }
    }

    /// A start landed: keep the claim if it is still wanted, let it go if a stop came first, then catch up
    /// with the run.
    private func startFinished(began: Bool, ticket: Int) {
        startTask = nil
        guard began else {
            failedRunID = run?.sessionID
            return
        }
        guard ticket == generation else {
            source.stopKeepingAwake()
            runChanged(to: run)
            return
        }
        setCovering(true)
    }

    /// Lets go of the claim (and disowns any start in flight).
    private func stopSession() {
        guard isCovering || startTask != nil else { return }
        generation += 1
        guard isCovering else { return }
        source.stopKeepingAwake()
        setCovering(false)
    }

    /// Moves ``isCovering`` and says so when it changed.
    private func setCovering(_ covering: Bool) {
        guard covering != isCovering else { return }
        isCovering = covering
        coverChanged()
    }
}
