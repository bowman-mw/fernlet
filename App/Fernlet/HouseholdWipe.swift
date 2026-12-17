// HouseholdWipe.swift
// Fernlet
//
// Delete Everything's household leg (household plan, sections 5, 11 and 18). Two halves: what this phone
// holds, and what the iCloud account holds. The account's half is written down before anything is tried,
// outlives the wipe, and is tried again at every opening until it is done, inside a decoy session too: a
// silent wipe runs there, and nothing else of the household does.
//
// TWO STEPS, IN THIS ORDER. `begin(silently:)` runs while the household is still open: it reads whose account the
// carrier worked under and writes down what is owed. Closing the household deletes the file that says so, and a silent
// wipe, which asks iCloud nothing where it knows of no household, would then owe nothing (switch-on review 2026-12-16).
// `run(_:)` comes after the closing.
//
// Where households are switched off and none was ever here (`HouseholdCloud.isNeededHere`), the account's half asks
// iCloud nothing. The phone's half runs regardless and finds nothing.

import CloudKitSync
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import Foundation

/// What Delete Everything found about the household's account before the household was closed.
nonisolated struct HouseholdWipeNote: Equatable, Sendable {
    /// When everything was deleted: only what is older goes from iCloud.
    let tapped: Date
    /// The record id the carrier last worked under here, if it ever did.
    let knownAccount: String?
    /// Whether the account has a household to be emptied, or may have one.
    let isOwed: Bool
    /// Whether what is owed is written down already.
    let isWritten: Bool
}

/// Delete Everything's household leg.
enum HouseholdWipe {
    /// The first step, while the household is still open: writes down what the iCloud account owes, at once where whose
    /// account it is can be told without asking. Nothing waits on the network before this phone's own part goes.
    ///
    /// - Parameter silently: Whether this is a silent wipe. One on a phone with no household looks for
    ///   none in the account: nothing there would be this phone's to know of.
    static func begin(silently: Bool) -> HouseholdWipeNote {
        let tapped = Date(), knownAccount = HouseholdCloud.knownAccount
        let wasHere = knownAccount != nil || HouseholdPlace.standard?.storeExists == true
        let isOwed = wasHere || (!silently && HouseholdBuild.isSwitchedOn)
        let isWritten = isOwed && HouseholdCloud.accountKeeper?.noteWipeAtOnce(now: tapped, knownAccount: knownAccount) == true
        return HouseholdWipeNote(tapped: tapped, knownAccount: knownAccount, isOwed: isOwed, isWritten: isWritten)
    }

    /// The second step, once no household is open: deletes it from this phone. What the account owes is then carried out
    /// by itself: Delete Everything does not wait for the network here.
    ///
    /// - Parameter note: What ``begin(silently:)`` found.
    /// - Returns: Whether everything on this phone is gone.
    static func run(_ note: HouseholdWipeNote) async -> Bool {
        let filesGone = HouseholdCloud.wipeFiles()
        let storeGone = HouseholdLocalStore.wipeOrdinaryPlaces()
        // The copies' tags name people and the household, and outlive it on purpose: not Delete Everything.
        let groupsGone = HouseholdCopyGroups.standard?.remove() ?? true
        if note.isOwed || HouseholdCloud.wipeIsPending, let keeper = HouseholdCloud.accountKeeper {
            Task {
                // Asked of iCloud only where it could not be told here (no tag, no carrier). With no account
                // at all there is nothing in iCloud to delete.
                if note.isOwed, !note.isWritten { _ = await keeper.noteWipe(now: note.tapped, knownAccount: note.knownAccount) }
                _ = await keeper.runWipe(now: Date())
            }
        }
        FernletAuditLog.log("household.wipe.noted", context: ["atOnce": note.isWritten ? "true" : "false"])
        return filesGone && storeGone && groupsGone
    }

    /// Tries again what an earlier Delete Everything still owes the account, whether or not households are switched on
    /// now. Asks iCloud nothing, and makes nothing to ask it with, when nothing is owed.
    static func retryIfPending() {
        guard HouseholdCloud.wipeIsPending, let keeper = HouseholdCloud.accountKeeper else { return }
        Task { _ = await keeper.runWipe(now: Date()) }
    }
}
