// HouseholdCatchUp.swift
// Fernlet
//
// Catching up in person, as the app holds it (household step 3a): the radio by which the household's phones and
// iPads find each other nearby, and the core's desk, which holds what passes only in person and does the talking.
// One for each household that is open here, made and let go of by `FernletStore+HouseholdCatchUp.swift`, and made
// only in a build that catches up in person (`HouseholdBuild.catchesUpInPerson`, `true` since 2026-12-17).
//
// It decides nothing about the radio. It says whether there is anybody to look for (``hasSomebodyToFind``), the run
// policy says whether the radio runs, and the seams start and stop it (`ProximityRunSeams.swift`, the one file that
// may). What it does itself is tend the desk after anything that changed the household (``tend()``): write one's own
// things again when somebody was blocked, hold the board to the roster as it is now, and read who is looked for.
//
// THE GATE. The desk asks the household's one gate before every step, as the session does (`HouseholdRunGate.mayRun`:
// closed by a decoy, an age pause and a wipe, and no in a cancelled task). Whoever stops the household closes it
// before the radio is stopped.

import FernletFoundation
import FernletHousehold
import FernletSocial
import Foundation

/// Whose device this is, in which household. None of it changes while the household is open here.
nonisolated struct HouseholdSeat: Equatable, Sendable {
    /// The household.
    let household: HouseholdID
    /// This person.
    let person: HouseholdMemberID
    /// This device's keys, as the household knows them.
    let device: HouseholdDeviceKeys

    /// The seat of the device that holds `replica`.
    init(_ replica: HouseholdReplica) {
        household = replica.household
        person = replica.me
        device = replica.device
    }
}

/// What the app asks of the household's radio. `HouseholdCatchUpRadio` is the one the app makes; a test hands its own.
@MainActor
protocol HouseholdCatchUpRadioing: AnyObject {
    /// Whether the radio was started and has not stopped, by its own account.
    var isListening: Bool { get }
    /// A catch-up with somebody else's device was finished: the person, and the device's signing key.
    var onCaughtUp: ((_ person: HouseholdMemberID, _ device: Data) -> Void)? { get set }
    /// A catch-up brought something this device did not have.
    var onLearned: (() -> Void)? { get set }
    /// Starts looking for the household's devices. Only the seams call it.
    func start()
    /// Stops at once. Only the seams call it.
    func stop()
    /// The iPhones of others that a catch-up was finished with and that are still near (step 3b: who is here).
    var iPhonesHere: Set<Data> { get }
    /// How many catch-ups in a row failed with each device of somebody else's that is near (step 3b).
    var failedTalks: [Data: Int] { get }
    /// Called when ``failedTalks`` changed.
    var onTroubleChanged: (() -> Void)? { get set }
    /// Reads again whom to look for.
    func refresh()
    /// The person did something here that the others should hear of.
    func changedHere()
    /// Stops, and forgets this device's keys: part of Delete Everything.
    func wipeIdentityForDeleteAll() throws
}

extension HouseholdCatchUpRadio: HouseholdCatchUpRadioing {}

extension HouseholdCatchUpRadioing {
    /// Nobody, of a radio that doesn't say (a test's).
    var iPhonesHere: Set<Data> { [] }
    /// None, of a radio that doesn't say.
    var failedTalks: [Data: Int] { [:] }
    /// Nobody is told, by a radio that doesn't say.
    var onTroubleChanged: (() -> Void)? {
        get { nil }
        set { _ = newValue }
    }
}

/// One open household's catching up in person: its radio, its desk, and whether there is anybody to look for.
@MainActor
final class HouseholdCatchUp {
    /// What makes a household's radio over its desk: the app's own, or a test's.
    typealias RadioMaker = @MainActor (HouseholdSeat, HouseholdTodayDesk) -> any HouseholdCatchUpRadioing

    /// The radio. Started and stopped by the seams alone (`ProximityRunSeams.swift`).
    let radio: any HouseholdCatchUpRadioing
    /// What passes only in person, and the talk with another device.
    let desk: HouseholdTodayDesk
    /// Whose device this is.
    let seat: HouseholdSeat
    /// Whether "Catch up in person" is on for this device, as last read.
    private(set) var switchIsOn: Bool
    /// Called when ``hasSomebodyToFind`` or ``switchIsOn`` changed: the run policy and the page read them.
    var onChanged: (() -> Void)?
    /// Called when a catch-up brought news of who is in: the household refreshes, so that what follows from it is done.
    var onRosterLearned: (() -> Void)?
    /// Called after each tending: what a catch-up brought is there, held to who is in and who is blocked. The table reads again.
    var onTended: (() -> Void)?
    /// Called when another device of this person's own handed over blocks in person (spec section 20): who is blocked in the
    /// household is brought in line with them.
    var onBlocksLearned: (() -> Void)?
    /// Walks together over the same desk (step 4c): made with it, stopped with it.
    let walks: HouseholdTodayWalkDesk
    /// Called after each tending too, for walks together (step 4c): who joined may have come with it.
    var onWalksTended: (() -> Void)?

    private let session: HouseholdSession
    private let gate: HouseholdRunGate
    /// Whether the desk found a device to look for when it was last asked.
    private var foundSomebody = false
    /// Whether another Apple Account is signed in, as the carrier last said; `nil` until it was asked once.
    private var anotherAccount: Bool?
    /// Who was in and who was out when the desk was last tended.
    private var roster: [HouseholdMembership]?
    /// Whether a catch-up brought something since then.
    private var learned = false
    /// The tending under way, and whether more was asked for meanwhile.
    private var tending: Task<Void, Never>?
    private var isOwed = false
    private var isClosed = false

    /// Puts the parts together over the board `store` keeps. It starts nothing and asks nothing of the keychain.
    ///
    /// `isPhone` is whether this device is an iPhone, which the desk tells the devices it finishes a catch-up with.
    /// - Throws: The store's own error, when it cannot be read now (the phone is locked).
    /// `blocks` is this person's blocks zone here, handed to and taken from their own other devices.
    init(session: HouseholdSession, store: HouseholdLocalStore, seat: HouseholdSeat, gate: HouseholdRunGate,
         isPhone: Bool = false, blocks: (any HouseholdOwnBlocksKeeping)? = nil, radio: RadioMaker) throws {
        let board = try HouseholdTodayBoard.stored(in: store, household: seat.household, me: seat.person,
                                                   device: seat.device.signing)
        self.session = session
        self.seat = seat
        self.gate = gate
        switchIsOn = board.isOn
        desk = HouseholdTodayDesk(board: board, session: session, store: store, isPhone: isPhone, blocks: blocks,
                                  mayRun: { gate.mayRun })
        walks = HouseholdTodayWalkDesk(today: desk, session: session)
        self.radio = radio(seat, desk)
        self.radio.onLearned = { [weak self] in self?.catchUpTaught() }
        walks.onWrote = { [weak self] in self?.radio.changedHere() }
    }

    isolated deinit {
        tending?.cancel()
    }

    // MARK: - What the run policy reads

    /// Whether there is a device to look for: the switch is on, no other Apple Account is signed in, and the household
    /// has another device that may be met, one's own others among them. No until all of it was read once.
    var hasSomebodyToFind: Bool { switchIsOn && foundSomebody && anotherAccount == false }

    /// Whether the household is stopped: a decoy, an age pause, a wipe.
    var isStopped: Bool { !gate.isOpen }

    // MARK: - What happened

    /// The household changed (a refresh, an edit, a block or its end, somebody in or out), or Fernlet came to the
    /// front: the radio reads again whom it may meet, at once, and then the desk is tended.
    func tend() {
        guard !isClosed, gate.isOpen else { return }
        radio.refresh()
        isOwed = true
        guard tending == nil else { return }
        tending = Task { [weak self] in
            self?.isOwed = false
            await self?.tendDesk(now: Date())
            self?.tendingEnded()
        }
    }

    /// Waits until the desk isn't being tended. For tests, like the desks' own.
    func settled() async {
        // R2: bounded; each turn ends one tending.
        for _ in 0 ..< 64 {
            guard let tending else { return }
            await tending.value
        }
    }

    /// What was asked for while the desk was tended is answered by one tending more.
    private func tendingEnded() {
        tending = nil
        onTended?()
        onWalksTended?()
        if isOwed { tend() }
    }

    /// Somebody blocked first: one's own things are written again so that nobody passes them on, and the others near
    /// hear of that. Then the board by the roster, and who is looked for.
    private func tendDesk(now: Date) async {
        if await desk.takeBlocksArrived(), !Task.isCancelled, gate.isOpen, !isClosed { onBlocksLearned?() }
        do {
            if try await desk.applyBlocks(now: now) { radio.changedHere() }
        } catch {
            FernletAuditLog.log("household.catchUp.blocksNotApplied", context: ["errorType": "\(type(of: error))"])
        }
        await desk.settle(now: now)
        let found = await !desk.partners(now: now).isEmpty
        let isOn = await desk.board.isOn
        let memberships = await session.replica.roster.view.memberships
        // A desk asked while the household is stopped, or in a cancelled task, answers with nobody.
        guard !Task.isCancelled, gate.isOpen, !isClosed else { return }
        note(found: found, isOn: isOn)
        let rosterIsNew = roster != nil && roster != memberships
        roster = memberships
        if learned, rosterIsNew { onRosterLearned?() }
        learned = false
    }

    /// The carrier said whether another Apple Account is signed in.
    func heard(anotherAccount: Bool) {
        guard self.anotherAccount != anotherAccount else { return }
        let before = hasSomebodyToFind
        self.anotherAccount = anotherAccount
        if hasSomebodyToFind != before { onChanged?() }
        if !anotherAccount { tend() }
    }

    /// A catch-up brought something: a row, a key, or news of who is in.
    private func catchUpTaught() {
        learned = true
        tend()
    }

    private func note(found: Bool, isOn: Bool) {
        guard foundSomebody != found || switchIsOn != isOn else { return }
        foundSomebody = found
        switchIsOn = isOn
        onChanged?()
    }

    // MARK: - The switch

    /// Turns "Catch up in person" on or off for this device. Off ends a catch-up under way; what already came stays until
    /// it is over. Returns whether that is written down.
    func setOn(_ isOn: Bool) async -> Bool {
        guard !isClosed else { return false }
        let isKept = await desk.setOn(isOn)
        note(found: foundSomebody, isOn: await desk.board.isOn)
        tend()
        return isKept
    }

    // MARK: - The end

    /// Fernlet left the front: nothing is tended until it is back.
    func leftFront() {
        isOwed = false
        tending?.cancel()
    }

    /// The household is no longer open here, its gate is closed and the radio was stopped: ends every talk and waits for
    /// what was under way, so that nothing of it runs behind a wipe.
    func close() async {
        isClosed = true
        isOwed = false
        onChanged = nil
        onRosterLearned = nil
        onBlocksLearned = nil
        onTended = nil
        onWalksTended = nil
        walks.stop()
        radio.onTroubleChanged = nil
        radio.onCaughtUp = nil
        radio.onLearned = nil
        tending?.cancel()
        await tending?.value
        await desk.cutAll()
    }
}
