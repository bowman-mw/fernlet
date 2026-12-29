import CloudKitSync
import FernletFoundation
import FernletUI
import SwiftUI

/// Privacy & Data's note while iCloud sync is paused because this iPhone is now signed in to a
/// different iCloud account (state-map risk `persistence-icloud-reload#2`, owner picks 2026-12-01).
///
/// Shown under the "Sync to iCloud" switch while `PersistenceController/accountSwitchPaused` holds and
/// sync is still chosen. Two answers:
/// - **Sync to this account** records the account signed in now and reloads, so the store attaches
///   CloudKit (`PersistenceController/syncToCurrentAccount(preferences:)`).
/// - **Keep on this iPhone only** records the account and turns sync off. Nothing in either iCloud
///   account is deleted, and no "kept copy" is recorded: the copy in the earlier account is out of this
///   iPhone's reach, and Delete everything must never aim at the account signed in now for it.
struct ICloudAccountSwitchSyncNote: View {
    @Environment(StoragePreferencesStore.self) private var storagePreferencesStore
    /// True while one of the two answers is being applied (both buttons disable).
    @State private var isApplying = false

    var body: some View {
        if PersistenceController.shared.accountSwitchPaused, storagePreferencesStore.preferences.iCloudSyncEnabled {
            VStack(alignment: .leading, spacing: 8) {
                Text("This iPhone is now signed in to a different iCloud account. Fernlet has paused syncing so your data doesn't move between accounts.",
                     comment: "Privacy & Data: iCloud sync is on, but the iPhone is now signed in to a different Apple Account than the one Fernlet synced with, so syncing is paused until the person chooses.")
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.terracotta)
                    .fernletWrappingText()
                Button { syncToThisAccount() } label: {
                    Text("Sync to this account",
                         comment: "Privacy & Data, paused iCloud sync note: button that starts syncing this iPhone's Fernlet data with the iCloud account it is signed in to now.")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ActionPillButtonStyle(.primary))
                .accessibilityIdentifier("privacy.icloud.accountSwitch.sync")
                Button { keepOnThisIPhone() } label: {
                    Text("Keep on this iPhone only",
                         comment: "Privacy & Data, paused iCloud sync note: button that turns iCloud sync off and keeps this iPhone's Fernlet data only on this iPhone.")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ActionPillButtonStyle(.secondary))
                .accessibilityIdentifier("privacy.icloud.accountSwitch.keepLocal")
            }
            .disabled(isApplying)
            .accessibilityIdentifier("privacy.icloud.accountSwitchPaused")
        }
    }

    /// "Sync to this account": the store attaches CloudKit under the account signed in now.
    private func syncToThisAccount() {
        FernletAuditLog.log("privacy.icloud.accountSwitch.sync")
        isApplying = true
        Task { @MainActor in
            do {
                try await PersistenceController.shared.syncToCurrentAccount()
                FernletFeedback.system.play(.done)
            } catch {
                // The tag is recorded, so the app's next reload attaches; the tap is felt, never silent.
                FernletAuditLog.log("persistence.reload.failed", context: [
                    "trigger": "accountSwitchSync", "errorType": "\(type(of: error))"
                ])
                FernletFeedback.system.play(.failed)
            }
            isApplying = false
        }
    }

    /// "Keep on this iPhone only": records the account, then turns sync off — the app's preference
    /// watcher reloads the store local-only, which clears the pause.
    private func keepOnThisIPhone() {
        FernletAuditLog.log("privacy.icloud.accountSwitch.keepLocal")
        PersistenceController.shared.recordCurrentAccountTag()
        storagePreferencesStore.update { $0.iCloudSyncEnabled = false }
        FernletFeedback.system.play(.done)
    }
}

/// The photo backup's question after this iPhone signs in to a different iCloud account (state-map risk
/// `own-photo-backup#2`, owner pick 2026-12-01: hold and ask).
///
/// Shown under the photo backup's switch while ``FernletStore/ownPhotoBackupHeldForAccount`` holds — with
/// the switch on, or off after a Retry of an unfinished enable met the new account. The bookkeeping was already reset (nothing deleted in either account) and uploads are
/// held; a restore of the new account's photos may already have run.
/// - **Back up** lifts the hold and runs a full pass (``FernletStore/backUpOwnPhotosToCurrentAccount()``).
/// - **Turn off** turns the photo backup off WITHOUT the usual delete: the earlier account's backup is
///   out of reach, and the account signed in now may hold someone else's
///   (``FernletStore/turnOffOwnPhotoBackupAfterAccountSwitch()``).
struct OwnPhotoAccountSwitchPrompt: View {
    /// The store whose photo backup is held.
    let store: FernletStore
    @Environment(StoragePreferencesStore.self) private var storagePreferencesStore
    /// True while one of the two answers is being applied (both buttons disable).
    @State private var isApplying = false

    var body: some View {
        if store.ownPhotoBackupHeldForAccount {
            VStack(alignment: .leading, spacing: 8) {
                question(Self.wording(switchOn: storagePreferencesStore.preferences.sealedBackupOwnPhotosEnabled))
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.terracotta)
                    .fernletWrappingText()
                Button { backUp() } label: {
                    Text("Back up",
                         comment: "Privacy & Data, photo backup account question: button that backs up this iPhone's photos to the iCloud account it is signed in to now.")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ActionPillButtonStyle(.primary))
                .accessibilityIdentifier("privacy.sealedBackup.ownPhotosAccount.backUp")
                Button { turnOff() } label: {
                    Text("Turn off",
                         comment: "Privacy & Data, photo backup account question: button that turns the encrypted photo backup off without deleting any backup in iCloud.")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ActionPillButtonStyle(.secondary))
                .accessibilityIdentifier("privacy.sealedBackup.ownPhotosAccount.turnOff")
            }
            .padding(.vertical, 8)
            .disabled(isApplying)
            .accessibilityIdentifier("privacy.sealedBackup.ownPhotosAccountHeld")
        }
    }

    /// Which question the prompt asks: the switch is on (uploads held), or off (a Retry of an unfinished
    /// enable met the new account — "Your photo backup is on" would be untrue there; owner pick 2026-12-01).
    enum Wording: Equatable {
        /// The photo backup switch is on.
        case switchOn
        /// The photo backup switch is off.
        case switchOff
    }

    /// The wording for the switch as saved.
    static func wording(switchOn: Bool) -> Wording {
        switchOn ? .switchOn : .switchOff
    }

    /// The question for `wording`, each a whole-sentence literal so the catalog keeps its comment.
    @ViewBuilder
    private func question(_ wording: Wording) -> some View {
        switch wording {
        case .switchOn:
            Text("Your photo backup is on, but this iPhone is now signed in to a different iCloud account. Back up your photos to this account?",
                 comment: "Privacy & Data, under the encrypted photo backup switch: the iPhone is now signed in to a different Apple Account, so photo uploads are held until the person chooses Back up or Turn off.")
        case .switchOff:
            Text("This iPhone is now signed in to a different iCloud account. Back up your photos to this account?",
                 comment: "Privacy & Data, under the encrypted photo backup switch while it is OFF: turning the photo backup on did not finish under the earlier Apple Account, and this iPhone is now signed in to a different one. Back up turns the photo backup on for this account; Turn off leaves it off.")
        }
    }

    /// "Back up": the photos go to the account signed in now. With the switch off (a Retry of an
    /// unfinished enable met the new account) "Back up" is that enable, and saves the switch on.
    private func backUp() {
        isApplying = true
        Task { @MainActor in
            if storagePreferencesStore.preferences.sealedBackupOwnPhotosEnabled {
                await store.backUpOwnPhotosToCurrentAccount()
                FernletFeedback.system.play(store.ownPhotoBackupUploadFailed ? .failed : .done)
            } else {
                let enabled = await store.setOwnPhotoBackupEnabled(true)
                if enabled { storagePreferencesStore.update { $0.sealedBackupOwnPhotosEnabled = true } }
                FernletFeedback.system.play(enabled ? .done : .failed)
            }
            isApplying = false
        }
    }

    /// "Turn off": the switch goes off; nothing is deleted in iCloud.
    private func turnOff() {
        isApplying = true
        Task { @MainActor in
            await store.turnOffOwnPhotoBackupAfterAccountSwitch()
            storagePreferencesStore.update { $0.sealedBackupOwnPhotosEnabled = false }
            FernletFeedback.system.play(.done)
            isApplying = false
        }
    }
}
