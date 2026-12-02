import CloudKitSync
import FernletFoundation
import Foundation

/// The Sealed backup v2 half of the iCloud account switch (state-map risk `own-photo-backup#2`, plan
/// Docs/iCloud-Account-Switch-Plan-2026-11-30.md): the bookkeeping is kept per phone, so after a switch
/// to another Apple ID the restore markers, accepted heads and rollback floors would still speak for the
/// old account — the new account's set would never be pulled, and could read as a rollback.
extension SealedBackupV2Engine {
    /// The start of every pass, after G and before any CloudKit call: compares the account the
    /// bookkeeping belongs to with the one signed in now, and returns the current tag for the head
    /// commit to record.
    ///
    /// - **Same:** carry on. **Signed out:** nothing changes. **First seen:** record it.
    /// - **Different:** G has already passed, so the person chose "Sync to this account" (the account
    ///   gate pauses every pass until then). Clear what the "can't open" check clears — every v2
    ///   payload's restore reopens and its accepted and observed heads go — plus the v2 rollback floors,
    ///   the choices pending over them and this session's spacing; delete NOTHING in either account;
    ///   record the new account. The pass then restores the new account's set (if any) before it
    ///   exports, exactly as on a new iPhone.
    func reconcileAccount() -> String? {
        let current = accountTag()
        let bookkeeping = host.sealedBackupBookkeeping
        switch ICloudAccountTag.compare(stored: bookkeeping.accountTag, current: current) {
        case .signedOut, .same:
            return current
        case .firstSeen:
            if let current { bookkeeping.recordAccountTag(current) }
            return current
        case .different:
            bookkeeping.clearForKeyLoss()
            // Through the service, so the floors cleared are the ones its restores check.
            serviceFactory(identityFactory()).resetRollbackFloorsForAccountSwitch(SealedBackupBookkeeping.v2Payloads)
            dropPendingChoices()
            lastRestoreOutcome.removeAll()
            hubSessionEnded()
            if let current { bookkeeping.recordAccountTag(current) }
            FernletAuditLog.log("sealedBackup.v2.accountSwitched.reset")
            return current
        }
    }
}
