// FernletStore+HouseholdWalks.swift
// Fernlet
//
// Walks together (household step 4c), on the store: whether it runs here, the switch "Let people join" and its file, and this phone's
// own walk as others close by are offered it. What is offered to this phone, joining, and who came too are in
// `FernletStore+HouseholdWalkOffers.swift`.
//
// - SWITCHED OFF in this build (`HouseholdBuild.isSwitchedOn`); the household's radio leg also needs `catchesUpInPerson`. A Debug
//   test or scene turns it on (`HouseholdState.walksForTesting`, `HouseholdWalksTestScenes`).
// - WHERE: only with a household open and this device in it, the household's gate open (no decoy, no age pause, no wipe). The
//   switch shows when somebody else lives there or a hangout is going; living alone with no hangout the card is today's (m1).
// - TWO WAYS, CLOSE BY ONLY: the household's catch-up radio (a `walk` row, to housemates whose iPhone finished a swap here), and the
//   hangout's direct links (a sealed offer, never passed on). Nothing about where anyone is goes anywhere: only that a person is
//   walking, for 15 minutes from the start at most.
// - THIS DEVICE ONLY: the switch, in `HouseholdWalks.json` in the household's folder; never read or written in a decoy.

import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletSocial
import ProximityKit
import Foundation

extension FernletStore {
    // MARK: - Whether it runs here

    /// Whether this build has walks together: `HouseholdBuild.isSwitchedOn`. In a Debug build a unit test or a scene turns it on.
    var householdWalksAreOn: Bool {
        #if DEBUG
        if household.walksForTesting || HouseholdWalksTestScenes.isOn { return true }
        #endif
        return HouseholdBuild.isSwitchedOn
    }

    /// The hangout's half: the mesh's exchange (a unit test hands its own).
    var householdWalkHangout: HouseholdWalkExchange {
        #if DEBUG
        if let exchange = household.walkHangoutForTesting { return exchange }
        #endif
        return meshFeatures.householdWalks
    }

    /// Whether a hangout is going now.
    var householdWalksHangoutIsGoing: Bool {
        #if DEBUG
        if let going = household.walkHangoutIsGoingForTesting { return going }
        #endif
        return meshNetworkManager.isInSession
    }

    /// Whether walks together may run here now: the build has it, a household is open and this device is in it, and nothing stops
    /// the household (a decoy, the age pause, a wipe).
    var householdWalksMayRun: Bool {
        householdWalksAreOn && householdGateInputs.mayRun && !duressSessionActive && householdRuntime != nil
            && household.model.standing.isIn
    }

    /// Whether somebody else lives in the household.
    var householdWalksHasOthers: Bool {
        household.model.people.contains { !$0.isMe }
    }

    /// Whether this phone's walk goes on the household's radio: catching up in person is in this build, made here and switched on
    /// on this device, and somebody else lives there.
    var householdWalksRadioReaches: Bool {
        householdCatchesUpInPerson && householdCatchUp?.switchIsOn == true && householdWalksHasOthers
    }

    /// The switch "Let people join" as the card shows it; `nil` where it is hidden: walks together not running here, or nobody who
    /// could join (alone in the household and no hangout going).
    var householdWalksSwitch: HouseholdWalksSwitch? {
        guard householdWalksMayRun, householdWalksHasOthers || householdWalksHangoutIsGoing else { return nil }
        let name = household.model.householdWord
        let isOn = householdWalksRecord?.letJoin ?? false
        guard householdCatchUp?.switchIsOn == true else { return HouseholdWalksSwitch(isOn: isOn, reach: .hangoutOnly(name)) }
        return HouseholdWalksSwitch(isOn: isOn, reach: .householdAndHangout(name))
    }

    // MARK: - The file

    /// Says where the file is, and reads it; ties the hangout's half to this store. When a household opens here.
    func openHouseholdWalks(at place: HouseholdPlace?) {
        if householdWalksAreOn { wireHouseholdWalkHangout() }
        guard household.walksKeeping.location?.folder != place?.folder else { return }
        household.walksKeeping = HouseholdWalksKeeping(location: place, record: nil, isRead: place == nil)
        readHouseholdWalks()
    }

    /// Reads the file where that was not possible yet (the phone was locked). In a decoy nothing is read.
    func readHouseholdWalks() {
        guard !household.walksKeeping.isRead, let place = household.walksKeeping.location, !duressSessionActive,
              !deleteAllInProgress else { return }
        switch place.readWalks() {
        case .unreadable: return
        case .missing: break
        case .undecodable: if !place.removeWalks() { FernletAuditLog.log("household.walks.fileNotRemoved") }
        case .record(let record): household.walksKeeping.record = record
        }
        household.walksKeeping.isRead = true
    }

    /// This device's record for the household open here; `nil` with none, in a decoy, or before the file was read.
    var householdWalksRecord: HouseholdWalksRecord? {
        guard !duressSessionActive, household.walksKeeping.isRead, let hex = householdRuntime?.household.hex else { return nil }
        return household.walksKeeping.record(of: hex)
    }

    /// "Let people join" on this device. Only where the switch shows; never in a decoy. Kept in memory and in its file.
    func setHouseholdWalksLetJoin(_ isOn: Bool) {
        readHouseholdWalks()
        guard householdWalksSwitch != nil, !deleteAllInProgress, var record = householdWalksRecord else { return }
        record.letJoin = isOn
        household.walksKeeping.record = record
        if let place = household.walksKeeping.location, !place.saveWalks(record) {
            // Kept in memory for now; the next change writes it again.
            FernletAuditLog.log("household.walks.fileNotWritten")
        }
        publishHouseholdWalks()
    }

    /// Everything goes: the switch leaves memory here (its file goes with the household's folder), the hangout forgets every offer
    /// and this phone's walk, and the board is emptied.
    func forgetHouseholdWalksForWipe() {
        householdWalkHangout.clear()
        household.forgetWalks()
        household.walksToClose = []
        household.walksKeeping = HouseholdWalksKeeping()
    }

    /// The household's gate moved: in a decoy, or while it is shut, nothing of walks together is held or offered; open again, the
    /// board is read again.
    func householdWalksFollowGate() {
        guard householdWalksMayRun else {
            if householdWalksAreOn { householdWalkHangout.clear() }
            household.forgetWalks()
            return
        }
        refreshHouseholdWalks()
    }

    // MARK: - The hangout's half

    /// Ties the hangout's exchange to this store: who it may talk to, who joined, and that its offers changed.
    private func wireHouseholdWalkHangout() {
        let hangout = householdWalkHangout
        hangout.mayTalk = { [weak self] key, _ in self?.householdWalkMayTalk(key) ?? false }
        hangout.onJoined = { [weak self] name, key, _ in self?.householdWalkJoinedInHangout(name: name, key: key) }
        hangout.onChanged = { [weak self] in self?.publishHouseholdWalks() }
    }

    /// Whether walks may pass with the hangout's peer whose signing key is `key`: walks together runs here, and the peer is neither
    /// one of this person's own devices nor a device of someone in the household they blocked. Friends they blocked never reach
    /// here (the hangout's own gate).
    func householdWalkMayTalk(_ key: Data) -> Bool {
        guard householdWalksMayRun, !household.model.myDevices.contains(where: { $0.signingKey == key }) else { return false }
        guard let owner = household.deviceOwners[key] else { return true }
        guard let person = household.model.people.first(where: { $0.member == owner }) else { return true }
        return !person.isMe && !person.isBlocked
    }

    // MARK: - This phone's walk

    /// A walk began here: with this device's switch on, it is offered to housemates close by (the radio, when it reaches them) and in
    /// the hangout (now, and to anyone linking within its first 15 minutes, a hangout begun after the walk too: so the stored switch
    /// counts, though it shows only once somebody could join). Nothing with the switch off, or where walks together doesn't run.
    func householdWalkStarted(at date: Date) {
        defer { publishHouseholdWalks() }
        guard let hex = worldWalk.walkItem, let item = HouseholdWalkItem.id(hex: hex), householdWalksMayRun,
              householdWalksRecord?.letJoin == true else { return }
        var own = HouseholdWalksOwnWalk(item: item, startedAt: date)
        own.inHangout = true
        householdWalkHangout.offer(walk: hex, startedAt: date)
        if householdWalksRadioReaches, let desk = householdCatchUp?.walks {
            own.onRadio = true
            householdWalksDo { _ = await desk.offerWalk(item, startedAt: date, now: Date()) }
        }
        household.walksLive.own = own
    }

    /// The walk with the item `hex` ended here (End, by itself, or logged from where it was saved): it is over for everyone it was
    /// offered to, and nobody else's walk stops. Who walked with whom goes from the bar.
    /// A walk walks together had forgotten (a decoy or the gate shut mid-walk, a walk logged from where it was saved) is closed on
    /// the radio as soon as the household runs (``closeForgottenHouseholdWalks()``).
    func householdWalkEnded(_ hex: String?) {
        var live = household.walksLive
        if let own = live.own, own.item.hex == hex {
            closeHouseholdWalk(own)
        } else if let item = hex.flatMap(HouseholdWalkItem.id(hex:)) {
            household.keepToClose(item)
        }
        live.own = nil
        live.joined = nil
        live.joinedIDs = []
        live.cameToo = nil
        live.told = []
        household.walksLive = live
        closeForgottenHouseholdWalks()
        publishHouseholdWalks()
    }

    /// Writes this phone's forgotten walks over as over on the radio, once the household runs and catching up in person is open here;
    /// until then they wait. Nothing is written in a decoy or while the gate is shut.
    func closeForgottenHouseholdWalks() {
        guard householdWalksMayRun, !household.walksToClose.isEmpty, let desk = householdCatchUp?.walks else { return }
        let items = household.walksToClose
        household.walksToClose = []
        householdWalksDo {
            // R2: bounded by HouseholdState.maxWalksToClose items.
            for item in items { _ = await desk.closeWalk(item, now: Date()) }
        }
    }

    /// Says that `own` is over (ended, or seven joined): its row is written again as over, and the hangout is told.
    func closeHouseholdWalk(_ own: HouseholdWalksOwnWalk) {
        guard !own.isClosed else { return }
        if own.inHangout { householdWalkHangout.over(walk: own.item.hex) }
        guard own.onRadio, let desk = householdCatchUp?.walks else { return }
        householdWalksDo { _ = await desk.closeWalk(own.item, now: Date()) }
    }

    /// Runs `work` after what walks together already does, one at a time.
    func householdWalksDo(_ work: @escaping @MainActor @Sendable () async -> Void) {
        let before = household.walksWork
        household.walksWork = Task { @MainActor in
            await before?.value
            await work()
        }
    }

    /// Waits until walks together has nothing under way (tests).
    func householdWalksSettled() async {
        // R2: bounded at four rounds: what is under way, and what it asked for.
        for _ in 0 ..< 4 {
            await household.walksWork?.value
            await household.walksReading?.value
        }
    }
}
