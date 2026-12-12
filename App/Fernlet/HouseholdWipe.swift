// HouseholdWipe.swift
// Fernlet
//
// Delete Everything's household leg (household plan, sections 5, 11 and 18). Two halves: what this phone
// holds, and what the iCloud account holds. The account's half is written down before anything is tried,
// outlives the wipe, and is tried again at every opening until it is done, inside a decoy session too: a
// silent wipe runs there, and nothing else of the household does.
//
// Until households are switched on (`HouseholdBuild`, step 2e) there is no household to delete from any
// account, so the account's half asks iCloud nothing. The phone's half runs regardless and finds nothing.

import CloudKitSync
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import Foundation

/// Delete Everything's household leg.
enum HouseholdWipe {
    /// Deletes the household from this phone and writes down what the iCloud account still owes, which is
    /// then carried out by itself: Delete Everything does not wait for the network here.
    ///
    /// - Parameter silently: Whether this is a silent wipe. One on a phone with no household looks for
    ///   none in the account: nothing there would be this phone's to know of.
    /// - Returns: Whether everything on this phone is gone, and what the account owes is written down.
    static func run(silently: Bool) async -> Bool {
        let keeper = HouseholdBuild.isSwitchedOn ? HouseholdCloud.accountKeeper : nil
        let knownAccount = HouseholdCloud.knownAccount
        let tapped = Date()
        // Written down at once where whose account it is can be told without asking: nothing waits on the
        // network before this phone's own part goes.
        let wantsNote = keeper != nil && (knownAccount != nil || !silently)
        let isNoted = wantsNote ? keeper?.noteWipeAtOnce(now: tapped, knownAccount: knownAccount) ?? false : false
        let filesGone = HouseholdCloud.wipeFiles()
        let storeGone = HouseholdLocalStore.wipeOrdinaryPlaces()
        // The copies' tags name people and the household, and outlive it on purpose: not Delete Everything.
        let groupsGone = HouseholdCopyGroups.standard?.remove() ?? true
        if let keeper {
            Task {
                // Asked of iCloud only where it could not be told here (no tag, no carrier). With no account
                // at all there is nothing in iCloud to delete.
                if wantsNote, !isNoted { _ = await keeper.noteWipe(now: tapped, knownAccount: nil) }
                _ = await keeper.runWipe(now: Date())
            }
        }
        FernletAuditLog.log("household.wipe.noted", context: ["atOnce": isNoted ? "true" : "false"])
        return filesGone && storeGone && groupsGone
    }

    /// Tries again what an earlier Delete Everything still owes the account. Asks iCloud nothing when
    /// nothing is owed.
    static func retryIfPending() {
        guard HouseholdBuild.isSwitchedOn, let keeper = HouseholdCloud.accountKeeper, keeper.wipeIsPending else { return }
        Task { _ = await keeper.runWipe(now: Date()) }
    }
}
