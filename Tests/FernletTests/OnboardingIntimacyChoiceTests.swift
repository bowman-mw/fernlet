// OnboardingIntimacyChoiceTests.swift
// FernletTests
//
// The intimacy-tracking opt-out right after the onboarding age gate (owner call: intimacy tracking
// stays visible by default for users verified 16+, and onboarding presents the option to disable it
// after the age gate).
//
// What these pin, each against the model the real screens drive (`OnboardingCoordinatorModel`):
//   * The choice lands in the SAME setting the Settings toggle drives, through the same setter, and
//     survives a reload.
//   * The default is unchanged: `intimacyTrackingVisible` still defaults on, the choice opens on
//     "keep", and a user who keeps it (or never answers) leaves the setting untouched.
//   * Under-16 and undetermined users never see the choice, and their setting is never written.
//   * Turning it off HIDES — the gated store reads nothing — and deletes nothing: the sealed row is
//     still there for a reader whose gate is open.
//
// Filter at SUITE level (`-only-testing:FernletTests/OnboardingIntimacyChoiceTests`) — a method-level
// filter matches no Swift Testing case and still prints a green banner.

import CoreData
import CryptoKit
import Foundation
import Testing
import CloudKitSync
import FernletDomainModel
import FernletPersistence
import PrivateHealthStore
import PrivateStoreCore
@testable import Fernlet

/// Every way the 16+ intimacy gate can still be CLOSED when the onboarding age check answers.
enum ClosedIntimacyGate: String, CaseIterable, Sendable {
    /// The system was never asked (or the request never came back) — the fail-closed start.
    case neverAsked
    /// "Don't Share", or an account with no age information.
    case declined
    /// A bracket entirely under 13.
    case underThirteen
    /// The band that motivated the split: old enough for nearby chat, not for intimacy.
    case thirteenToSixteen
    /// A 16+ bracket the system returned WITHOUT provenance — deliberately not enough to open a gate.
    case sixteenPlusWithoutProvenance
    /// Placed under the line, then a re-check that shared nothing: still under it.
    case belowThenDeclined
    /// Placed under the line, then a "sharing" answer with no age in it: still under it.
    case belowThenEmptyAnswer
    /// Apple says 18 or older (an adult's Apple Account on the phone), the person typed 15.
    case typedUnderSixteen
    /// Apple gave no age, the person typed 14.
    case typedUnderSixteenUnknownAge

    /// Whether Apple placed the person under 16, as opposed to never having ruled.
    var isBelow: Bool {
        switch self {
        case .underThirteen, .thirteenToSixteen, .belowThenDeclined, .belowThenEmptyAnswer,
             .typedUnderSixteen, .typedUnderSixteenUnknownAge: true
        case .neverAsked, .declined, .sixteenPlusWithoutProvenance: false
        }
    }

    /// Puts `store` into this state: Apple's answer, and for the typed cases the profile age too.
    @MainActor
    func apply(to store: FernletStore) {
        let ageAssurance = store.ageAssurance
        switch self {
        case .neverAsked:
            ageAssurance.clear()
        case .declined:
            ageAssurance.applyUndetermined()
        case .underThirteen:
            ageAssurance.applyDetermination(lowerBound: nil, upperBound: 12, provenance: .guardianDeclared)
        case .thirteenToSixteen:
            ageAssurance.applyDetermination(lowerBound: 13, upperBound: 15, provenance: .guardianDeclared)
        case .sixteenPlusWithoutProvenance:
            ageAssurance.applyDetermination(lowerBound: 16, upperBound: nil, provenance: nil)
        case .belowThenDeclined:
            ageAssurance.applyDetermination(lowerBound: 13, upperBound: 15, provenance: .selfDeclared)
            ageAssurance.applyUndetermined()
        case .belowThenEmptyAnswer:
            ageAssurance.applyDetermination(lowerBound: 13, upperBound: 15, provenance: .selfDeclared)
            ageAssurance.applyDetermination(lowerBound: nil, upperBound: nil, provenance: nil)
        case .typedUnderSixteen:
            store.settings.userProfile.age = 15
            ageAssurance.applyDetermination(lowerBound: 18, upperBound: nil, provenance: .selfDeclared)
        case .typedUnderSixteenUnknownAge:
            store.settings.userProfile.age = 14
            ageAssurance.applyUndetermined()
        }
    }
}

@MainActor
struct OnboardingIntimacyChoiceTests {

    // MARK: - Fixtures

    /// A throwaway defaults suite for the model's own writes (`lockSetupDeferred`,
    /// `hasCompletedOnboarding`), so `complete()` never touches the test host's `.standard`.
    private func isolatedDefaults() -> UserDefaults {
        UserDefaults(suiteName: "fernlet.tests.onboardingIntimacy.\(UUID().uuidString)") ?? .standard
    }

    /// A completion marker in a directory of its own, so `complete()` never writes the app's real one.
    private func isolatedMarker() -> OnboardingCompletionMarker {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("fernlet.tests.onboardingIntimacy.\(UUID().uuidString)", isDirectory: true)
        return OnboardingCompletionMarker(url: directory.appendingPathComponent(OnboardingCompletionMarker.fileName))
    }

    /// An onboarding model standing on the personal-details step — the step that runs the age check.
    /// Walked there with the real `advance()`, bounded by the step count.
    private func modelAtPersonalDetails(_ store: FernletStore) -> OnboardingCoordinatorModel {
        let model = OnboardingCoordinatorModel(store: store, defaults: isolatedDefaults(), marker: isolatedMarker(), onComplete: {})
        for _ in OnboardingCoordinatorModel.Step.allCases where model.step != .personalDetails {
            model.advance()
        }
        #expect(model.step == .personalDetails)
        return model
    }

    /// A 16+ answer with provenance — the only kind of bracket that opens the intimacy gate.
    private func seedSixteenPlus(_ store: FernletStore) {
        store.ageAssurance.applyDetermination(
            lowerBound: AgeGate.intimacy.minimumAge, upperBound: nil, provenance: .selfDeclared
        )
    }

    /// Walks the choice the way the UI does: the age check answers, the personal-details step swaps to
    /// its second page (still the same step), the user picks and taps Continue, and the flow moves on.
    private func answerIntimacyChoice(_ model: OnboardingCoordinatorModel, keep: Bool) {
        model.ageCheckFinished()
        #expect(model.isShowingIntimacyChoice, "a 16+ user must be offered the choice after the age check")
        #expect(model.step == .personalDetails, "the choice is a page of the personal-details step, not a step")
        model.confirmIntimacyTrackingChoice(keep: keep)
        #expect(!model.isShowingIntimacyChoice)
        #expect(model.step == .dietaryPattern, "Continue must move the flow on")
    }

    // MARK: - The choice persists to the Settings setting

    /// "Turn it off" writes `intimacyTrackingVisible` — the field the Settings toggle reads — through
    /// `setIntimacyTrackingVisible`, the setter the toggle drives, and the value survives a reload.
    @Test func theChoicePersistsToTheSettingsSetting() {
        let sidecar = uniqueSensitiveVisibilityDefaults()
        let (store, repository, _) = makeTestStoreWithRepositories(sensitiveVisibilityDefaults: sidecar)
        seedSixteenPlus(store)
        let model = modelAtPersonalDetails(store)

        answerIntimacyChoice(model, keep: false)
        // Draft until the flow completes, like every other onboarding choice.
        #expect(store.settings.intimacyTrackingVisible, "the answer must not persist before complete()")

        model.complete()

        #expect(!store.settings.intimacyTrackingVisible, "the answer did not reach the Settings setting")
        #expect(!store.isIntimacyTrackingVisible)
        // Written through the Settings setter, not around it: only `setIntimacyTrackingVisible` records
        // the device-local resolution, which is what keeps a mixed-version key-drop from reopening it.
        #expect(sidecar.object(forKey: "sensitiveVisibilityResolvedIntimacyVisible") as? Bool == false,
                "the answer bypassed the setter the Settings toggle uses")
        // Settings shows the toggle (not the age notice) for this user, bound to the value just written.
        #expect(store.isIntimateLoggingAllowed)

        store.flushPendingSnapshotSave()
        let reloaded = repository.loadSnapshot(todayKey: store.todayKey).settings
        #expect(!reloaded.intimacyTrackingVisible, "the answer did not survive a reload")
    }

    // MARK: - The default is unchanged

    /// The setting still defaults on, the choice opens on "keep", and keeping it — or never answering —
    /// leaves the setting exactly where it was.
    @Test func theDefaultIsUnchanged() {
        #expect(FernletSettings().intimacyTrackingVisible, "the default flipped")

        let store = makeTestStore()
        seedSixteenPlus(store)
        let model = modelAtPersonalDetails(store)
        #expect(model.keepsIntimacyTracking, "the choice must open on \"keep\"")

        answerIntimacyChoice(model, keep: true)
        model.complete()

        #expect(store.settings.intimacyTrackingVisible)
        #expect(store.isIntimacyTrackingVisible)

        let untouched = makeTestStore()
        seedSixteenPlus(untouched)
        OnboardingCoordinatorModel(store: untouched, defaults: isolatedDefaults(), marker: isolatedMarker(), onComplete: {}).complete()
        #expect(untouched.settings.intimacyTrackingVisible, "completing without the choice changed the default")
        #expect(untouched.isIntimacyTrackingVisible)
    }

    /// Coming back to the choice shows the answer already given, not the default.
    @Test func theChoiceReopensOnTheAnswerAlreadyGiven() {
        let store = makeTestStore()
        seedSixteenPlus(store)
        let model = modelAtPersonalDetails(store)
        answerIntimacyChoice(model, keep: false)

        model.back()
        #expect(model.step == .personalDetails)
        #expect(!model.keepsIntimacyTracking, "going back lost the answer")
    }

    // MARK: - Under 16 and undetermined never see it

    /// For every closed-gate outcome the age check can produce, the step moves straight on, the choice
    /// never appears, and the setting is never written — intimacy stays hidden exactly as before.
    @Test(arguments: ClosedIntimacyGate.allCases)
    func underSixteenAndUndeterminedUsersNeverSeeTheChoice(gate: ClosedIntimacyGate) {
        let store = makeTestStore()
        gate.apply(to: store)
        let model = modelAtPersonalDetails(store)

        #expect(!model.offersIntimacyTrackingChoice)
        model.ageCheckFinished()

        #expect(!model.isShowingIntimacyChoice, "\(gate.rawValue): the choice was offered")
        #expect(model.step == .dietaryPattern, "\(gate.rawValue): the flow did not move on")

        model.complete()
        #expect(store.settings.intimacyTrackingVisible, "\(gate.rawValue): the setting was written")
        #expect(!store.isIntimacyTrackingVisible, "\(gate.rawValue): the age gate stopped hiding intimacy")
    }

    /// Apple's four answers to gates 13/16/18, with the bounds it really returns (inclusive upper edges:
    /// "12 or younger", "13 to 15", "16 to 17", "18 or older"), under every provenance. Only the last
    /// two may reach the page.
    @Test(arguments: [
        (lower: nil, upper: 12, offered: false), (lower: 13, upper: 15, offered: false),
        (lower: 16, upper: 17, offered: true), (lower: 18, upper: nil, offered: true),
    ] as [(lower: Int?, upper: Int?, offered: Bool)],
    [AgeAssuranceProvenance.selfDeclared, .guardianDeclared, .confirmed])
    func theChoiceFollowsApplesFourBrackets(
        answer: (lower: Int?, upper: Int?, offered: Bool), provenance: AgeAssuranceProvenance
    ) {
        let store = makeTestStore()
        let model = modelAtPersonalDetails(store)
        store.ageAssurance.applyDetermination(lowerBound: answer.lower, upperBound: answer.upper, provenance: provenance)
        model.ageCheckFinished()
        #expect(model.isShowingIntimacyChoice == answer.offered)
        #expect(model.step == (answer.offered ? .personalDetails : .dietaryPattern))
    }

    /// Apple answers from the Apple Account's birth date, and the account on the phone may not be the
    /// person's own (or may carry an older birth date). The age typed on the same screen is the one
    /// thing Fernlet hears from the person, so an age under 16 there keeps the page away whatever Apple
    /// says. It only ever closes: 16 and over typed changes nothing.
    @Test(arguments: [13, 14, 15, 16, 30], [(lower: 16, upper: 17), (lower: 18, upper: nil)] as [(lower: Int, upper: Int?)])
    func anAgeTypedUnderSixteenKeepsThePageAwayWhateverAppleSays(typed: Int, apple: (lower: Int, upper: Int?)) {
        let store = makeTestStore()
        let model = modelAtPersonalDetails(store)
        model.profile.age = typed
        store.ageAssurance.applyDetermination(lowerBound: apple.lower, upperBound: apple.upper, provenance: .selfDeclared)

        model.ageCheckFinished()

        #expect(model.isShowingIntimacyChoice == (typed >= 16), "typed \(typed)")
        model.complete()
        #expect(store.isIntimateLoggingAllowed == (typed >= 16), "typed \(typed): the gate after onboarding")
        #expect(store.isIntimacyTrackingVisible == (typed >= 16), "typed \(typed): intimacy after onboarding")
    }

    /// The page follows THIS run's answer from Apple. A confirmation left on the device by whoever set
    /// it up before says nothing about the person onboarding now: if they share nothing, they are not
    /// asked.
    @Test func aStandingManualConfirmationNeverRaisesTheChoice() {
        let store = makeTestStore()
        store.ageAssurance.selfAttest(.intimacy)
        #expect(store.isIntimateLoggingAllowed, "the fixture must start with the gate opened by hand")
        let model = modelAtPersonalDetails(store)

        store.ageAssurance.applyUndetermined()
        model.ageCheckFinished()

        #expect(!model.isShowingIntimacyChoice, "asked on somebody else's word")
        #expect(model.step == .dietaryPattern)
    }

    /// Apple's answer is asynchronous: it can land after Back has left the step. It moves nothing then,
    /// and the step asks again when it is reached again.
    @Test func anAnswerLandingAfterBackMovesNothing() {
        let store = makeTestStore()
        let model = modelAtPersonalDetails(store)
        model.back()
        #expect(model.step == .goal)

        seedSixteenPlus(store)
        model.ageCheckFinished()

        #expect(model.step == .goal, "a late answer moved the flow")
        #expect(!model.isShowingIntimacyChoice, "a late answer raised the page over another step")
    }

    /// The page is never a latch: if the verdict moves below the line while it is up, it is gone, and
    /// what was picked on it is never written.
    @Test func thePageLeavesWhenTheVerdictCloses() {
        let store = makeTestStore()
        seedSixteenPlus(store)
        let model = modelAtPersonalDetails(store)
        model.ageCheckFinished()
        #expect(model.isShowingIntimacyChoice)

        ClosedIntimacyGate.thirteenToSixteen.apply(to: store)

        #expect(!model.isShowingIntimacyChoice, "the page outlived the verdict that allowed it")
        model.confirmIntimacyTrackingChoice(keep: false)
        #expect(model.intimacyTrackingDraft == nil, "an answer was taken past a closed gate")
    }

    /// Quitting in the middle of onboarding keeps Apple's answer (it is written at once, unlike the
    /// rest of the draft), so the next run starts closed and a decline there reopens nothing.
    @Test func aBelowAnswerSurvivesARelaunchInTheMiddleOfOnboarding() {
        let sidecar = uniqueSensitiveVisibilityDefaults()
        let first = makeTestStore(sensitiveVisibilityDefaults: sidecar)
        first.ageAssurance.applyDetermination(lowerBound: 13, upperBound: 15, provenance: .selfDeclared)

        let relaunched = makeTestStore(sensitiveVisibilityDefaults: sidecar)
        let model = modelAtPersonalDetails(relaunched)
        #expect(!model.offersIntimacyTrackingChoice)
        relaunched.ageAssurance.applyUndetermined()
        model.ageCheckFinished()

        #expect(!model.isShowingIntimacyChoice)
        #expect(!relaunched.ageAssurance.mayOfferSelfAttestation(for: .intimacy),
                "declining on the second run put the manual confirmation back")
    }

    /// An answer given while the gate was open does not outlive the gate: go back, re-run the check to
    /// a closed verdict, and completing writes nothing.
    @Test func anAnswerDoesNotOutliveAGateThatClosed() {
        let store = makeTestStore()
        seedSixteenPlus(store)
        let model = modelAtPersonalDetails(store)
        answerIntimacyChoice(model, keep: false)

        model.back()
        ClosedIntimacyGate.thirteenToSixteen.apply(to: store)
        model.ageCheckFinished()
        #expect(!model.isShowingIntimacyChoice)

        model.complete()
        #expect(store.settings.intimacyTrackingVisible, "a stale answer was written past a closed gate")
    }

    /// The choice page's Back records nothing and returns to the personal-details form.
    @Test func backingOutOfTheChoiceRecordsNothingAndStays() {
        let store = makeTestStore()
        seedSixteenPlus(store)
        let model = modelAtPersonalDetails(store)

        model.ageCheckFinished()
        #expect(model.isShowingIntimacyChoice)
        model.leaveIntimacyChoice()

        #expect(!model.isShowingIntimacyChoice, "Back did not return to the form")
        #expect(model.step == .personalDetails, "Back moved the flow")
        #expect(model.intimacyTrackingDraft == nil, "Back recorded an answer")
    }

    /// The Back chip on the map (2026-12-02) reads the model's one Back decision: on the choice page
    /// it returns to the personal-details form, and only from the form does it go back a step.
    @Test func theBackChipLeavesTheChoiceBeforeItLeavesTheStep() {
        let store = makeTestStore()
        seedSixteenPlus(store)
        let model = modelAtPersonalDetails(store)
        #expect(model.furthestStep == .personalDetails)

        model.ageCheckFinished()
        #expect(model.isShowingIntimacyChoice)
        let choiceHasBack = model.currentBackAction != nil
        #expect(choiceHasBack, "the choice page drew no Back")
        model.currentBackAction?()

        #expect(!model.isShowingIntimacyChoice, "Back on the choice page did not return to the form")
        #expect(model.step == .personalDetails, "Back on the choice page left the step")
        #expect(model.intimacyTrackingDraft == nil, "Back recorded an answer")

        model.currentBackAction?()
        #expect(model.step == .goal, "Back on the form did not go back a step")
        #expect(model.furthestStep == .personalDetails)
    }

    // MARK: - Off hides, never deletes

    /// A sealed intimacy row, gated the way `ContentView` wires the store. Turning intimacy off in
    /// onboarding makes the gated store read nothing and refuse writes — and the row is still there.
    @Test func turningItOffHidesWithoutDeleting() throws {
        let store = makeTestStore()
        seedSixteenPlus(store)
        let context = PrivatePersistenceController(inMemory: true).container.viewContext
        let latch = UserDefaults(suiteName: "fernlet.tests.intimacyLatch.\(UUID().uuidString)") ?? .standard
        let gated = IntimacyLogStore(repository: IntimacyLogRepository(context: context, defaults: latch))
        gated.attachVisibilityGate { [store] in store.isIntimacyTrackingVisible }
        let key = SymmetricKey(size: .bits256)
        try gated.insert(IntimacyLog(eventDate: Date(), note: "logged before onboarding finished"), contentKey: key)
        #expect(try gated.logs(contentKey: key).count == 1)

        let model = modelAtPersonalDetails(store)
        answerIntimacyChoice(model, keep: false)
        model.complete()

        // Hidden: the decrypt seam reads nothing and seals nothing.
        #expect(try gated.logs(contentKey: key).isEmpty, "hidden intimacy was still decrypted")
        #expect(throws: IntimacyTrackingHiddenError.self) {
            try gated.insert(IntimacyLog(eventDate: Date(), note: "must not seal while hidden"), contentKey: key)
        }
        // Never deleted: a reader whose gate is open still finds the row.
        let auditor = IntimacyLogStore(repository: IntimacyLogRepository(context: context, defaults: latch))
        auditor.attachVisibilityGate { true }
        #expect(try auditor.logs(contentKey: key).first?.note == "logged before onboarding finished",
                "turning intimacy off deleted the sealed log")
    }
}
