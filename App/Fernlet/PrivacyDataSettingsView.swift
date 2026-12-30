import FernletLook
import LocalAuthentication
import CloudKitSync
import FernletFoundation
import FernletLock
import SwiftUI
import UIKit
import FernletDomainModel
import HealthKitGateway
import FernletUI
import FernletLockUI
// Step 5c's own-photo device-binding consent surface reads `OwnPhotoKeyBindingOutcome`.
import PrivateMediaStore

/// The slice of CloudKit the Privacy & Data screen needs: count what's in the account, and delete it.
///
/// Conformers: `CloudKitDataService` (the real queries, via the retroactive conformance below) and
/// `MockPrivacyCloudDataService` (canned answers for UI tests). ``PrivacyDataSettingsView`` uses
/// detection to populate the "Cloud records" card and the multi-device warning, and the delete for
/// the type-DELETE-to-confirm iCloud wipe. Main-actor-bound like the view that owns it.
@MainActor
protocol PrivacyCloudDataManaging {
    /// - Returns: Counts of the account's existing Fernlet records, or nil when none were found.
    func detectExistingData() async throws -> ExistingDataSummary?
    /// Deletes every Fernlet record from the account's private database.
    /// - Parameter confirmation: Carries the user's typed "DELETE"; the service refuses without it.
    func deleteAllCloudKitData(confirmation: DeletionConfirmation) async throws -> DeletionResult
}

extension CloudKitDataService: PrivacyCloudDataManaging {}

/// Abstraction over swapping the persistence stack when storage preferences change.
///
/// Conformers: `PersistenceController` (the real Core Data reload) and
/// `MockPrivacyPersistenceReloader` (a no-op with an optional UI-test delay).
/// ``PrivacyDataSettingsView`` calls it whenever the iCloud sync toggle flips so the store starts
/// reading/writing the newly-selected home before the preference is persisted.
@MainActor
protocol PrivacyPersistenceReloading {
    func reload(with preferences: StoragePreferences) async throws
}

extension PersistenceController: PrivacyPersistenceReloading {}

/// The Health-integration switches the Privacy & Data screen drives: master enable/disable and a
/// jump to the system Health privacy settings.
///
/// Conformers: `HealthKitService` (the real integration — disabling purges the locally cached
/// HealthKit-derived values, fail-closed) and `MockPrivacyHealthKitService` (flips the preference
/// only, for UI tests). Selected per call by `makeHealthKitService()` based on the UI-test
/// environment.
@MainActor
protocol PrivacyHealthKitServicing {
    func disableIntegration() async throws
    func enableIntegration() async throws
    func openHealthPrivacySettings() async
}

extension HealthKitService: PrivacyHealthKitServicing {}

/// One sealed-backup payload whose most recent restore attempt needs the user's attention (WS-4).
///
/// Built on the fly by ``PrivacyDataSettingsView``'s encrypted-backup status banner from
/// `FernletStore.sealedBackupRestoreStatus`; identified by payload type so `ForEach` renders one
/// line per payload.
private struct SealedBackupAttention: Identifiable {
    let payload: SealedBackupPayloadType
    let outcome: SealedBackupRestoreOutcome
    var id: SealedBackupPayloadType { payload }
}

/// The Privacy & Data screen (regrouped 2026-08-21, artboard 5f — SETT-11, XCUT-21): photo
/// protection first (a protective, moss-outlined card — the shape for "this is careful", not
/// "this destroys"), then the Health-access row into ``HealthAccessSettingsView``, the backups
/// (iCloud sync + sealed encrypted backups + iOS-backup inclusion), data export, and — at the
/// bottom, under their own label — the only two terracotta things on the page: Delete iCloud data
/// and Delete everything.
///
/// The duplicate Health master + seven capability toggles this page used to carry moved onto the
/// one Health surface (SETT-27); this page keeps a single counted row. Delete everything presents
/// the typed-gate ``DeleteEverythingSheet`` (artboard 5e) instead of the old system alert.
///
/// Pushed from ``SettingsSheet`` via `SettingsRoute.privacyData`. Access is layered: with no app
/// lock configured the screen shows a setup interstitial (plus — deliberately — the delete card,
/// since erasing your own data must not require first handing Fernlet a passcode); with a lock, a
/// fresh `LocalAuthentication` device-owner check is required on every entry before the controls
/// appear. The lock gate protects *browsing* the privacy posture; the confirm dialogs protect the
/// destructive actions themselves.
///
/// Key collaborators: ``PrivacyCloudDataManaging`` and ``PrivacyPersistenceReloading`` (injected, or
/// chosen by `PrivacyDataServiceFactory`), ``PrivacyHealthKitServicing`` (chosen per call),
/// `StoragePreferencesStore` and `FernletLockService` from the environment, and an optional
/// ``FernletStore`` — export, trainer share, sealed-backup status, and the delete-everything button
/// render only when a store is present (the injected-nil case is previews and unit tests).
///
/// Invariants (WS-3/4/5 and the nothing-silent rule):
/// - Every destructive or recovery-path-removing toggle routes through ``DestructiveConfirmation``;
///   enabling a sealed backup shows an informed-consent disclosure before any upload.
/// - Turning sync off records `cloudCopyKept` *before* the cloud delete can throw, so a stranded
///   iCloud copy stays reachable by the delete-everything funnel.
/// - Restore problems and escrow-key conflicts surface in a visible banner with a retry, never a
///   silent swallow; an incomplete wipe raises a failure alert naming the surviving store.
/// - The plaintext JSON export is purged once the share sheet finishes, and a wipe also drops the
///   view's reference to the exported URL.
struct PrivacyDataSettingsView: View {
    @Environment(FernletLockService.self) private var lockService
    @Environment(StoragePreferencesStore.self) private var storagePreferencesStore
    /// Drives the 5f·AX3 degradation: the lock-photos button's label shortens at accessibility
    /// Dynamic Type sizes while keeping its moss outline and lock glyph.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The World's framed look (`b2-settings-privacy`): framed cards and rows on the dotted page.
    @Environment(\.fernletFramedLook) private var look
    /// The app's capture-protection state, handed explicitly to the recovery-code sheet (G9-2).
    @Environment(CaptureProtectionState.self) private var captureProtection

    @State private var hasFreshVerification = false
    @State private var isVerifying = false
    @State private var verificationError: String?

    @State private var existingDataSummary: ExistingDataSummary?
    @State private var deleteConfirmationText = ""
    @State private var isShowingDisableConfirmation = false
    /// True when the disable/delete sheet was opened by the "Delete iCloud data" button (sync
    /// already off) rather than by the sync switch — it changes the sheet's question.
    @State private var isCloudDeleteOnlyEntry = false
    @State private var isShowingEnableConfirmation = false
    /// This screen's own "delete everything" wipe state (busy / success / failure) plus the shared
    /// confirmation glue — deliberately per-screen, never shared with ``SettingsSheet``'s (the
    /// enclosing sheet's dismiss guard keys off ITS flag; see the mid-wipe comment on `body`).
    @State private var deleteFlow = DeleteEverythingFlow()
    @State private var isUpdatingStorage = false
    @State private var isDetectingCloudData = false
    @State private var operationError: String?
    /// Which card `operationError` belongs to. A single terracotta line at the very bottom of a long
    /// page — under "Delete everything" — is not feedback for a switch that snapped back near the
    /// top, so every failure now renders beneath the control that produced it.
    @State private var operationErrorScope: PrivacyErrorScope = .general
    @State private var didSeedUITestPreferences = false
    @State private var pendingSealedBackupEnable: SealedBackupPayloadType?
    /// The own-photo escrow backup's enable confirmation. Its own flag rather than a case on
    /// `pendingSealedBackupEnable`, because the photo route is deliberately NOT a
    /// `SealedBackupPayloadType` (see `SealedPhotoCorpus`).
    @State private var pendingOwnPhotoBackupEnable = false
    /// Set when turning the photo backup OFF failed to delete its iCloud records. The preference is
    /// left ON (so the records stay targetable) and the status banner explains why.
    @State private var ownPhotoBackupDisableFailed = false
    /// Set when the user confirmed "lock photos to this device" but the keychain could not complete
    /// the binding right then. Their consent IS recorded (it is a durable decision), so the copy
    /// says the choice is saved and will finish — never a silent no-op button.
    @State private var ownPhotoBindingDeferred = false
    /// Payloads whose "turn the backup off" CloudKit delete FAILED. Their preference is deliberately
    /// left ON (so the orphaned CKRecords stay targetable by a retry or by delete-all) and the status
    /// banner says so, instead of the failure being swallowed by an off-looking toggle.
    @State private var sealedBackupDisableFailures: Set<SealedBackupPayloadType> = []
    /// Drives the shared destructive-confirmation alert. Any OFF/destructive toggle assigns to this
    /// instead of mutating directly, so the warning (and only-on-confirm mutation) is guaranteed (WS-5).
    @State private var pendingDestructiveAction: DestructiveConfirmation?
    @State private var isResolvingEscrowConflict = false
    /// One "Retry restore" pass in flight at a time (R3): the coordinator it calls has no in-flight
    /// guard of its own, so repeated taps would overlap whole restore passes.
    @State private var isRetryingRestore = false
    /// Set when the iCloud record probe THREW. Without it a failed query is indistinguishable from
    /// "this account is empty", which suppresses the multi-device warning on a false premise.
    @State private var cloudCountsUnavailable = false
    @State private var exportPayload: DataExportPayload?
    @State private var isBuildingExport = false
    /// How many corrected searches this device remembers (research §26 fix 1.10, and F9b's recipe
    /// picks), read on appear and after a forget so the row can state the count and hide itself when
    /// there is nothing to forget.
    /// A snapshot rather than a live read: `body` must not touch `UserDefaults` on every render.
    @State private var rememberedSearchCorrections = 0
    /// The payloads whose pre-reset iCloud copy an app-lock reset's owner hold keeps
    /// (`SealedBackupRestoreHold`) — their restores and re-uploads wait for the device owner. Read on
    /// appear and after a backup switch changes — a snapshot, so `body` never touches defaults.
    @State private var backupPayloadsKeptForOwner: Set<SealedBackupPayloadType> = []
    /// Whether an app-lock reset still holds every ambient restore for the device owner — a snapshot
    /// (read on appear and after the owner's "Restore"), because the hold is a defaults bit, not
    /// observable state.
    @State private var restoreAwaitsOwner = false
    /// One owner-hold release or period-backup choice in flight at a time.
    @State private var isSettlingPeriodBackupChoice = false
    /// The "Restore it here" confirmation (§10.6): entries deleted here since that backup may return.
    @State private var isConfirmingPeriodRestoreHere = false
    /// The set "Restore it here" was tapped for — exactly the one the line named (review
    /// U5-backup-v2-C-U5-2), handed to the restore when the confirmation is accepted.
    @State private var periodRestoreHereHead: SealedBackupHeadStamp?
    /// The intimate-log or journal "Restore it here" / "Restore anyway" waiting for its confirmation
    /// (design 2026-09-30, §10.1) — exactly the set the row named.
    @State private var pendingV2Restore: PendingV2Restore?
    /// Presents the typed-gate ``DeleteEverythingSheet`` for this screen's delete buttons.
    @State private var showDeleteEverything = false
    /// The recovery code's row, sheets and one-time offer (G9-2).
    @State private var recoveryCode: RecoveryCodePresenter
    private let cloudDataService: any PrivacyCloudDataManaging
    private let persistenceController: any PrivacyPersistenceReloading
    private let store: FernletStore?

    init(
        store: FernletStore? = nil,
        cloudDataService: (any PrivacyCloudDataManaging)? = nil,
        persistenceController: (any PrivacyPersistenceReloading)? = nil
    ) {
        self.store = store
        _recoveryCode = State(initialValue: RecoveryCodePresenter.live(
            duressActive: { [store] in store?.duressSessionActive ?? false },
            anyBackupEnabled: { StoragePreferencesStore.currentPreferences().hasSealedBackup }
        ))
        self.cloudDataService = cloudDataService ?? PrivacyDataServiceFactory.makeCloudDataService()
        self.persistenceController = persistenceController ?? PrivacyDataServiceFactory.makePersistenceReloader()
    }

    var body: some View {
        v2RestoreAlert(consentAlerts(screenContent))
            .destructiveConfirmation($pendingDestructiveAction)
            // Success ("OK") just clears the flag — this is a pushed screen, so it stays put either way.
            .deleteEverythingAlerts(deleteFlow, successButtonTitle: "OK", successButtonRole: .cancel) {
                deleteFlow.showSuccess = false
            }
            .sheet(item: $exportPayload) { payload in
                ActivityShareView(items: [payload.url]) { purgeExportsAfterShare() }
            }
            // The typed-gate confirm (artboard 5e), shared with the hub's Danger-zone entry point.
            // Nothing mutates until the sheet's armed confirm calls `runWipe`.
            .sheet(isPresented: $showDeleteEverything) {
                DeleteEverythingSheet(
                    offer: deleteFlow.healthSampleOffer(
                        masterEnabled: storagePreferencesStore.preferences.healthKitMasterEnabled,
                        everRequestedWritableCapability: nil
                    ),
                    hasICloudDayCopy: storagePreferencesStore.preferences.hasICloudDayCopy,
                    hasSealedBackup: storagePreferencesStore.preferences.hasSealedBackup,
                    household: store?.householdDeleteStays
                ) { includeHealth in
                    guard let store else { return }
                    deleteFlow.runWipe(store: store, includingHealthSamples: includeHealth) {
                        // The wipe has just swept the exported file off disk; drop the view's
                        // reference too, so re-presenting the share sheet can't hand out a
                        // now-deleted plaintext URL.
                        exportPayload = nil
                        // The wipe deleted the recovery code's records in iCloud; the row must stop
                        // saying "Made on …" (state-map risk `recovery-code-status#1`).
                        Task { await recoveryCode.refreshAfterWipe() }
                    }
                }
            }
            .recoveryCodeSheets(recoveryCode, captureProtection: captureProtection) { retrySealedRestore() }
            .task { await onFirstAppear() }
    }

    /// The screen itself: the scrolling controls plus the two busy overlays, the navigation chrome,
    /// and the two sheets it presents. The consent alerts and the destructive/delete presentations
    /// are layered on by `body`.
    private var screenContent: some View {
        ZStack {
            ScrollView {
                content
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 30)
            }
            .scrollContentBackground(.hidden)
            .fernletPageBackground()
            // T1-4: either busy overlay below dims and blocks touches but was transparent to
            // VoiceOver/Switch Control, which could keep walking (and operating) the settings rows
            // underneath — including the delete/storage controls the overlay exists to guard.
            // F7 ruling: the harness proved `.isModal` on a ZStack-presented cover already hides
            // covered content unaided, so this explicit `.accessibilityHidden` is redundant with
            // both overlays' own `.isModal` trait. Left in deliberately — belt-and-braces on the
            // one screen guarding a destructive, in-progress wipe — and it costs nothing: the
            // mid-wipe Back-button escape hatch lives on the nav bar, outside this ScrollView, so
            // hiding the scroll content doesn't hide the way out. The `isEnabled:` form: a runtime
            // `false` on `.accessibilityHidden(_:)` leaves an empty, undescribed accessibility node
            // beside the scroll view (the UI audit's "Element has no description").
            .accessibilityHidden(true, isEnabled: isUpdatingStorage || deleteFlow.isDeleting)

            if isUpdatingStorage {
                storageSpinner
            } else if deleteFlow.isDeleting {
                DeletingEverythingOverlay()
            }
        }
        // The plate carries the title and Back (`b2-settings-privacy`).
        .fernletPushedPage("Privacy & Data")
        // Mid-wipe escape hatches, mirroring the SettingsSheet entry point's guard set. The busy
        // overlay lives INSIDE this pushed view, so the nav bar's Back chevron stays tappable above
        // it — and the enclosing Settings sheet's own `interactiveDismissDisabled` keys off ITS
        // per-screen `DeleteEverythingFlow`, which is idle for a wipe started here. Either escape
        // tears down the @State-owned flow that presents the success/FAILURE alert (a silently
        // failed wipe) and re-enables the delete button mid-wipe. `interactiveDismissDisabled`
        // applies from a pushed child of the sheet.
        .navigationBarBackButtonHidden(deleteFlow.isDeleting)
        .interactiveDismissDisabled(deleteFlow.isDeleting)
        // In a World panel the plate's Back and ✕ (and the edge swipe) are the escapes: held off
        // until the wipe ends.
        .worldPanelHeld(deleteFlow.isDeleting)
        .sheet(isPresented: $isShowingDisableConfirmation) {
            disableICloudConfirmationSheet
        }
    }

    /// A v2 row's "Restore it here" / "Restore anyway" waiting for its confirmation: the payload and
    /// the exact set it names.
    struct PendingV2Restore: Equatable {
        /// The intimate logs or the journal.
        let payload: SealedBackupPayloadType
        /// `.restoreHere` or `.restoreAnyway`, with the set.
        let choice: SealedBackupV2RowChoice
    }

    /// The intimate-log and journal "Restore it here" / "Restore anyway" confirmation (design
    /// 2026-09-30, §10.1): a merge — it adds entries and never removes one — so it is confirmed, not
    /// marked destructive. Its words are the kind's own (never a spliced noun).
    private func v2RestoreAlert(_ content: some View) -> some View {
        content
            // `presenting:` hands the pending restore to the buttons: a framed prompt closes (which
            // clears `pendingV2Restore`) before the button's action runs.
            .fernletPrompt(pendingV2RestoreTitle, isPresented: $pendingV2Restore.isPresent(),
                           presenting: pendingV2Restore, tone: .serious) { pending in
                FernletPromptButton("Cancel", role: .cancel) { pendingV2Restore = nil }
                FernletPromptButton("Restore") {
                    runV2BackupChoice(pending.choice, payload: pending.payload)
                    pendingV2Restore = nil
                }
            } message: { _ in
                pendingV2RestoreMessage
            }
    }

    /// Whether the pending restore is "Restore anyway" (an older set).
    private var pendingV2RestoreIsAnyway: Bool {
        if case .restoreAnyway = pendingV2Restore?.choice { return true }
        return false
    }

    /// The v2 restore confirmation's title.
    private var pendingV2RestoreTitle: LocalizedStringKey {
        switch (pendingV2Restore?.payload, pendingV2RestoreIsAnyway) {
        case (.journalNarratives?, true): return "Add the older journal backup to this iPhone?"
        case (.journalNarratives?, false): return "Add the journal backup to this iPhone?"
        case (.worldPassport?, true): return "Add the older passport backup to this iPhone?"
        case (.worldPassport?, false): return "Add the passport backup to this iPhone?"
        case (_, true): return "Add the older intimate log backup to this iPhone?"
        case (_, false): return "Add the intimate log backup to this iPhone?"
        }
    }

    /// The v2 restore confirmation's body: the journal's names its fork rule (an entry changed on both
    /// iPhones shows both versions) and that deleted entries may come back (design §10.1, Q-B6).
    private var pendingV2RestoreMessage: Text {
        switch (pendingV2Restore?.payload, pendingV2RestoreIsAnyway) {
        case (.journalNarratives?, true):
            Text("Its entries are added here. If an entry was changed on both iPhones, you'll see both versions. Entries deleted since that backup was made may come back. After this, this iPhone backs up your journal.",
                 comment: "Privacy & Data: confirmation body for restoring an older journal Sealed backup anyway.")
        case (.journalNarratives?, false):
            Text("Its entries are added here. If an entry was changed on both iPhones, you'll see both versions. Entries deleted since that backup was made may come back. After this, this iPhone backs up your journal, and your other iPhone will show that its backup was replaced.",
                 comment: "Privacy & Data: confirmation body for adding another iPhone's journal Sealed backup here.")
        case (.worldPassport?, true):
            Text("Its places are added here, each with the earliest date either iPhone has. Places deleted since that backup was made may come back. After this, this iPhone backs up your passport.",
                 comment: "Privacy & Data: confirmation body for restoring an older World passport Sealed backup anyway.")
        case (.worldPassport?, false):
            Text("Its places are added here, each with the earliest date either iPhone has. Places deleted since that backup was made may come back. After this, this iPhone backs up your passport, and your other iPhone will show that its backup was replaced.",
                 comment: "Privacy & Data: confirmation body for adding another iPhone's World passport Sealed backup here.")
        case (_, true):
            Text("Its logs are added here. After this, this iPhone backs up your intimate logs.",
                 comment: "Privacy & Data: confirmation body for restoring an older intimate-log Sealed backup anyway.")
        case (_, false):
            Text("Its logs are added here. After this, this iPhone backs up your intimate logs, and your other iPhone will show that its backup was replaced.",
                 comment: "Privacy & Data: confirmation body for adding another iPhone's intimate-log Sealed backup here.")
        }
    }

    /// The three informed-consent alerts that gate anything leaving the device: turning iCloud sync
    /// on, and turning on either kind of encrypted backup. Grouped here so `body` stays readable;
    /// they stay in the same order and position in the modifier chain as before.
    private func consentAlerts(_ content: some View) -> some View {
        content
            .fernletPrompt("Turn on iCloud sync?", isPresented: $isShowingEnableConfirmation, tone: .serious) {
                FernletPromptButton("Cancel", role: .cancel)
                FernletPromptButton("Turn on") { enableICloudSync() }
            } message: {
                Text("Your local data will upload to iCloud and sync to your other Fernlet devices.")
            }
            // `presenting:` for the same reason as the restore prompt above: the payload is cleared
            // before the button's action runs.
            .fernletPrompt("Turn on encrypted backup?", isPresented: $pendingSealedBackupEnable.isPresent(),
                           presenting: pendingSealedBackupEnable, tone: .serious) { payload in
                FernletPromptButton("Cancel", role: .cancel) { pendingSealedBackupEnable = nil }
                FernletPromptButton("Encrypt & back up") {
                    applySealedBackup(payload, enabled: true)
                    pendingSealedBackupEnable = nil
                }
            } message: { payload in
                Text(sealedBackupDisclosure(for: payload))
            }
            .fernletPrompt("Restore the cycle backup here?", isPresented: $isConfirmingPeriodRestoreHere, tone: .serious) {
                FernletPromptButton("Cancel", role: .cancel)
                FernletPromptButton("Restore") {
                    if let head = periodRestoreHereHead {
                        runPeriodBackupChoice { await $0.restorePeriodBackupHere(head) }
                    }
                }
            } message: {
                Text("Fernlet adds the entries from the backup in iCloud to this iPhone's cycle history the next time you open the Cycle page in Private. Entries you deleted on this iPhone since that backup was made may come back.")
            }
            .fernletPrompt("Back up your photos?", isPresented: $pendingOwnPhotoBackupEnable, tone: .serious) {
                FernletPromptButton("Cancel", role: .cancel) { pendingOwnPhotoBackupEnable = false }
                FernletPromptButton("Encrypt & back up") { applyOwnPhotoBackup(enabled: true) }
            } message: {
                Text(Self.ownPhotoBackupSizeDisclosure + "\n\n" + sealedBackupDisclosure(for: nil)
                     + "\n\n" + Self.ownPhotoBackupBindingDisclosure)
            }
    }

    /// Share-sheet completion sweep. The export is a full, UNENCRYPTED JSON dump of the user's
    /// decrypted data. Once the share sheet is done reading it — whether the user shared it or
    /// cancelled — remove it rather than letting it linger in tmp/ until the next "delete
    /// everything". Sweeping the whole exports directory also clears any older exports from previous
    /// days at the same seam. Runs on completion (after `UIActivityViewController` has finished
    /// copying the file into whatever activity read it), not on dismissal, so the share can't race
    /// the delete. A failed sweep means that plaintext dump is STILL in tmp/, so it is recorded
    /// rather than dropped; "Delete everything" and the launch sweep remain the backstop.
    private func purgeExportsAfterShare() {
        guard let store else { return }
        guard store.purgeDataExports() else {
            FernletAuditLog.log("privacy.export.purgeFailed", context: ["trigger": "shareCompleted"])
            return
        }
    }

    /// First-appearance work: the DEBUG UI-test seeding, the entry verification, and the iCloud
    /// record count.
    private func onFirstAppear() async {
        #if DEBUG
        seedUITestPreferencesIfNeeded()
        if ProcessInfo.processInfo.environment["FERNLET_UI_TEST_PRIVACY_AUTH"] == "1" {
            hasFreshVerification = true
        }
        #endif
        // Ask for the check straight away rather than making every visit tap a button first: the
        // card stays as the RETRY state after a cancel or failure, which is when it has something
        // to say. Arriving here from a search result used to cost hub → result → Verify → Face ID.
        if shouldVerifyOnAppear { verifyFreshAccess() }
        // One read of the correction-memory count per visit (research §26 fix 1.10) — the row states
        // it and hides itself at zero. Read here, not in `body`, so rendering never touches defaults.
        rememberedSearchCorrections = store?.foodSearchCorrectionCount ?? 0
        refreshOwnerHoldSnapshots()
        await loadCloudCountsIfNeeded()
    }

    /// Whether the entry check should fire by itself: nothing verified yet and no attempt already
    /// made — with or without a Fernlet passcode (owner question Q5). UI tests that assert the gate
    /// card drive the button themselves, so the automatic pass stands down under the mock-services
    /// environment.
    private var shouldVerifyOnAppear: Bool {
        guard !hasFreshVerification, !isVerifying, verificationError == nil else { return false }
        #if DEBUG
        if ProcessInfo.processInfo.environment["FERNLET_UI_TEST_PRIVACY_SERVICES"] == "1" { return false }
        #endif
        return true
    }

    /// Without a Fernlet passcode, Privacy & Data is entered through the same fresh Face ID or iPhone
    /// passcode check (period-data design 2026-09-30, §9.18, Q5) — the device-owner check that also
    /// stands in front of the "Restore" an app-lock reset waits for. Deletion stays offered beneath
    /// the check: it reveals nothing, and it never needed a lock.
    @ViewBuilder
    private var content: some View {
        if hasFreshVerification {
            privacyControls
        } else if isLockConfigured {
            freshVerificationGate
        } else {
            VStack(alignment: .leading, spacing: 16) {
                freshVerificationGate
                noLockDeleteCard
            }
        }
    }

    private var freshVerificationGate: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionLabel("Fresh verification required")
            Text(verificationError == nil
                 ? "Privacy & Data asks for a fresh Face ID or device passcode check every time you enter."
                 : "Privacy & Data needs a fresh Face ID or device passcode check before it can show you anything.")
                .font(FernletFramedFont.body)
                .foregroundStyle(look?.dim ?? Color.slate)
                .fernletWrappingText()

            if let verificationError {
                Text(verificationError)
                    .font(FernletFramedFont.note)
                    .foregroundStyle(Color.terracottaInk)
                    .fernletWrappingText()
            }

            Button {
                verifyFreshAccess()
            } label: {
                Label {
                    Text(verifyButtonTitle)
                } icon: {
                    FernletIcon(.lock, scale: 2, tint: look?.onAccent ?? Color.onMoss)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.primary))
            .disabled(isVerifying)
            .accessibilityIdentifier("privacy.verify")
        }
        .settingsCard()
        .accessibilityIdentifier("privacy.lock.gate")
    }

    /// "Try again" once an attempt has been made — the card is the retry state after the automatic
    /// check on entry was cancelled or failed. `LocalizedStringKey`: as a `String` it took `Label`'s
    /// verbatim initializer, so "Verify to continue" and "Verifying" never reached the catalog.
    private var verifyButtonTitle: LocalizedStringKey {
        if isVerifying { return "Verifying" }
        return verificationError == nil ? "Verify to continue" : "Try again"
    }

    /// The delete affordance shown beneath the entry check to a user with no Fernlet passcode. Same
    /// funnel and same dialog as the card inside `privacyControls`; only the framing differs, because
    /// here it sits on a screen the user has not been let into yet. Deletion is offered without the
    /// check: the check exists so someone holding an unlocked phone can't BROWSE the user's privacy
    /// posture, and it reveals nothing to erase your own data — the confirm dialog, not the check, is
    /// what stands between a tap and a wipe.
    private var noLockDeleteCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Delete your data")
            Text("You don't need to verify to delete what Fernlet has stored. This works for the entries Fernlet keeps encrypted too.")
                .font(.fernlet(.bubble))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()

            deleteEverythingButton
        }
        .settingsCard()
        .accessibilityIdentifier("privacy.lock.noLockDeleteCard")
    }

    /// 5f order: protection first, deletion last, with "Connect by tapping phones" at the very top (World
    /// Friends spec §1.6). The two terracotta controls live only in the Delete group at the bottom, so the
    /// two reds on this page are the two deletes.
    ///
    /// **Boxed in an `AnyView`, as ``sealedBackupStatusBanner`` is**, to keep the page off the main thread's stack.
    /// Unboxed, the controls were one value of 17.3 KB that ``content``, every modifier step of ``screenContent``
    /// and of `body`, and both alert wrappers each copied, and a Debug build keeps all the copies live at once: on
    /// 2026-12-29 the verified page used 792 KB of an iPhone's 1 MB main-thread stack in a Debug build (the
    /// simulator's 8 MB stack hides it). A box holds the same view type every render, so identity and @State are
    /// kept. `PrivacyDataViewTypeSizeTests` holds the sizes down.
    private var privacyControls: AnyView {
        AnyView(privacyControlsStack)
    }

    private var privacyControlsStack: some View {
        VStack(alignment: .leading, spacing: 16) {
            connectByTappingSection
            photoProtectionCard
            healthAccessRow
            iCloudCard
            // World-Airports-Spec §9: the Flighty import and "Remove imported flights" (none in a decoy).
            if let store, !store.worldFog.isDecoy { PrivacyAirportsFlightsCard(store: store) }
            multiDeviceWarningBanner
            sealedBackupStatusBanner
            localBackupCard
            if store != nil { exportDataCard }
            deleteSection

            // Anything not claimed by a card still gets said.
            operationErrorLine(.general)
        }
        // `.contain` makes the stack its own addressable container element: the gate tests keep
        // their "privacy.controls" marker AND the leaf controls keep their own identifiers.
        // A bare identifier on the stack stamps every contained element instead (the documented
        // container-id-overrides-children gotcha), which silently renamed privacy.health.access
        // and friends to "privacy.controls".
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("privacy.controls")
        // Shown only once the fresh device-owner check passed, so this is the owner.
        .task { releaseOwnerHoldKeepingNothing() }
    }

    /// Re-reads the owner-hold snapshots — the payloads whose pre-reset copy an app-lock reset's hold
    /// keeps, and whether every restore still waits for the owner — so `body` never touches defaults or
    /// the sealed stores.
    private func refreshOwnerHoldSnapshots() {
        // A decoy names no sealed backup (owner's pick, 2026-12-03), so no hold keeps one for it.
        backupPayloadsKeptForOwner = isDecoy ? [] : store?.sealedBackupPayloadsKeptForOwner ?? []
        restoreAwaitsOwner = store?.sealedBackupRestoreAwaitsOwner ?? false
    }

    /// Releases an app-lock reset's hold that keeps no enabled backup's pre-reset copy (review
    /// U5-backup-v2-C-U5-5): with nothing of this install's to restore, the "Restore your Sealed
    /// backup?" prompt would claim a backup that does not exist, and the held bit would stop the
    /// restore of any backup turned on later. Runs behind this screen's fresh device-owner check.
    private func releaseOwnerHoldKeepingNothing() {
        guard let store, store.releaseSealedBackupRestoreHoldKeepingNothing(
            preferences: storagePreferencesStore.preferences
        ) else { return }
        refreshOwnerHoldSnapshots()
    }

    /// The single Health row this page keeps (SETT-27): the master switch and the per-capability
    /// cards live on ``HealthAccessSettingsView``, and the count here is derived from the same
    /// helper that page uses, so the two can never disagree.
    ///
    /// A view-destination link, not a value link: this screen is also mounted standalone by the
    /// UI-test harness (no `SettingsRoute` destination in that stack), where a value link would be
    /// silently dead.
    private var healthAccessRow: some View {
        // One framed row (`b2-settings-privacy`): the pixel heart, the name, the count, the chevron.
        FernletFramedSection(header: nil) {
            NavigationLink {
                HealthAccessSettingsView(store: store)
            } label: {
                HStack(spacing: 12) {
                    WorldSpriteView(sprite: WorldSprites.heartSm, scale: 2)
                        .frame(width: 28)
                    FernletRowLabel("Health access", value: Text(verbatim: healthAccessCountLabel))
                }
            }
            .buttonStyle(FernletRowButtonStyle())
            .accessibilityIdentifier("privacy.health.access")
        }
    }

    /// "N of M" over the offered capability cards, or the off state.
    private var healthAccessCountLabel: String {
        let preferences = storagePreferencesStore.preferences
        guard preferences.healthKitMasterEnabled else {
            return String(localized: "Off", comment: "Health-access count when the master switch is off")
        }
        let counts = HealthAccessSettingsView.sharedKindCounts(
            preferences: preferences,
            visible: store?.visibleHealthCapabilities ?? HealthCapability.allCases
        )
        return String(localized: "\(counts.shared) of \(counts.total)", comment: "How many Health kinds are shared")
    }

    /// Which control an ``operationError`` came from, so it renders next to that control.
    private enum PrivacyErrorScope { case iCloud, backupStatus, health, export, general }

    /// The failure line for one card, or nothing when the current error belongs elsewhere.
    @ViewBuilder
    private func operationErrorLine(_ scope: PrivacyErrorScope) -> some View {
        if let operationError, operationErrorScope == scope {
            Text(operationError)
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.terracotta)
                .fernletWrappingText()
                .accessibilityIdentifier("privacy.operationError")
        }
    }

    /// An iCloud sync choice the Core Data stack never reached: the app's own reload for it failed
    /// (on launch, after an iCloud sign-in, or for a switch made elsewhere), so the store still runs
    /// the other choice. State-map risk `persistence-icloud-reload#1`; owner pick 2026-11-30: say so,
    /// retry on every foreground (`FernletApp`), and offer Try again here.
    @ViewBuilder
    private var syncSwitchUnfinishedNote: some View {
        let chosen = storagePreferencesStore.preferences
        if PersistenceController.shared.syncSwitchUnfinished(chosen: chosen) {
            VStack(alignment: .leading, spacing: 8) {
                Group {
                    if chosen.iCloudSyncEnabled {
                        Text("Fernlet couldn't finish turning iCloud sync on. It will try again the next time you open Fernlet.",
                             comment: "Privacy & Data: turning iCloud sync on failed in the background; the app retries when it is next opened.")
                    } else {
                        Text("Fernlet couldn't finish turning iCloud sync off. It will try again the next time you open Fernlet.",
                             comment: "Privacy & Data: turning iCloud sync off failed in the background; the app retries when it is next opened.")
                    }
                }
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.terracotta)
                .fernletWrappingText()
                Button { retrySyncSwitch() } label: {
                    Text("Try again").frame(maxWidth: .infinity)
                }
                .buttonStyle(ActionPillButtonStyle(.secondary))
                .disabled(isUpdatingStorage)
            }
            .accessibilityIdentifier("privacy.icloud.switchUnfinished")
        }
    }

    /// Try again for ``syncSwitchUnfinishedNote``: the same reload, with the saved choice.
    private func retrySyncSwitch() {
        isUpdatingStorage = true
        Task { @MainActor in
            do {
                try await reloadPersistence(with: storagePreferencesStore.preferences)
                FernletFeedback.system.play(.done)
            } catch {
                // The note stays up and says what is true; the tap is felt, never silent.
                FernletFeedback.system.play(.failed)
            }
            isUpdatingStorage = false
        }
    }

    /// Records a failure against the card that raised it, and speaks it. One seam so a new failure
    /// path cannot ship without saying where it belongs — or without being heard.
    ///
    /// The sentence was previously rendered as a plain `Text` inside a card the user may not be
    /// looking at, on the screen that runs iCloud sync, sealed backups and the deletion ceremonies:
    /// "nothing happened, and nothing said so" is the worst outcome on this surface. Clearing the
    /// error (`nil`) announces nothing — silence is the correct sound for a failure going away.
    ///
    /// Localization note: these sentences reach us as plain `String`s and several call sites pass
    /// bare literals, so they are frozen English today. That is the review's T2-1 class (the
    /// `String`-typed-copy sweep), not something announcing them creates or hides — the printed and
    /// spoken forms stay the same words either way, and both are fixed by the same one edit.
    private func setOperationError(_ message: String?, scope: PrivacyErrorScope = .general) {
        operationError = message
        operationErrorScope = scope
        guard let message else { return }
        // A6: the error haptic beside the spoken error, so a sighted person feels it too.
        FernletFeedback.system.play(.failed)
        FernletAnnouncer.system.announce(.error, resolved: message)
    }

    private var exportDataCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            // One literal, not a `+`: a concatenation is a `String`, which binds `Text`'s verbatim
            // initializer and never reaches the catalog (the T2-1 class). Same rendered words. A short
            // line with More (game feel, item 3), the share icon before it.
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                PrivacyRowIcon(sprite: WorldSprites.share)
                SettingsMoreText(
                    short: "Export a readable copy of your own Fernlet data as a JSON file.",
                    full: """
                        Export a readable copy of your own Fernlet data as a JSON file. It leaves out your \
                        sealed period, intimate, and sensitive-memory data, and your photos.
                        """,
                    font: .fernlet(.bodySmall)
                )
            }

            // The framed primary button (the same one as the entry check's): it fades while the
            // export is being prepared.
            Button {
                runExport()
            } label: {
                Label(isBuildingExport ? "Preparing…" : "Export my data",
                      systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.primary))
            .disabled(isBuildingExport)
            .accessibilityIdentifier("privacy.export")

            forgetSearchCorrectionsRow

            operationErrorLine(.export)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsCard(label: "Your data")
    }

    /// The one-line escape hatch for the local correction memory (research §26 fix 1.10, review
    /// finding M7).
    ///
    /// A correction is learned from a single tap in "Adjust meal" — and, since ingredient-search round
    /// F9b, a recipe pick from a single tap lower in a recipe's ingredient list — is listed nowhere, and
    /// has no per-entry undo, so without this row the only way to unlearn a mistaken one was to delete
    /// everything. It counts and forgets both; the text names both, because a person who has never
    /// opened Adjust meal would otherwise see a count of "corrected searches" they never made.
    /// Deliberately NOT terracotta: the two reds on this page are still the two deletes (5f), and this
    /// forgets a ranking preference, not content. It still routes through
    /// ``DestructiveConfirmation`` like every other data-destroying control, and hides itself entirely
    /// when there is nothing remembered.
    @ViewBuilder private var forgetSearchCorrectionsRow: some View {
        if rememberedSearchCorrections > 0 {
            VStack(alignment: .leading, spacing: 6) {
                // Phrased so the count never has to agree with a noun: "1 corrected food searches"
                // is the plural bug an interpolated count invites, and the fix that avoids adding an
                // inflected string-catalog key while the catalog sync is deliberately deferred.
                SettingsMoreText(
                    short: "Fernlet remembers the food searches you've corrected on this device (\(rememberedSearchCorrections)).",
                    full: "Fernlet remembers the food searches you've corrected on this device (\(rememberedSearchCorrections)): a food you replaced in Adjust meal, or an ingredient you picked from lower in a recipe's list. It comes up first the next time you search the same words.",
                    font: .fernlet(.bodySmall), ink: .slate
                )
                Button {
                    presentForgetSearchCorrectionsConfirmation()
                } label: {
                    Text("Forget corrected searches")
                        .font(.fernlet(.label))
                        .foregroundStyle(Color.moss)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("privacy.forgetSearchCorrections")
            }
        }
    }

    private func presentForgetSearchCorrectionsConfirmation() {
        pendingDestructiveAction = DestructiveConfirmation(
            title: "Forget corrected searches?",
            message: """
                Fernlet will stop putting the foods you picked at the top of those searches. \
                Your meals, recipes and everything else stay exactly as they are.
                """,
            confirmLabel: "Forget",
            auditEvent: "privacy.searchCorrections.forgetConfirmed",
            tone: .ask
        ) {
            store?.forgetAllFoodSearchCorrections()
            rememberedSearchCorrections = store?.foodSearchCorrectionCount ?? 0
        }
    }

    private func runExport() {
        guard let store else { return }
        isBuildingExport = true
        setOperationError(nil, scope: .export)
        do {
            let url = try store.writeDataExportFile()
            exportPayload = DataExportPayload(url: url)
        } catch {
            setOperationError(
                String(localized: "privacy.error.export",
                       defaultValue: "Couldn't prepare your export. Please try again.",
                       comment: "Shown and spoken when building the privacy data export fails."),
                scope: .export
            )
        }
        isBuildingExport = false
    }

    /// Identifiable wrapper so the share sheet can present the freshly-written export file.
    ///
    /// Driven through `.sheet(item:)` — assigning a new payload presents ``ActivityShareView`` with
    /// the file URL, and dismissal nils it out.
    fileprivate struct DataExportPayload: Identifiable {
        let id = UUID()
        let url: URL
    }

    /// The photo-protection card (SETT-11): a protective one-way action with its own card, a lock
    /// glyph and a MOSS OUTLINE — the shape Fernlet uses for "this is careful", never terracotta
    /// (this card destroys nothing). Its explanation and one-way footnote sit inside the card, so
    /// the paragraph is no longer a stray target below an unrelated button. The lock ceremony —
    /// ``DestructiveConfirmation`` plus consent recording, including the deferred-keychain path —
    /// is unchanged.
    @ViewBuilder
    private var photoProtectionCard: some View {
        if store != nil {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    // T1-8: not `.combine`d with the label beside it — without this VoiceOver
                    // reaches it as its own stop and speaks the raw symbol name, "lock shield".
                    Image(systemName: "lock.shield")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(Color.moss)
                        .accessibilityHidden(true)
                    SectionLabel("Photo protection")
                }
                // The intro: a short line with More (game feel, item 3), the photo icon before it. The
                // lock's own explanations under the button stay whole.
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    PrivacyRowIcon(sprite: WorldSprites.photo)
                    SettingsMoreText(
                        short: "Photos are sealed on this device.",
                        full: "Photos are sealed on this device. Locking them means a future iCloud backup can never carry them off it.",
                        font: .fernlet(.bodySmall)
                    )
                }
                ownPhotoDeviceBindingRow
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .settingsCard()
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.moss.opacity(0.45), lineWidth: 1.5)
            )
        }
    }

    /// The backups card (`b2-settings-privacy`): its label above a framed section, one row per switch
    /// with dotted rules between them; the photo switch keeps its size disclosure in its row, and any
    /// found-backup line or failure sits in its own row underneath.
    private var iCloudCard: some View {
        FernletFramedSection("Backups") {
            Toggle(isOn: iCloudBinding) {
                // A two-line row takes the kit's row padding above and below its words.
                SettingsIconRowLabel(sprite: SettingsTileArt.cloud, title: Text("Sync to iCloud"),
                                     detail: Text("Private database sync for daily logs across your Fernlet devices."))
                    .padding(.vertical, 7)
            }
            .accessibilityIdentifier("privacy.icloud.toggle")
            // Sync paused for a different iCloud account (`persistence-icloud-reload#2`): beside the
            // switch it is about, with the person's two answers.
            ICloudAccountSwitchSyncNote()

            // No switch for the retired sensitive-notes backup (owner decision 2026-09-23: Tier-2
            // memories never leave the device). A copy an earlier build uploaded is deleted quietly by
            // the sealed-backup launch pass — there is nothing left for the user to turn off.
            // Withheld while cycle tracking is hidden. The backup reconcile honors the visibility gate
            // by design (skipping rather than disabling the pref, since disabling DELETES the iCloud
            // backup) — but that skip is silent, so leaving this toggle live would let the user switch
            // it on, confirm a disclosure promising an encrypted upload, and be told it succeeded while
            // nothing was ever uploaded. Don't offer a backup for a feature that is switched off.
            if store?.isPeriodTrackingVisible ?? true {
                PrivacyIconToggle("Sealed backup for period data", sprite: WorldSprites.diary, isOn: sealedPeriodBinding)
            } else {
                backupNote(Text("Sealed backup for period data is unavailable while period tracking is turned off. Your existing backup is kept."))
            }

            PrivacyIconToggle("Sealed backup for journal entries", sprite: WorldSprites.pen, isOn: sealedJournalBinding)

            // The World passport's own switch (round 7, owner 2026-10-29: "Have it's own switch"):
            // every place first visited, sealed like the journal. No hide switch, so always offered.
            Toggle(isOn: sealedPassportBinding) {
                // A two-line row takes the kit's row padding above and below its words.
                SettingsIconRowLabel(sprite: WorldSprites.stampMed, title: Text(Self.passportBackupTitle),
                                     detail: Text("Every place your passport keeps, sealed so only your devices can read it."))
                    .padding(.vertical, 7)
            }
            .accessibilityIdentifier("privacy.sealedBackup.passport")

            // Withheld while intimacy tracking is hidden, for exactly the reason the period toggle is:
            // the reconcile honors the hard visibility gate by SKIPPING (disabling the pref would delete
            // the iCloud backup, making "hide" destructive), and that skip is silent — so a live toggle
            // here would promise an upload that never happens.
            // With the 16+ age gate shut there is neither toggle nor note: the note says the feature is
            // "turned off", which is not why, and would name it to someone it is not for.
            if store?.isIntimacyTrackingVisible ?? false {
                PrivacyIconToggle("Sealed backup for intimate logs", sprite: WorldSprites.heartSm, isOn: sealedIntimacyBinding)
            } else if store?.isIntimateLoggingAllowed ?? false {
                backupNote(Text("Sealed backup for intimate logs is unavailable while intimacy tracking is turned off. Your existing backup is kept."))
            }

            // ONE switch for all three own-photo corpora (meal, recipe, gym progress). They are
            // internal record namespaces, not three consent questions — "back up my photos" is a
            // single decision about the user's own pictures — and the size disclosure below is
            // attached to the switch rather than buried in the confirm dialog, because photos are
            // the one backup whose cost the user pays in iCloud storage.
            VStack(alignment: .leading, spacing: 0) {
                PrivacyIconToggle("Sealed backup for your photos", sprite: WorldSprites.photo, isOn: ownPhotoBackupBinding)
                    .accessibilityIdentifier("privacy.sealedBackup.ownPhotos")
                backupNote(Text(Self.ownPhotoBackupSizeDisclosure), padded: false)
                    .padding(.bottom, 14)
            }
            // Photo uploads held for a different iCloud account (`own-photo-backup#2`): the question
            // sits under the switch it is about.
            if let store { OwnPhotoAccountSwitchPrompt(store: store) }
            foundBackupLines

            // The recovery code (G9-2): never in a duress session, where the decoy must not reveal,
            // make or use the owner's code.
            if !(store?.duressSessionActive ?? false) {
                RecoveryCodeRow(presenter: recoveryCode)
            }

            // Beneath the switches themselves, not at the far bottom of the page.
            syncSwitchUnfinishedNote
            StoragePreferencesUnsavedNote()
            operationErrorLine(.iCloud)
        }
    }

    /// A quiet line in the backups card (an unavailable switch's reason, the photo size disclosure).
    /// `padded` gives a row of its own the row's padding; the disclosure under its switch takes none.
    private func backupNote(_ text: Text, padded: Bool = true) -> some View {
        text
            .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.rowDetail)
            .foregroundStyle(look?.dim ?? Color.slate)
            .fernletWrappingText()
            .padding(.vertical, look == nil || !padded ? 0 : 8)
    }

    /// Which found backups get a line: one whose switch here is off, never in a decoy, and the
    /// intimate-log one only while the 16+ age gate is open (its switch is not drawn otherwise, so the
    /// line would name the feature and point at nothing).
    static func foundPayloadsToName(
        _ found: SealedBackupPresence, preferences: StoragePreferences, isDecoy: Bool, intimacyAgeOpen: Bool
    ) -> [SealedBackupPayloadType] {
        guard !isDecoy else { return [] }
        return SealedBackupBookkeeping.v2Payloads.filter { payload in
            found.restorablePayloads.contains(payload)
                && !preferences.isSealedBackupEnabled(for: payload)
                && (payload != .intimacyLogs || intimacyAgeOpen)
        }
    }

    /// The sealed backups iCloud was found to hold (`ExistingDataSummary.sealedBackups`) whose switch on
    /// this iPhone is off — one line each, saying how to restore it (bug confirmation 2026-10-15 §2).
    /// Every switch is a device-only preference, so on a new iPhone they all start off and nothing else
    /// says the old phone's journal, cycle notes, intimate logs or photos are waiting in iCloud.
    @ViewBuilder
    private var foundBackupLines: some View {
        let found = existingDataSummary?.sealedBackups ?? SealedBackupPresence()
        let preferences = storagePreferencesStore.preferences
        ForEach(Self.foundPayloadsToName(
            found, preferences: preferences, isDecoy: isDecoy,
            intimacyAgeOpen: store?.isIntimateLoggingAllowed ?? false
        ), id: \.self) { payload in
            Text("Found an encrypted \(payload.displayNoun) backup in iCloud. To restore it to this iPhone, turn on its switch above with Sync to iCloud on.")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.bark)
                .fernletWrappingText()
                .accessibilityIdentifier("privacy.sealedBackup.found.\(payload.rawValue)")
        }
        if !found.photoCorpora.isEmpty, !preferences.sealedBackupOwnPhotosEnabled {
            Text("Found an encrypted photo backup in iCloud. To restore your photos to this iPhone, turn on the photo backup above.")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.bark)
                .fernletWrappingText()
                .accessibilityIdentifier("privacy.sealedBackup.found.ownPhotos")
        }
    }

    /// The delete-the-iCloud-copy control, sized to what is actually up there.
    ///
    /// A full-width destructive card (``DestructiveCardButtonStyle``) while iCloud holds (or may
    /// hold) Fernlet records; a quiet terracotta text link once the account is known to be empty —
    /// the loudest control on the card used to be an offer to delete nothing, directly under
    /// "No Fernlet iCloud records were found".
    @ViewBuilder
    private var deleteCloudDataControl: some View {
        if showsProminentCloudDelete {
            Button(role: .destructive) {
                prepareDisableICloudFlow(deleteOnly: true)
            } label: {
                Label("Delete iCloud data", systemImage: "trash")
            }
            .buttonStyle(DestructiveCardButtonStyle())
            .accessibilityIdentifier("privacy.icloud.delete")
        } else {
            Button(role: .destructive) {
                prepareDisableICloudFlow(deleteOnly: true)
            } label: {
                Text("Delete iCloud data")
                    .font(.fernlet(.label))
                    .foregroundStyle(Color.terracottaInk)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("privacy.icloud.delete")
        }
    }

    /// Whether iCloud is known — or merely believed — to hold something worth a primary button.
    private var showsProminentCloudDelete: Bool {
        existingDataSummary != nil
            || cloudCountsUnavailable
            || storagePreferencesStore.preferences.iCloudSyncEnabled
            || storagePreferencesStore.preferences.cloudCopyKept
    }

    /// Security-hardening Phase 5, step 5c: the consent surface for **device-binding** the user's
    /// own photos.
    ///
    /// Binding is the whole point of the split — a bound key makes a stolen container or a restored
    /// device backup worthless — but it costs the user their photos on a phone swap, so Fernlet will
    /// not do it silently. The switch above is one of the two things that unlocks it (it is the
    /// sanctioned cross-device route, so a backed-up library binds automatically); this row is the
    /// other, for users who want the binding without the iCloud cost and are willing to say so.
    ///
    /// Three honest states, and no fourth: already bound, still preparing (the eager re-seal pass
    /// has not proven completion, so the gate would refuse), or offerable. A deferred bind — the
    /// keychain was briefly unavailable — says so instead of leaving a button that looked like it
    /// did nothing.
    @ViewBuilder
    private var ownPhotoDeviceBindingRow: some View {
        if let store {
            if store.ownPhotoKeyDeviceBound {
                ownPhotoDeviceBoundLine
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.slate)
                    .fernletWrappingText()
                    .accessibilityIdentifier("privacy.ownPhotos.deviceBound")
            } else if !store.ownPhotoSweepComplete {
                Text("""
                    Fernlet is still checking your existing photos. \
                    Locking them to this device becomes available once that finishes.
                    """)
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.slate)
                    .fernletWrappingText()
                    .accessibilityIdentifier("privacy.ownPhotos.deviceBindingPreparing")
            } else {
                // A protective moss-outline button, deliberately off terracotta (SETT-11): the
                // action is careful and one-way, but it destroys nothing — terracotta on this
                // page now means exactly the two deletes at the bottom. The confirm alert's solid
                // terracotta confirm stays, as the destructive token allows inside alerts.
                Button {
                    presentOwnPhotoDeviceBindingConfirmation()
                } label: {
                    ownPhotoLockButtonLabel
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .font(.fernlet(.label))
                .foregroundStyle(Color.moss)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.moss, lineWidth: 1.5)
                )
                .contentShape(RoundedRectangle(cornerRadius: 12))
                // T2-2: ``ownPhotoLockButtonLabel`` shortens to "Lock photos" at accessibility
                // sizes, which is a legitimate LAYOUT decision but leaves the button's spoken
                // NAME ambiguous — locked to what? VoiceOver has no width to run out of, so the
                // name stays the full one at every size while the drawn label keeps shortening.
                // Identical to the derived label at default sizes, so nothing changes there.
                .accessibilityLabel("Lock photos to this device")
                // Voice Control: both drawn forms, the accessibility-size one first.
                .accessibilityInputLabels([Text("Lock photos"), Text("Lock photos to this device")])
                .accessibilityIdentifier("privacy.ownPhotos.lockToDevice")

                ownPhotoDeviceBindingExplanation

                if ownPhotoBindingDeferred {
                    Text("""
                        Couldn't lock the photos to this device just now. Your choice is saved — \
                        Fernlet will finish it the next time it can reach the keychain.
                        """)
                        .font(.fernlet(.bodySmall))
                        .foregroundStyle(Color.terracotta)
                        .fernletWrappingText()
                        .accessibilityIdentifier("privacy.ownPhotos.deviceBindingDeferred")
                }
            }
        }
    }

    /// What the device-bound photos line says, by whether the encrypted photo backup covers a phone
    /// swap. Two whole sentences chosen by the backup switch, rather than one sentence with its
    /// second half spliced on by `+` — which made it a `String` that never reached the catalog, and
    /// a fragment no translator could reorder.
    private var ownPhotoDeviceBoundLine: Text {
        if storagePreferencesStore.preferences.sealedBackupOwnPhotosEnabled {
            return Text("""
                These photos are locked to this device: their key never leaves it, so a copy of \
                your device backup can't open them. They won't restore onto a new phone from a \
                device backup — the encrypted photo backup under Backups is how they come back.
                """)
        }
        return Text("""
            These photos are locked to this device: their key never leaves it, so a copy of \
            your device backup can't open them. They won't restore onto a new phone at all. \
            Turn on the encrypted photo backup under Backups if you want them to survive a \
            phone swap.
            """)
    }

    /// The lock button's label: the full sentence normally, shortened to "Lock photos" at
    /// accessibility Dynamic Type sizes (5f·AX3) — the lock glyph stays at every size, and the
    /// moss outline lives on the button itself, so both survive the shortening.
    @ViewBuilder
    private var ownPhotoLockButtonLabel: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Label("Lock photos", systemImage: "lock.iphone")
        } else {
            Label("Lock photos to this device", systemImage: "lock.iphone")
        }
    }

    /// The trade, stated before the tap — and it differs by exactly one fact: whether the encrypted
    /// photo backup is already covering the phone-swap case. With the backup on, a short line with More;
    /// with it off the words are a warning and stay whole. One literal per branch: the `+`-built `String`
    /// it used to be never reached the catalog.
    @ViewBuilder
    private var ownPhotoDeviceBindingExplanation: some View {
        if storagePreferencesStore.preferences.sealedBackupOwnPhotosEnabled {
            SettingsMoreText(
                short: "Locks your meal, recipe and progress photos to a key that never leaves this device.",
                full: """
                    Locks your meal, recipe and progress photos to a key that never leaves this device, \
                    so a copy of your device backup can't open them. Your encrypted photo backup still \
                    restores them onto a new phone.
                    """,
                font: .fernlet(.bodySmall), ink: .slate
            )
        } else {
            Text("""
                Locks your meal, recipe and progress photos to a key that never leaves this device, so a \
                copy of your device backup can't open them. Because the encrypted photo backup (under \
                Backups) is off, these photos then won't come back on a new or erased phone. This can't be undone.
                """)
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
        }
    }

    private func presentOwnPhotoDeviceBindingConfirmation() {
        let backedUp = storagePreferencesStore.preferences.sealedBackupOwnPhotosEnabled
        pendingDestructiveAction = DestructiveConfirmation(
            title: "Lock photos to this device?",
            // One multi-line literal per branch rather than `+`-concatenation: a concatenation is
            // a `String` expression, which cannot become a `LocalizedStringKey` and so never
            // reaches a catalog (T2-1). The rendered words are byte-identical.
            message: backedUp
                ? """
                  Your meal, recipe and progress photos will be encrypted with a key that never leaves \
                  this device. They'll come back on a new phone only through your encrypted photo \
                  backup, never from a device backup. This can't be undone.
                  """
                : """
                  Your meal, recipe and progress photos will be encrypted with a key that never leaves \
                  this device. They will NOT restore onto a new or erased phone, and a device backup \
                  won't bring them back. Turn on the encrypted photo backup first if you want them to \
                  survive a phone swap. This can't be undone.
                  """,
            confirmLabel: "Lock to this device",
            auditEvent: "privacy.ownPhotos.deviceBindingConfirmed"
        ) {
            lockOwnPhotosToThisDevice()
        }
    }

    private func lockOwnPhotosToThisDevice() {
        guard let store else { return }
        // Consent is recorded by the store even when the bind defers, so the flag below reports a
        // transient keychain failure rather than re-asking a question the user already answered.
        ownPhotoBindingDeferred = !store.lockOwnPhotosToThisDevice().isBound
    }

    /// The honest size disclosure for the own-photo backup. Fernlet puts no count cap on meal,
    /// recipe or progress photos, so a heavy user's library really can run to hundreds of megabytes
    /// — and it is the USER's iCloud quota, not the developer's. Said plainly next to the switch.
    ///
    /// A resolved `String` (one catalog key) rather than a `LocalizedStringKey`, because the backup
    /// consent alert joins it with the other two paragraphs.
    private static var ownPhotoBackupSizeDisclosure: String {
        String(localized: "privacy.ownPhotos.sizeDisclosure",
               defaultValue: """
                   Your meal, recipe and progress photos, encrypted. Fernlet doesn't limit how many photos you keep, \
                   so this can use a lot of your iCloud storage — roughly 150–400 KB per photo, which is 100–250 MB \
                   or more for a big library. Only photos that changed are uploaded.
                   """,
               comment: "Privacy & Data: under the encrypted photo backup switch, and the first paragraph of its consent alert. The sizes are approximate; keep the numbers.")
    }

    /// The one consequence of this switch that is NOT about iCloud, said before the tap rather than
    /// only afterwards in `ownPhotoDeviceBindingRow`: once the first backup actually lands, these
    /// photos' key is locked to this device, which is irreversible and changes how they come back on
    /// a new phone. Deliberately phrased "once your photos are safely in the backup" because that is
    /// exactly the gate — the binding follows a committed upload, never the switch alone.
    private static var ownPhotoBackupBindingDisclosure: String {
        String(localized: "privacy.ownPhotos.bindingDisclosure",
               defaultValue: """
                   Once your photos are safely in the backup, Fernlet locks their encryption key to this device, \
                   so a copy of your device backup can't open them. That can't be undone, and from then on this \
                   encrypted backup is how they come back on a new phone.
                   """,
               comment: "Privacy & Data: the last paragraph of the encrypted photo backup's consent alert. Turning the backup on is what eventually locks the photos' key to this iPhone.")
    }

    /// True when an iCloud account is signed in on this device. A DEBUG launch override lets UI tests
    /// exercise the "another device has data" path without a real iCloud account (mirrors the
    /// `iCloudAvailabilityOverride` seam in `Persistence`).
    private var iCloudAccountPresent: Bool {
        #if DEBUG
        if let forced = ProcessInfo.processInfo.environment["FERNLET_UI_TEST_ICLOUD_ACCOUNT"] {
            return forced == "1"
        }
        #endif
        return FileManager.default.ubiquityIdentityToken != nil
    }

    private var multiDeviceWarning: MultiDeviceSyncWarning? {
        MultiDeviceSyncWarning.classify(
            iCloudAccountPresent: iCloudAccountPresent,
            syncEnabled: storagePreferencesStore.preferences.iCloudSyncEnabled,
            otherDeviceHasData: existingDataSummary?.hasData ?? false,
            // A standing refusal from the mirror's own export/import events (F2): without it the page
            // said nothing while iCloud took none of this iPhone's changes.
            iCloudRefusedChanges: PersistenceController.shared.mirrorSyncHealth.lastingIssue != nil,
            // Which activity was refused, so a refused setup or download is not worded as an upload
            // (state-map note `mirror-sync-health#1`).
            refusedActivity: PersistenceController.shared.mirrorSyncHealth.lastingIssue?.activity
        )
    }

    /// Non-silent multi-device divergence warning (Phase 1): when sync is off, the user's devices can't
    /// merge. While sync is on it shows only for an account that is missing or an iCloud refusal. Reuses the loaded `existingDataSummary` to name the
    /// other device's data when present.
    @ViewBuilder
    private var multiDeviceWarningBanner: some View {
        if let warning = multiDeviceWarning {
            // Under the look (`b2-settings-privacy`): a framed sage note straight under the backups,
            // with no label of its own; today's tinted box with its label without it.
            let shape = RoundedRectangle(cornerRadius: look == nil ? 14 : FernletFramedLook.cardRadius)
            VStack(alignment: .leading, spacing: 8) {
                if look == nil { SectionLabel("Multiple devices") }
                Text(warning.message)
                    .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                if warning == .anotherDeviceHasData, let summary = existingDataSummary {
                    // Grammar agreement on each count: the fixed plurals read "1 workouts".
                    Text("Found ^[\(summary.mealLogCount) meal log](inflect: true), ^[\(shownJournalCount(summary)) journal entry](inflect: true), ^[\(summary.workoutCount) workout](inflect: true) in this iCloud account.")
                        .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.note)
                        .foregroundStyle(look?.dim ?? Color.slate)
                        .fernletWrappingText()
                }
            }
            .padding(look == nil ? 14 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(look?.sage ?? Color.terracotta.opacity(0.08), in: shape)
            .overlay { if let look { shape.strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth) } }
            .background { if let look { shape.fill(look.shadow).offset(y: 3) } }
            .accessibilityIdentifier("privacy.multiDevice.warning")
        }
    }

    /// Non-silent surface for sealed-backup restore problems (WS-4) and cross-device escrow-key
    /// conflicts (WS-3). Hidden entirely when there is nothing to report. Reads the store's observable
    /// status so a deferred/failed restore is visible and retryable instead of silently swallowed.
    ///
    /// Boxed for the main thread's stack, as ``privacyControls`` is: its lines are 6.6 KB of the controls' value.
    private var sealedBackupStatusBanner: AnyView {
        AnyView(sealedBackupStatusLines)
    }

    @ViewBuilder
    private var sealedBackupStatusLines: some View {
        if showsSealedBackupStatusBanner {
            VStack(alignment: .leading, spacing: 12) {
                ownPhotoStatusLines
                sealedBackupDisableFailureLines
                reuploadDeferredLines
                periodBackupStateLines
                intimacyBackupStateLines
                journalBackupStateLines
                passportBackupStateLines
                escrowConflictSection
                attentionLines
                if showsRetryRestore { retryRestoreButton }
                if offersRecoveryCode { RecoveryCodeBannerButton(presenter: recoveryCode) }
                operationErrorLine(.backupStatus)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .settingsCard(label: "Encrypted backup status")
            .accessibilityIdentifier("privacy.sealedBackup.statusBanner")
        }
    }

    /// Whether a duress decoy is open: this page then names no sealed entry or backup of one.
    private var isDecoy: Bool { store?.duressSessionActive ?? false }

    /// How many journal entries iCloud holds, as this page may say it: none in a decoy, whose journal is empty.
    private func shownJournalCount(_ summary: ExistingDataSummary) -> Int {
        isDecoy ? 0 : summary.journalEntryCount
    }

    /// The payload backups whose last restore attempt needs the user's attention, in `allCases` order.
    /// Empty in a decoy: each line names a kind of private entry.
    private var sealedBackupAttentionItems: [SealedBackupAttention] {
        guard let store, !store.duressSessionActive else { return [] }
        return SealedBackupPayloadType.allCases.compactMap { payload in
            guard let outcome = store.sealedBackupAttentionOutcome(payload), outcome.needsAttention else { return nil }
            return SealedBackupAttention(payload: payload, outcome: outcome)
        }
    }

    /// Whether turning the photo backup on was cut short with photos already in iCloud
    /// (`FernletStore.ownPhotoBackupEnableUnfinished(switchOn:)`).
    private var ownPhotoEnableUnfinished: Bool {
        store?.ownPhotoBackupEnableUnfinished(
            switchOn: storagePreferencesStore.preferences.sealedBackupOwnPhotosEnabled
        ) ?? false
    }

    /// The own-photo route's restore outcome when it needs attention, else nil.
    private var ownPhotoAttention: SealedBackupRestoreOutcome? {
        store?.ownPhotoBackupStatus.flatMap { $0.needsAttention ? $0 : nil }
    }

    /// The Phase 2.1 nudge: the photo backup is on and this device's format check has not latched.
    /// Deliberately independent of the failure states around it — the healthy pre-marker user is
    /// exactly who the nudge exists for.
    private var showsHashMigrationPending: Bool {
        guard let store else { return false }
        // Not while uploads are held for a different iCloud account: the account question under the
        // switch speaks for the route, and a Retry there could not latch anything.
        return storagePreferencesStore.preferences.sealedBackupOwnPhotosEnabled
            && !store.sealedPhotoHashMigrationComplete
            && !store.ownPhotoBackupHeldForAccount
    }

    /// Whether anything at all is wrong with the encrypted backups. The banner is hidden entirely
    /// when this is false — there is no "everything is fine" state to report here. The pending
    /// format check counts (load-bearing, not styling): the other conditions enumerate failure
    /// states only, so without it a healthy pre-marker user — the nudge's whole target population
    /// — would never see the banner, the line, or the Retry button the line points at.
    private var showsSealedBackupStatusBanner: Bool {
        guard let store else { return false }
        return store.sealedBackupEscrowConflict || showsPeriodCatchUpLine
            || store.periodBackupExportState != .clear
            || Self.showsOwnerHoldLine(kept: backupPayloadsKeptForOwner, preferences: storagePreferencesStore.preferences)
            || store.journalBackupRowState != .none || store.intimacyBackupRowState != .none
            || store.passportBackupRowState != .none
            || !sealedBackupAttentionItems.isEmpty || !sealedBackupDisableFailures.isEmpty
            || ownPhotoAttention != nil || ownPhotoBackupDisableFailed
            || store.ownPhotoBackupEnableFailed || store.ownPhotoBackupUploadFailed
            || ownPhotoEnableUnfinished
            || store.ownPhotoBackupVerifiedUnreadable > 0
            || showsHashMigrationPending
    }

    /// The own-photo backup's status lines: a failed enable or upload, an unclean verification, a
    /// failed disable-delete, a restore outcome that needs attention, and the Phase 2.1 format-check
    /// nudge (pending, or blocked by another device's entries).
    @ViewBuilder
    private var ownPhotoStatusLines: some View {
        ownPhotoEnableFailedLine
        if let store, store.ownPhotoBackupUploadFailed {
            // An UPLOAD failure, which the restore vocabulary cannot express: a device that has
            // photos never takes the restore path at all, so without this line a pass in which
            // nothing reached iCloud is completely invisible — an ON switch, an accepted size
            // disclosure, and no backup.
            Text("""
                Couldn't upload your photos to your encrypted backup just now, so some or \
                all of them may not be in iCloud yet. We'll keep trying, or tap Retry.
                """)
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
                .accessibilityIdentifier("privacy.sealedBackup.ownPhotosUploadFailed")
        }

        if let store, store.ownPhotoBackupVerifiedUnreadable > 0 {
            // A committed-but-not-clean verification pass. Distinct from the upload failure above:
            // the manifest reached iCloud, but these photos could not be read to verify, so they
            // may be missing from the backup or out of date in it. Silently reporting the pass as
            // clean is exactly what the verification pass exists to prevent.
            //
            // One count-bearing key whose `one`/`other` English is authored in the catalog, rather
            // than two English sentences picked by `== 1`: a language with more plural forms than
            // English needs the choice to be the catalog's, not this branch's.
            Text(Self.photosUnreadableLine(store.ownPhotoBackupVerifiedUnreadable))
            .font(.fernlet(.bodySmall))
            .foregroundStyle(Color.slate)
            .fernletWrappingText()
            .accessibilityIdentifier("privacy.sealedBackup.ownPhotosVerifiedUnreadable")
        }

        if ownPhotoBackupDisableFailed {
            Text("Couldn't delete your encrypted photo backup from iCloud just now, so it's still switched on — that way it can still be removed. Turn it off again to retry.")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
                .accessibilityIdentifier("privacy.sealedBackup.ownPhotosDisableFailed")
        }

        // The photo route reuses the same outcome vocabulary as the payload backups, so
        // it reads the same — only the noun differs.
        if let ownPhotoAttention {
            Text(restoreStatusMessage(ownPhotoAttention, noun: Self.ownPhotoBackupNoun))
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
                .accessibilityIdentifier("privacy.sealedBackup.ownPhotosStatus")
        }

        // The Phase 2.1 format-check nudge (owner decision D3: a deliberate, user-visible pass —
        // never a silent whole-library decrypt). Two copies, because the two states have opposite
        // remedies: pending invites the Retry beside it, while blocked-by-another-device carries
        // NO Retry invitation — a Retry here structurally cannot clear it, and a standing
        // invitation to re-run whole-library decrypts that cannot succeed is a treadmill.
        //
        // Whole-sentence literals in first-argument position, like the verification lines above:
        // a built `String` binds the verbatim overload and stays English in every language.
        if showsHashMigrationPending {
            if let store, store.sealedPhotoHashMigrationBlockedByOtherDevice {
                Text("This device's photos are verified. Photos backed up from another device still need checking there — open Fernlet on that device.")
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.slate)
                    .fernletWrappingText()
                    .accessibilityIdentifier("privacy.sealedBackup.formatCheckOtherDevice")
            } else {
                Text("Your encrypted photo backup is due a format check on this device. Tap Retry to verify your photos — Fernlet reads each one, so a large library can take a moment.")
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.slate)
                    .fernletWrappingText()
                    .accessibilityIdentifier("privacy.sealedBackup.formatCheckPending")
            }
        }
    }

    /// A FAILED enable (bug confirmation 2026-10-15 §1). The switch stayed off, so nothing retries by
    /// itself — no "we'll keep trying" — and the Retry beside it re-runs the enable the user consented
    /// to (`FernletStore.retrySealedBackups`), not the ordinary pass that stops at the off switch.
    @ViewBuilder
    private var ownPhotoEnableFailedLine: some View {
        if ownPhotoEnableUnfinished {
            // State-map risk `own-photo-backup#1` (owner pick 2026-11-30): some photos are in iCloud
            // under an off switch — after Fernlet closed mid-enable, or a failed enable that committed
            // one corpus, where the line below ("your photos aren't in iCloud") would be untrue.
            Text("Turning on your encrypted photo backup didn't finish, so it's still off, but some of your photos are already in iCloud. Tap Retry to finish turning it on.",
                 comment: "Privacy & Data: turning on the encrypted photo backup was cut short (Fernlet closed, or it failed partway); some photos already reached iCloud while the switch reads off. Retry finishes turning it on.")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
                .accessibilityIdentifier("privacy.sealedBackup.ownPhotosEnableUnfinished")
        } else if let store, store.ownPhotoBackupEnableFailed {
            Text("Couldn't turn on your encrypted photo backup, so it's still off and your photos aren't in iCloud. Tap Retry to try again.")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
                .accessibilityIdentifier("privacy.sealedBackup.ownPhotosEnableFailed")
        }
    }

    /// A failed disable-delete, one line per payload. The pref stayed ON deliberately (see
    /// `applySealedBackup`), so the remedy is the toggle the user already has — say so rather than
    /// leaving an off-looking switch and a live backup.
    private var sealedBackupDisableFailureLines: some View {
        ForEach(SealedBackupPayloadType.allCases.filter(sealedBackupDisableFailures.contains), id: \.self) { payload in
            Text("Couldn't delete your encrypted \(payload.displayNoun) backup from iCloud just now, so it's still switched on — that way it can still be removed. Turn it off again to retry.")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
                .accessibilityIdentifier("privacy.sealedBackup.disableFailed")
        }
    }

    /// The owner-hold lines and the period catch-up line (the intimate logs and the journal speak
    /// through their own rows), each naming the remedy that works for the state it is actually in.
    @ViewBuilder
    private var reuploadDeferredLines: some View {
        let preferences = storagePreferencesStore.preferences
        if restoreAwaitsOwner, Self.showsOwnerHoldLine(kept: backupPayloadsKeptForOwner, preferences: preferences) {
            // The owner's restore (design §5.3, Q14): the hold stops every ambient restore, so this is
            // the only way back — shown only while it keeps a pre-reset copy of a backup that is on
            // (review U5-backup-v2-C-U5-5; a hold that keeps nothing is released on entry instead).
            ownerHoldLine
        } else if !restoreAwaitsOwner, Self.showsOwnerHoldLine(kept: backupPayloadsKeptForOwner, preferences: preferences) {
            // Released, and a kept payload's restore has not landed yet: its own catch-up line would
            // promise an upload the hold still stops (review C-U2-R1), so this one line speaks for it.
            // Every restore is a merge now, so every kept payload's restore can land (design
            // 2026-09-30, §7.3).
            ownerHoldReleasedLine
        }
        reuploadDeferredPayloadLines
    }

    /// Whether the "your app lock was reset" line shows: at least one payload backup is on AND the
    /// owner hold still keeps that payload's pre-reset copy. A backup turned off (deleted) since the
    /// reset, or one that was off at the reset, has nothing in iCloud to keep, so it never raises the
    /// line and its own deferral line shows instead (review N-1).
    ///
    /// - Parameters:
    ///   - kept: The payloads whose pre-reset iCloud copy the owner hold keeps.
    ///   - preferences: The storage preferences.
    static func showsOwnerHoldLine(kept: Set<SealedBackupPayloadType>, preferences: StoragePreferences) -> Bool {
        SealedBackupRestoreHold.keepsAnyEnabledCopy(kept, preferences: preferences)
    }

    /// After an app-lock reset: what Fernlet is (not) doing with the Sealed backup it made before the
    /// reset, and the owner's way back — "Restore", behind this screen's fresh device-owner check
    /// (design §5.3, §10.6, Q14). It releases the ambient-restore hold; each payload then restores at
    /// its next Private settle.
    private var ownerHoldLine: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your app lock was reset. Fernlet is keeping your Sealed backup from before the reset in iCloud as it was, and won't restore it or back up this iPhone over it on its own. Restore your Sealed backup?")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
                .accessibilityIdentifier("privacy.sealedBackup.heldForOwner")
            periodChoiceButton("Restore", identifier: "privacy.sealedBackup.restoreForOwner") {
                runPeriodBackupChoice { await $0.releaseSealedBackupRestoreHoldForOwner() }
            }
        }
    }

    /// After the owner's "Restore": what is still waiting, and why nothing is backed up over it yet.
    private var ownerHoldReleasedLine: some View {
        Text("Fernlet will restore your Sealed backup from before the reset the next time you open Private. Until it's back, Fernlet won't back up this iPhone over it.")
            .font(.fernlet(.bodySmall))
            .foregroundStyle(Color.slate)
            .fernletWrappingText()
            .accessibilityIdentifier("privacy.sealedBackup.restoringForOwner")
    }

    /// The period backup's export states (period-data design 2026-09-30, §10.6): another iPhone's set
    /// in iCloud, or one older than this iPhone has seen, with the two explicit choices; a restore
    /// waiting for its key from iCloud Keychain, or a set no key here opens, each with the confirmed
    /// "Start a new backup"; or entries that cannot open here, which pause it.
    @ViewBuilder
    private var periodBackupStateLines: some View {
        switch store?.periodBackupExportState ?? .clear {
        case .clear:
            EmptyView()
        case .heldByAnotherDevice(let head):
            VStack(alignment: .leading, spacing: 10) {
                periodHeldLine(head)
                periodRestoreOrReplaceButtons(head)
            }
        case .olderThanSeen(let head):
            // Review B1-D-B1-R1 (design §4.6): the restore refused the set as older than one this
            // iPhone has seen — the restore-status line above says so — and every export waits on it.
            // "Restore it here" merges exactly that set anyway; "Replace" writes over it.
            VStack(alignment: .leading, spacing: 10) {
                periodRestoreOrReplaceButtons(head)
            }
        case .sealedWithAnotherKey:
            // Review U5-backup-v2-L-U5-R1: no key this iPhone holds opens it (after an escrow adopt,
            // a set sealed under the key the adopt replaced), so the only choice here is the engine's
            // explicit "Start a new backup" (design 2026-09-30 §4.6, §5.6). Also shown while this
            // install's restore waits on a set that will not authenticate, which every export waits
            // on too (review B1-D-B1-R1).
            VStack(alignment: .leading, spacing: 10) {
                Text("Your cycle backup in iCloud was saved with a backup key this iPhone doesn't have, so it can't be restored here. Backing up this iPhone would replace it.")
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.slate)
                    .fernletWrappingText()
                    .accessibilityIdentifier("privacy.sealedBackup.periodSealedWithAnotherKey")
                periodStartNewButton
            }
        case .waitingForKey:
            // Review B1 fix round 2 N-1 (design §10.1): this install's restore waits for the backup
            // key iCloud Keychain syncs — a new iPhone, usually, whose backup may be the only copy of
            // the history. Named as waiting, never as a set this iPhone can't restore or another
            // iPhone's; "Start a new backup" sits behind its own confirmation, which says to wait.
            VStack(alignment: .leading, spacing: 10) {
                Text("Your cycle backup is waiting for its key from iCloud Keychain. Make sure iCloud Keychain is on. New cycle entries aren't backed up until it arrives.")
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.slate)
                    .fernletWrappingText()
                    .accessibilityIdentifier("privacy.sealedBackup.periodWaitingForKey")
                periodStartNewButton
            }
        case .unopenableEntries:
            Text("Some cycle entries on this iPhone can't be opened, so your cycle backup is paused. Nothing in iCloud was changed.")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
                .accessibilityIdentifier("privacy.sealedBackup.periodUnopenable")
        case .tooLarge:
            // State-map risk `period-backup-export-state#0` (owner-approved copy, 2026-11-30).
            Text("Your cycle history is too large for Sealed backup.",
                 comment: "Privacy & Data: the cycle Sealed backup is over its size bound, so nothing is uploaded.")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
                .accessibilityIdentifier("privacy.sealedBackup.periodTooLarge")
        case .failed:
            Text("Your cycle backup didn't finish. It will try again the next time you open the Cycle page in Private.",
                 comment: "Privacy & Data: the last cycle Sealed backup upload failed; it retries when the Cycle page in Private is next opened.")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
                .accessibilityIdentifier("privacy.sealedBackup.periodFailed")
        }
    }

    /// "Restore it here" (behind its confirmation) and "Replace it with this iPhone's history" (behind
    /// its destructive confirmation) for exactly the set `head` the card names.
    @ViewBuilder
    private func periodRestoreOrReplaceButtons(_ head: SealedBackupHeadStamp) -> some View {
        periodChoiceButton("Restore it here", identifier: "privacy.sealedBackup.periodRestoreHere") {
            periodRestoreHereHead = head
            isConfirmingPeriodRestoreHere = true
        }
        periodChoiceButton("Replace it with this iPhone's history", identifier: "privacy.sealedBackup.periodReplace") {
            confirmPeriodBackupReplace(head)
        }
    }

    /// The "saved from another iPhone" line. A set an earlier version of Fernlet wrote names no
    /// iPhone, so its line says so instead of guessing (review U5-backup-v2-C-U5-4): it may well be
    /// this iPhone's own backup from before the update.
    @ViewBuilder
    private func periodHeldLine(_ head: SealedBackupHeadStamp) -> some View {
        Group {
            if head.writer == SealedBackupHeadStamp.v1Writer {
                Text("Your cycle backup in iCloud was saved by an earlier version of Fernlet, which didn't record which iPhone saved it. Backing up this iPhone would replace it.")
            } else {
                Text("Your cycle backup was saved from another iPhone. Backing up this iPhone would replace it.")
            }
        }
        .font(.fernlet(.bodySmall))
        .foregroundStyle(Color.slate)
        .fernletWrappingText()
        .accessibilityIdentifier("privacy.sealedBackup.periodHeldByAnotherDevice")
    }

    /// One of the status card's choice buttons, in the Retry button's style.
    private func periodChoiceButton(
        _ title: LocalizedStringKey,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity)
                .fernletWrappingText()
        }
        .buttonStyle(.plain)
        .font(.fernlet(.label))
        .foregroundStyle(Color.onMoss)
        .padding(.vertical, 11)
        .frame(minHeight: 44)
        .background(Color.mossFill.opacity(isSettlingPeriodBackupChoice ? 0.55 : 1), in: RoundedRectangle(cornerRadius: 12))
        .disabled(isSettlingPeriodBackupChoice)
        .accessibilityIdentifier(identifier)
    }

    /// "Replace it with this iPhone's history", behind its destructive confirmation (§10.6): the other
    /// iPhone's entries leave the backup, never the other iPhone. Only for a set that opens here and
    /// names its writer — a set this iPhone cannot open is replaced only by "Start a new backup"
    /// (``confirmPeriodBackupStartNew()``), never behind this "other iPhone" sentence.
    ///
    /// - Parameter head: The set the card names (another iPhone's, or one refused as older).
    private func confirmPeriodBackupReplace(_ head: SealedBackupHeadStamp) {
        pendingDestructiveAction = DestructiveConfirmation(
            title: "Replace the cycle backup?",
            message: "Entries that exist only on your other iPhone won't be in the backup anymore. Your other iPhone keeps its own entries.",
            confirmLabel: "Replace",
            auditEvent: "privacy.sealedBackup.periodReplaceConfirmed"
        ) {
            runPeriodBackupChoice { appStore in
                await appStore.replacePeriodBackupWithThisIPhone(head)
            }
        }
    }

    /// "Start a new backup" for a set this iPhone cannot open (waiting for its key, sealed with
    /// another key, damaged), shown under the line that names why.
    private var periodStartNewButton: some View {
        periodChoiceButton("Start a new backup", identifier: "privacy.sealedBackup.periodStartNew") {
            confirmPeriodBackupStartNew()
        }
    }

    /// "Start a new backup", behind its own destructive confirmation (design 2026-09-30 §10.1, review
    /// B1 fix round 2 N-1): the set it writes over may be the only copy of the cycle history, and on a
    /// new iPhone its key is usually still on its way — published to iCloud Keychain on the launch
    /// after it was made (`IdentityService.reconcileBackupEscrowKey`), so it arrives even when the
    /// iPhone that saved it is gone. The copy says so, and names the only reasons to start over.
    private func confirmPeriodBackupStartNew() {
        pendingDestructiveAction = DestructiveConfirmation(
            title: "Start a new cycle backup?",
            message: "This iPhone can't open the cycle backup in iCloud. A new backup replaces it for good, for every iPhone that uses it. If its key hasn't arrived through iCloud Keychain yet, wait for it: it usually arrives, even if you no longer have the iPhone that saved it. Only start over if you've reset iCloud Keychain or the backup is damaged.",
            confirmLabel: "Start new backup",
            auditEvent: "privacy.sealedBackup.periodStartNewConfirmed"
        ) {
            runPeriodBackupChoice { appStore in
                await appStore.startNewPeriodBackup()
            }
        }
    }

    /// Runs one owner or period-backup choice, one at a time, then refreshes the hold snapshots.
    private func runPeriodBackupChoice(_ choice: @escaping (FernletStore) async -> Void) {
        guard let store, !isSettlingPeriodBackupChoice else { return }
        isSettlingPeriodBackupChoice = true
        Task {
            await choice(store)
            refreshOwnerHoldSnapshots()
            isSettlingPeriodBackupChoice = false
        }
    }

    /// The intimate-log Sealed backup's rows (design 2026-09-30, §10.1): another iPhone's set, a set
    /// refused as older, one this iPhone cannot open, entries that pause it, a wait, a failure, or the
    /// catch-up line — each with the choice that answers it. Never shown while intimacy tracking is
    /// hidden or a duress session runs (``FernletStore/intimacyBackupRowState`` is `.none` then).
    @ViewBuilder
    private var intimacyBackupStateLines: some View {
        if let store {
            SealedBackupV2StatusRows(copy: .intimacy, state: store.intimacyBackupRowState, isBusy: isSettlingPeriodBackupChoice) { choice in
                confirmV2BackupChoice(choice, payload: .intimacyLogs)
            }
        }
    }

    /// The journal Sealed backup's rows (design 2026-09-30, §10.1, unit B3), with the same states and
    /// choices as the intimate logs'. Never shown during a duress session
    /// (``FernletStore/journalBackupRowState`` is `.none` then, §7.6).
    @ViewBuilder
    private var journalBackupStateLines: some View {
        if let store {
            SealedBackupV2StatusRows(copy: .journal, state: store.journalBackupRowState, isBusy: isSettlingPeriodBackupChoice) { choice in
                confirmV2BackupChoice(choice, payload: .journalNarratives)
            }
        }
    }

    /// The World passport Sealed backup's rows (round 7), with the same states and choices as the
    /// journal's. Never shown during a duress session (``FernletStore/passportBackupRowState`` is
    /// `.none` then: the decoy's passport is empty).
    @ViewBuilder
    private var passportBackupStateLines: some View {
        if let store {
            SealedBackupV2StatusRows(copy: .passport, state: store.passportBackupRowState, isBusy: isSettlingPeriodBackupChoice) { choice in
                confirmV2BackupChoice(choice, payload: .worldPassport)
            }
        }
    }

    /// Confirms one intimate-log or journal choice: the restores behind their alert, Replace, Start a
    /// new backup and Remove behind a destructive confirmation (design 2026-09-30, §10.1). Nothing runs
    /// until the user confirms.
    private func confirmV2BackupChoice(_ choice: SealedBackupV2RowChoice, payload: SealedBackupPayloadType) {
        switch choice {
        case .restoreHere, .restoreAnyway:
            pendingV2Restore = PendingV2Restore(payload: payload, choice: choice)
        case .replace, .startNew, .remove:
            pendingDestructiveAction = v2DestructiveConfirmation(choice, payload: payload)
        }
    }

    /// The destructive confirmation for a v2 Replace, Start a new backup or Remove, in the kind's own
    /// words.
    private func v2DestructiveConfirmation(_ choice: SealedBackupV2RowChoice, payload: SealedBackupPayloadType) -> DestructiveConfirmation? {
        let run = { runV2BackupChoice(choice, payload: payload) }
        if payload == .worldPassport { return passportDestructiveConfirmation(choice, perform: run) }
        let journal = payload == .journalNarratives
        switch choice {
        case .replace:
            return DestructiveConfirmation(
                title: journal ? "Replace the journal backup with this iPhone's journal?" : "Replace the intimate log backup with this iPhone's logs?",
                message: journal
                    ? "Entries that are only in the backup won't be in it anymore. If your other iPhone still has them, they stay on that iPhone."
                    : "Logs that are only in the backup won't be in it anymore. If your other iPhone still has them, they stay on that iPhone.",
                confirmLabel: "Replace",
                auditEvent: journal ? "privacy.sealedBackup.journalReplaceConfirmed" : "privacy.sealedBackup.intimacyReplaceConfirmed",
                perform: run
            )
        case .startNew:
            // The set it writes over may be the only copy, and its key usually arrives through iCloud
            // Keychain even when the iPhone that saved it is gone (review B1 fix round 2 N-1).
            return DestructiveConfirmation(
                title: journal ? "Start a new journal backup?" : "Start a new intimate log backup?",
                message: journal
                    ? "This iPhone can't open the journal backup in iCloud. A new backup replaces it for good, for every iPhone that uses it. If its key hasn't arrived through iCloud Keychain yet, wait for it: it usually arrives, even if you no longer have the iPhone that saved it. Only start over if you've reset iCloud Keychain or the backup is damaged."
                    : "This iPhone can't open the intimate log backup in iCloud. A new backup replaces it for good, for every iPhone that uses it. If its key hasn't arrived through iCloud Keychain yet, wait for it: it usually arrives, even if you no longer have the iPhone that saved it. Only start over if you've reset iCloud Keychain or the backup is damaged.",
                confirmLabel: "Start new backup",
                auditEvent: journal ? "privacy.sealedBackup.journalStartNewConfirmed" : "privacy.sealedBackup.intimacyStartNewConfirmed",
                perform: run
            )
        case .remove(let ids):
            return DestructiveConfirmation(
                title: journal ? "Remove \(ids.count) entries this iPhone can't open?" : "Remove \(ids.count) intimate logs this iPhone can't open?",
                message: journal
                    ? "They'll be checked again first, and only entries that still can't be opened are removed. This can't be undone."
                    : "They'll be checked again first, and only logs that still can't be opened are removed. This can't be undone.",
                confirmLabel: "Remove",
                auditEvent: journal ? "privacy.sealedBackup.journalRemoveConfirmed" : "privacy.sealedBackup.intimacyRemoveConfirmed",
                perform: run
            )
        case .restoreHere, .restoreAnyway:
            return nil
        }
    }

    /// The World passport's destructive confirmation for a v2 Replace, Start a new backup or Remove
    /// (round 7), in its own words.
    private func passportDestructiveConfirmation(_ choice: SealedBackupV2RowChoice, perform run: @escaping () -> Void) -> DestructiveConfirmation? {
        switch choice {
        case .replace:
            return DestructiveConfirmation(
                title: "Replace the passport backup with this iPhone's passport?",
                message: "Places that are only in the backup won't be in it anymore. If your other iPhone still has them, they stay on that iPhone.",
                confirmLabel: "Replace",
                auditEvent: "privacy.sealedBackup.passportReplaceConfirmed",
                perform: run
            )
        case .startNew:
            return DestructiveConfirmation(
                title: "Start a new passport backup?",
                message: "This iPhone can't open the passport backup in iCloud. A new backup replaces it for good, for every iPhone that uses it. If its key hasn't arrived through iCloud Keychain yet, wait for it: it usually arrives, even if you no longer have the iPhone that saved it. Only start over if you've reset iCloud Keychain or the backup is damaged.",
                confirmLabel: "Start new backup",
                auditEvent: "privacy.sealedBackup.passportStartNewConfirmed",
                perform: run
            )
        case .remove(let ids):
            return DestructiveConfirmation(
                title: "Remove \(ids.count) places this iPhone can't open?",
                message: "They'll be checked again first, and only places that still can't be opened are removed. This can't be undone.",
                confirmLabel: "Remove",
                auditEvent: "privacy.sealedBackup.passportRemoveConfirmed",
                perform: run
            )
        case .restoreHere, .restoreAnyway:
            return nil
        }
    }

    /// The row state Privacy & Data shows for an intimate-log, journal or passport backup.
    private static func v2RowState(_ payload: SealedBackupPayloadType, in appStore: FernletStore) -> SealedBackupV2RowState {
        switch payload {
        case .journalNarratives: return appStore.journalBackupRowState
        case .worldPassport: return appStore.passportBackupRowState
        case .intimacyLogs, .periodData, .sensitiveNotes: return appStore.intimacyBackupRowState
        }
    }

    /// Records a confirmed intimate-log, journal or passport choice as an intent (carried out now if
    /// the Private tab is open, else at the next visit) and, when it waits for that visit, says so once.
    private func runV2BackupChoice(_ choice: SealedBackupV2RowChoice, payload: SealedBackupPayloadType) {
        runPeriodBackupChoice { appStore in
            await appStore.carryOutSealedBackupChoice(choice, for: payload)
            let state = Self.v2RowState(payload, in: appStore)
            if state == .finishing {
                FernletAnnouncer.system.announce(.status, LocalizedStringResource(
                    "Open Private to finish.",
                    comment: "Privacy & Data: a Sealed backup choice waits for the next visit to the Private tab."
                ))
            }
        }
    }

    /// Whether the period "will catch up" line is TRUE right now (design 2026-09-30 §10.1, R2-F13c/d):
    /// an upload is owed, iCloud sync and the period backup are on (otherwise the switches speak for
    /// themselves), the owner hold does not keep the period copy, and no other period state is shown.
    private var showsPeriodCatchUpLine: Bool {
        guard let store else { return false }
        return Self.showsPeriodCatchUp(
            isDecoy: store.duressSessionActive,
            uploadOwed: store.sealedBackupPeriodReuploadDeferred,
            preferences: storagePreferencesStore.preferences,
            keptForOwner: backupPayloadsKeptForOwner.contains(.periodData),
            exportState: store.periodBackupExportState,
            periodAttentionShown: sealedBackupAttentionItems.contains { $0.payload == .periodData }
        )
    }

    /// The rule behind `showsPeriodCatchUpLine`, as a pure function so it is testable. "No other
    /// period state is shown" includes the period's restore-status line: an export waiting for its
    /// key from iCloud Keychain speaks through that line, and the catch-up promise ("the next time you
    /// open the Cycle page") beside it was untrue (state-map risk `period-backup-export-state#0`).
    /// Never in a decoy: the period state is forced clear there, which let the line say the tracking was
    /// turned off.
    static func showsPeriodCatchUp(
        isDecoy: Bool = false,
        uploadOwed: Bool,
        preferences: StoragePreferences,
        keptForOwner: Bool,
        exportState: PeriodBackupExportState,
        periodAttentionShown: Bool
    ) -> Bool {
        !isDecoy && uploadOwed && preferences.iCloudSyncEnabled && preferences.sealedBackupPeriodEnabled
            && !keptForOwner && exportState == .clear && !periodAttentionShown
    }

    /// The per-payload re-upload deferral lines — each withheld while the owner hold keeps that
    /// payload's pre-reset copy, since the upload it promises is held (``ownerHoldLine`` says so).
    @ViewBuilder
    private var reuploadDeferredPayloadLines: some View {
        if let store, showsPeriodCatchUpLine {
            // The flag means "the cloud copy is behind this iPhone" (period-data design 2026-09-30,
            // §9.10): every cycle change marks it, as do an escrow adopt and a switch turned on with
            // Private closed. The export needs the Private tab's key and runs at the Cycle page's
            // settle — never from here — so the copy names that, not Retry. While another state of
            // the period backup is shown (another iPhone's set, entries that can't open), that line
            // speaks instead.
            Text(store.isPeriodTrackingVisible
                 ? "Your cycle backup will catch up the next time you open the Cycle page in Private."
                 : "Your cycle backup will catch up after you turn period tracking back on and open the Cycle page in Private.")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
                .accessibilityIdentifier("privacy.sealedBackup.periodDeferred")
        }
    }

    /// The cross-device escrow-key conflict explanation and its adopt button.
    @ViewBuilder
    private var escrowConflictSection: some View {
        if let store, store.sealedBackupEscrowConflict {
            Text("We found the backup key from your other device. To keep your encrypted backups in sync across devices, this device can switch to it. Backups made only on this device may need to be re-uploaded.")
                .font(.fernlet(.body))
                .foregroundStyle(Color.bark)
                .fernletWrappingText()
            Button { resolveEscrowConflict() } label: {
                Label(isResolvingEscrowConflict ? "Switching…" : "Use my other device's key",
                      systemImage: "key.horizontal")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .font(.fernlet(.label))
            .foregroundStyle(isResolvingEscrowConflict ? Color.bark : Color.onMoss)
            .padding(.vertical, 11)
            .background(
                Color.mossFill.opacity(isResolvingEscrowConflict ? 0.55 : 1),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .disabled(isResolvingEscrowConflict)
            .accessibilityIdentifier("privacy.sealedBackup.resolveConflict")
        }
    }

    /// One line per payload backup whose restore needs attention.
    private var attentionLines: some View {
        ForEach(sealedBackupAttentionItems) { item in
            Text(restoreStatusMessage(item.outcome, payload: item.payload))
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
        }
    }

    /// Whether the banner offers "Use a recovery code" (G9-2): a payload or the photo route waits for
    /// a key this phone lacks or holds no key that opens it, and no duress session runs.
    private var offersRecoveryCode: Bool {
        guard let store, !store.duressSessionActive else { return false }
        return sealedBackupAttentionItems.contains { RecoveryCodePresenter.offersRecovery(for: $0.outcome) }
            || ownPhotoAttention.map(RecoveryCodePresenter.offersRecovery(for:)) ?? false
    }

    /// Whether "Retry restore" can actually do anything about the states on screen.
    ///
    /// NOT for the payload backups' owed uploads (period, intimate logs, journal): they restore and
    /// export only with the Private tab's key, at the next hub settle, which their own lines name
    /// (design 2026-09-30, §10.1, R2-F9) — a Retry from Settings could not run them.
    private var showsRetryRestore: Bool {
        guard let store else { return false }
        return sealedBackupAttentionItems.contains(where: { $0.outcome.isRetryable })
            // The photo route rides the same Retry: `restoreSealedBackupsIfNeeded` runs
            // its synchronize pass too, so one button covers both routes — for a failed
            // restore, for the ids a partial restore left owed (the repair pass), and
            // for a failed upload.
            || (ownPhotoAttention?.isRetryable ?? false)
            // A failed enable: Retry re-runs the enable (`FernletStore.retrySealedBackups`).
            || store.ownPhotoBackupEnableFailed
            // An enable cut short (state-map risk `own-photo-backup#1`): Retry finishes it.
            || ownPhotoEnableUnfinished
            || store.ownPhotoBackupUploadFailed
            // A committed-but-not-clean verification pass: Retry runs a FULL pass, which re-reads
            // every photo — the one remedy for "couldn't read N of your photos to verify".
            || store.ownPhotoBackupVerifiedUnreadable > 0
            // The pending format check (Phase 2.1): Retry runs the full pass that heals and
            // latches. NOT offered for the blocked-by-another-device state — that copy carries no
            // Retry invitation, because a Retry here structurally cannot clear it.
            || (showsHashMigrationPending && !store.sealedPhotoHashMigrationBlockedByOtherDevice)
    }

    /// The one retry for both routes. Disabled while a retry is in flight (R3: one pass per tap —
    /// `restoreSealedBackupsIfNeeded` has no in-flight guard of its own, so overlapping taps would
    /// run concurrent escrow-reconcile + restore + photo-verification passes).
    private var retryRestoreButton: some View {
        Button { retrySealedRestore() } label: {
            Label(isRetryingRestore ? "Retrying…" : "Retry restore", systemImage: "arrow.clockwise")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .font(.fernlet(.label))
        .foregroundStyle(isRetryingRestore ? Color.bark : Color.onMoss)
        .padding(.vertical, 11)
        .background(
            Color.mossFill.opacity(isRetryingRestore ? 0.55 : 1),
            in: RoundedRectangle(cornerRadius: 12)
        )
        .disabled(isRetryingRestore)
        .accessibilityIdentifier("privacy.sealedBackup.retryRestore")
    }

    private func restoreStatusMessage(_ outcome: SealedBackupRestoreOutcome, payload: SealedBackupPayloadType) -> String {
        restoreStatusMessage(outcome, noun: payload.displayNoun)
    }

    /// The mid-sentence noun the own-photo route's restore lines use — the photo backup's equivalent
    /// of `SealedBackupPayloadType.displayNoun`, which it is not a case of.
    private static var ownPhotoBackupNoun: String {
        String(localized: "sealedBackup.noun.ownPhotos", defaultValue: "photo",
               comment: "Mid-sentence noun for the encrypted backup of the user's own meal, recipe and progress photos, e.g. 'Couldn't reach your photo backup just now.'")
    }

    /// The photo-verification line for `count` photos that could not be read. The key carries `one`
    /// and `other` English in the catalog ("so it may be" / "so some may be").
    private static func photosUnreadableLine(_ count: Int) -> String {
        String(localized: "privacy.ownPhotos.verifiedUnreadable",
               defaultValue: "Couldn't read \(count) of your photos while verifying your encrypted backup, so some may be missing from iCloud or out of date there. Copies already backed up were kept. Tap Retry to verify again.",
               comment: "Privacy & Data: the encrypted photo backup's verification pass could not read this many photos. Needs a plural variation; the one-photo English says 'so it may be missing'.")
    }

    /// The same copy, keyed by a bare noun so the own-photo route — which is not a
    /// `SealedBackupPayloadType` — reads identically to the payload backups.
    ///
    /// Each line is one catalog sentence with the noun as its argument (the house pattern of
    /// `displayNoun`, whose keys are mid-sentence nouns), never English with a word spliced in.
    private func restoreStatusMessage(_ outcome: SealedBackupRestoreOutcome, noun: String) -> String {
        switch outcome {
        case .deferredKeyNotSynced:
            return String(localized: "sealedBackup.restore.deferredKeyNotSynced",
                          defaultValue: "Couldn't restore your \(noun) backup on this device yet — iCloud Keychain may still be syncing. We'll keep trying, or tap Retry.",
                          comment: "Privacy & Data: a Sealed backup could not be restored yet because its key has not arrived through iCloud Keychain. The placeholder is a mid-sentence backup noun such as 'period' or 'photo'.")
        case .deferredLocked:
            return String(localized: "sealedBackup.restore.deferredLocked",
                          defaultValue: "Your \(noun) backup is ready to restore, but Fernlet is locked. Unlock, then tap Retry.",
                          comment: "Privacy & Data: a Sealed backup is waiting for Fernlet's app lock to be unlocked. The placeholder is a mid-sentence backup noun such as 'period' or 'photo'.")
        case .deferredTransient:
            return String(localized: "sealedBackup.restore.deferredTransient",
                          defaultValue: "Couldn't reach your \(noun) backup just now. We'll keep trying, or tap Retry.",
                          comment: "Privacy & Data: iCloud could not be reached for a Sealed backup. The placeholder is a mid-sentence backup noun such as 'period' or 'photo'.")
        case .notRecognized:
            return String(localized: "sealedBackup.restore.notRecognized",
                          defaultValue: "A \(noun) backup was found in iCloud, but it isn't encrypted with this account's key, so it can't be restored on this device.",
                          comment: "Privacy & Data: a Sealed backup in iCloud was sealed with a different account's key. The placeholder is a mid-sentence backup noun such as 'period' or 'photo'.")
        case .rolledBack:
            // No Retry hint: retrying re-fetches the same record. The honest ask is to re-upload
            // from a device that still holds the data, which is the only path that recovers.
            return String(localized: "sealedBackup.restore.rolledBack",
                          defaultValue: "The \(noun) backup in iCloud is older than one this device already has, so Fernlet didn't restore it — that shouldn't happen on its own. Nothing was changed. If you still have this data on another device, back it up again from there.",
                          comment: "Privacy & Data: the Sealed backup in iCloud is older than this iPhone's copy, so it was not restored. The placeholder is a mid-sentence backup noun such as 'period' or 'photo'.")
        case .needsNewerFernlet:
            // No Retry hint either: only an update reads it (review B3 fix round 1).
            return String(
                localized: "sealedBackup.restore.needsNewerFernlet",
                defaultValue: "Some \(noun) entries or the \(noun) backup need a newer version of Fernlet. Update Fernlet to keep backing them up.",
                comment: "Privacy & Data: a Sealed backup, or entries on this iPhone, were written by a newer version of Fernlet that this version can't read. The placeholder is a mid-sentence backup noun such as 'period'."
            )
        case .restored, .nothingToRestore, .skippedStoreNotEmpty:
            return ""
        }
    }

    private func retrySealedRestore() {
        guard let store else { return }
        // One pass in flight at a time (R3): `SealedBackupCoordinator.restoreSealedBackupsIfNeeded`
        // has no in-flight guard, so without this every tap would spawn another overlapping
        // escrow-reconcile + restore + photo-verification pass.
        guard !isRetryingRestore else { return }
        FernletAuditLog.log("privacy.sealedBackup.retryRestore")
        isRetryingRestore = true
        // `userInitiated` asks the Sealed backup v2 engine for an ambient pass of every payload (the
        // owner hold, E1 and every gate honoured; a no-op while Private is closed) and makes the photo
        // pass a full one — or, after a failed photo-backup enable, re-runs that enable, whose result
        // persists the switch exactly as the toggle's would.
        Task {
            let enableRetried = await store.retrySealedBackups()
            await MainActor.run {
                if let enableRetried { finishOwnPhotoBackupApply(enabled: true, ok: enableRetried) }
                isRetryingRestore = false
                if let event = Self.retryRestoreEvent(enableRetried: enableRetried, stillRetryable: showsRetryRestore) {
                    FernletFeedback.system.play(event)
                }
            }
        }
    }

    /// What a finished "Retry restore" pass feels like (B10): the person tapped and waited, so
    /// `done` when nothing on the banner is left to retry, `failed` when something still is. A failed
    /// photo-backup enable has already played `failed` beside its own error line, so the pass adds
    /// nothing then. Only this tap is ever felt: the automatic passes (launch, foreground, the hub's
    /// settle) are background work, and background work is silent.
    static func retryRestoreEvent(enableRetried: Bool?, stillRetryable: Bool) -> FernletFeedbackEvent? {
        guard enableRetried != false else { return nil }
        return stillRetryable ? .failed : .done
    }

    private func resolveEscrowConflict() {
        guard let store else { return }
        FernletAuditLog.log("privacy.sealedBackup.resolveEscrowConflict")
        isResolvingEscrowConflict = true
        Task {
            let adopted = await store.resolveSealedBackupEscrowConflict()
            await MainActor.run {
                isResolvingEscrowConflict = false
                // Nothing silent: a failed adoption leaves the conflict banner exactly as it was,
                // which on its own reads as a button that does nothing.
                guard adopted else {
                    setOperationError(
                        String(localized: "privacy.error.adoptBackupKey",
                               defaultValue: "Couldn't switch to your other device's backup key. Check iCloud and try again.",
                               comment: "Shown and spoken when adopting the sealed-backup key written by another device fails."),
                        scope: .backupStatus
                    )
                    FernletAuditLog.log("privacy.sealedBackup.resolveEscrowConflict.failed")
                    return
                }
                // B10: the switch the person asked for and waited on ("Switching…") landed; the
                // conflict banner going away is what it looks like.
                FernletFeedback.system.play(.done)
            }
        }
    }

    /// "Connect by tapping phones", the page's first switch (World Friends spec §1.6, `fr-tap-switch`,
    /// approved 2026-10-31): on by default, with the line under it saying what listening means. The line
    /// describes the tap, which is centimetres; the rings that come before it work at about 3 m. Off,
    /// strangers' phones coming together do nothing; Nearby friends and codes still work.
    @ViewBuilder
    private var connectByTappingSection: some View {
        if let store {
            FernletFramedSection(header: nil) {
                Toggle(isOn: Binding(get: { store.settings.allowConnectByTapping },
                                     set: { store.setAllowConnectByTapping($0) })) {
                    // A two-line row takes the kit's row padding above and below its words.
                    FernletRowLabel("Connect by tapping phones",
                                    detail: "Listens only while Home or Friends nearby is on screen, and only for a phone a few centimetres away. Sends no name and nothing that follows you.")
                        .padding(.vertical, 7)
                }
                .accessibilityIdentifier("privacy.connectByTapping")
            }
        }
    }

    /// The iOS-backup switch: its label above a one-row framed section (`b2-settings-privacy`).
    private var localBackupCard: some View {
        FernletFramedSection("Local backup") {
            Toggle(isOn: localBackupIncludedBinding) {
                SettingsIconRowLabel(sprite: WorldSprites.box, title: Text("Include local data in iOS backup"),
                                     detail: Text("When off, your local Fernlet data is excluded from iOS and iCloud device backups."))
                    .padding(.vertical, 7)
            }
            .accessibilityIdentifier("privacy.localBackup.toggle")
        }
    }

    /// The Delete group at the BOTTOM of the page (5f): the only two terracotta things on the
    /// page, under their own label — Delete iCloud data (sized to what is actually up there) and
    /// Delete everything. Nothing else on the screen is red-adjacent, so the two reds are the two
    /// deletes.
    private var deleteSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Erase Fernlet's iCloud records, or everything Fernlet stores on this phone and in your iCloud.")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()

            deleteCloudDataControl
            deleteEverythingButton
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsCard(label: "Delete")
    }

    /// The second entry point into the shared delete funnel.
    ///
    /// It used to be "Delete all protected data" calling `lockService.reset()`, whose copy claimed to
    /// delete "all other protected Fernlet data" — false twice over. `reset()` clears exactly four sealed
    /// entities (cycle notes, journal, intimate logs, Worry Box) and left days, photos, coins, recipes
    /// and Fernlet's Health samples untouched; and the `try?` meant a FAILED delete looked identical to a
    /// successful one on a screen whose whole premise is that nothing destructive happens silently.
    /// Renders nothing without a store — the injected-nil case is previews and unit tests, and a delete
    /// button that silently does nothing would be worse than an absent one.
    @ViewBuilder
    private var deleteEverythingButton: some View {
        if store != nil {
            Button(role: .destructive) {
                showDeleteEverything = true
            } label: {
                Label("Delete everything", systemImage: "trash.fill")
            }
            .buttonStyle(DestructiveCardButtonStyle())
            .disabled(deleteFlow.isDeleting)
            .accessibilityIdentifier("privacy.lock.deleteProtectedData")
        }
    }

    private var storageSpinner: some View {
        ZStack {
            Color.black.opacity(0.20).ignoresSafeArea()
            // The framed busy card (`b3-deleting`'s card). Its spinner is hidden, not labelled: the
            // sentence IS the label, and labelling both would speak the same state twice.
            SettingsBusyCard(text: "Updating storage settings…")
                .accessibilityIdentifier("privacy.storage.spinner")
        }
        // T1-4: this overlay's covered-content half is `screenContent`'s `.accessibilityHidden`.
        .accessibilityAddTraits(.isModal)
    }

    private var disableICloudConfirmationSheet: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if isUpdatingStorage {
                    disableSheetSpinner
                } else {
                    disableSheetExplanation
                    disableSheetActions
                }
            }
            .fernletSheetStyle()
            // Titled by the door the user came through: from the Delete button (sync already off)
            // "Turn off iCloud sync?" described nothing they had asked for. The title and its line
            // sit inside the sheet under Cancel (`b3-icloud-off`).
            .fernletSheetToolbar(
                title: isCloudDeleteOnlyEntry ? Text("Delete iCloud data?") : Text("Turn off iCloud sync?"),
                subtitle: isCloudDeleteOnlyEntry
                    ? Text("This removes Fernlet's records from your iCloud account.")
                    : Text("Stop syncing now, or also delete iCloud data."),
                onCancel: { isShowingDisableConfirmation = false }
            )
        }
        .fernletSheet()
    }

    /// The in-sheet busy state while the persistence stack is being swapped.
    private var disableSheetSpinner: some View {
        VStack(spacing: 12) {
            Spacer()
            // See ``storageSpinner`` — the sentence below is the label.
            FernletLoadingMark(.ring, size: .large)
            Text("Updating storage settings…")
                .font(.fernlet(.body))
                .foregroundStyle(Color.bark)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("privacy.storage.spinner")
    }

    /// What turning sync off actually costs — the record counts, the divergence warning, the
    /// deletion warning — and the type-DELETE confirmation field that arms the destructive button.
    private var disableSheetExplanation: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                cloudCountsCard

                if !isCloudDeleteOnlyEntry {
                    // The warnings are framed terracotta notices (`b3-icloud-off`).
                    FernletNotice("Stopping sync keeps your data on this device but disconnects it from iCloud: changes you make here will no longer reach your other Fernlet devices, and theirs won't reach you. The two will drift apart until you turn sync back on.", tone: .warn)
                        .accessibilityIdentifier("privacy.icloud.divergenceWarning")
                }

                FernletNotice("This will delete data from iCloud, which may also remove it from other Fernlet devices signed into the same Apple ID. Your encrypted (sealed) backups in iCloud are deleted too — if you lose this device, that data can't be recovered. This device keeps a local copy of everything else.", tone: .warn)

                // The confirm word is a MATCHING INPUT under the localization wall: the prompt
                // inserts the same localized word `DeleteConfirmationWord.matches` compares
                // against, so the two can never disagree across languages.
                SheetField("Type \(DeleteConfirmationWord.localizedWord) to confirm") {
                    TextField(DeleteConfirmationWord.localizedWord, text: $deleteConfirmationText,
                              prompt: .fieldPrompt(verbatim: DeleteConfirmationWord.localizedWord))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                        .sheetTextInput()
                        .accessibilityIdentifier("privacy.icloud.confirmText")
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
    }

    /// The two ways out: keep the iCloud copy, or delete it (armed only by the typed DELETE).
    private var disableSheetActions: some View {
        // Localized, fold-compared arm check — never a hardcoded English literal (the wall's
        // matching-input rule; the service still receives its frozen token below).
        let isArmed = DeleteConfirmationWord.matches(deleteConfirmationText)
        return VStack(spacing: 12) {
            // "Stop syncing, keep iCloud data" is an answer to "do you want to turn sync off?".
            // Entered from the Delete button — with sync already off — it answers nothing.
            if !isCloudDeleteOnlyEntry {
                Button {
                    stopSyncingKeepCloudData()
                } label: {
                    Text("Stop syncing, keep iCloud data").frame(maxWidth: .infinity)
                }
                .buttonStyle(ActionPillButtonStyle(.secondary))
                .accessibilityIdentifier("privacy.icloud.stopSync")
            }

            HStack {
                Spacer()
                Button {
                    disableICloudSyncAndDeleteCloudData()
                } label: {
                    // Terracotta, not moss: this deletes, and moss is the app's affirmative colour.
                    // Solid once the typed word arms it; faded fill, readable words before.
                    ArmedDeleteLabel(title: "Delete iCloud data", isArmed: isArmed)
                }
                .buttonStyle(.plain)
                .disabled(!isArmed)
                .accessibilityIdentifier("privacy.icloud.confirmDelete")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .fernletSheetStyle()
    }

    private var cloudCountsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Cloud records")
            if isDetectingCloudData {
                HStack(spacing: 8) {
                    FernletLoadingMark(.ring)
                    Text("Checking iCloud")
                        .font(.fernlet(.labelSmall))
                        .foregroundStyle(Color.slate)
                }
            } else if let summary = existingDataSummary {
                Text("\(summary.mealLogCount) meal logs, \(shownJournalCount(summary)) journal entries, \(summary.workoutCount) workouts")
                    .font(.fernlet(.stat))
                    .foregroundStyle(Color.bark)
                    .accessibilityIdentifier("privacy.icloud.counts")
                Text("Also found \(summary.hygieneLogCount) hygiene logs, \(summary.hydrationLogCount) hydration logs, and \(summary.sleepRecordCount) sleep records.")
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.slate)
                    .fernletWrappingText()
            } else if cloudCountsUnavailable {
                // The probe threw. Saying "none found" here would report a check that never ran.
                Text("Couldn't check iCloud just now, so what's up there is unknown.")
                    .font(.fernlet(.body))
                    .foregroundStyle(Color.bark)
                    .fernletWrappingText()
                    .accessibilityIdentifier("privacy.icloud.countsUnavailable")
            } else {
                Text("No Fernlet iCloud records were found.")
                    .font(.fernlet(.body))
                    .foregroundStyle(Color.bark)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsCard()
    }

    private var isLockConfigured: Bool {
        if let uiTestOverride = uiTestLockConfiguredOverride {
            return uiTestOverride
        }
        // A PASSCODE, not merely "not .notConfigured": the tap-opened Private tab is a no-passcode
        // state too (period-data design §4.1). Either way the screen is entered through the fresh
        // device-owner check (Q5); this only decides whether the no-passcode delete card shows
        // beneath it, and whether a missing iPhone passcode may stand in for the check.
        return lockService.isLockConfigured
    }

    private var uiTestLockConfiguredOverride: Bool? {
        #if DEBUG
        guard ProcessInfo.processInfo.environment["FERNLET_UI_TEST_PRIVACY_SERVICES"] == "1",
              let value = ProcessInfo.processInfo.environment["FERNLET_UI_TEST_LOCK_CONFIGURED"] else {
            return nil
        }
        return value == "1"
        #else
        // Absent from a shipping binary: the real lock state is the only answer there.
        return nil
        #endif
    }

    private var iCloudBinding: Binding<Bool> {
        Binding(
            get: { storagePreferencesStore.preferences.iCloudSyncEnabled },
            set: { newValue in
                guard newValue != storagePreferencesStore.preferences.iCloudSyncEnabled else { return }
                if newValue {
                    isShowingEnableConfirmation = true
                } else {
                    prepareDisableICloudFlow()
                }
            }
        )
    }

    private var sealedPeriodBinding: Binding<Bool> {
        Binding(
            get: { storagePreferencesStore.preferences.sealedBackupPeriodEnabled },
            set: { newValue in handleSealedBackupToggle(.periodData, enabled: newValue) }
        )
    }

    private var sealedJournalBinding: Binding<Bool> {
        Binding(
            get: { storagePreferencesStore.preferences.sealedBackupJournalEnabled },
            set: { newValue in handleSealedBackupToggle(.journalNarratives, enabled: newValue) }
        )
    }

    /// The World passport backup row's title, in ONE place (design session 2026-10-29): the owner may
    /// still pick "Passport", which is this one line.
    static let passportBackupTitle: LocalizedStringKey = "Sealed backup for your passport"

    private var sealedPassportBinding: Binding<Bool> {
        Binding(
            get: { storagePreferencesStore.preferences.sealedBackupPassportEnabled },
            set: { newValue in handleSealedBackupToggle(.worldPassport, enabled: newValue) }
        )
    }

    private var sealedIntimacyBinding: Binding<Bool> {
        Binding(
            get: { storagePreferencesStore.preferences.sealedBackupIntimacyEnabled },
            set: { newValue in handleSealedBackupToggle(.intimacyLogs, enabled: newValue) }
        )
    }

    /// The own-photo escrow backup switch. Enabling asks for informed consent (the same
    /// "nothing leaves the device unencrypted" dialog the other payloads use, plus the size
    /// disclosure); disabling routes through the WS-5 destructive ceremony, because turning it off
    /// DELETES the photo backup from iCloud.
    private var ownPhotoBackupBinding: Binding<Bool> {
        Binding(
            get: { storagePreferencesStore.preferences.sealedBackupOwnPhotosEnabled },
            set: { newValue in handleOwnPhotoBackupToggle(enabled: newValue) }
        )
    }

    private func handleOwnPhotoBackupToggle(enabled: Bool) {
        FernletAuditLog.log(
            "privacy.sealedBackup.changed",
            context: ["payload": "ownPhotos", "enabled": enabled ? "true" : "false"]
        )
        if enabled {
            pendingOwnPhotoBackupEnable = true
        } else if store?.ownPhotoBackupHeldForAccount == true {
            // Held for a different iCloud account (`own-photo-backup#2`): turning off deletes nothing in
            // either account (the coordinator's teardown sees the hold), so the delete warning would be
            // untrue — it turns off at once, like the account question's "Turn off".
            applyOwnPhotoBackup(enabled: false)
        } else {
            pendingDestructiveAction = DestructiveConfirmation(
                title: "Turn off encrypted photo backup?",
                message: """
                    This permanently deletes your encrypted meal, recipe and progress photo backup \
                    from iCloud. If you lose or replace this device, those photos can't be recovered. \
                    Turn off anyway?
                    """,
                confirmLabel: "Turn off",
                auditEvent: "privacy.sealedBackup.disableConfirmed.ownPhotos"
            ) {
                applyOwnPhotoBackup(enabled: false)
            }
        }
    }

    private func applyOwnPhotoBackup(enabled: Bool) {
        guard let store else {
            // No store (UI-test harness): just reflect the preference.
            storagePreferencesStore.update { $0.sealedBackupOwnPhotosEnabled = enabled }
            return
        }
        Task {
            let ok = await store.setOwnPhotoBackupEnabled(enabled)
            await MainActor.run { finishOwnPhotoBackupApply(enabled: enabled, ok: ok) }
        }
    }

    /// The one-time "make a recovery code?" offer after an encrypted backup is turned on (G9-2,
    /// owner call R5 = A). Never in a duress session.
    private func offerRecoveryCodeOnce() {
        guard !(store?.duressSessionActive ?? false) else { return }
        recoveryCode.offerOnceAfterBackupTurnedOn()
    }

    /// Persists the photo-backup switch after the store's enable/disable answered `ok` — the toggle's
    /// path and Retry's re-run of a failed enable (bug confirmation 2026-10-15 §1) end here alike.
    private func finishOwnPhotoBackupApply(enabled: Bool, ok: Bool) {
        if ok {
            storagePreferencesStore.update { $0.sealedBackupOwnPhotosEnabled = enabled }
            ownPhotoBackupDisableFailed = false
            if enabled { offerRecoveryCodeOnce() }
        } else if !enabled {
            // Same rule as the payload toggles: a failed delete keeps the preference ON so
            // the surviving records stay targetable by a retry (and by "delete everything"),
            // and the banner says so instead of the failure hiding behind an off switch.
            ownPhotoBackupDisableFailed = true
            FernletAuditLog.log("privacy.sealedBackup.disableFailed", context: ["payload": "ownPhotos"])
        } else if store?.deleteAllInProgress == true {
            // Delete everything stopped the enable mid-pass (state-map gap `own-photo-backup#0`):
            // not a failure to report — the wipe is removing the backup it was building.
            FernletAuditLog.log("privacy.sealedBackup.enableStoppedByWipe", context: ["payload": "ownPhotos"])
        } else {
            // A FAILED enable. The preference stays off, so the switch the user just
            // consented to (size + binding disclosures) snaps back — say why instead of
            // letting it look like a switch that refuses to move.
            setOperationError(
                String(localized: "privacy.error.enablePhotoBackup",
                       defaultValue: "Couldn't turn on the encrypted photo backup. Check that iCloud is available and try again.",
                       comment: "Shown and spoken when enabling the encrypted photo backup fails."),
                scope: .iCloud
            )
            FernletAuditLog.log("privacy.sealedBackup.enableFailed", context: ["payload": "ownPhotos"])
        }
    }

    private func handleSealedBackupToggle(_ payload: SealedBackupPayloadType, enabled: Bool) {
        FernletAuditLog.log(
            "privacy.sealedBackup.changed",
            context: ["payload": payload.rawValue, "enabled": enabled ? "true" : "false"]
        )
        if enabled {
            // Require explicit, informed confirmation before any data leaves the device.
            pendingSealedBackupEnable = payload
        } else if payload == .worldPassport {
            confirmPassportBackupTurnOff()
        } else if payload == .intimacyLogs || payload == .journalNarratives {
            confirmV2BackupTurnOff(payload)
        } else if payload == .periodData, store?.periodBackupSlotIsAnotherIPhones == true {
            // The period slot holds another iPhone's backup (design 2026-09-30 §9, R2-F3): turning
            // this iPhone's switch off keeps it, so the confirmation says so instead of promising a
            // delete that will not run.
            pendingDestructiveAction = DestructiveConfirmation(
                title: "Stop backing up this iPhone's cycle history?",
                message: "The cycle backup saved from your other iPhone stays in iCloud.",
                confirmLabel: "Stop",
                auditEvent: "privacy.sealedBackup.disableKeepingOtherIPhonesConfirmed.\(payload.rawValue)"
            ) {
                applySealedBackup(payload, enabled: false)
            }
        } else {
            // Turning a sealed backup OFF permanently deletes that encrypted backup from iCloud — a
            // destructive, irreversible action that must be confirmed first (WS-5).
            let noun = payload.displayNoun
            pendingDestructiveAction = DestructiveConfirmation(
                title: "Turn off encrypted \(noun) backup?",
                message: """
                    This permanently deletes your encrypted \(noun) backup from iCloud. \
                    If you lose or replace this device, that data can't be recovered. Turn off anyway?
                    """,
                confirmLabel: "Turn off",
                auditEvent: "privacy.sealedBackup.disableConfirmed.\(payload.rawValue)"
            ) {
                applySealedBackup(payload, enabled: false)
            }
        }
    }

    /// Turning the intimate-log or journal backup off (design 2026-09-30 §10.1, R2-F3): on a slot this
    /// iPhone last observed as another iPhone's, the cloud copy is KEPT and the confirmation says so;
    /// otherwise the backup is deleted from iCloud for every iPhone that uses it. Each kind in its own
    /// words.
    private func confirmV2BackupTurnOff(_ payload: SealedBackupPayloadType) {
        let journal = payload == .journalNarratives
        let slotIsAnotherIPhones = journal
            ? store?.journalBackupSlotIsAnotherIPhones == true
            : store?.intimacyBackupSlotIsAnotherIPhones == true
        let turnOff = { applySealedBackup(payload, enabled: false) }
        if slotIsAnotherIPhones {
            pendingDestructiveAction = DestructiveConfirmation(
                title: journal ? "Stop backing up this iPhone's journal?" : "Stop backing up this iPhone's intimate logs?",
                message: journal
                    ? "The journal backup saved from your other iPhone stays in iCloud."
                    : "The intimate log backup saved from your other iPhone stays in iCloud.",
                confirmLabel: "Stop",
                auditEvent: "privacy.sealedBackup.disableKeepingOtherIPhonesConfirmed.\(payload.rawValue)",
                perform: turnOff
            )
        } else {
            pendingDestructiveAction = DestructiveConfirmation(
                title: journal ? "Turn off Sealed backup for journal entries?" : "Turn off Sealed backup for intimate logs?",
                message: journal
                    ? "This permanently deletes the journal backup from iCloud, for every iPhone that uses it. If you lose or replace this iPhone, your journal can't be recovered."
                    : "This permanently deletes the intimate log backup from iCloud, for every iPhone that uses it. If you lose or replace this iPhone, your intimate logs can't be recovered.",
                confirmLabel: "Turn off",
                auditEvent: "privacy.sealedBackup.disableConfirmed.\(payload.rawValue)",
                perform: turnOff
            )
        }
    }

    /// Turning the World passport backup off (round 7; the journal's rules, R2-F3): on a slot this
    /// iPhone last observed as another iPhone's, the cloud copy is KEPT and the confirmation says so;
    /// otherwise the backup is deleted from iCloud for every iPhone that uses it.
    private func confirmPassportBackupTurnOff() {
        let payload = SealedBackupPayloadType.worldPassport
        let turnOff = { applySealedBackup(payload, enabled: false) }
        if store?.passportBackupSlotIsAnotherIPhones == true {
            pendingDestructiveAction = DestructiveConfirmation(
                title: "Stop backing up this iPhone's passport?",
                message: "The passport backup saved from your other iPhone stays in iCloud.",
                confirmLabel: "Stop",
                auditEvent: "privacy.sealedBackup.disableKeepingOtherIPhonesConfirmed.\(payload.rawValue)",
                perform: turnOff
            )
        } else {
            pendingDestructiveAction = DestructiveConfirmation(
                title: "Turn off Sealed backup for your passport?",
                message: "This permanently deletes the passport backup from iCloud, for every iPhone that uses it. If you lose or replace this iPhone, your passport can't be recovered.",
                confirmLabel: "Turn off",
                auditEvent: "privacy.sealedBackup.disableConfirmed.\(payload.rawValue)",
                perform: turnOff
            )
        }
    }

    private func applySealedBackup(_ payload: SealedBackupPayloadType, enabled: Bool) {
        guard let store else {
            // No store (UI-test harness): just reflect the preference.
            setSealedBackupPreference(payload, enabled)
            return
        }
        Task {
            // The user's own switch keeps a slot this iPhone observed as another iPhone's (R2-F3);
            // "Delete everything" deletes whoever wrote it.
            let ok = await store.setSealedBackupEnabled(enabled, payloadType: payload, deletingAnySlot: false)
            await MainActor.run {
                // A delete that landed ends the owner hold's claim on that payload (review N-1).
                refreshOwnerHoldSnapshots()
                if enabled {
                    if ok {
                        setSealedBackupPreference(payload, true)
                        sealedBackupDisableFailures.remove(payload)
                        offerRecoveryCodeOnce()
                    } else {
                        // A FAILED enable (escrow key not provisioned, or a reconcile failure). The
                        // preference stays off, so the toggle the user just confirmed through the
                        // "Encrypt & back up" consent alert snaps back — say why rather than leaving
                        // the screen whose invariant is "never a silent swallow" doing exactly that.
                        setOperationError(
                            String(localized: "privacy.error.enableSealedBackup",
                                   defaultValue: "Couldn't turn on the encrypted \(payload.displayNoun) backup. Check that iCloud sync is on and try again.",
                                   comment: "Shown and spoken when enabling a sealed iCloud backup fails. The argument is the noun for the data kind (period, journal, …), localized by SealedBackupPayloadType.displayNoun."),
                            scope: .iCloud
                        )
                        FernletAuditLog.log(
                            "privacy.sealedBackup.enableFailed",
                            context: ["payload": payload.rawValue]
                        )
                    }
                } else if ok {
                    setSealedBackupPreference(payload, false)
                    sealedBackupDisableFailures.remove(payload)
                } else {
                    // The CloudKit delete FAILED. Clearing the pref here would "honor the off intent"
                    // by making the surviving CKRecords unreachable: `hasSealedBackup` reads false, so
                    // neither delete-all nor a re-toggle would ever target them again, and the backup
                    // outlives the user's decision to remove it. Keep the pref ON — mirroring
                    // delete-all's `keepSealedBackupFlags` — and surface the failure non-silently so
                    // the retry (toggling off again) still has something to point at.
                    sealedBackupDisableFailures.insert(payload)
                    FernletAuditLog.log(
                        "privacy.sealedBackup.disableFailed",
                        context: ["payload": payload.rawValue]
                    )
                }
            }
        }
    }

    private func setSealedBackupPreference(_ payload: SealedBackupPayloadType, _ value: Bool) {
        storagePreferencesStore.update {
            switch payload {
            case .periodData: $0.sealedBackupPeriodEnabled = value
            // Retired payload: no toggle reaches this arm any more; the flag is cleared by the launch
            // pass's retirement sweep, never set by the UI.
            case .sensitiveNotes: $0.sealedBackupSensitiveNotesEnabled = value
            case .journalNarratives: $0.sealedBackupJournalEnabled = value
            case .intimacyLogs: $0.sealedBackupIntimacyEnabled = value
            case .worldPassport: $0.sealedBackupPassportEnabled = value
            }
        }
    }

    /// The encrypted-backup consent paragraphs: three every backup shares, plus one naming the
    /// payload. Each paragraph is a whole catalog sentence; joining PARAGRAPHS with a blank line is
    /// layout, not sentence assembly.
    private func sealedBackupDisclosure(for payload: SealedBackupPayloadType?) -> String {
        var lines = [
            String(localized: "privacy.sealedBackup.disclosure.encryptedOnly",
                   defaultValue: "Your data leaves this device only in encrypted form.",
                   comment: "Encrypted backup consent alert, first paragraph."),
            String(localized: "privacy.sealedBackup.disclosure.appleCantRead",
                   defaultValue: "Apple can't read it.",
                   comment: "Encrypted backup consent alert, second paragraph: 'it' is the encrypted backup."),
            String(localized: "privacy.sealedBackup.disclosure.keychainLoss",
                   defaultValue: "If iCloud Keychain is ever permanently lost, this backup can't be recovered on a new device.",
                   comment: "Encrypted backup consent alert, third paragraph: the backup's key lives in iCloud Keychain."),
        ]
        switch payload {
        case .periodData:
            lines.append(String(localized: "privacy.sealedBackup.disclosure.period",
                                defaultValue: "Period data is sensitive; it is uploaded only in this encrypted form.",
                                comment: "Encrypted backup consent alert, last paragraph when turning on the cycle backup."))
        case .intimacyLogs:
            lines.append(String(localized: "privacy.sealedBackup.disclosure.intimacy",
                                defaultValue: "Intimate logs are sensitive; they are uploaded only in this encrypted form.",
                                comment: "Encrypted backup consent alert, last paragraph when turning on the intimate log backup."))
        case .journalNarratives:
            lines.append(String(localized: "privacy.sealedBackup.disclosure.journal",
                                defaultValue: "Your journal text is uploaded only in this encrypted form.",
                                comment: "Encrypted backup consent alert, last paragraph when turning on the journal backup."))
        case .worldPassport:
            lines.append(String(localized: "privacy.sealedBackup.disclosure.passport",
                                defaultValue: "The places in your passport are uploaded only in this encrypted form.",
                                comment: "Encrypted backup consent alert, last paragraph when turning on the World passport backup (the places first visited)."))
        case .sensitiveNotes, nil:
            break
        }
        return lines.joined(separator: "\n\n")
    }

    private var localBackupIncludedBinding: Binding<Bool> {
        // "Include local data in iOS backup". With the default `localBackupExcludedFromiOSBackup = false`,
        // this derives to true → the toggle defaults ON (data included/recoverable), and the user must
        // opt OUT to exclude. The label stays accurate; only the default position flipped.
        Binding(
            get: { !storagePreferencesStore.preferences.localBackupExcludedFromiOSBackup },
            set: { newValue in
                if newValue {
                    // Re-including local data in device backups is non-destructive (it restores a
                    // recovery path) — commit directly. Any explicit toggle IS a decision, so record
                    // `backupExclusionChoiceMade` too: without it, an existing install that re-includes
                    // here would be re-asked by the Phase-6 one-time launch prompt on the next launch.
                    FernletAuditLog.log("privacy.localBackup.included")
                    storagePreferencesStore.update {
                        $0.localBackupExcludedFromiOSBackup = false
                        $0.backupExclusionChoiceMade = true
                    }
                } else {
                    // EXCLUDING drops the sealed store (journals, intimate logs, cycle history —
                    // encrypted with a ThisDeviceOnly key, so NO cloud recovery) from every device
                    // backup. Warn before committing (WS-5). "Cycle history", not "cycle notes": since
                    // the period-data cutover every cycle entry lives in the sealed store (§10.5).
                    pendingDestructiveAction = DestructiveConfirmation(
                        title: "Exclude Fernlet data from device backups?",
                        message: """
                            Excluding from device backup means your journals, intimate logs and \
                            cycle history won't be in any iPhone backup. Because they're encrypted with a \
                            key that never leaves this device, erasing or losing this device would lose \
                            them permanently. Exclude anyway?
                            """,
                        confirmLabel: "Exclude",
                        auditEvent: "privacy.localBackup.excludeConfirmed"
                    ) {
                        // Same decision-recording as the include branch: a confirmed exclude settles
                        // the Phase-6 launch question too.
                        storagePreferencesStore.update {
                            $0.localBackupExcludedFromiOSBackup = true
                            $0.backupExclusionChoiceMade = true
                        }
                    }
                }
            }
        )
    }

    private func seedUITestPreferencesIfNeeded() {
        #if DEBUG
        guard !didSeedUITestPreferences,
              ProcessInfo.processInfo.environment["FERNLET_UI_TEST_PRIVACY_SERVICES"] == "1" else { return }
        didSeedUITestPreferences = true
        storagePreferencesStore.update { preferences in
            preferences.iCloudSyncEnabled = ProcessInfo.processInfo.environment["FERNLET_UI_TEST_ICLOUD_ENABLED"] == "1"
            preferences.healthKitMasterEnabled = ProcessInfo.processInfo.environment["FERNLET_UI_TEST_HEALTH_ENABLED"] == "1"
            if preferences.healthKitMasterEnabled {
                preferences.healthKitCapabilityEnabled = Dictionary(
                    uniqueKeysWithValues: HealthCapability.allCases.map { ($0.rawValue, true) }
                )
            }
        }
        #endif
    }

    private func verifyFreshAccess() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["FERNLET_UI_TEST_PRIVACY_AUTH"] == "1" {
            hasFreshVerification = true
            return
        }
        #endif

        isVerifying = true
        verificationError = nil
        let hasFernletPasscode = isLockConfigured
        // The system's Face ID / passcode sheet shows this line, so it is the app's to localize.
        let reason = String(localized: "privacy.verify.reason",
                            defaultValue: "Verify to access Privacy & Data settings.",
                            comment: "Shown by iOS in the Face ID or device passcode prompt that guards Privacy & Data.")
        Task { @MainActor in
            let context = LAContext()
            context.localizedReason = reason
            do {
                let success = try await context.evaluatePolicy(
                    .deviceOwnerAuthentication,
                    localizedReason: reason
                )
                hasFreshVerification = success
            } catch let error as LAError where error.code == .passcodeNotSet && !hasFernletPasscode {
                // No iPhone passcode AND no Fernlet passcode: nothing can tell the owner from whoever
                // holds the phone, and the Private tab already opens with a tap. Refusing here would
                // only lock the owner out of their own privacy controls (design §4.4 step 3's rule).
                FernletAuditLog.log("privacy.verify.noDeviceOwnerCheck")
                hasFreshVerification = true
            } catch {
                verificationError = error.localizedDescription
            }
            isVerifying = false
        }
    }

    /// - Parameter deleteOnly: True when the sheet was opened by the "Delete iCloud data" button
    ///   rather than by turning the sync switch off, which is the whole difference between the two
    ///   questions the sheet can ask.
    ///
    /// The delete-only framing is withheld while sync is still ON, deliberately: this flow turns
    /// sync off as well, so with sync on the user must still see the divergence warning and the
    /// keep-the-copy alternative rather than a sheet that only mentions deletion.
    private func prepareDisableICloudFlow(deleteOnly: Bool = false) {
        deleteConfirmationText = ""
        isCloudDeleteOnlyEntry = deleteOnly && !storagePreferencesStore.preferences.iCloudSyncEnabled
        isShowingDisableConfirmation = true
        Task { await loadCloudCountsIfNeeded(force: true) }
    }

    private func enableICloudSync() {
        // R8: the App Review demo's sample data never reaches iCloud (`ReviewDemo`).
        #if FERNLET_DEMO
        guard !ReviewDemo.blocksCloudAndHealth else {
            setOperationError(ReviewDemo.cloudAndHealthBlockedMessage, scope: .iCloud)
            return
        }
        #endif
        FernletAuditLog.log("privacy.icloud.syncEnabled")
        // Turning sync on is the person's choice of the account signed in now, so the reload below
        // attaches it rather than pausing for a choice already made (risk `persistence-icloud-reload#2`).
        PersistenceController.shared.recordCurrentAccountTag()
        applyStoragePreferences { preferences in
            preferences.iCloudSyncEnabled = true
            // The live sync copy is now the cloud copy; the standalone "kept" marker no longer applies.
            preferences.cloudCopyKept = false
        }
    }

    private func stopSyncingKeepCloudData() {
        FernletAuditLog.log("privacy.icloud.syncDisabled.keepData")
        applyStoragePreferences { preferences in
            preferences.iCloudSyncEnabled = false
            // Record that a full copy is being LEFT in iCloud with sync off. Nothing else remembers this,
            // so without it `hasAnyCloudCopy` reads false for this user — the delete dialog omits the
            // iCloud sentence and "delete everything" can't reach the stranded copy.
            preferences.cloudCopyKept = true
        }
        isShowingDisableConfirmation = false
    }

    private func disableICloudSyncAndDeleteCloudData() {
        // Same localized comparison as the arm check (defense in depth on the same gate).
        guard DeleteConfirmationWord.matches(deleteConfirmationText) else { return }
        FernletAuditLog.log("privacy.icloud.deletionInitiated")
        isUpdatingStorage = true
        setOperationError(nil, scope: .iCloud)
        Task { @MainActor in
            do {
                // Record the copy TOGETHER with turning sync off: `deleteAllCloudKitData` below can
                // throw, and by then sync-off has persisted — exactly the sync-off-with-cloud-copy
                // state `cloudCopyKept` exists to track. Without this, the catch shows a one-shot
                // error and the stranded copy becomes invisible forever: `hasAnyCloudCopy` reads
                // false, so the delete dialog never claims it and "delete everything" never reaches
                // it. The success path clears the marker below.
                try await StoragePreferenceToggle.apply({ preferences in
                    preferences.iCloudSyncEnabled = false
                    preferences.cloudCopyKept = true
                }, to: storagePreferencesStore, reload: reloadPersistence(with:))
                FernletAuditLog.log("privacy.icloud.syncDisabled")
                // Sync is off in memory now, so every Sealed backup pass fails its gate; wait until
                // none is still uploading, so no set can land after the delete below.
                await store?.stopSealedBackupsBeforeCloudDelete()

                // The service validates the FROZEN English token (a wire/service contract, mirrored
                // by ContentView's programmatic pass) — never the user's localized typed text. The
                // localized gate above is what authorizes handing it over.
                _ = try await cloudDataService.deleteAllCloudKitData(
                    confirmation: DeletionConfirmation(userTypedConfirmation: DeleteConfirmationWord.serviceToken)
                )
                // The cloud copy is now gone, so clear the "kept a copy" marker — leaving it set would make
                // the delete dialog keep promising to remove an iCloud copy that no longer exists.
                storagePreferencesStore.update { $0.cloudCopyKept = false }
                // The cloud records were just deleted, so the previously-detected summary is stale. Clear it
                // so the "Cloud records" card and the always-on multi-device warning banner immediately
                // reflect the now-empty cloud instead of continuing to report data that no longer exists.
                existingDataSummary = nil
                isShowingDisableConfirmation = false
                confirmCloudDataDeleted()
            } catch {
                setOperationError(error.localizedDescription, scope: .iCloud)
                isShowingDisableConfirmation = false
            }
            isUpdatingStorage = false
        }
    }

    /// B10: "Delete iCloud data" finished. The sheet just closes on success, so this says it: the
    /// `done` haptic at once, and — once the sheet has settled, as every sheet-closing confirmation
    /// waits (``TaskConfirmation/sheetSettle``) — a sentence for VoiceOver, which used to hear nothing.
    private func confirmCloudDataDeleted() {
        FernletFeedback.system.play(.done)
        Task { @MainActor in
            do {
                try await Task.sleep(for: TaskConfirmation.sheetSettle)
            } catch {
                return
            }
            FernletAnnouncer.system.announce(.success, resolved: String(
                localized: "privacy.icloud.deleted.spoken", defaultValue: "Your iCloud data was deleted.",
                comment: "Spoken after Delete iCloud data finishes and its sheet closes."))
        }
    }

    /// Runs one iCloud switch through ``StoragePreferenceToggle``: the reload, then only `change`
    /// on the record (state-map risk `storage-preferences-blob#1`).
    private func applyStoragePreferences(_ change: @escaping (inout StoragePreferences) -> Void) {
        isUpdatingStorage = true
        setOperationError(nil, scope: .iCloud)
        Task { @MainActor in
            do {
                try await StoragePreferenceToggle.apply(change, to: storagePreferencesStore, reload: reloadPersistence(with:))
            } catch {
                setOperationError(error.localizedDescription, scope: .iCloud)
            }
            isUpdatingStorage = false
        }
    }

    private func reloadPersistence(with preferences: StoragePreferences) async throws {
        #if DEBUG
        if ProcessInfo.processInfo.environment["FERNLET_UI_TEST_SLOW_RELOAD"] == "1" {
            // Propagates: this function is `async throws` and both callers already surface the error,
            // so a cancelled reload ends the wait instead of vanishing into a `try?`.
            try await Task.sleep(for: .milliseconds(1500))
        }
        #endif
        do {
            try await persistenceController.reload(with: preferences)
        } catch {
            FernletAuditLog.log("persistence.reload.failed", context: [
                "trigger": "privacySettings",
                "errorType": "\(type(of: error))"
            ])
            throw error
        }
    }

    private func loadCloudCountsIfNeeded(force: Bool = false) async {
        guard force || existingDataSummary == nil else { return }
        isDetectingCloudData = true
        defer { isDetectingCloudData = false }
        do {
            existingDataSummary = try await cloudDataService.detectExistingData()
            cloudCountsUnavailable = false
        } catch {
            // "The query failed" is not "the account is empty": conflating them would claim no
            // iCloud records exist and suppress the multi-device warning on a check that never ran.
            existingDataSummary = nil
            cloudCountsUnavailable = true
            FernletAuditLog.log("privacy.icloud.detectFailed", context: [
                "errorType": "\(type(of: error))"
            ])
        }
    }

}

/// Chooses the cloud-data and persistence-reload implementations for this launch.
///
/// ``PrivacyDataSettingsView``'s initializer falls back to it when no service is injected: the
/// `FERNLET_UI_TEST_PRIVACY_SERVICES` launch environment selects the mocks (with env-supplied
/// counts); every normal launch gets `CloudKitDataService` and `PersistenceController.shared`.
@MainActor
private enum PrivacyDataServiceFactory {
    /// - Returns: A `MockPrivacyCloudDataService` under the UI-test environment, else the live service.
    static func makeCloudDataService() -> any PrivacyCloudDataManaging {
        // The `environment` binding lives INSIDE the region with its only reader: left outside it
        // would be unused in Release, and warnings are errors on every target.
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if environment["FERNLET_UI_TEST_PRIVACY_SERVICES"] == "1" {
            return MockPrivacyCloudDataService(summary: ExistingDataSummary(
                mealLogCount: Int(environment["FERNLET_UI_TEST_MEAL_LOGS"] ?? "7") ?? 7,
                journalEntryCount: Int(environment["FERNLET_UI_TEST_JOURNAL_ENTRIES"] ?? "3") ?? 3,
                workoutCount: Int(environment["FERNLET_UI_TEST_WORKOUTS"] ?? "2") ?? 2,
                hygieneLogCount: 1,
                hydrationLogCount: 1,
                sleepRecordCount: 1
            ))
        }
        #endif
        return CloudKitDataService()
    }

    /// - Returns: A `MockPrivacyPersistenceReloader` under the UI-test environment, else the shared controller.
    static func makePersistenceReloader() -> any PrivacyPersistenceReloading {
        #if DEBUG
        if ProcessInfo.processInfo.environment["FERNLET_UI_TEST_PRIVACY_SERVICES"] == "1" {
            return MockPrivacyPersistenceReloader()
        }
        #endif
        return PersistenceController.shared
    }
}

// DEBUG-only: these doubles fabricate privacy answers (a canned `DeletionResult`, a lock state, a
// HealthKit flip). In a shipping binary they must not merely be unreachable — they must be ABSENT,
// so nothing in the app can be talked into them. Their only references are the factories above,
// which are themselves inside `#if DEBUG` regions.
#if DEBUG

/// Test double for ``PrivacyCloudDataManaging`` that returns a canned summary and simulates the
/// type-DELETE-to-confirm contract without touching CloudKit.
///
/// Built by `PrivacyDataServiceFactory` when the UI-test launch environment asks for mock privacy
/// services; the delete still throws unless the confirmation text is exactly "DELETE", so the
/// confirm gate stays exercised in tests.
@MainActor
private struct MockPrivacyCloudDataService: PrivacyCloudDataManaging {
    var summary: ExistingDataSummary

    func detectExistingData() async throws -> ExistingDataSummary? {
        summary
    }

    func deleteAllCloudKitData(confirmation: DeletionConfirmation) async throws -> DeletionResult {
        guard confirmation.userTypedConfirmation == "DELETE" else {
            throw CloudKitDataServiceError.confirmationRequired
        }
        return DeletionResult(deletedRecordCount: 12, mayAffectOtherDevices: true)
    }
}

/// Test double for ``PrivacyPersistenceReloading`` that does nothing (optionally slowly).
///
/// Used under the UI-test privacy-services environment; `FERNLET_UI_TEST_SLOW_RELOAD` adds a delay
/// so tests can assert the "Updating storage settings…" spinner appears.
@MainActor
private struct MockPrivacyPersistenceReloader: PrivacyPersistenceReloading {
    func reload(with preferences: StoragePreferences) async throws {
        if ProcessInfo.processInfo.environment["FERNLET_UI_TEST_SLOW_RELOAD"] == "1" {
            try await Task.sleep(for: .milliseconds(1500))
        }
    }
}

/// Test double for ``PrivacyHealthKitServicing`` that flips the stored preferences without touching
/// HealthKit.
///
/// Used under the UI-test privacy-services environment so the master toggle's on/off flows (and the
/// capability reset on disable) can be exercised on simulators without Health authorization.
/// Internal (not private) because ``HealthAccessSettingsView`` — where the master switch lives
/// since SETT-27 — selects it through the same environment seam.
@MainActor
struct MockPrivacyHealthKitService: PrivacyHealthKitServicing {
    let preferencesStore: StoragePreferencesStore

    func disableIntegration() async throws {
        preferencesStore.update { preferences in
            preferences.healthKitMasterEnabled = false
            preferences.healthKitCapabilityEnabled = StoragePreferences.defaultHealthKitCapabilityEnabled
        }
    }

    func enableIntegration() async throws {
        preferencesStore.update { $0.healthKitMasterEnabled = true }
    }

    func openHealthPrivacySettings() async { }
}

#endif

/// A privacy choice the iPhone's keychain refused to save (state-map risk `storage-preferences-blob#2`;
/// owner's pick 2026-12-01): the switch stays as tapped, because the choice is already in force for
/// this session, and this note says it may switch back the next time Fernlet opens, with Try again.
/// Shown under the switches on Privacy & data and on Health access, the two pages whose switches write
/// `StoragePreferencesStore`; it goes away once a save works.
struct StoragePreferencesUnsavedNote: View {
    @Environment(StoragePreferencesStore.self) private var storagePreferencesStore

    var body: some View {
        if storagePreferencesStore.hasUnsavedChange {
            VStack(alignment: .leading, spacing: 8) {
                Text("Fernlet couldn't save that change on this iPhone, so it may switch back next time Fernlet opens.",
                     comment: "Privacy & Data and Health access: the iPhone refused to save a privacy switch; the switch still shows the new choice, which may revert after Fernlet restarts.")
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.terracotta)
                    .fernletWrappingText()
                Button { retry() } label: {
                    Text("Try again").frame(maxWidth: .infinity)
                }
                .buttonStyle(ActionPillButtonStyle(.secondary))
            }
            .accessibilityIdentifier("privacy.preferences.unsaved")
        }
    }

    /// Saves the shown choice again; the outcome is felt either way, and the note stays while it fails.
    private func retry() {
        FernletFeedback.system.play(storagePreferencesStore.retryPersist() ? .done : .failed)
    }
}

/// A Privacy & data row's pixel icon at the leading edge (game feel, item 3), lined up with the first
/// line of the words beside it, as ``SettingsIconRowLabel`` draws it. Decoration: VoiceOver skips it.
private struct PrivacyRowIcon: View {
    let sprite: WorldSprite

    var body: some View {
        WorldPlaqueIcon(sprite: sprite, scale: 2)
            .frame(minWidth: 22)
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
    }
}

/// A one-line backup switch with its pixel icon before its name (game feel, item 3). The name is the
/// same catalog key the plain `Toggle(_:isOn:)` used, and it stays the switch's VoiceOver label.
private struct PrivacyIconToggle: View {
    let title: LocalizedStringKey
    let sprite: WorldSprite
    @Binding var isOn: Bool

    init(_ title: LocalizedStringKey, sprite: WorldSprite, isOn: Binding<Bool>) {
        self.title = title
        self.sprite = sprite
        _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            SettingsIconRowLabel(sprite: sprite, title: Text(title))
        }
    }
}

#if DEBUG
extension PrivacyDataSettingsView {
    /// The bytes one value of each of the page's outer views takes, read from the types without drawing anything.
    /// `PrivacyDataViewTypeSizeTests` holds them to limits, so the controls put back inline turn a test red before
    /// the page nears the end of a phone's main-thread stack.
    static var viewTypeByteSizes: [String: Int] {
        [
            "body": byteSize { $0.body },
            "screenContent": byteSize { $0.screenContent },
            "content": byteSize { $0.content },
            "privacyControls": byteSize { $0.privacyControls },
            "privacyControlsStack": byteSize { $0.privacyControlsStack },
            "sealedBackupStatusBanner": byteSize { $0.sealedBackupStatusBanner },
            "sealedBackupStatusLines": byteSize { $0.sealedBackupStatusLines },
        ]
    }

    /// The size of the view `make` would build. `make` is never run: only its result type is read.
    private static func byteSize<Content: View>(_ make: (PrivacyDataSettingsView) -> Content) -> Int {
        MemoryLayout<Content>.size
    }
}
#endif
