// OnboardingLaunchGateTests.swift
// FernletTests
//
// Owner's bug, 2026-11-20: "every so often, the onboarding screen shows up instead of the app".
//
// The cause these reproduce: the completion bit lives in `UserDefaults.standard`, which iOS cannot
// read before the first unlock after a restart. A process started then (a drive relaunch, a
// background refresh, a prewarm) reads `false` and `@AppStorage` keeps it, so tapping the icon later
// showed onboarding. A locked read is modelled here the way the app sees it — the defaults bit reads
// `false` — while the store's own settings (which load only after an unlock) say finished.
//
// What these pin:
//   * An unreadable defaults domain never means "new person" while the store says finished.
//   * Nothing finished + still locked = wait for the unlock, never onboarding.
//   * A decision holds: the app is never swapped for onboarding by a later read, and an iCloud pull
//     mid-onboarding does not yank a new person into the app.
//   * Onboarding can never overwrite a finished setup, and over an existing passcode it skips the
//     lock step and offers "Continue to Fernlet", which writes nothing else.
//   * Owner, 2026-11-29 (it still showed "randomly throughout"): a third witness, the
//     `OnboardingCompletionMarker` file, is written at every finish and healed from the others;
//     any one of the three shows the app, and onboarding shows only when all three agree.
//   * Owner, 2026-12-02 (the onboarding walk): the steps start at "Make Sprout yours", the furthest
//     step reached is never lowered by Back, a phone that already holds a passcode opens on a screen
//     of its own before step 1, the one Back decision (`currentBackAction`), and "Start Fernlet"
//     finishing exactly once (`beginFinishing()` / `finishOnce()`).
//
// Filter at SUITE level (`-only-testing:FernletTests/OnboardingLaunchGateTests`).

import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

@MainActor
struct OnboardingLaunchGateTests {

    private typealias Gate = OnboardingLaunchGate

    private func evidence(
        defaults: Bool = false, settings: Bool = false, unlocked: Bool = true, passcode: Bool = false,
        marker: Bool = false
    ) -> Gate.Evidence {
        // `launchedToStartOver` is pinned off: its default reads this process's launch arguments.
        Gate.Evidence(defaultsSayFinished: defaults, settingsSayFinished: settings,
                      protectedDataAvailable: unlocked, passcodeConfigured: passcode,
                      markerSaysFinished: marker, launchedToStartOver: false)
    }

    /// A marker in a directory of its own, so no test touches the app's real one.
    private func isolatedMarker() -> OnboardingCompletionMarker {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("fernlet.tests.onboardingMarker.\(UUID().uuidString)", isDirectory: true)
        return OnboardingCompletionMarker(url: directory.appendingPathComponent(OnboardingCompletionMarker.fileName))
    }

    private func isolatedDefaults() -> UserDefaults {
        UserDefaults(suiteName: "fernlet.tests.onboardingLaunchGate.\(UUID().uuidString)") ?? .standard
    }

    // MARK: - The decision table

    /// The bug itself: a locked launch read the defaults bit as `false`, the store says finished.
    @Test func lockedDefaultsReadWithFinishedStoreShowsTheApp() {
        #expect(Gate.decide(evidence(defaults: false, settings: true, unlocked: false)) == .app)
        #expect(Gate.decide(evidence(defaults: false, settings: true, unlocked: true)) == .app)
    }

    /// A launch asked to start over (the DEBUG `-resetOnboarding` flag) sets the store's witness aside, so a
    /// reset after one finished run opens step 1 again; the device's own bit and marker still count, and
    /// without the flag the store's witness decides as before. Found 2026-12-02: the onboarding UI tests that
    /// ran after one finished run opened Home.
    @Test func aLaunchAskedToStartOverSetsTheStoresWitnessAside() {
        var startOver = evidence(settings: true)
        startOver.launchedToStartOver = true
        #expect(Gate.decide(startOver) == .onboarding(existingSetup: false))
        startOver.passcodeConfigured = true
        #expect(Gate.decide(startOver) == .onboarding(existingSetup: true))
        startOver.defaultsSayFinished = true
        #expect(Gate.decide(startOver) == .app, "the device's own bit no longer counts")
        var marked = evidence(settings: true, marker: true)
        marked.launchedToStartOver = true
        #expect(Gate.decide(marked) == .app, "the marker no longer counts")
        #expect(Gate.decide(evidence(settings: true)) == .app)
    }

    /// Either witness alone is enough.
    @Test func eitherWitnessShowsTheApp() {
        #expect(Gate.decide(evidence(defaults: true, settings: false)) == .app)
        #expect(Gate.decide(evidence(defaults: true, settings: false, unlocked: false)) == .app)
    }

    /// Nothing says finished and the phone is still locked: wait, never onboarding.
    @Test func nothingReadableWhileLockedWaitsForTheUnlock() {
        #expect(Gate.decide(evidence(unlocked: false)) == .waitForUnlock)
        #expect(Gate.decide(evidence(unlocked: false, passcode: true)) == .waitForUnlock)
    }

    /// A genuinely new phone gets onboarding; one holding a passcode gets the existing-setup flow.
    @Test func unlockedWithNothingFinishedShowsOnboarding() {
        #expect(Gate.decide(evidence()) == .onboarding(existingSetup: false))
        #expect(Gate.decide(evidence(passcode: true)) == .onboarding(existingSetup: true))
    }

    // MARK: - Settling

    /// The wait gives way to the decision the unlock makes.
    @Test func theUnlockEdgeReplacesTheWait() {
        let e = evidence(settings: true)
        #expect(Gate.settle(current: .waitForUnlock, next: Gate.decide(e), evidence: e) == .app)
        let fresh = evidence()
        #expect(Gate.settle(current: .waitForUnlock, next: Gate.decide(fresh), evidence: fresh)
                == .onboarding(existingSetup: false))
    }

    /// The app is never swapped for onboarding by a later read.
    @Test func theAppHoldsAgainstALaterRead() {
        let e = evidence(unlocked: true)
        #expect(Gate.settle(current: .app, next: Gate.decide(e), evidence: e) == .app)
        let locked = evidence(unlocked: false)
        #expect(Gate.settle(current: .app, next: Gate.decide(locked), evidence: locked) == .app)
    }

    /// An iCloud settings pull landing mid-onboarding does not end the flow; the device's own bit
    /// (which onboarding's finish writes) does.
    @Test func onboardingGivesWayOnlyToTheDevicesOwnBit() {
        let pulled = evidence(settings: true)
        #expect(Gate.settle(current: .onboarding(existingSetup: false), next: Gate.decide(pulled), evidence: pulled)
                == .onboarding(existingSetup: false))
        let finished = evidence(defaults: true)
        #expect(Gate.settle(current: .onboarding(existingSetup: false), next: Gate.decide(finished), evidence: finished)
                == .app)
    }

    /// The bit is healed only when another witness says finished, the app shows, and the write can land.
    @Test func healsTheDefaultsBitOnlyWhenUnlocked() {
        #expect(Gate.shouldHealDefaults(evidence(settings: true, unlocked: true), settled: .app))
        #expect(Gate.shouldHealDefaults(evidence(marker: true), settled: .app))
        #expect(!Gate.shouldHealDefaults(evidence(settings: true, unlocked: false), settled: .app))
        #expect(!Gate.shouldHealDefaults(evidence(defaults: true, settings: true), settled: .app))
        #expect(!Gate.shouldHealDefaults(evidence(), settled: .onboarding(existingSetup: false)))
    }

    // MARK: - The marker file (2026-11-29)

    /// The marker alone shows the app, even while the phone is still locked: it is the witness a
    /// pre-unlock launch can read when the other two read empty.
    @Test func theMarkerAloneShowsTheApp() {
        #expect(Gate.decide(evidence(marker: true)) == .app)
        #expect(Gate.decide(evidence(unlocked: false, marker: true)) == .app)
        #expect(Gate.decide(evidence(passcode: true, marker: true)) == .app)
    }

    /// The marker is the device's own witness, so onboarding gives way to it like the bit.
    @Test func onboardingGivesWayToTheMarker() {
        let finished = evidence(marker: true)
        #expect(Gate.settle(current: .onboarding(existingSetup: true), next: Gate.decide(finished), evidence: finished)
                == .app)
    }

    /// A settings pull mid-onboarding is never healed into a device witness: if it were, the next
    /// edge would read the healed bit or marker and end a new person's onboarding.
    @Test func aSettingsPullMidOnboardingHealsNothing() {
        let pulled = evidence(settings: true)
        let settled = Gate.settle(current: .onboarding(existingSetup: false), next: Gate.decide(pulled), evidence: pulled)
        #expect(settled == .onboarding(existingSetup: false))
        #expect(!Gate.shouldHealDefaults(pulled, settled: settled))
        #expect(!Gate.shouldHealMarker(pulled, settled: settled))
    }

    /// An install from before the marker gets one at its first unlocked edge in the app.
    @Test func healsAMissingMarkerOnceTheAppShows() {
        #expect(Gate.shouldHealMarker(evidence(defaults: true), settled: .app))
        #expect(Gate.shouldHealMarker(evidence(settings: true), settled: .app))
        #expect(!Gate.shouldHealMarker(evidence(defaults: true, marker: true), settled: .app))
        #expect(!Gate.shouldHealMarker(evidence(defaults: true, unlocked: false), settled: .app))
        #expect(!Gate.shouldHealMarker(evidence(), settled: .onboarding(existingSetup: false)))
    }

    /// Write, read and remove round-trip, and a second write is harmless.
    @Test func theMarkerFileRoundTrips() {
        let marker = isolatedMarker()
        #expect(!marker.isPresent)
        marker.write()
        #expect(marker.isPresent)
        marker.write()
        #expect(marker.isPresent)
        marker.remove()
        #expect(!marker.isPresent)
    }

    // MARK: - Onboarding can never overwrite a finished setup

    /// Walking the whole flow over a store that already finished onboarding replaces nothing.
    @Test func completingOverAFinishedSetupKeepsEverything() {
        let store = makeTestStore()
        store.completeOnboarding(profile: store.settings.userProfile,
                                 preferences: store.settings.nutritionPreferences, goal: .strength)
        store.setCompanionName("Bramble")
        let defaults = isolatedDefaults()
        let marker = isolatedMarker()
        var completed = 0
        let model = OnboardingCoordinatorModel(store: store, defaults: defaults, marker: marker,
                                               onComplete: { completed += 1 })
        model.goal = .recovery
        model.starterName = "Someone else"

        model.complete()

        #expect(store.settings.selectedGoal == .strength, "onboarding overwrote the person's goal")
        #expect(store.settings.companionName == "Bramble", "onboarding overwrote the companion's name")
        #expect(defaults.bool(forKey: OnboardingDefaults.hasCompletedOnboardingKey))
        #expect(marker.isPresent, "the finish wrote no marker")
        #expect(completed == 1)
    }

    /// "Continue to Fernlet" marks onboarding finished and writes nothing else.
    @Test func continueWithExistingSetupWritesOnlyTheCompletionBit() {
        let store = makeTestStore()
        let goalBefore = store.settings.selectedGoal
        let profileBefore = store.settings.userProfile
        let defaults = isolatedDefaults()
        let marker = isolatedMarker()
        var completed = 0
        let model = OnboardingCoordinatorModel(store: store, defaults: defaults, existingSetup: true,
                                               marker: marker, onComplete: { completed += 1 })
        model.goal = goalBefore == .recovery ? .strength : .recovery

        model.continueWithExistingSetup()

        #expect(store.settings.hasCompletedOnboarding)
        #expect(store.settings.selectedGoal == goalBefore)
        #expect(store.settings.userProfile == profileBefore)
        #expect(defaults.bool(forKey: OnboardingDefaults.hasCompletedOnboardingKey))
        #expect(marker.isPresent, "Continue to Fernlet wrote no marker")
        #expect(completed == 1)
    }

    /// Without an existing setup the shortcut does nothing.
    @Test func continueWithoutAnExistingSetupDoesNothing() {
        let store = makeTestStore()
        let defaults = isolatedDefaults()
        let marker = isolatedMarker()
        let model = OnboardingCoordinatorModel(store: store, defaults: defaults, marker: marker, onComplete: {})
        model.continueWithExistingSetup()
        #expect(!store.settings.hasCompletedOnboarding)
        #expect(!defaults.bool(forKey: OnboardingDefaults.hasCompletedOnboardingKey))
        #expect(!marker.isPresent)
    }

    /// Over an existing passcode the lock step is skipped both ways, so it can never be offered, and
    /// the furthest step follows the skip.
    @Test func theLockStepIsSkippedOverAnExistingPasscode() {
        let model = OnboardingCoordinatorModel(store: makeTestStore(), defaults: isolatedDefaults(),
                                               existingSetup: true, marker: isolatedMarker(), onComplete: {})
        model.startNewSetup()
        #expect(model.skipsLockSetup)
        model.advance()
        #expect(model.step == .starterCustomization)
        model.advance()
        #expect(model.step == .storageChoice, "the lock step was offered over an existing passcode")
        #expect(model.furthestStep == .storageChoice)
        model.back()
        #expect(model.step == .starterCustomization, "Back landed on the lock step")
        #expect(model.furthestStep == .storageChoice)

        let fresh = OnboardingCoordinatorModel(store: makeTestStore(), defaults: isolatedDefaults(),
                                            marker: isolatedMarker(), onComplete: {})
        #expect(!fresh.skipsLockSetup)
        fresh.advance()
        fresh.advance()
        #expect(fresh.step == .lockSetup)
        #expect(fresh.furthestStep == .lockSetup)
    }

    // MARK: - The walk (2026-12-02)

    private typealias Step = OnboardingCoordinatorModel.Step

    /// A new person's flow, writing only to throwaway places.
    private func freshModel(onComplete: @escaping () -> Void = {}) -> OnboardingCoordinatorModel {
        OnboardingCoordinatorModel(store: makeTestStore(), defaults: isolatedDefaults(),
                                   marker: isolatedMarker(), onComplete: onComplete)
    }

    /// Whether the Back chip is drawn on the screen showing now.
    private func hasBack(_ model: OnboardingCoordinatorModel) -> Bool {
        model.currentBackAction != nil
    }

    /// Sprout says hello first, then is made the person's own (the owner's note, 2026-12-02); the rest keep
    /// the order they had.
    @Test func theStepsStartAtSproutsHelloAndRunInTheApprovedOrder() {
        let approved: [Step] = [.welcome, .starterCustomization, .lockSetup, .storageChoice, .goal,
                                .personalDetails, .dietaryPattern, .permissions]
        #expect(Step.allCases == approved)

        let model = freshModel()
        #expect(model.step == .welcome)
        #expect(model.furthestStep == .welcome)
        #expect(!model.canGoBack)
        #expect(!model.isShowingExistingSetup)
        #expect(!model.isFinishing)

        var visited = [model.step]
        for _ in approved.dropFirst() {
            model.advance()
            visited.append(model.step)
        }
        #expect(visited == approved, "advance() no longer walks the steps in order")
        #expect(model.canGoBack)
    }

    /// The map keeps what the walk has reached: Back never lowers the furthest step, and going
    /// forward again raises it only past where it already was.
    @Test func theFurthestStepIsRaisedByAdvanceAndNeverLoweredByBack() {
        let model = freshModel()
        model.advance()
        model.advance()
        model.advance()
        #expect(model.step == .storageChoice)
        #expect(model.furthestStep == .storageChoice)

        model.back()
        model.back()
        #expect(model.step == .starterCustomization)
        #expect(model.furthestStep == .storageChoice, "Back lowered the furthest step")

        model.advance()
        #expect(model.step == .lockSetup)
        #expect(model.furthestStep == .storageChoice, "walking forward again under the furthest step moved it")

        model.advance()
        model.advance()
        #expect(model.step == .goal)
        #expect(model.furthestStep == .goal)

        // Back is a no-op on the first step, whichever step that is.
        for _ in Step.allCases { model.back() }
        #expect(model.step == .welcome)
        #expect(!model.canGoBack)
        #expect(model.furthestStep == .goal)
    }

    /// The goal step's second page (the owner's note, 2026-12-02): the goal cards' Continue shows level,
    /// interests and constraints on a page of their own, still step 5; its Back returns to the cards with
    /// what was typed kept, and its Continue moves on.
    @Test func theGoalStepShowsItsSecondPageBeforeMovingOn() {
        let model = freshModel()
        while model.step != .goal { model.advance() }
        #expect(!model.isShowingGoalDetails)

        model.goalChosen()
        #expect(model.isShowingGoalDetails)
        #expect(model.step == .goal, "the second page is not a step of its own")
        model.goalPlanningInterests = "running"

        model.currentBackAction?()
        #expect(!model.isShowingGoalDetails, "Back on the second page did not return to the goal cards")
        #expect(model.step == .goal)
        #expect(model.goalPlanningInterests == "running")

        model.goalChosen()
        model.confirmGoalDetails()
        #expect(model.step == .personalDetails)
        #expect(!model.isShowingGoalDetails)

        model.back()
        #expect(model.step == .goal)
        #expect(!model.isShowingGoalDetails, "Back from the next step landed past the goal cards")
    }

    /// A phone that already holds a passcode opens on the already-set-up screen; "Set up as a new
    /// person" goes on to step 1 with nothing written, and only step 1's Back returns to it.
    @Test func theAlreadySetUpScreenComesBeforeStepOneAndWritesNothing() {
        let store = makeTestStore()
        let defaults = isolatedDefaults()
        let marker = isolatedMarker()
        var completed = 0
        let model = OnboardingCoordinatorModel(store: store, defaults: defaults, existingSetup: true,
                                               marker: marker, onComplete: { completed += 1 })
        #expect(model.isShowingExistingSetup)
        #expect(model.step == .welcome)

        model.startNewSetup()
        #expect(!model.isShowingExistingSetup)
        #expect(model.step == .welcome, "Set up as a new person skipped a step")

        model.returnToExistingSetup()
        #expect(model.isShowingExistingSetup, "step 1 could not return to the already-set-up screen")

        // Past step 1 there is a step to go back to, so the screen is out of reach.
        model.startNewSetup()
        model.advance()
        model.returnToExistingSetup()
        #expect(!model.isShowingExistingSetup, "a later step returned to the already-set-up screen")
        #expect(model.step == .starterCustomization)

        #expect(!store.settings.hasCompletedOnboarding)
        #expect(!defaults.bool(forKey: OnboardingDefaults.hasCompletedOnboardingKey))
        #expect(!marker.isPresent)
        #expect(completed == 0)
    }

    /// A plain first run can never reach the already-set-up screen.
    @Test func aNewPersonNeverSeesTheAlreadySetUpScreen() {
        let model = freshModel()
        #expect(!model.isShowingExistingSetup)
        model.startNewSetup()
        model.returnToExistingSetup()
        #expect(!model.isShowingExistingSetup)
        #expect(model.step == .welcome)
    }

    /// The one Back decision for a new person: no chip on step 1, `back()` everywhere after it.
    @Test func backIsMissingOnStepOneAndGoesBackAStepAfterIt() {
        let model = freshModel()
        #expect(!hasBack(model), "step 1 drew a Back with nowhere to go")

        model.advance()
        #expect(hasBack(model))
        model.currentBackAction?()
        #expect(model.step == .welcome)
        #expect(!hasBack(model))

        model.advance()
        model.advance()
        model.currentBackAction?()
        #expect(model.step == .starterCustomization)
    }

    /// The one Back decision over an existing passcode: none on the already-set-up screen, back to
    /// that screen from step 1, and a plain step back from every later step.
    @Test func backOverAnExistingPasscodeReturnsToTheAlreadySetUpScreenOnlyFromStepOne() {
        let model = OnboardingCoordinatorModel(store: makeTestStore(), defaults: isolatedDefaults(),
                                               existingSetup: true, marker: isolatedMarker(), onComplete: {})
        #expect(!hasBack(model), "the already-set-up screen drew a Back")

        model.startNewSetup()
        #expect(hasBack(model), "step 1 after Set up as a new person has no way back")
        model.currentBackAction?()
        #expect(model.isShowingExistingSetup)
        #expect(model.step == .welcome)
        #expect(!hasBack(model))

        model.startNewSetup()
        model.advance()
        model.currentBackAction?()
        #expect(model.step == .welcome, "Back from step 2 did not go back a step")
        #expect(!model.isShowingExistingSetup, "Back from step 2 jumped to the already-set-up screen")
    }

    /// "Start Fernlet" is let through once, hands over once however often the slide reports its end,
    /// and never before the tap; Back is off while the paper slides away.
    @Test func startFernletBeginsOnceAndFinishesOnce() {
        let store = makeTestStore()
        let defaults = isolatedDefaults()
        let marker = isolatedMarker()
        var completed = 0
        let model = OnboardingCoordinatorModel(store: store, defaults: defaults, marker: marker,
                                               onComplete: { completed += 1 })
        model.advance()
        #expect(hasBack(model))

        model.finishOnce()
        #expect(completed == 0, "finishOnce() ran before Start Fernlet was tapped")
        #expect(!store.settings.hasCompletedOnboarding)
        #expect(!defaults.bool(forKey: OnboardingDefaults.hasCompletedOnboardingKey))
        #expect(!marker.isPresent)
        #expect(!model.isFinishing)

        #expect(model.beginFinishing())
        #expect(model.isFinishing)
        #expect(!model.beginFinishing(), "a second tap was let through")
        #expect(!hasBack(model), "Back stayed on while finishing")
        #expect(completed == 0, "beginFinishing() handed over before the slide ended")
        #expect(!store.settings.hasCompletedOnboarding)

        model.finishOnce()
        model.finishOnce()
        #expect(completed == 1, "the hand-over to the app ran \(completed) times")
        #expect(store.settings.hasCompletedOnboarding)
        #expect(defaults.bool(forKey: OnboardingDefaults.hasCompletedOnboardingKey))
        #expect(marker.isPresent)
        #expect(!model.beginFinishing())
    }

    /// The name tag and the map's Sprout show the saved companion on the already-set-up screen, and
    /// the one being made on the steps.
    @Test func theTagAndTheMapShowTheSavedCompanionThenTheOneBeingMade() {
        let store = makeTestStore()
        store.setCompanionName("Bramble")
        var saved = store.settings.companionAppearance
        saved.bodyColor = .rose
        store.setCompanionAppearance(saved)
        let model = OnboardingCoordinatorModel(store: store, defaults: isolatedDefaults(), existingSetup: true,
                                               marker: isolatedMarker(), onComplete: {})
        #expect(model.tagName == "Bramble")
        #expect(model.mapAppearance == saved)

        model.startNewSetup()
        #expect(model.tagName == CompanionName.standard)
        model.starterName = "  Pip "
        #expect(model.tagName == "Pip")
        model.starterName = ""
        #expect(model.tagName == CompanionName.standard, "an emptied name left the tag blank")

        model.starterColor = .moss
        var made = CompanionAppearance.standard
        made.bodyColor = .moss
        #expect(model.mapAppearance == made)
    }
}
