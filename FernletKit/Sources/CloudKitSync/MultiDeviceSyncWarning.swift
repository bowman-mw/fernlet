// MultiDeviceSyncWarning.swift
// CloudKitSync
//
// Pure classifier for the "your devices will diverge without iCloud" warning (Phase 1 of the
// multi-device-without-iCloud roadmap). With sync off there is no merge path between a user's own
// devices, so the day history (and per-row stores) drift apart silently. This type turns three already-
// available signals into a single warning state the UI renders; keeping it free of FileManager / view
// state makes the three-way decision trivially unit-testable.

import Foundation

/// Pure classifier for the "your devices will diverge without iCloud" warning.
///
/// With sync off there is no merge path between a user's own devices, so day history and the
/// per-row stores drift apart silently. `classify` turns four already-available signals —
/// account presence, the sync preference, ``CloudKitDataService``'s existing-data detection and
/// the mirror's standing refusals (``MirrorSyncHealth``, by the activity refused) — into one of seven warning cases, or `nil`
/// when sync is on with an account signed in, iCloud is taking the changes, and no warning is warranted. Deliberately free of FileManager and view state so the three-way decision is
/// trivially unit-testable; the settings banner and disable-sync sheet render `message` as-is.
public nonisolated enum MultiDeviceSyncWarning: Equatable, Sendable {
    /// An iCloud account is present and another device signed into it already wrote Fernlet data, but
    /// sync is off — the strongest, most specific warning (changes here won't merge with that device).
    case anotherDeviceHasData
    /// An iCloud account is present but sync is off and no other-device data was detected — changes here
    /// won't propagate to (or later merge with) the user's other devices.
    case syncOffWithAccount
    /// No iCloud account on this device — local-only by necessity; nothing can sync or merge.
    case noICloudAccount
    /// Sync is chosen but no iCloud account is signed in: the switch reads "on" while the store loads
    /// without CloudKit (`Persistence` attaches it only with an account), so nothing syncs until the
    /// user signs in. Without this case the page showed no warning at all — "selected" passed for
    /// "working" (simulator log review 2026-10-29).
    case syncOnWithoutAccount
    /// Sync is on and an account is signed in, but iCloud refused this device's changes and will
    /// refuse them again (``MirrorSyncHealth/lastingIssue``): a schema that lacks a field, a full
    /// account. Before this case the page said nothing, so "on" passed for "reaching iCloud" (release
    /// review 2026-11-18, finding F2).
    case iCloudRefusedChanges
    /// Sync is on and an account is signed in, but iCloud refused to SET UP the mirror (its zone or
    /// subscriptions) and will refuse again, so nothing syncs in either direction. Its own wording
    /// since state-map note `mirror-sync-health#1` (2026-11-30): it used to borrow the upload line.
    case iCloudSyncCouldNotStart
    /// Sync is on and an account is signed in, but iCloud refused to send other devices' changes
    /// DOWN and will refuse again, while this iPhone's own changes may still be going up.
    case iCloudNotSendingChanges

    /// Classify the multi-device state. Returns `nil` when no warning is warranted (sync is on and an
    /// account is signed in, so the devices stay merged through CloudKit).
    ///
    /// - Parameters:
    ///   - iCloudAccountPresent: an iCloud account is signed in on this device
    ///     (`FileManager.default.ubiquityIdentityToken != nil`).
    ///   - syncEnabled: `StoragePreferences.iCloudSyncEnabled`.
    ///   - otherDeviceHasData: another device already wrote data
    ///     (`ExistingDataSummary.hasData` from `detectExistingData()`).
    ///   - iCloudRefusedChanges: the mirror has a standing lasting failure
    ///     (`PersistenceController.mirrorSyncHealth.lastingIssue != nil`). Only matters while sync is
    ///     on with an account; a transient failure never sets it.
    ///   - refusedActivity: which activity that standing failure belongs to
    ///     (``MirrorSyncIssue/activity``), so a refused setup or download is not worded as a refused
    ///     upload. Nil keeps the upload wording whenever `iCloudRefusedChanges` is set.
    public static func classify(
        iCloudAccountPresent: Bool,
        syncEnabled: Bool,
        otherDeviceHasData: Bool,
        iCloudRefusedChanges: Bool = false,
        refusedActivity: MirrorSyncActivity? = nil
    ) -> MultiDeviceSyncWarning? {
        guard iCloudAccountPresent else { return syncEnabled ? .syncOnWithoutAccount : .noICloudAccount }
        guard !syncEnabled else { return refusal(refused: iCloudRefusedChanges, activity: refusedActivity) }
        return otherDeviceHasData ? .anotherDeviceHasData : .syncOffWithAccount
    }

    /// The warning for a standing mirror refusal while sync is on, by the activity refused.
    private static func refusal(refused: Bool, activity: MirrorSyncActivity?) -> MultiDeviceSyncWarning? {
        switch activity {
        case .setup?: return .iCloudSyncCouldNotStart
        case .importing?: return .iCloudNotSendingChanges
        case .exporting?: return .iCloudRefusedChanges
        case nil: return refused ? .iCloudRefusedChanges : nil
        }
    }

    /// User-facing copy for the settings banner / disable-sync sheet. Onboarding card copy is composed at
    /// the call site because its framing differs (a forward-looking choice, not a current-state warning).
    public var message: String {
        switch self {
        case .anotherDeviceHasData:
            // Phrased "this iCloud account" rather than "another device": the detected data may be this
            // device's own earlier upload (e.g. after "stop syncing, keep iCloud data"), and we don't track
            // a writer identity to tell them apart.
            return "This iCloud account already has Fernlet data. With sync off, changes here won't merge "
                + "with it, so this device and any others will drift apart."
        case .syncOffWithAccount:
            return "With iCloud sync off, changes on this device won't sync to your other Fernlet "
                + "devices, and they won't merge later."
        case .noICloudAccount:
            return "Without iCloud, this device's logs stay here only — they won't sync to or merge "
                + "with another device."
        case .syncOnWithoutAccount:
            // Package source: `bundle: .module`, or the lookup goes to `Bundle.main` and renders English forever.
            return String(localized: "multiDevice.syncOnWithoutAccount",
                          defaultValue: "iCloud sync is on, but this iPhone isn't signed in to iCloud, so nothing is syncing yet. Your logs are safe on this iPhone and start syncing once you sign in to iCloud in the Settings app.",
                          bundle: .module,
                          comment: "Privacy & Data, multiple-devices note: the user chose iCloud sync but no iCloud account is signed in on this device.")
        case .iCloudRefusedChanges:
            return String(localized: "multiDevice.iCloudRefusedChanges",
                          defaultValue: "iCloud did not accept the latest changes from this iPhone, so for now they are only on this iPhone. Nothing is lost here, and Fernlet keeps trying.",
                          bundle: .module,
                          comment: "Privacy & Data, multiple-devices note: iCloud sync is on and signed in, but iCloud refused to save this device's recent changes and will keep refusing until something changes on Apple's side or in the account.")
        case .iCloudSyncCouldNotStart:
            return String(localized: "multiDevice.iCloudSyncCouldNotStart",
                          defaultValue: "iCloud sync couldn't start on this iPhone, so nothing is syncing right now. Your logs are safe on this iPhone, and Fernlet keeps trying.",
                          bundle: .module,
                          comment: "Privacy & Data, multiple-devices note: iCloud sync is on and signed in, but iCloud refused to set sync up on this device and will keep refusing until something changes on Apple's side or in the account.")
        case .iCloudNotSendingChanges:
            return String(localized: "multiDevice.iCloudNotSendingChanges",
                          defaultValue: "iCloud isn't sending changes from your other devices to this iPhone right now. Everything on this iPhone is safe, and Fernlet keeps trying.",
                          bundle: .module,
                          comment: "Privacy & Data, multiple-devices note: iCloud sync is on and signed in, but iCloud refused to send other devices' changes down to this device and will keep refusing until something changes.")
        }
    }
}
