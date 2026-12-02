// ICloudAccountSwitch.swift
// CloudKitSync
//
// The iCloud account tag and the pure account-switch gate (state-map risks
// `persistence-icloud-reload#2` and `own-photo-backup#2`, plan Docs/iCloud-Account-Switch-Plan-2026-11-30.md,
// owner picks 2026-12-01). A phone that signs out of one Apple ID and into another while Fernlet uses
// iCloud would otherwise attach the same local store, and the same photo-backup bookkeeping, to the
// new account. The tag tells the accounts apart without a network call or a CloudKit request.

import CryptoKit
import Foundation
import FernletFoundation

/// A short, one-way tag for the iCloud account this iPhone is signed in to.
///
/// `FileManager.default.ubiquityIdentityToken` is an opaque value that changes when the signed-in
/// account changes and is nil when nobody is signed in; Apple's guidance is to archive it and compare
/// the archives. The tag is SHA-256 of that archive, first 16 bytes, lowercase hex: device-local, never
/// synced, and not a secret — it cannot be turned back into an Apple ID. Each place that keeps
/// bookkeeping per account stores the tag it last worked under (``PersistenceController`` in
/// `fernlet.iCloud.accountTag`; the photo backup and the Sealed backup v2 bookkeeping in their own
/// keys) and compares it with ``current()`` (``compare(stored:current:)``).
public nonisolated enum ICloudAccountTag {
    /// How many bytes of the digest the tag keeps (R2: a named bound).
    public static let tagByteCount = 16

    /// The tag for an archived identity token: SHA-256 of `archive`, first ``tagByteCount`` bytes, hex.
    ///
    /// - Parameter archive: The `NSKeyedArchiver` data of a `ubiquityIdentityToken`.
    /// - Returns: A 32-character lowercase hex string.
    public static func tag(forArchivedToken archive: Data) -> String {
        SHA256.hash(data: archive).prefix(tagByteCount).map { String(format: "%02x", $0) }.joined()
    }

    /// The tag of the iCloud account signed in now, or nil when nobody is signed in (or the token could
    /// not be archived, which is logged and read as signed out — the cautious "behave as today" answer).
    public static func current() -> String? {
        guard let token = FileManager.default.ubiquityIdentityToken else { return nil }
        do {
            let archive = try NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: false)
            return tag(forArchivedToken: archive)
        } catch {
            FernletAuditLog.log("cloudkit.account.tagUnavailable", context: ["errorType": "\(type(of: error))"])
            return nil
        }
    }

    /// How a stored tag compares with the current one.
    ///
    /// - Parameters:
    ///   - stored: The tag the bookkeeping last worked under, or nil for none recorded.
    ///   - current: The tag signed in now, or nil when signed out.
    public static func compare(stored: String?, current: String?) -> ICloudAccountComparison {
        guard let current else { return .signedOut }
        guard let stored else { return .firstSeen }
        return stored == current ? .same : .different
    }
}

/// What ``ICloudAccountTag/compare(stored:current:)`` found.
public nonisolated enum ICloudAccountComparison: Equatable, Sendable {
    /// Nobody is signed in to iCloud now. Nothing changes: a pass's CloudKit calls fail on their own.
    case signedOut
    /// Signed in, and no tag was recorded before (a first launch, or bookkeeping just wiped): record it.
    case firstSeen
    /// Signed in to the account the bookkeeping was kept under.
    case same
    /// Signed in to a different account from the one the bookkeeping was kept under.
    case different
}

/// What a store reload does with CloudKit, given the account it last synced under.
public nonisolated enum AccountSwitchDecision: Equatable, Sendable {
    /// Attach CloudKit as today (when an account is signed in; a signed-out phone loads local-only on
    /// its own, as it always has).
    case attach
    /// Sync is chosen, but this iPhone is now signed in to a DIFFERENT iCloud account: load local-only
    /// and keep sync chosen until the person picks "Sync to this account" or "Keep on this iPhone only".
    case pauseForChoice
    /// Sync is not chosen: load local-only.
    case localOnly
}

/// The pure gate in front of every Core Data reload (owner pick 2026-12-01: pause now, before the
/// two-Apple-ID phone test).
///
/// What `NSPersistentCloudKitContainer` does with the rows the old account mirrored when the same store
/// is attached under a new account is not something Fernlet's code decides — it may export them into the
/// new account, which would put one person's health log in another person's iCloud. So under a
/// different account the store is not attached until the person chooses. The same account and a
/// signed-out phone behave exactly as before, and a first launch with no stored tag only records it.
public nonisolated enum AccountSwitchGate {
    /// The decision for one reload.
    ///
    /// - Parameters:
    ///   - storedTag: The tag the synced store last attached CloudKit under, or nil for none recorded.
    ///   - currentTag: The tag signed in now, or nil when signed out.
    ///   - syncChosen: `StoragePreferences.iCloudSyncEnabled`.
    public static func decide(storedTag: String?, currentTag: String?, syncChosen: Bool) -> AccountSwitchDecision {
        guard syncChosen else { return .localOnly }
        switch ICloudAccountTag.compare(stored: storedTag, current: currentTag) {
        case .different: return .pauseForChoice
        case .signedOut, .firstSeen, .same: return .attach
        }
    }
}
