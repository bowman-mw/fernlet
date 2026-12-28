import FernletLook
import Observation
import SwiftUI
import CloudKitSync
import FernletDomainModel
import FernletFoundation
import FernletLock
import FernletScoring
import FernletUI

/// Abstraction over the "does this iCloud account already hold Fernlet data?" probe.
///
/// Conformers: `CloudKitDataService` (the real CloudKit query, via the retroactive conformance
/// below) and `MockExistingCloudDataDetector` (fixed answers for UI tests and previews).
/// ``OnboardingStorageChoiceView`` runs it before revealing the storage choices so a returning
/// user sees "Restore from iCloud" and the local-only warning instead of the fresh-install copy.
protocol ExistingCloudDataDetecting {
    /// - Returns: Counts of the account's existing Fernlet records, or nil when none were found.
    func detectExistingData() async throws -> ExistingDataSummary?
}

extension CloudKitDataService: ExistingCloudDataDetecting {}

// DEBUG-only: this double fabricates the answer the storage step keys its durable
// `cloudCopyKept` decision off, so in a shipping binary it must be ABSENT, not merely unreachable.
// Its only reference is `OnboardingCloudDataDetectorFactory.makeDetector`, itself inside `#if DEBUG`.
#if DEBUG
/// Test double for ``ExistingCloudDataDetecting`` that returns a canned summary without touching CloudKit.
///
/// Built by ``OnboardingCloudDataDetectorFactory`` when the UI-test launch environment asks for a
/// deterministic storage step — either "no existing data" or a summary assembled from env counts.
private struct MockExistingCloudDataDetector: ExistingCloudDataDetecting {
    var summary: ExistingDataSummary?

    func detectExistingData() async throws -> ExistingDataSummary? {
        summary
    }
}
#endif

/// Namespace for the `UserDefaults` keys onboarding writes and the rest of the app reads.
///
/// `FernletApp` keys the onboarding-vs-main-UI decision off `hasCompletedOnboardingKey`;
/// `lockSetupDeferredKey` records that the lock step was skipped so lockable features can prompt
/// for setup at first use instead of assuming a lock exists. ``DeferredLockSetupNudge`` is that
/// first-use prompt, and `progressPhotoLockNudgeAnsweredKey` is its one bit of memory.
enum OnboardingDefaults {
    static let hasCompletedOnboardingKey = "hasCompletedOnboarding"
    static let lockSetupDeferredKey = "lockSetupDeferred"
    /// `true` once the progress-photo lock-setup nudge has been answered — "Not now", or a lock set
    /// up from it — so it never shows again. Device-local UI memory: no content, no timestamps.
    static let progressPhotoLockNudgeAnsweredKey = "fernlet.progressPhotos.lockNudgeAnswered"
}

/// The first-use prompt a deferred onboarding lock step promises, on the one lockable surface that
/// keeps working without a lock: the progress-photo strip under Move.
///
/// `OnboardingDefaults.lockSetupDeferredKey` has said since it was written that lockable features
/// "can prompt for setup at first use" — and until this type nothing read it. The Private hub owes
/// no nudge (its gate will not open at all without a lock). The photo strip does, because it
/// deliberately keeps capture working with no lock: a user who tapped "Skip for now" could fill it
/// with body photos without ever hearing that the lock could cover them.
///
/// **When it is offered** — all three must hold: no lock is configured; the user DEFERRED the
/// onboarding lock step (`lockSetupDeferred == true` — a user who chose a lock there and later
/// removed it made that call deliberately, and nobody is assumed to have skipped a step they never
/// saw); and it has not been answered yet.
///
/// **How it is answered** — "Not now", or a lock actually set up from it; either way it never
/// returns. A setup sheet backed out of configures nothing and so answers nothing: the card stays.
/// A lock set up from it also clears the deferral — the same write the onboarding lock step makes
/// when a lock is chosen there — so the bit stays true to its name.
///
/// **What it never does** — gate, delay or intercept capture. It is an inline card ABOVE the
/// capture control (``ProgressPhotoSectionContent``), never a modal in front of it.
///
/// Lives beside ``OnboardingDefaults`` on purpose: both keys it touches are literals declared in
/// this file, which is what lets `PersistedSurfaceWipeBoundaryTests` resolve them to their rows
/// rather than record a symbolic seam. `@MainActor` + `@Observable` because a SwiftUI view owns it
/// as `@State` and must re-render the moment it is answered — `UserDefaults` is not observable.
@MainActor
@Observable
final class DeferredLockSetupNudge {
    /// The one surface a lock set up from the nudge opens: the strip the user is standing on, so
    /// they land back on their photos rather than behind a prompt. The Private hub still asks for
    /// the new passcode the first time it opens (`FernletLockService.configure(credential:grantingScope:)`).
    static let grantingScope: FernletLockScope = .progressPhotos

    /// Drives the lock-setup sheet. Raised only by ``setUpLock()``; SwiftUI lowers it on dismissal.
    var isPresentingLockSetup = false
    /// Mirrors the persisted answer so the card disappears the moment it is answered.
    private(set) var isAnswered: Bool
    @ObservationIgnored private let defaults: UserDefaults

    /// - Parameter defaults: Where the answer and the deferral live. Production uses `.standard`,
    ///   which the onboarding lock step writes; tests pass a throwaway suite.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isAnswered = defaults.bool(forKey: OnboardingDefaults.progressPhotoLockNudgeAnsweredKey)
    }

    /// Whether the card shows right now — the three conditions in the type's documentation.
    func isOffered(isLockConfigured: Bool) -> Bool {
        guard !isLockConfigured, !isAnswered else { return false }
        return defaults.bool(forKey: OnboardingDefaults.lockSetupDeferredKey)
    }

    /// "Set up lock": presents `FernletLockSetupView` granting ``grantingScope``.
    func setUpLock() {
        isPresentingLockSetup = true
    }

    /// "Not now": answered for good. The deferral itself stands — no lock was set up.
    func notNow() {
        recordAnswered()
    }

    /// The setup sheet's `onDismiss`. Only a lock that now EXISTS answers the nudge; a sheet the user
    /// cancelled configured nothing, so the card stays for them.
    func lockSetupDismissed(isLockConfigured: Bool) {
        guard isLockConfigured else { return }
        recordAnswered()
        defaults.set(false, forKey: OnboardingDefaults.lockSetupDeferredKey)
    }

    private func recordAnswered() {
        defaults.set(true, forKey: OnboardingDefaults.progressPhotoLockNudgeAnsweredKey)
        isAnswered = true
    }
}

/// Chooses the ``ExistingCloudDataDetecting`` implementation for this launch.
///
/// `FernletApp` calls ``makeDetector()`` when presenting onboarding: UI-test launch environment
/// variables select a `MockExistingCloudDataDetector` (detection disabled, or a summary built
/// from env-supplied counts); every normal launch gets the real `CloudKitDataService`.
@MainActor
struct OnboardingCloudDataDetectorFactory {
    /// - Returns: A mock detector when the UI-test environment requests one, else the live CloudKit service.
    static func makeDetector() -> any ExistingCloudDataDetecting {
        // The `environment` binding lives INSIDE the region with its only readers: left outside it
        // would be unused in Release, and warnings are errors on every target.
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if environment["FERNLET_UI_TEST_DISABLE_CLOUD_DETECTION"] == "1" {
            return MockExistingCloudDataDetector(summary: nil)
        }

        guard environment["FERNLET_UI_TEST_EXISTING_CLOUD_DATA"] == "1" else {
            return CloudKitDataService()
        }

        return MockExistingCloudDataDetector(summary: ExistingDataSummary(
            mealLogCount: Int(environment["FERNLET_UI_TEST_MEAL_LOGS"] ?? "7") ?? 7,
            journalEntryCount: Int(environment["FERNLET_UI_TEST_JOURNAL_ENTRIES"] ?? "3") ?? 3,
            workoutCount: Int(environment["FERNLET_UI_TEST_WORKOUTS"] ?? "2") ?? 2,
            hygieneLogCount: 0,
            hydrationLogCount: 0,
            sleepRecordCount: 0
        ))
        #else
        return CloudKitDataService()
        #endif
    }
}

/// View model for the whole first-run onboarding flow: the current ``Step`` plus every draft choice
/// the user makes along the way.
///
/// Owned as `@State` by ``OnboardingCoordinator``. All choices (goal, body profile, dietary
/// preferences, starter name/color, proximity display name, training level/interests/constraints)
/// accumulate here as plain properties and are committed to ``FernletStore`` in one shot by
/// ``complete()`` — nothing persists per-step, so abandoning onboarding mid-flow writes nothing.
/// The two exceptions are the lock step, which records its skip/choice in `UserDefaults`
/// (``OnboardingDefaults``) immediately, and the storage step, which writes preferences from its
/// own view. `@MainActor` + `@Observable`: SwiftUI reads it on the main actor and re-renders on
/// mutation; the store and completion callback are `@ObservationIgnored` since they never change.
///
/// The flow is drawn as one walk (owner-approved 2026-12-02): Sprout says hello first, then is made the
/// person's own (the owner's note on the merged app, 2026-12-02), and stands on a stone per step on the map
/// above the paper. ``furthestStep`` remembers how far the walk has gone,
/// so the map's mist and props stay put on Back; it is on-screen memory only, never saved. On a phone
/// that already holds a Fernlet passcode the flow opens on a screen of its own before step 1
/// (``isShowingExistingSetup``), and "Start Fernlet" finishes through ``beginFinishing()`` and
/// ``finishOnce()`` so the paper can slide away before ``complete()`` runs, exactly once.
///
/// The personal-details step exits through ``ageCheckFinished()`` rather than ``advance()``: for a
/// user the 16+ intimacy gate admits, the age check is followed by ``OnboardingIntimacyChoiceScreen``
/// — keep intimacy tracking (the default) or turn it off — as a second page of that same step. The
/// answer is draft state too, committed by ``complete()`` through the same setter the Settings
/// toggle uses. Under-16 and undetermined users never see the page and their setting is never
/// touched.
///
/// The goal step has a second page too (the owner's note, 2026-12-02): the goal cards fill a screen, so
/// the level, interests and constraints that used to sit under them were easy to leave unseen. They are
/// a page of their own now (``isShowingGoalDetails``), reached by the goal page's Continue.
///
/// The eating step's second page asks "Download better maps?" (``isShowingMapsChoice``, owner 2026-12-27). Its answer is
/// draft too, so nothing is downloaded during setup.
@MainActor
@Observable
final class OnboardingCoordinatorModel {
    /// The ordered onboarding pages.
    ///
    /// `rawValue` order is the flow order — ``advance()`` walks `rawValue + 1` and completes the
    /// flow after the final case — so reordering cases reorders the screens.
    enum Step: Int, CaseIterable {
        case welcome
        case starterCustomization
        case lockSetup
        case storageChoice
        case goal
        case personalDetails
        case dietaryPattern
        case permissions

        /// The "3 of 8" progress caption shown at the top of every onboarding screen.
        ///
        /// Resolved here because ``OnboardingPanelCountChip`` draws the `String` it is given as it is,
        /// never looking it up — drawn unresolved, it read "3 of 8" in every language.
        var indexText: String {
            String(localized: "onboarding.step.index", defaultValue: "\(rawValue + 1) of \(Self.allCases.count)",
                   comment: "Onboarding progress caption, e.g. '3 of 8'. Arguments: this step's number, then the number of steps.")
        }
    }

    /// The page currently on screen. Moved only by ``advance()`` and ``back()``.
    private(set) var step: Step = .welcome
    /// The furthest step reached. Raised by ``advance()`` and never lowered by ``back()``: the map's
    /// mist and props stay as far as the person has been (owner's pick 2026-12-02). Never saved.
    private(set) var furthestStep: Step = .welcome
    /// Whether the screen before step 1 is showing: "Fernlet is already set up on this iPhone", with
    /// its two choices. True from the start when ``existingSetup`` is, lowered by ``startNewSetup()``
    /// and raised again by step 1's Back (``returnToExistingSetup()``). Always false otherwise.
    private(set) var isShowingExistingSetup: Bool
    /// Whether "Start Fernlet" has been tapped (``beginFinishing()``): the paper is sliding away, and
    /// every button is off until ``finishOnce()`` hands over to the app.
    private(set) var isFinishing = false
    /// Whether ``finishOnce()`` has run ``complete()``; it never runs it twice.
    @ObservationIgnored private var didFinish = false
    var goal: GoalType
    var profile: UserNutritionProfile
    var nutritionPreferences: UserNutritionPreferences
    var goalPlanningLevel = "beginner"
    var goalPlanningInterests = ""
    var goalPlanningConstraints = ""
    var starterName = CompanionName.standard
    /// Typed, not a display string — the picker, the live preview, and the write in `complete()` all
    /// read this one value, so they cannot disagree about what colour was chosen.
    var starterColor: CompanionAssetColor = .fern
    var proximityDisplayName = ""
    /// The answer from the intimacy choice page — `nil` until the user continues past it, so a user
    /// who never saw the page (under 16, undetermined) or never answered it leaves the setting
    /// exactly as it stands. Draft like everything else here: only ``complete()`` commits it.
    private(set) var intimacyTrackingDraft: Bool?
    /// Raised by ``ageCheckFinished()``, lowered by the page's two ways out. Never read on its own:
    /// see ``isShowingIntimacyChoice``.
    private var isIntimacyChoiceRaised = false
    /// Whether the personal-details step is showing its second page, the intimacy choice. Raised only
    /// by ``ageCheckFinished()``, and shown only while ``offersIntimacyTrackingChoice`` still holds, so
    /// the page can never outlive the answer that allowed it.
    var isShowingIntimacyChoice: Bool { isIntimacyChoiceRaised && offersIntimacyTrackingChoice }
    /// Whether the goal step is showing its second page: level, interests and constraints. Raised only
    /// by ``goalChosen()``.
    private(set) var isShowingGoalDetails = false
    /// Whether the eating step is showing its second page, "Download better maps?". Raised only by ``dietChosen()``.
    private(set) var isShowingMapsChoice = false
    /// The answer to it: nil until given. Only ``complete()`` commits it.
    private(set) var mapsDraft: MapsChoice?

    @ObservationIgnored private let store: FernletStore
    @ObservationIgnored private let onComplete: () -> Void
    /// Where the lock step's deferral and the completion bit land (``OnboardingDefaults``).
    @ObservationIgnored private let defaults: UserDefaults
    /// The completion marker file (``OnboardingCompletionMarker``), written beside the bit.
    @ObservationIgnored private let marker: OnboardingCompletionMarker
    /// Whether this phone already holds a Fernlet passcode though nothing said onboarding finished
    /// (``OnboardingLaunchGate``). Fixed for the flow's life.
    @ObservationIgnored let existingSetup: Bool
    /// The lock step is skipped over an existing passcode: its setup sheet would be refused anyway
    /// (`FernletLockService.configure` never mints over a lock), and offering it would suggest a
    /// second passcode could replace the first.
    var skipsLockSetup: Bool { existingSetup }

    /// Exposed so the personal-details step can run the system age-range request. Onboarding is the one
    /// place Fernlet asks unprompted; everywhere else the request is user-initiated from Settings.
    var ageAssurance: AgeAssuranceStore { store.ageAssurance }

    /// - Parameter store: The app store the onboarding steps read and write.
    /// - Parameter defaults: Where the lock deferral and `hasCompletedOnboarding` are written.
    ///   Production uses `.standard`, which `FernletApp` reads; tests pass a throwaway suite.
    /// - Parameter onComplete: Called once onboarding finishes.
    /// - Parameter existingSetup: A Fernlet passcode already exists on this phone
    ///   (``OnboardingLaunchGate``): the flow offers "Continue to Fernlet" and skips its lock step.
    /// - Parameter marker: The completion marker file. Production uses ``OnboardingCompletionMarker/standard``,
    ///   which `FernletApp` reads; tests pass one in a throwaway directory.
    init(store: FernletStore, defaults: UserDefaults = .standard, existingSetup: Bool = false,
         marker: OnboardingCompletionMarker = .standard, onComplete: @escaping () -> Void) {
        self.store = store
        self.defaults = defaults
        self.marker = marker
        self.existingSetup = existingSetup
        self.isShowingExistingSetup = existingSetup
        self.onComplete = onComplete
        self.goal = store.settings.selectedGoal
        self.profile = store.settings.userProfile
        self.nutritionPreferences = store.settings.nutritionPreferences
    }

    /// Moves to the next ``Step``, or runs ``complete()`` when the last step finishes.
    func advance() {
        guard var next = Step(rawValue: step.rawValue + 1) else {
            complete()
            return
        }
        if skipsLockSetup && next == .lockSetup, let after = Step(rawValue: next.rawValue + 1) { next = after }
        step = next
        if next.rawValue > furthestStep.rawValue { furthestStep = next }
    }

    /// Returns to the previous ``Step``; a no-op on the first one.
    ///
    /// Safe to re-enter any step: every choice except the lock deferral and the storage preference
    /// is draft state on this model, and both of those are simply re-written by the step's own
    /// action when the user chooses again.
    func back() {
        guard var previous = Step(rawValue: step.rawValue - 1) else { return }
        if skipsLockSetup && previous == .lockSetup, let before = Step(rawValue: previous.rawValue - 1) { previous = before }
        step = previous
    }

    /// Whether there is a step to go back to. False on the first step, whichever step that is.
    var canGoBack: Bool { Step(rawValue: step.rawValue - 1) != nil }

    /// What the Back chip on the map does on the screen showing now, or `nil` where there is nowhere
    /// to go back to (no chip is drawn then). The one place that decides it:
    ///
    /// - the already-set-up screen: nothing;
    /// - the intimacy page: back to the personal-details form (``leaveIntimacyChoice()``);
    /// - the goal step's second page: back to the goal cards (``leaveGoalDetails()``);
    /// - the eating step's second page: back to the eating choices (``leaveMapsChoice()``);
    /// - step 1: nothing, except after "Set up as a new person", when it returns to the
    ///   already-set-up screen (``returnToExistingSetup()``);
    /// - every other step: ``back()``.
    var currentBackAction: (() -> Void)? {
        guard !isShowingExistingSetup, !isFinishing else { return nil }
        if isShowingIntimacyChoice { return { self.leaveIntimacyChoice() } }
        if isShowingGoalDetails { return { self.leaveGoalDetails() } }
        if isShowingMapsChoice { return { self.leaveMapsChoice() } }
        if canGoBack { return { self.back() } }
        guard existingSetup else { return nil }
        return { self.returnToExistingSetup() }
    }

    /// "Set up as a new person" on the already-set-up screen: on to step 1, with nothing written.
    /// The passcode stays and nothing is erased; the lock step is skipped as before (``skipsLockSetup``).
    func startNewSetup() {
        guard existingSetup else { return }
        isShowingExistingSetup = false
    }

    /// Step 1's Back after "Set up as a new person": returns to the already-set-up screen. Does
    /// nothing anywhere else, so a plain first run can never reach that screen.
    func returnToExistingSetup() {
        guard existingSetup, !canGoBack else { return }
        isShowingExistingSetup = true
    }

    /// The name on the paper's wooden tag: the saved companion's on the already-set-up screen, else
    /// the name being typed on step 1; "Sprout" when either is empty.
    var tagName: String {
        isShowingExistingSetup ? store.settings.companionDisplayName : CompanionName.displayed(starterName)
    }

    /// How Sprout is drawn on the map: in the look this iPhone already holds on the already-set-up
    /// screen, else the standard companion in the colour picked on step 1.
    var mapAppearance: CompanionAppearance {
        if isShowingExistingSetup { return store.settings.companionAppearance }
        var appearance = CompanionAppearance.standard
        appearance.bodyColor = starterColor
        return appearance
    }

    /// "Start Fernlet" was tapped. True the first time only: the caller then slides the paper away
    /// and calls ``finishOnce()`` when the slide ends (at once with Reduce Motion). A second tap, or
    /// a tap while the slide runs, gets false and does nothing.
    func beginFinishing() -> Bool {
        guard !isFinishing else { return false }
        isFinishing = true
        return true
    }

    /// The end of Start Fernlet's slide: runs ``complete()`` exactly once, however many times the
    /// animation reports it has ended, and never before ``beginFinishing()``.
    func finishOnce() {
        guard isFinishing, !didFinish else { return }
        didFinish = true
        complete()
    }

    /// "Continue to Fernlet" on a phone that already holds a Fernlet passcode
    /// (``OnboardingLaunchGate/Decision/onboarding(existingSetup:)``): marks onboarding finished and
    /// opens the app, writing nothing else — no profile, goals, storage choice, companion or lock.
    func continueWithExistingSetup() {
        guard existingSetup else { return }
        FernletAuditLog.log("onboarding.continuedWithExistingSetup")
        finishKeepingExistingSetup()
    }

    /// The one finish that keeps everything: the store's completion witness, the device's bit, then
    /// the hand-back. Shared by ``continueWithExistingSetup()`` and ``complete()``'s guard.
    private func finishKeepingExistingSetup() {
        store.markOnboardingFinished()
        markFinishedOnDevice()
        onComplete()
    }

    /// The device's two witnesses (``OnboardingLaunchGate``): the defaults bit and the marker file.
    private func markFinishedOnDevice() {
        defaults.set(true, forKey: OnboardingDefaults.hasCompletedOnboardingKey)
        marker.write()
    }

    /// Records that lock setup was deferred ("Face ID later" or "Skip for now"), audits it, and advances.
    func deferLockSetup() {
        defaults.set(true, forKey: OnboardingDefaults.lockSetupDeferredKey)
        FernletAuditLog.log("onboarding.lock.skipped")
        advance()
    }

    /// Records that a lock was actually configured (clearing any earlier deferral), audits the
    /// method, and advances.
    /// - Parameter method: Audit-log label for how the lock was set up (e.g. "passcode").
    func markLockSetupChosen(via method: String) {
        defaults.set(false, forKey: OnboardingDefaults.lockSetupDeferredKey)
        FernletAuditLog.log("onboarding.lock.chosen", context: ["method": method])
        advance()
    }

    // MARK: - The goal step's second page

    /// The goal page's Continue: on to the step's second page (level, interests, constraints), so nobody
    /// passes them unseen under the goal cards. The count and Sprout's stone stay where they are.
    func goalChosen() {
        isShowingGoalDetails = true
    }

    /// The second page's Continue: moves the flow on. What was typed is draft state, as before.
    func confirmGoalDetails() {
        isShowingGoalDetails = false
        advance()
    }

    /// The second page's Back: returns to the goal cards, keeping what was typed.
    func leaveGoalDetails() {
        isShowingGoalDetails = false
    }

    // MARK: - The eating step's second page

    /// The eating page's Continue: on to "Download better maps?". The count and Sprout's stone stay where they are.
    func dietChosen() {
        isShowingMapsChoice = true
    }

    /// Either answer: recorded as draft, and the flow moves on.
    func answerMaps(_ choice: MapsChoice) {
        guard isShowingMapsChoice else { return }
        mapsDraft = choice
        isShowingMapsChoice = false
        advance()
    }

    /// The second page's Back: returns to the eating choices.
    func leaveMapsChoice() {
        isShowingMapsChoice = false
    }

    // MARK: - Intimacy tracking choice (right after the age gate)

    /// Whether the intimacy choice applies to this user: only when Apple's own answer placed them at 16
    /// or older (`FernletStore.appleAnswerMeetsIntimacyAge`) and the age typed on this step is 16 or
    /// older too. A user the system placed under 16, or never ruled on, can never be offered it; nor can
    /// someone who shares nothing on a phone where a confirmation was made by hand before, nor someone
    /// who typed an age under 16 on a phone whose Apple Account says otherwise.
    var offersIntimacyTrackingChoice: Bool {
        store.appleAnswerMeetsIntimacyAge && !FernletStore.isUnderIntimacyAge(profile.age)
    }

    /// What the choice page shows selected: the user's answer once given, else the setting as it
    /// stands — `true` ("keep") on every fresh install, because `intimacyTrackingVisible` defaults on.
    var keepsIntimacyTracking: Bool { intimacyTrackingDraft ?? store.settings.intimacyTrackingVisible }

    /// The personal-details step's exit once the system age check has answered (declined and
    /// unavailable included): straight on for everyone the 16+ gate refuses, the intimacy choice
    /// page first for everyone it admits.
    ///
    /// A page swap inside the step rather than a presented sheet, deliberately: this runs the moment
    /// the SYSTEM age-range sheet returns, and a presentation started while that one is still
    /// animating away can fail silently on device — leaving a flag raised over nothing on screen.
    ///
    /// Apple's answer is asynchronous, so it can land after Back has left the step: then it moves
    /// nothing (the answer itself is recorded), and the step asks again when it is reached again.
    func ageCheckFinished() {
        guard step == .personalDetails else { return }
        guard offersIntimacyTrackingChoice else {
            advance()
            return
        }
        isIntimacyChoiceRaised = true
    }

    /// The choice page's Continue: records the answer as draft and moves the flow on. Does nothing once
    /// the page may no longer be shown.
    func confirmIntimacyTrackingChoice(keep: Bool) {
        guard isShowingIntimacyChoice else { return }
        intimacyTrackingDraft = keep
        isIntimacyChoiceRaised = false
        advance()
    }

    /// The choice page's Back: returns to the personal-details form with nothing recorded.
    func leaveIntimacyChoice() {
        isIntimacyChoiceRaised = false
    }

    /// Commits the intimacy answer through `FernletStore.setIntimacyTrackingVisible(_:)` — the SAME
    /// setter the Settings toggle drives — so the answer IS the Settings setting and can be changed
    /// there any time. Off is a hide on the gate's usual terms, never a delete: the sealed logs stay,
    /// unread, until the user turns it back on.
    ///
    /// Writes nothing without an answer, when the answer matches the setting (a default "keep" leaves
    /// the default untouched and runs no un-hide settle), or when the gate is closed by the time
    /// onboarding completes — someone who answered, went back and re-ran the check to a closed verdict
    /// is someone the choice no longer applies to.
    private func applyIntimacyTrackingChoice() {
        guard let keep = intimacyTrackingDraft, offersIntimacyTrackingChoice else { return }
        guard keep != store.settings.intimacyTrackingVisible else { return }
        store.setIntimacyTrackingVisible(keep)
    }

    /// Commits every accumulated choice to the store, marks onboarding done, and hands control back
    /// to `FernletApp` via `onComplete`.
    ///
    /// - Important: This is the single persistence point for the flow — profile, preferences, goal,
    ///   default workout goals/profile, proximity display name, companion name, the starter body
    ///   color, and the intimacy and maps answers all land here, so a flow abandoned before this call leaves
    ///   the store untouched.
    func complete() {
        // Never over a finished setup (owner's bug 2026-11-20): if anything already says onboarding
        // finished — another device's settings arriving over iCloud mid-flow, or a launch that showed
        // onboarding to someone who had finished it — nothing typed here replaces what they have.
        guard !store.settings.hasCompletedOnboarding else {
            FernletAuditLog.log("onboarding.complete.keptExistingSetup")
            finishKeepingExistingSetup()
            return
        }
        store.completeOnboarding(profile: profile, preferences: nutritionPreferences, goal: goal)
        applyIntimacyTrackingChoice()
        if let mapsDraft { store.worldMaps.choose(mapsDraft) }
        store.replaceGoals(WorkoutPlanner.defaultGoals(
            level: goalPlanningLevel,
            interests: goalPlanningInterests,
            constraints: goalPlanningConstraints
        ))
        store.setWorkoutProfile(WorkoutProfile.fromOnboarding(
            level: goalPlanningLevel,
            interests: goalPlanningInterests,
            constraints: goalPlanningConstraints
        ))
        let name = proximityDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { store.setProximityDisplayName(name) }
        let trimmedStarterName = starterName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedStarterName.isEmpty {
            store.setCompanionName(trimmedStarterName)
        }
        // Write `bodyColor` — the field the renderer actually reads (via
        // `CompanionAppearance.resolvedBodyColor`). This used to set `palette`, which nothing in the
        // render path consults: its only remaining job is supplying the absent-key decode default for
        // `bodyColor`, and since the synthesized encoder always emits `bodyColor`, even that never
        // fired. The colour picked during onboarding was silently discarded.
        //
        // Choosing `CompanionAssetColor` also fixes a second casualty of the old mapping: `CompanionPalette`
        // has no `.moss` case, so Fern and Moss both mapped to `.fern` and were indistinguishable.
        var appearance = store.settings.companionAppearance
        appearance.bodyColor = starterColor
        store.setCompanionAppearance(appearance)
        markFinishedOnDevice()
        // A14: setup's one completion moment, once ever — felt as "Start Fernlet" lands, and said
        // once the swap to the app has settled (the onboarding view is the one going away, so an
        // unstructured task, not its `.task`).
        FernletFeedback.system.play(.done)
        Task { @MainActor in await TaskConfirmation.onboardingFinished.announceAfterSheetCloses() }
        onComplete()
    }
}

/// Root view of first-run onboarding: one frame for every step (owner-approved 2026-12-02).
///
/// Presented by `FernletApp` when `OnboardingDefaults.hasCompletedOnboardingKey` is unset. Owns the
/// ``OnboardingCoordinatorModel`` as `@State` and threads its bindings and callbacks into each step
/// view; the injected ``ExistingCloudDataDetecting`` goes to the storage step.
///
/// **The frame.** The drawn map (``OnboardingMapScene``) sits on top, edge to edge under the status
/// bar, at the same height on every step; the paper panel (``OnboardingPanelFrame``) fills the rest
/// and holds whichever step is showing. The map is one view for the whole flow, so Sprout can hop
/// from stone to stone; only the paper's contents swap, with the shared spring. Back and "3 of 8"
/// are paper chips in the map's top corners. The map never resizes for the keyboard: the paper
/// shrinks instead, and its scroll view keeps the focused field in view.
///
/// **The ending.** "Start Fernlet" slides the paper down and off while the map's frame grows to the
/// whole screen, and only then runs `complete()`; with Reduce Motion it runs at once.
struct OnboardingCoordinator: View {
    @State private var model: OnboardingCoordinatorModel
    private let detector: any ExistingCloudDataDetecting
    /// Whether a passcode exists: the map's gate is drawn shut or open. Injected by `FernletApp`.
    @Environment(FernletLockService.self) private var lockService
    /// Whether logs sync to iCloud: the map's house has a cloud over it or not. Injected by `FernletApp`.
    @Environment(StoragePreferencesStore.self) private var storagePreferencesStore
    /// With Reduce Motion, Start Fernlet has no slide and the landing tick does not wait for a hop.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// At the accessibility text sizes the map is the short strip, so the words get the room.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Raised inside Start Fernlet's animation: the paper is off the screen and the map fills it.
    @State private var isSlidingAway = false
    /// The stone Sprout is hopping onto after `advance()`; nil after Back, so no tick is owed.
    @State private var landingStep: OnboardingCoordinatorModel.Step?
    /// The bottom edge of the chips, measured inside the map, so the map draws its walk below them.
    @State private var chipsBottom: CGFloat = 0

    init(
        store: FernletStore,
        detector: any ExistingCloudDataDetecting,
        existingSetup: Bool = false,
        onComplete: @escaping () -> Void
    ) {
        _model = State(initialValue: OnboardingCoordinatorModel(
            store: store, existingSetup: existingSetup, onComplete: onComplete
        ))
        self.detector = detector
    }

    var body: some View {
        GeometryReader { proxy in
            layout(in: proxy)
        }
        .environment(\.onboardingCompanionName, model.tagName)
        // Onboarding comes before ContentView, which sets the look for everything else.
        .worldDesignLanguage()
        // Copy that describes the user follows the Sex picker as it changes, before the profile is
        // saved (AddressedCopy); masculine until it is answered, like the profile's own default.
        .environment(\.fernletTermOfAddress, model.profile.sex.termOfAddress)
        // One keyboard "Done" for every step's fields (the age is a number pad with no return key).
        // The coordinator is the window's root view, with no stack and no sheet chrome around it, and
        // the steps it swaps in all share its host, so they must not declare a second one.
        .keyboardDoneToolbar()
        .onChange(of: model.step) { old, new in
            landingStep = new.rawValue > old.rawValue ? new : nil
        }
        .task(id: landingStep) { await playLandingTick() }
    }

    /// The map over the paper. The map's height is a share of the WHOLE screen (the safe-area insets
    /// are added back, the keyboard's included), so it is the same on every step and never moves when
    /// the keyboard comes up.
    private func layout(in proxy: GeometryProxy) -> some View {
        let insets = proxy.safeAreaInsets
        let screenHeight = proxy.size.height + insets.top + insets.bottom
        let share = dynamicTypeSize.isAccessibilitySize ? OnboardingMapLayout.shortStripShare : OnboardingMapLayout.heightShare
        let mapHeight = (screenHeight * share).rounded()
        return VStack(spacing: 0) {
            mapStrip(height: mapHeight, screenHeight: screenHeight, safeTop: insets.top)
            OnboardingPanelFrame { currentScreen }
                .animation(OnboardingPanelMetrics.stepChange, value: model.step)
                // The personal-details step's second page swaps in with the same spring as a step change.
                .animation(OnboardingPanelMetrics.stepChange, value: model.isShowingIntimacyChoice)
                .animation(OnboardingPanelMetrics.stepChange, value: model.isShowingGoalDetails)
                .animation(OnboardingPanelMetrics.stepChange, value: model.isShowingMapsChoice)
                .animation(OnboardingPanelMetrics.stepChange, value: model.isShowingExistingSetup)
                .offset(y: isSlidingAway ? screenHeight - mapHeight : 0)
                .disabled(model.isFinishing)
        }
        .ignoresSafeArea(.container, edges: .top)
    }

    /// The map's place in the frame, with the chips over its top corners. The scene is an overlay of
    /// a strip of fixed height, so on Start Fernlet its own frame can grow to the whole screen (under
    /// the paper as it slides away) without the layout moving; the walk keeps the strip's height.
    private func mapStrip(height: CGFloat, screenHeight: CGFloat, safeTop: CGFloat) -> some View {
        Color.clear
            .frame(height: height)
            .overlay(alignment: .top) {
                OnboardingMapScene(state: mapState, walkHeight: height, topInset: max(chipsBottom, safeTop))
                    .frame(height: isSlidingAway ? screenHeight : height)
                    // Decoration: nothing on the map is read or tapped.
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .top) { chips(safeTop: safeTop) }
            .coordinateSpace(.named(OnboardingPanelMetrics.mapSpace))
    }

    /// Back (top left, where there is somewhere to go back to) and the count (top right), just below
    /// the status bar. The count keeps its place on the already-set-up screen, unseen and unread, so
    /// the map's walk sits at the same height there as on the eight steps.
    private func chips(safeTop: CGFloat) -> some View {
        HStack(spacing: 12) {
            if let back = model.currentBackAction {
                OnboardingBackButton(action: back)
            }
            Spacer(minLength: 0)
            OnboardingPanelCountChip(text: model.step.indexText)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.frame(in: .named(OnboardingPanelMetrics.mapSpace)).maxY
                } action: { chipsBottom = $0 }
                .opacity(model.isShowingExistingSetup ? 0 : 1)
                .accessibilityHidden(true, isEnabled: model.isShowingExistingSetup)
        }
        .frame(minHeight: 44)
        .padding(.horizontal, OnboardingPanelMetrics.gutter)
        .padding(.top, safeTop)
        .animation(OnboardingPanelMetrics.stepChange, value: model.currentBackAction == nil)
        .opacity(isSlidingAway ? 0 : 1)
        .disabled(model.isFinishing)
    }

    /// What the map draws, from the model and the two stores the lock and storage steps write. Over
    /// an existing passcode the lock step is skipped, so the gate is shut from the start.
    private var mapState: OnboardingMapState {
        OnboardingMapState(
            step: model.isShowingExistingSetup ? 0 : model.step.rawValue,
            furthest: model.isShowingExistingSetup ? 0 : model.furthestStep.rawValue,
            appearance: model.mapAppearance,
            passcodeSet: lockService.isLockConfigured || model.existingSetup,
            syncsToICloud: storagePreferencesStore.preferences.iCloudSyncEnabled
        )
    }

    /// The light tick as Sprout lands on a new stone: once per `advance()`, after the hop (at once
    /// with Reduce Motion, which has no hop), never on Back. A second step change before it lands
    /// cancels it, so quick taps tick once.
    private func playLandingTick() async {
        guard landingStep != nil else { return }
        if !reduceMotion {
            // The hop over a skipped lock step crosses two stones and is in the air longer.
            let stones = model.skipsLockSetup && landingStep == .storageChoice ? 2 : 1
            do { try await Task.sleep(for: .seconds(OnboardingMapHop.airtime(stones: stones))) } catch { return }
        }
        FernletFeedback.system.play(.tick)
    }

    /// "Start Fernlet" with no cut: the paper slides down and off, the map's frame grows to the whole
    /// screen, and then `complete()` hands over to the app. With Reduce Motion there is no slide. The
    /// model lets this through once, and runs `complete()` once.
    private func startFernlet() {
        guard model.beginFinishing() else { return }
        guard !reduceMotion else {
            model.finishOnce()
            return
        }
        withAnimation(OnboardingPanelMetrics.slideAway) { isSlidingAway = true } completion: { model.finishOnce() }
    }

    /// The paper's page: the already-set-up screen before step 1, else the step showing.
    @ViewBuilder
    private var currentScreen: some View {
        if model.isShowingExistingSetup {
            OnboardingExistingSetupScreen(
                continueAction: model.continueWithExistingSetup,
                setUpNewAction: model.startNewSetup
            )
        } else {
            stepScreen
        }
    }

    /// The step showing, wired to the model's draft state and its ways forward. Back is not passed
    /// down: it is the chip on the map.
    @ViewBuilder
    private var stepScreen: some View {
        switch model.step {
        case .welcome:
            OnboardingWelcomeView(continueAction: model.advance)
                // R8: the App Review demo build's one extra button, under Continue (`ReviewDemo`).
                #if FERNLET_DEMO
                .safeAreaInset(edge: .bottom, spacing: 0) { ReviewDemoStartLink(start: model.startReviewDemo) }
                #endif
        case .starterCustomization:
            OnboardingStarterScreen(
                starterName: $model.starterName,
                starterColor: $model.starterColor,
                continueAction: model.advance
            )
        case .lockSetup:
            OnboardingLockSetupView(
                setPasscodeAction: { model.markLockSetupChosen(via: "passcode") },
                laterAction: model.deferLockSetup,
                skipAction: model.deferLockSetup
            )
        case .storageChoice:
            OnboardingStorageChoiceView(detector: detector, continueAction: model.advance)
        case .goal:
            goalStep
        case .personalDetails:
            personalDetailsStep
        case .dietaryPattern:
            if model.isShowingMapsChoice {
                OnboardingMapsScreen(answer: model.answerMaps)
            } else {
                OnboardingDietaryPatternScreen(preferences: $model.nutritionPreferences, continueAction: model.dietChosen)
            }
        case .permissions:
            OnboardingPermissionsView(finishAction: startFernlet)
        }
    }

    /// The goal step: the goal cards, then its second page (level, interests, constraints). The page
    /// belongs to this step, as the intimacy page belongs to the next one: the same "5 of 8", Sprout on the
    /// same stone, and its Back returns to the cards (``OnboardingCoordinatorModel/currentBackAction``).
    @ViewBuilder
    private var goalStep: some View {
        if model.isShowingGoalDetails {
            OnboardingGoalDetailsScreen(
                level: $model.goalPlanningLevel,
                interests: $model.goalPlanningInterests,
                constraints: $model.goalPlanningConstraints,
                continueAction: model.confirmGoalDetails
            )
        } else {
            OnboardingGoalScreen(goal: $model.goal, continueAction: model.goalChosen)
        }
    }

    /// The personal-details step: its form, then — for a user the 16+ gate admits — its second page,
    /// the intimacy choice.
    ///
    /// Continue on the form exits through ``OnboardingCoordinatorModel/ageCheckFinished()`` rather
    /// than `advance`, because the age answer decides whether the choice page comes first. The page
    /// belongs to THIS step (same "N of 8" count, Sprout on the same stone) rather than being a ninth
    /// one, so the count never depends on an age answer and nobody the gate refuses meets a step that
    /// isn't there for them. Its Back returns to the form, not to the previous step
    /// (``OnboardingCoordinatorModel/currentBackAction``).
    @ViewBuilder
    private var personalDetailsStep: some View {
        if model.isShowingIntimacyChoice {
            OnboardingIntimacyChoiceScreen(
                keepsIntimacyTracking: model.keepsIntimacyTracking,
                continueAction: model.confirmIntimacyTrackingChoice(keep:)
            )
        } else {
            OnboardingPersonalDetailsScreen(
                profile: $model.profile,
                displayName: $model.proximityDisplayName,
                ageAssurance: model.ageAssurance,
                continueAction: model.ageCheckFinished
            )
        }
    }
}

/// The scrolling page of an onboarding step inside the paper panel: the wooden name tag, the
/// heading, the step's subtitle, then the step's own content, in a column capped at 620pt.
///
/// Every step view wraps its body in this so the tag, the heading's type and the spacing stay
/// identical across the flow; the step's save/continue bar sits outside it, pinned below. The count
/// and Back are not here: they are chips on the map (``OnboardingCoordinator``).
struct OnboardingScreenContainer<Content: View>: View {
    /// The heading. Callers pass an authored literal through the `LocalizedStringKey` initializer,
    /// which is what lets it extract into the string catalog (a `String` here would silently opt the
    /// whole onboarding flow out of localization); Welcome passes a `Text` it resolved for the user,
    /// since it carries the companion's name and "Welcome" agrees with them in Spanish (*Bienvenida*).
    var title: Text
    /// Authored copy, so `LocalizedStringKey` rather than `String`, for the same reason. The
    /// already-set-up screen has none.
    var subtitle: LocalizedStringKey?
    /// Whether the heading is Sprout's line or the app's plain title: it decides what VoiceOver reads.
    var voice: OnboardingHeadingVoice
    @ViewBuilder var content: Content
    /// VoiceOver's cursor, moved to the heading when a step appears. The coordinator swaps steps in
    /// place — no push, no sheet — so nothing told VoiceOver the screen had changed: the cursor
    /// stayed wherever the old step's Continue had been and could land on the next step's Continue,
    /// skipping a whole screen unheard. Every step builds a fresh container, so `onAppear` fires
    /// once per step and the new heading is the first thing spoken.
    @AccessibilityFocusState private var isHeaderFocused: Bool
    /// The name on the tag (the coordinator sets it; it follows the name field on step 1).
    @Environment(\.onboardingCompanionName) private var companionName
    /// The framed look's inks for the heading and the subtitle.
    @Environment(\.fernletFramedLook) private var look

    /// The localizing initializer, for an authored heading: every step but Welcome and the last.
    init(
        title: LocalizedStringKey, subtitle: LocalizedStringKey?, voice: OnboardingHeadingVoice,
        @ViewBuilder content: () -> Content
    ) {
        self.init(title: Text(title), subtitle: subtitle, voice: voice, content: content)
    }

    /// The `Text`-taking initializer, for a heading the caller resolved: Welcome's, which names the
    /// companion and is agreed with the profile being edited through `AddressedCopy`, and the last
    /// step's, which has a catalog key of its own. `Text` is not expressible by a literal, so this
    /// can never take a call site that meant to localize.
    init(
        title: Text, subtitle: LocalizedStringKey?, voice: OnboardingHeadingVoice,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.voice = voice
        self.content = content()
    }

    var body: some View {
        // The paddings are kept small on purpose (the owner's note, 2026-12-02): on an iPhone 17 the lock,
        // storage, personal-details and eating steps, and the first two, show whole without scrolling.
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    heading
                    if let subtitle {
                        Text(subtitle)
                            .font(FernletFramedFont.body)
                            .foregroundStyle(look?.dim ?? WorldPalette.dim)
                            .fernletWrappingText()
                    }
                }
                content
            }
            .padding(.horizontal, OnboardingPanelMetrics.gutter)
            .padding(.top, 10)
            .padding(.bottom, 12)
            .frame(maxWidth: 620, alignment: .leading)
        }
        // A step that fits does not rubber-band; one that does not (the largest text sizes, a small phone) scrolls.
        .scrollBounceBehavior(.basedOnSize)
        .onAppear { isHeaderFocused = true }
    }

    /// The tag over the heading. To VoiceOver they are one element, the heading's: "Pip says: Ready
    /// when you are." where Sprout speaks, the plain title where it does not. The tag is hidden and
    /// its name folded into that label, so the name is never read twice.
    private var heading: some View {
        VStack(alignment: .leading, spacing: 8) {
            OnboardingPanelNameTag(name: companionName)
                .accessibilityHidden(true)
            title
                .font(OnboardingPanelMetrics.heading)
                .foregroundStyle(look?.text ?? WorldPalette.bark)
                .fernletWrappingText()
                .accessibilityLabel(spokenHeading)
                // The step's title, the top of the Headings rotor, as `ScreenHeader` was.
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(.h1)
                .accessibilityFocused($isHeaderFocused)
                .accessibilityIdentifier("onboarding.heading")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What VoiceOver reads for the tag and the heading together.
    private var spokenHeading: Text {
        switch voice {
        case .sprout:
            Text("\(Text(verbatim: companionName)) says: \(title)",
                 comment: "Onboarding, VoiceOver: the companion's name tag and its line read as one. Arguments: the companion's name, then the heading it says.")
        case .app:
            title
        }
    }
}

/// Onboarding's goal step, first page: picking a goal preset.
///
/// Reuses ``GoalPresetCards`` from Settings so the goal choice shows the same paired nutrition and
/// training summaries in both places. The binding points into the coordinator model's draft state;
/// nothing is saved until the flow's `complete()`. Continue goes to the step's second page
/// (``OnboardingGoalDetailsScreen``).
private struct OnboardingGoalScreen: View {
    @Binding var goal: GoalType
    var continueAction: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            OnboardingScreenContainer(
                title: "Which way suits you?",
                subtitle: "Choose a focus.",
                voice: .sprout
            ) {
                // Reuse the Settings preset cards so the moment the goal is actually chosen shows the
                // same paired nutrition + training summaries, not just displayName + tagline. The
                // binding is onboarding's `@State`; it persists on `complete()`, so no per-tap save.
                GoalPresetCards(selectedGoal: $goal)
            }
            SheetSaveBar(label: "Continue") { continueAction() }
        }
        .accessibilityIdentifier("onboarding.goal")
    }
}

/// Onboarding's goal step, second page: how training should fit the person's life (their level, what
/// they like, what gets in the way). A page of its own since 2026-12-02 (the owner's note): under the
/// goal cards these three sat below the fold, and Continue was easy to tap without ever seeing them.
/// The three bindings point into the coordinator model's draft state.
private struct OnboardingGoalDetailsScreen: View {
    @Binding var level: String
    @Binding var interests: String
    @Binding var constraints: String
    var continueAction: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            OnboardingScreenContainer(
                title: "How should movement fit your life?",
                subtitle: nil,
                voice: .sprout
            ) {
                VStack(alignment: .leading, spacing: 14) {
                    SheetField("Current level") {
                        FlowLayout(spacing: 8) {
                            // `level` holds the frozen token (`WorkoutPlanner.defaultGoals` and
                            // `WorkoutProfile.fromOnboarding` parse it); the chip draws
                            // `ExperienceLevel.displayName`. It drew `option.capitalized` — the
                            // English token itself, case-folded in code.
                            ForEach(ExperienceLevel.allCases) { option in
                                Button(option.displayName) { FernletFeedback.system.select(option.rawValue, in: &level) }
                                    .buttonStyle(ChipButtonStyle(selected: level == option.rawValue))
                            }
                        }
                    }

                    // Each field is named by its caption: the caption is a separate element, so
                    // VoiceOver otherwise named the field by its example placeholder.
                    SheetField("Interests") {
                        TextField("strength, running, mobility", text: $interests,
                                  prompt: .fieldPrompt("strength, running, mobility"))
                            .sheetTextInput()
                            .accessibilityLabel("Interests")
                    }

                    SheetField("Constraints") {
                        TextField("shoulder issues, hotel gyms only", text: $constraints,
                                  prompt: .fieldPrompt("shoulder issues, hotel gyms only"))
                            .sheetTextInput()
                            .accessibilityLabel("Constraints")
                    }
                }
            }
            SheetSaveBar(label: "Continue") { continueAction() }
        }
        .accessibilityIdentifier("onboarding.goal.details")
    }
}

/// The second onboarding step, after Sprout's hello: naming the companion and choosing its starter body
/// color, with a live close-up. Its heading speaks about Sprout, so it stays in the app's own voice; the
/// wooden tag over the heading and the Sprout on the map above follow the field and the picker as they change.
///
/// The color is a typed `CompanionAssetColor` end to end — picker, preview, and the eventual write
/// in the model's `complete()` all read the same binding, which is what keeps the previewed color
/// and the persisted one from drifting (see the property comments below for the history).
private struct OnboardingStarterScreen: View {
    @Binding var starterName: String
    @Binding var starterColor: CompanionAssetColor
    var continueAction: () -> Void

    /// A curated starter subset of `CompanionAssetColor` — the wardrobe offers the full set later.
    /// Typed rather than stringly-typed so the picker, the preview, and the write on `complete()` are
    /// driven by one value: the previous `String` needed a lookup table at each use site, and the two
    /// tables drifted (see `complete()`).
    private let colors: [CompanionAssetColor] = [.fern, .moss, .rose, .sun]

    /// The appearance the preview draws. Derived from the live binding, so picking a colour updates the
    /// companion on screen — previously the preview took the default `.standard` and could not react to
    /// the picker at all, which is why changing colour appeared to do nothing.
    private var previewAppearance: CompanionAppearance {
        var appearance = CompanionAppearance.standard
        appearance.bodyColor = starterColor
        return appearance
    }

    var body: some View {
        VStack(spacing: 0) {
            OnboardingScreenContainer(
                title: "Make Sprout yours",
                subtitle: "Pick a starter name and color. You can change these later.",
                voice: .app
            ) {
                // Decorative: a live preview of the colour being picked below, at a fixed
                // `.thriving`, close up in a framed tile; the map above shows it as it will stand.
                VStack(spacing: 8) {
                    OnboardingCloseUpTile(appearance: previewAppearance)
                    Text("Close up, and on the map")
                        .font(.fernlet(.bodySmall))
                        .foregroundStyle(WorldPalette.dim)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity)

                SheetField("Name") {
                    TextField(text: $starterName, prompt: .fieldPrompt(verbatim: CompanionName.standard)) {
                        Text(verbatim: CompanionName.standard)
                    }
                        .textInputAutocapitalization(.words)
                        .sheetTextInput()
                        // Read "Sprout, text field" — the default name, with nothing saying it is one.
                        .accessibilityLabel("Name")
                        .accessibilityIdentifier("onboarding.starter.name")
                }

                SheetField("Color") {
                    // `label` is the model's own name, so onboarding and the wardrobe agree.
                    FernletSegmentedPicker("Color", selection: $starterColor, options: colors) { color in
                        Text(color.label)
                    }
                    .accessibilityIdentifier("onboarding.starter.color")
                }
            }
            SheetSaveBar(label: "Continue") { continueAction() }
        }
        .accessibilityIdentifier("onboarding.starter")
    }
}

/// Onboarding step for the body profile (age, weight, height, sex, activity), the proximity
/// display name, and the one unprompted age-range request Fernlet ever makes.
///
/// The typed age (field + ±1 stepper) feeds nutrition targets only; the age-gated features
/// (intimacy 16+, mesh chat 13+) read Apple's DeclaredAgeRange answer instead, requested through
/// ``AgeAssuranceStore`` when Continue is tapped. A declined or unavailable answer never blocks
/// onboarding. `continueAction` runs once the answer is recorded; the coordinator wires it to
/// ``OnboardingCoordinatorModel/ageCheckFinished()``, which shows users the 16+ gate admits the
/// step's second page, ``OnboardingIntimacyChoiceScreen``.
private struct OnboardingPersonalDetailsScreen: View {
    @Binding var profile: UserNutritionProfile
    @Binding var displayName: String
    var ageAssurance: AgeAssuranceStore
    var continueAction: () -> Void

    /// Flipped by Continue to run the system age-range request; the modifier flips it back and advances.
    @State private var isRequestingAgeRange = false

    /// Age as text so it can be TYPED. The stepper alone meant a 48-year-old tapped + eighteen times
    /// from the default 30; the field takes the number directly and the stepper stays for ±1 nudges.
    /// Digits only, and deliberately NOT clamped up to 13 while typing — a half-typed "4" would jump
    /// to 13 mid-entry. Continue stays disabled below 13, which is the real gate.
    private var ageText: Binding<String> {
        Binding(
            get: { profile.age > 0 ? "\(profile.age)" : "" },
            set: { typed in
                let digits = typed.filter(\.isNumber).prefix(3)
                profile.age = min(Int(digits) ?? 0, 100)
            }
        )
    }

    /// The ±1 stepper's value. Reads through a floor of 13 so a half-typed age (or an empty field)
    /// can't hand `Stepper(value:in:)` a value outside its own range and leave the buttons stuck.
    private var steppedAge: Binding<Int> {
        Binding(
            get: { max(profile.age, 13) },
            set: { profile.age = $0 }
        )
    }

    /// One framed list: the name friends see, then age, weight, height, and the two labelled pickers that
    /// feed nutrition targets. One list with no caption of its own, so the whole step shows on one screen
    /// (the owner's note, 2026-12-02). The paragraph that used to follow it, announcing iPhone's age-range
    /// question, was removed on the owner's word the same day: the system sheet explains itself.
    private var bodyProfileField: some View {
        FernletFramedSection {
            nameRow
            ageRow
            // Weight, height and sex start "Not set" (TestFlight review, 2026-12): the first −/+ tap
            // starts from the stand-in, and only then is the value the person's.
            measureRow("Weight", value: BodyMeasurementEntry.weightBinding($profile.weightPounds),
                       range: BodyMeasurementEntry.weightRange(), isGiven: profile.isWeightGiven,
                       text: { OnboardingMeasureText.weight($0, imperial: $1) })
            measureRow("Height", value: BodyMeasurementEntry.heightBinding($profile.heightInches),
                       range: BodyMeasurementEntry.heightRange(), isGiven: profile.isHeightGiven,
                       text: { OnboardingMeasureText.height($0, imperial: $1) })
            // The same words Settings uses for these two fields (``BodyProfileFieldLabel``).
            FernletDropdown(BodyProfileFieldLabel.sex, selection: $profile.givenSex,
                            options: BodyMeasurementEntry.sexOptions) { sex in
                Text(verbatim: BodyMeasurementEntry.sexTitle(sex))
            }
            ActivityLevelField(level: $profile.activityLevel)
        }
    }

    /// A measurement row (design `b2-onb-6`): "Weight: **170 lb**" (or "**Not set**"), then the framed −/+ at the end.
    /// Voice Control answers to the field's word ("Weight"), not its value.
    private func measureRow(_ label: LocalizedStringKey, value: Binding<Double>, range: ClosedRange<Double>,
                            isGiven: Bool, text: @escaping (Double, Bool) -> String) -> some View {
        let shown = isGiven ? text(value.wrappedValue, BodyMeasurementEntry.usesImperial) : BodyMeasurementEntry.notSet
        return HStack(spacing: 12) {
            HStack(spacing: 0) {
                Text(label)
                Text(verbatim: ": ")
                Text(verbatim: shown).fontWeight(.bold)
            }
            .font(FernletFramedFont.rowTitle)
            .foregroundStyle(WorldPalette.bark)
            .accessibilityHidden(true)
            Spacer(minLength: 8)
            FernletStepper(label, value: value, in: range, step: 1, display: nil)
                .accessibilityValue(Text(verbatim: shown))
                .accessibilityInputLabels([Text(label)])
        }
    }

    /// The name friends see: the field's word, then the framed field filling the row. The word is drawn
    /// for the eye; the field carries it as its name for VoiceOver and Voice Control.
    private var nameRow: some View {
        HStack(spacing: 12) {
            Text("Your name")
                .font(FernletFramedFont.rowTitle)
                .foregroundStyle(WorldPalette.bark)
                .fixedSize()
                .accessibilityHidden(true)
            TextField("How friends will see you", text: $displayName, prompt: .fieldPrompt("How friends will see you"))
                .textInputAutocapitalization(.words)
                .sheetTextInput(font: .fernlet(.label))
                .accessibilityLabel("Your name")
                .accessibilityIdentifier("onboarding.displayName")
        }
    }

    /// Age: typed, with a framed −/+ beside it for one-year nudges.
    private var ageRow: some View {
        HStack(spacing: 12) {
            Text("Age")
                .font(FernletFramedFont.rowTitle)
                .foregroundStyle(WorldPalette.bark)
            TextField("30", text: ageText, prompt: .fieldPrompt("30"))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .sheetTextInput(font: .fernlet(.label))
                .frame(maxWidth: 90)
                .accessibilityLabel("Age")
                .accessibilityIdentifier("onboarding.profile.age")
            Spacer(minLength: 0)
            FernletStepper("Age", value: steppedAge, in: 13...100, step: 1)
                .fixedSize()
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            OnboardingScreenContainer(
                title: "A little about you.",
                subtitle: "These are optional except age. Fernlet never asks for weight goals.",
                voice: .sprout
            ) {
                bodyProfileField
            }
            SheetSaveBar(
                label: "Continue",
                disabled: profile.age < 13 || isRequestingAgeRange
            ) { isRequestingAgeRange = true }
        }
        .accessibilityIdentifier("onboarding.personal")
        // Ask on Continue rather than on appear, so the system sheet lands after the form has been
        // on screen rather than ambushing the step. `onFinish` advances whatever the answer was — a
        // declined or unavailable range is recorded as undetermined and never blocks onboarding.
        .requestsAgeRange(when: $isRequestingAgeRange, into: ageAssurance, onFinish: continueAction)
    }

}

/// Onboarding step for choosing an eating pattern (balanced, higher-protein, plant-forward,
/// lower-carb) via a column of ``OnboardingChoiceRow``s.
///
/// Writes only `preferences.dietaryPattern` on the coordinator model's draft; the subtitle copy is
/// deliberately gentle — the pattern tunes suggestions without imposing rules.
private struct OnboardingDietaryPatternScreen: View {
    @Binding var preferences: UserNutritionPreferences
    var continueAction: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            OnboardingScreenContainer(
                title: "How do you like to eat?",
                subtitle: "This tunes suggestions without locking you into rules.",
                voice: .sprout
            ) {
                VStack(spacing: 10) {
                    ForEach(DietaryPattern.allCases) { pattern in
                        OnboardingChoiceRow(
                            title: pattern.label,
                            subtitle: subtitle(for: pattern),
                            isSelected: preferences.dietaryPattern == pattern
                        ) {
                            FernletFeedback.system.select(pattern, in: &preferences.dietaryPattern)
                        }
                        .accessibilityIdentifier("onboarding.diet.\(pattern.rawValue)")
                    }
                }
            }
            SheetSaveBar(label: "Continue") { continueAction() }
        }
        .accessibilityIdentifier("onboarding.diet")
    }

    private func subtitle(for pattern: DietaryPattern) -> LocalizedStringKey {
        switch pattern {
        case .balanced: "A flexible mix of meals and snacks."
        case .higherProtein: "More protein-forward ideas when useful."
        case .plantForward: "More plants, legumes, grains, and produce."
        case .lowerCarb: "Lower-carb options without strict tracking."
        }
    }
}

/// A tappable single-select card row — icon, title, subtitle — with the house selected/unselected
/// styling (moss tint and stroke when chosen).
///
/// Used by ``OnboardingDietaryPatternScreen`` for its pattern choices; purely presentational, with
/// selection state and the tap action owned by the caller.
private struct OnboardingChoiceRow: View {
    var title: String
    var subtitle: LocalizedStringKey
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            OnboardingRadioCard(title: Text(verbatim: title), detail: Text(subtitle), isSelected: isSelected)
        }
        .buttonStyle(.plain)
        // Selection is drawn by the tick and the ring; the trait is the spoken one.
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        // Voice Control: the title alone is what a user reads off the card and says.
        .accessibilityInputLabels([Text(verbatim: title)])
    }
}

/// The value half of onboarding's weight and height steppers ("170 lb", "5 ft 8 in"), in the units
/// ``BodyMeasurementEntry`` steps in; the field's word ("Weight") is the stepper's own label.
nonisolated enum OnboardingMeasureText {
    static func weight(_ displayValue: Double, imperial: Bool) -> String {
        "\(Int(displayValue.rounded())) \(imperial ? "lb" : "kg")"
    }

    static func height(_ displayValue: Double, imperial: Bool) -> String {
        let whole = Int(displayValue.rounded())
        return imperial ? "\(whole / 12) ft \(whole % 12) in" : "\(whole) cm"
    }
}

// R8: the one custom condition — the App Review demo build only (`ReviewDemo`).
#if FERNLET_DEMO
extension OnboardingCoordinatorModel {
    /// The first step's "Look around with sample data": commits the demo persona the way ``complete()``
    /// commits a real answer set, plants the sample data under the demo passcode, and hands over to
    /// the app. Nothing here exists in a normal build.
    ///
    /// - Returns: false when the demo passcode could not be set up; nothing is committed then, and the
    ///   person stays on the first step.
    func startReviewDemo(lockService: FernletLockService) async -> Bool {
        // First, before the passcode or a single sample row (state-map risk `review-demo#1`).
        ReviewDemo.markActiveBeforeSeeding()
        guard let key = await ReviewDemo.configureLock(lockService) else {
            ReviewDemo.abandonStart(lockService: lockService)
            return false
        }
        profile = ReviewDemo.persona(from: profile)
        store.completeOnboarding(profile: profile, preferences: nutritionPreferences, goal: goal)
        store.replaceGoals(WorkoutPlanner.defaultGoals(
            level: goalPlanningLevel,
            interests: goalPlanningInterests,
            constraints: goalPlanningConstraints
        ))
        store.setWorkoutProfile(WorkoutProfile.fromOnboarding(
            level: goalPlanningLevel,
            interests: goalPlanningInterests,
            constraints: goalPlanningConstraints
        ))
        store.setProximityDisplayName(ReviewDemo.personaName)
        store.setCompanionName(starterName)
        await ReviewDemo.seed(store: store, lockService: lockService, key: key)
        markFinishedOnDevice()
        FernletFeedback.system.play(.done)
        onComplete()
        return true
    }
}
#endif
