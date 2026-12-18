// FernletStore+HouseholdCatchUp.swift
// Fernlet
//
// Catching up in person, on the store (household step 3a).
//
// - ON SINCE 2026-12-17 (`HouseholdBuild.catchesUpInPerson`). Set to `false`, no board, desk, radio or identity is made, and
//   the three facts below say what changes nothing. A test turns it on or off through a property that only a Debug build has.
// - ONE A HOUSEHOLD. Made when a household opens here (``openHouseholdCatchUp(for:)``) and let go of when it is no
//   longer open (``closeHouseholdCatchUp(of:)``): gate closed, radio stopped, talks ended, and only then is the store
//   emptied.
// - THE RUN POLICY decides when the radio runs, from three facts read here; the seams start and stop it.
// - DELETE EVERYTHING stops the radio with the others, ends the rest with the household, and wipes the radio's copy of
//   this device's keys with the other radios' (``wipeHouseholdRadioIdentity()``).
// - COOKING keeps the radio up on every tab: each cooking screen that is open holds a claim (``CookingScreenClaim``).

import FernletConnections
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletSocial
import Foundation
import ProximityKit

extension FernletStore {
    // MARK: - Whether this build has it

    /// Whether this build catches up in person: `HouseholdBuild.catchesUpInPerson`. In a Debug build a unit test turns it
    /// on or off, and the `join-close` test scene on two phones turns it on.
    var householdCatchesUpInPerson: Bool {
        #if DEBUG
        if let forced = householdCatchUpForTesting { return forced }
        if HouseholdTestScenes.catchUpIsOn { return true }
        #endif
        return HouseholdBuild.catchesUpInPerson
    }

    /// The radio the app makes: over this device's one identity, built for the household's own row of the namespace. It
    /// reads no key until it is started.
    static func householdCatchUpRadio(seat: HouseholdSeat, desk: HouseholdTodayDesk) -> any HouseholdCatchUpRadioing {
        HouseholdCatchUpRadio(namespace: .fernlet,
                              identity: .fernletApp(namespace: HouseholdCatchUpRadio.radioNamespace(of: .fernlet)),
                              household: seat.household, device: seat.device, desk: desk)
    }

    // MARK: - Opening and closing

    /// Makes what catches up in person for the household open here, once. Nothing in a build without it, in a decoy, or
    /// while the store cannot be read (it is tried again at the next coming to the front).
    func openHouseholdCatchUp(for runtime: HouseholdRuntime) {
        guard householdCatchesUpInPerson, householdCatchUp == nil, let store = runtime.store,
              householdGateInputs.mayRun else { return }
        do {
            let catchUp = try HouseholdCatchUp(session: runtime.session, store: store, seat: runtime.seat, gate: runtime.gate,
                                               isPhone: runtime.deviceKind == .iPhone, blocks: runtime.blocks,
                                               radio: householdCatchUpRadioMaker)
            catchUp.onChanged = { [weak self] in self?.householdCatchUpChanged() }
            catchUp.onRosterLearned = { [weak self] in self?.householdRuntime?.refresher.screenOpened() }
            catchUp.radio.onCaughtUp = { [weak self] person, device in self?.householdCaughtUp(with: person, device: device) }
            catchUp.onBlocksLearned = { [weak self] in self?.reconcileHouseholdBlocksHeldHere() }
            catchUp.onWalksTended = { [weak self] in self?.refreshHouseholdWalks() }
            householdCatchUp = catchUp
            openHouseholdTable(for: runtime, over: catchUp)
        } catch {
            FernletAuditLog.log("household.catchUp.notOpened", context: ["errorType": "\(type(of: error))"])
        }
    }

    /// The household `runtime` is no longer open here: the gate closes first, the radio stops, and every talk and task
    /// ends before this returns, so the store can be emptied behind it. In Delete Everything the stopped radio is kept for
    /// its last step, the keys. Nothing when there is none.
    func closeHouseholdCatchUp(of runtime: HouseholdRuntime) async {
        guard let catchUp = householdCatchUp else { return }
        runtime.closeTable()
        householdTableKeeping.forget()
        runtime.gate.close(because: .wipe)
        executeProximityRunActions([.householdCatchUp(.stop)])
        householdCatchUp = nil
        if deleteAllInProgress { householdRadioToForget = catchUp.radio }
        await catchUp.close()
    }

    /// Delete Everything's last word to the household's radio, beside the other radios': it forgets this device's keys and
    /// is let go of.
    func wipeHouseholdRadioIdentity() throws {
        guard let radio = householdRadioToForget else { return }
        householdRadioToForget = nil
        try radio.wipeIdentityForDeleteAll()
    }

    // MARK: - What moves it

    /// Whom to look for, or the switch, changed: the run policy decides again and the page is drawn again.
    private func householdCatchUpChanged() {
        reapplyProximityRunPolicy()
        refreshHouseholdSnapshot()
    }

    /// The household's gate was set. Open, what catches up is there (it is never made while something stops the household)
    /// and its desk is tended; closed, the radio stops now and not at the next edge.
    func householdCatchUpFollowsGate() {
        if let runtime = householdRuntime { openHouseholdCatchUp(for: runtime) }
        guard let catchUp = householdCatchUp else { return }
        if catchUp.isStopped {
            if catchUp.radio.isListening { reapplyProximityRunPolicy() }
        } else {
            catchUp.tend()
        }
    }

    /// A catch-up with a device of `person` was finished: they were met in person now. Never for one's own device.
    private func householdCaughtUp(with person: HouseholdMemberID, device: Data) {
        guard let catchUp = householdCatchUp, !catchUp.isStopped, person != catchUp.seat.person else { return }
        noteHouseholdMeeting(fingerprint: IdentityService.fingerprint(of: device))
        householdTableKeeping.hasMet(person, device: device)
        refreshHouseholdTableBoard()
    }

    /// "Catch up in person" on the household page, for this device only. Whether it is written down.
    func setHouseholdCatchUp(isOn: Bool) async -> Bool {
        guard let catchUp = householdCatchUp, householdGateInputs.mayRun else { return false }
        let isKept = await catchUp.setOn(isOn)
        if !isKept { FernletAuditLog.log("household.catchUp.switchNotKept") }
        refreshHouseholdSnapshot()
        return isKept
    }

    // MARK: - Cooking

    /// A cooking screen came up under `claim`. The first one is an edge of the run policy, where there is a radio it could
    /// change.
    func cookingScreenAppeared(_ claim: UUID) {
        let wasUp = !cookingScreens.isEmpty
        cookingScreens.insert(claim)
        guard !wasUp, householdCatchUp != nil else { return }
        reapplyProximityRunPolicy()
        refreshHouseholdTableBoard()
    }

    /// The cooking screen with `claim` is gone. With another still open nothing changes.
    func cookingScreenDisappeared(_ claim: UUID) {
        guard cookingScreens.remove(claim) != nil, cookingScreens.isEmpty, householdCatchUp != nil else { return }
        reapplyProximityRunPolicy()
        refreshHouseholdTableBoard()
        raiseHouseholdNotNowStrip()
    }
}

/// One cooking screen's claim that cooking is going on, for the run policy: taken when the screen appears, given back when
/// it disappears. Taking it twice is taking it once, and a screen torn down without a word gives it back with its state.
@MainActor
final class CookingScreenClaim {
    private let id = UUID()
    private weak var store: FernletStore?

    isolated deinit {
        giveBack()
    }

    /// The screen is up.
    func take(in store: FernletStore) {
        self.store = store
        store.cookingScreenAppeared(id)
    }

    /// The screen is gone.
    func giveBack() {
        store?.cookingScreenDisappeared(id)
        store = nil
    }
}
