// FernletStore+HouseholdLooks.swift
// Fernlet
//
// Everyone's own companion in the household (owner, 2026-12-17, "share looks with the household"): each person's look goes to the
// household as a row of its own (`member-look`), so the house, the household page, the table and walks together draw the companion
// they chose and not a plain one, and a change shows on the others' devices with the household's next refresh.
//
// - WHAT: the look as friends see it (``CompanionAppearance/forFriends``), never the companion's feeling, state or background.
//   One's own is still drawn on this device as on the map, with the day's colour (``HouseholdCompanionSprite``): drawn, never sent.
// - WHEN: none is there yet (an existing household, after the update), or this device's look is not the one it last wrote. A look
//   another device of the same person wrote is left alone until it is changed here, so two devices that don't sync never take turns.
// - OLDER BUILDS keep the row, pass it on and show nothing. Until somebody's row arrives, their friend's card here is drawn.
// - Never in a decoy, while the household's gate is shut, or while everything is deleted.

import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletSocial
import Foundation
import ProximityKit

extension FernletStore {
    /// The looks this device has from people's friend cards, by person; a look they shared with the household goes before it.
    var householdFriendLooks: [HouseholdMemberID: CompanionAppearance] {
        var looks: [HouseholdMemberID: CompanionAppearance] = [:]
        // R2: bounded by the devices the roster ever held.
        for (key, member) in household.deviceOwners where looks[member] == nil {
            looks[member] = cachedFriendState(fingerprint: IdentityService.fingerprint(of: key))?.appearance
        }
        return looks
    }

    /// The person changed their companion on this device: it is drawn and shared at once.
    func householdLookChanged() {
        guard householdRuntime != nil, !duressSessionActive else { return }
        shareHouseholdLook(changedHere: true)
        refreshHouseholdSnapshot()
    }

    /// Writes this person's look for the household where it is owed (see the file's header). One writing at a time.
    func shareHouseholdLook(changedHere: Bool = false) {
        guard let runtime = householdRuntime, householdGateInputs.mayRun, !duressSessionActive, !deleteAllInProgress,
              !household.isStaged else { return }
        if changedHere { household.lookChangedHere = true }
        guard household.lookSharing == nil else { return }
        household.lookSharing = Task { @MainActor [weak self] in
            let wrote = await self?.writeHouseholdLook(on: runtime) ?? false
            self?.household.lookSharing = nil
            if wrote { self?.householdDidEdit() }
        }
    }

    /// Writes the look as it is now unless the household has it, or another device's is to be left alone. Whether it was written.
    private func writeHouseholdLook(on runtime: HouseholdRuntime) async -> Bool {
        let replica = await runtime.session.replica
        guard replica.status.isIn, householdRuntime === runtime, !duressSessionActive, !deleteAllInProgress,
              let body = HouseholdRowReading.body(look: settings.companionAppearance),
              let mine = HouseholdRowReading.look(from: body) else { return false }
        let changedHere = household.lookChangedHere
        if let shared = HouseholdRowReading.memberLooks(in: replica)[replica.me] {
            guard shared.look != mine else {
                household.lookChangedHere = false
                return false
            }
            guard changedHere || shared.device == replica.device.signing else { return false }
        }
        do {
            try await runtime.session.put(.memberLook, item: HouseholdRowReading.memberItem(replica.me), body: body, now: Date())
            household.lookChangedHere = false
            return true
        } catch {
            FernletAuditLog.log("household.look.failed", context: ["errorType": "\(type(of: error))"])
            return false
        }
    }
}
