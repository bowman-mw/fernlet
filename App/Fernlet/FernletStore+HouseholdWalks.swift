// FernletStore+HouseholdWalks.swift
// Fernlet
//
// Walks together (household step 4c), on the store: whether it runs here, the switch "Let people join" and its file, and this phone's
// own walk as others close by are offered it. What is offered to this phone, joining, and who came too are in
// `FernletStore+HouseholdWalkOffers.swift`.
//
// - SWITCHED ON with households, 2026-12-17 (`HouseholdBuild.isSwitchedOn`); the household's radio leg also needs
//   `catchesUpInPerson`. A Debug test or scene can turn it on too (`HouseholdState.walksForTesting`, `HouseholdWalksTestScenes`).
// - WHERE: only with a household open and this device in it, the household's gate open (no decoy, no age pause, no wipe). The
//   switch is asked about as a walk starts, and only with somebody who could join: a hangout going, or a household phone close by
//   (owner, 2026-12-17). A switch that wasn't asked about offers nothing, whatever it was left at: the walk stays private.
// - TWO WAYS, CLOSE BY ONLY: the household's catch-up radio (a `walk` row, to housemates whose iPhone finished a swap here), and the
//   hangout's direct links (a sealed offer, never passed on). Nothing about where anyone is goes anywhere: only that a person is
//   walking, for 15 minutes from the start; or, where the person opens the walk to others on the way ("Friends nearby" on the walking
//   card, owner 2026-12-17: "like an activity"), until they close it or the walk ends, offered again before each 15 minutes pass.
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

    /// Whether the phone of somebody else in the household is close by now, as the household's radio last met it; never somebody
    /// blocked, never one of this person's own.
    var householdWalksHousemateIsNear: Bool {
        guard householdWalksRadioReaches, let radio = householdCatchUp?.radio else { return false }
        return radio.iPhonesHere.contains { householdWalkMayTalk($0) }
    }

    /// The switch "Let people join" as the walk's start asks it; `nil` where it isn't asked: walks together not running here, or
    /// nobody who could join now (no hangout going and no household phone close by).
    var householdWalksSwitch: HouseholdWalksSwitch? {
        guard householdWalksMayRun, householdWalksHangoutIsGoing || householdWalksHousemateIsNear else { return nil }
        return HouseholdWalksSwitch(isOn: householdWalksRecord?.letJoin ?? false, reach: householdWalksReach)
    }

    /// Who could find a walk of this person's, for the switch's line.
    private var householdWalksReach: HouseholdWalksReach {
        let name = household.model.householdWord
        return householdCatchUp?.switchIsOn == true ? .householdAndHangout(name) : .hangoutOnly(name)
    }

    /// Whether the walk recording now is open to others, for the walking card; `nil` where it can't be opened: no walk, walks
    /// together not running here, or the walk is full.
    func householdOwnWalkSwitch(at now: Date) -> HouseholdWalksSwitch? {
        guard householdWalksMayRun, worldWalk.isRecording, worldWalk.walkItem != nil, worldWalk.walkedWith.count < Workout.maxWalkedWith,
              (household.walksLive.own?.counted.count ?? 0) < Workout.maxWalkedWith else { return nil }
        return HouseholdWalksSwitch(isOn: household.walksLive.own?.isOpen(at: now) ?? false, reach: householdWalksReach)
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

    /// A walk began here: with the switch shown and on, it is offered to housemates close by (the radio, when it reaches them) and in
    /// the hangout, for its first 15 minutes. Nothing with the switch off or not shown (a switch left on earlier keeps quiet where
    /// nobody could join as the walk began; owner, 2026-12-17), or where walks together doesn't run.
    func householdWalkStarted(at date: Date) {
        defer { publishHouseholdWalks() }
        guard let hex = worldWalk.walkItem, let item = HouseholdWalkItem.id(hex: hex), householdWalksSwitch?.isOn == true else { return }
        household.walksLive.own = offeringHouseholdWalk(HouseholdWalksOwnWalk(item: item, offeredAt: date), at: date)
    }

    /// Offers `own` to everyone close by from `date` on, over both ways, and returns it as it stands then.
    private func offeringHouseholdWalk(_ own: HouseholdWalksOwnWalk, at date: Date) -> HouseholdWalksOwnWalk {
        var own = own
        let item = own.item
        own.offeredAt = date
        own.isClosed = false
        own.inHangout = true
        householdWalkHangout.offer(walk: item.hex, startedAt: date)
        if householdWalksRadioReaches, let desk = householdCatchUp?.walks {
            own.onRadio = true
            householdWalksDo { _ = await desk.offerWalk(item, startedAt: date, now: Date()) }
        }
        return own
    }

    /// The person opens the walk they are on to others ("Friends nearby" on the walking card): from now until they close it or the
    /// walk ends. Who joined already stays counted. Nothing in a decoy, with no walk, or once it is full. The switch kept for the
    /// next walk is not touched.
    func openHouseholdWalk(now: Date = Date()) {
        defer { publishHouseholdWalks() }
        guard householdOwnWalkSwitch(at: now) != nil, let item = worldWalk.walkItem.flatMap(HouseholdWalkItem.id(hex:)) else { return }
        household.walksToClose.removeAll { $0 == item }
        var own = household.walksLive.own ?? HouseholdWalksOwnWalk(item: item, offeredAt: now)
        guard own.item == item else { return }
        own.staysOpen = true
        household.walksLive.own = offeringHouseholdWalk(own, at: now)
    }

    /// The person lets nobody else join the walk they are on. Who joined already walks on with them.
    func stopLettingPeopleJoinWalk() {
        defer { publishHouseholdWalks() }
        guard var own = household.walksLive.own else { return }
        closeHouseholdWalk(own)
        own.isClosed = true
        own.staysOpen = false
        household.walksLive.own = own
    }

    /// Offers a walk opened on the way again, before its 15 minutes pass.
    func keepHouseholdWalkOpen(now: Date = Date()) {
        guard householdWalksMayRun, worldWalk.isRecording, let own = household.walksLive.own, own.staysOpen, !own.isClosed,
              now.timeIntervalSince(own.offeredAt) >= HouseholdWalksOwnWalk.offeredAgainAfter else { return }
        household.walksLive.own = offeringHouseholdWalk(own, at: now)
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
