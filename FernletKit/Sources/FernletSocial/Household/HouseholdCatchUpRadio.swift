// HouseholdCatchUpRadio.swift
// FernletSocial/Household
//
// The radio by which the phones and iPads of one household catch up when they are near each other, with no
// internet and no iCloud (household step 3a). It finds the household's devices by codes nobody else can read
// (`HouseholdCatchUpTags`), connects to one, makes sure who is there, and lets the household core's desk
// (`HouseholdTodayDesk`) talk to the desk at the other end. What is said and what is written down is the
// core's; when to dial is the core's schedule's. Here is only the air.
//
// Modelled on `PresenceManager` (hearts in person), over the same engine, ProximityKit's
// `ProximityPresenceSession`, on a Bonjour row of its own (`ProximityNamespace.forHouseholdCatchUps()`).
// `HouseholdCatchUpRadio+Air.swift` has who is near and who is dialled; `+Connections.swift` one connection
// from its first byte to its end.
//
// What it promises:
//   - Nobody but the one device a code named learns who this is. Every frame, from the first one on and both ways, is
//     sealed under a key only the two devices can work out (`HouseholdCatchUpSealedChannel`), every envelope inside is
//     checked against that device's signing key before it is looked at (`HouseholdCatchUpTrustPolicy`), and nothing is
//     committed before the roster was read again. Somebody who passes the frames on between two phones, each taking
//     them for the other, sees how large they are, when they go and that those two belong together.
//   - One connection a device, at most two dialled by this device at a time and four in all, each with a time
//     limit for every step. Every way a connection can end goes through `end(_:)`, once.
//   - One task a connection talks to the desk, so messages are answered in the order they came, and the same
//     task tells the desk when the connection was cut. Stopping cancels it: the desk asks before each step
//     whether it may go on (`HouseholdRunGate.mayRun`), and in a cancelled task it may not.
//   - One timer (`tick()`): codes that change every quarter of an hour, devices gone out of reach, time limits
//     and the next dial are all instants it compares with the clock.
//   - Nothing of a person, a household or a key is written to any log.
//
// Lifetime: every task captures the radio weakly and holds it across no suspension; `deinit` cancels what is
// left. The radio never outlives its owner and keeps nothing on disk.

import FernletConnections
import FernletFoundation
import FernletHousehold
import Foundation
import Observation
import ProximityKit

/// What the radio talks to: the household core's desk. A protocol so that a test can stand in for it.
public nonisolated protocol HouseholdCatchUpDesk: Sendable {
    /// The devices to look for and to answer now; nobody while the household may not run.
    func partners(now: Date) async -> [HouseholdTodayPartner]
    /// Begins a catch-up over a connection on which `partner`'s key was verified. `line` is the connection's number: what
    /// comes late about an earlier one is nothing to a later one.
    func begin(with partner: Data, line: Int, now: Date) async -> HouseholdTodayReply
    /// Takes the partner's next message on that connection.
    func receive(_ message: Data, from partner: Data, line: Int, now: Date) async -> HouseholdTodayReply
    /// The connection is gone before the catch-up had ended.
    func cut(_ partner: Data, line: Int) async
}

nonisolated extension HouseholdTodayDesk: HouseholdCatchUpDesk {}

/// The household's radio: finds this household's other devices nearby and catches up with them.
///
/// The app makes one for each household it opens, with an identity built for ``radioNamespace(of:)`` and the
/// desk over the open household, and calls ``start()`` and ``stop()`` as its run policy says, ``refresh()`` when
/// who is in, who is blocked or the switch changed, and ``changedHere()`` when the person did something others
/// should hear of. It reads ``here`` and hears ``onCaughtUp`` and ``onLearned``.
@MainActor
@Observable
public final class HouseholdCatchUpRadio: ProximityPayloadHandling {

    // MARK: What the app reads

    /// The people who are here: those with whom a catch-up was finished since one of their devices came within
    /// reach. A code on the air alone puts nobody here, since a stranger can repeat one, and nor does another
    /// device of one's own.
    public private(set) var here: Set<HouseholdMemberID> = []
    /// A catch-up with a device of somebody else's was finished: their "Last caught up" is now. The person, and
    /// the signing key of the device.
    @ObservationIgnored public var onCaughtUp: ((_ person: HouseholdMemberID, _ device: Data) -> Void)?
    /// A catch-up brought something this device did not have: a row, a roster statement or a key.
    @ObservationIgnored public var onLearned: (() -> Void)?
    /// ``failedTalks`` changed (`HouseholdCatchUpRadio+Door.swift`).
    @ObservationIgnored public var onTroubleChanged: (() -> Void)?
    /// Whether the radio was started and has not stopped, by its own account. It is also true while there is
    /// nobody to look for, when nothing is on the air.
    public var isListening: Bool { isRunning }

    // MARK: Limits

    /// The radio's time limits and other lengths of time, in seconds.
    struct Limits {
        /// From dialling to a connection.
        var connect: TimeInterval = 12
        /// From a connection to knowing who is there.
        var verify: TimeInterval = 25
        /// The same for ProximityKit's own timer, which goes by real time and not by `uptime`; 0 is none.
        var coordinatorVerify: TimeInterval = 25
        /// From then to the end of the catch-up.
        var swap: TimeInterval = 20
        /// How long a connection is left open after a finished catch-up, for the last message to arrive.
        var linger: TimeInterval = 1
        /// How long a device may be off the air before it counts as gone: its code changes every quarter of an
        /// hour, and while it does the device is gone for a moment.
        var lostGrace: TimeInterval = 45
        /// The longest the timer sleeps, so that a change of codes is never late by more (presence's rule).
        var longestSleep: TimeInterval = 30
        /// The shortest, so that it can never spin.
        var shortestSleep: TimeInterval = 0.05
    }

    /// Connections at once, whoever dialled: as many as the engine holds. The schedule dials two at most.
    nonisolated static let maxConnections = 4
    /// Records on the air that are remembered, whoever sent them.
    nonisolated static let maxSightings = 128
    /// Talks whose task is not done. One ends with its connection, but for a send that ProximityKit never comes back
    /// from once its line is gone; each such one is kept by its own task for good, so there is an end to them.
    nonisolated static let maxTalks = 16

    // MARK: What it is made of

    @ObservationIgnored let identity: IdentityService
    @ObservationIgnored private let identityIsOfNamespace: Bool
    @ObservationIgnored let household: HouseholdID
    /// This device's keys, as the household knows them.
    @ObservationIgnored let me: HouseholdDeviceKeys
    @ObservationIgnored let desk: any HouseholdCatchUpDesk
    /// ProximityKit's presence engine, on the household's row. Built once; a test reaches its seams through it.
    @ObservationIgnored let engine: ProximityPresenceSession
    /// Shared by every connection, so that an envelope is taken once, whichever it comes over.
    @ObservationIgnored let replayCache = ReplayCache()

    /// The date, for the codes and the desk.
    @ObservationIgnored var nowProvider: () -> Date = { Date() }
    /// Seconds on a clock that never goes back, for everything that waits.
    @ObservationIgnored var uptime: () -> TimeInterval = HouseholdCatchUpRadio.steadyClock()
    /// The timer's one suspension.
    @ObservationIgnored var sleep: @MainActor (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    @ObservationIgnored var limits = Limits()

    // MARK: State

    /// Observed, so that whoever watches ``isListening`` hears of a radio that stopped because its engine failed.
    private(set) var isRunning = false
    /// Whether the engine is up.
    @ObservationIgnored var isOnAir = false
    /// The devices looked for, by signing key, as last read.
    @ObservationIgnored var partners: [Data: HouseholdTodayPartner] = [:]
    /// Readings of who is looked for are numbered as they begin, and one that ends after a later one is dropped.
    @ObservationIgnored var lastReading = 0
    @ObservationIgnored var lastReadingTaken = 0
    /// The codes of this epoch, while on the air.
    @ObservationIgnored var tags: HouseholdCatchUpTags?
    /// The epoch in which no name and certificate could be made: not tried again before the next, as presence does.
    @ObservationIgnored var postureFailedEpoch: UInt64?
    /// What is on the air, by the engine's name for it, the codes of strangers among them: one of them may be
    /// the device of somebody this phone has not heard of yet.
    @ObservationIgnored var sightings: [UUID: Sighting] = [:]
    /// The devices near, each with the number of this meeting.
    @ObservationIgnored var meetings: [Data: Meeting] = [:]
    @ObservationIgnored var lastMeeting: UInt64 = 0
    /// The devices with which a catch-up was finished in this sighting, and in which epoch last.
    @ObservationIgnored var metInEpoch: [Data: UInt64] = [:]
    /// Whom a dialler's code named, until its connection is there, by the engine's name for that device.
    @ObservationIgnored var admitted: [UUID: Data] = [:]
    @ObservationIgnored var schedule: HouseholdTodaySchedule
    @ObservationIgnored var connections: [Connection] = []
    /// Moves when a connection comes, goes or gets a coordinator, for the observation of their states.
    var connectionsRevision = 0
    /// The talks whose task is not done yet, by number.
    @ObservationIgnored var talks: Set<Int> = []
    @ObservationIgnored var lastTalk = 0
    /// The catch-ups that failed in a row with each device, and what was last told of them.
    @ObservationIgnored var failures: [Data: Int] = [:]
    @ObservationIgnored var failuresTold: [Data: Int] = [:]
    /// The devices that said they are iPhones, while they are near.
    @ObservationIgnored var saidIPhone: Set<Data> = []

    @ObservationIgnored private var clockTask: Task<Void, Never>?
    @ObservationIgnored private var observationTask: Task<Void, Never>?
    @ObservationIgnored private var readingTask: Task<Void, Never>?

    /// One record on the air.
    struct Sighting {
        let peer: PeerHandle
        let codes: Set<String>
        /// The device it names, if it names one this phone looks for.
        var match: HouseholdCatchUpTags.Match?
        /// When it left the air, if it did.
        var lostAt: TimeInterval?
        /// When it was last dialled: of two records naming one device, one may be a stranger's echo.
        var dialledAt: TimeInterval = -.infinity
    }

    /// A device within reach.
    struct Meeting {
        /// Its code's epoch, the newest heard.
        var epoch: UInt64
        /// What the schedule knows the sighting by: new when the device came back after it had gone, and when its
        /// code changed. Both are a reason to catch up.
        var number: UInt64
    }

    /// How far a connection has come.
    enum Phase: Equatable {
        case dialling
        case verifying
        case talking
        /// Over, and open a moment longer for the last message to arrive.
        case lingering
    }

    /// One connection, dialled or answered. It holds the trust policy, which its coordinator holds weakly.
    struct Connection {
        let id = UUID()
        /// The device the code named: the only one this connection may be with.
        let device: HouseholdDeviceKeys
        var peer: PeerHandle
        var phase: Phase
        /// When the step it is in has taken too long.
        var deadline: TimeInterval
        /// Whether the schedule counts it, and has to hear how it went.
        var isScheduled: Bool
        var coordinator: ProximityCoordinator?
        /// The line the coordinator speaks on.
        var channel: HouseholdCatchUpSealedChannel?
        var trustPolicy: HouseholdCatchUpTrustPolicy?
        var isCommitting = false
        /// Whether the device was in, and not only told that it is out, when the talk began.
        var wasIn = false
        /// What came and was not handed to the desk yet.
        let inbox = HouseholdCatchUpInbox()
        /// What it is doing now.
        var task: Task<Void, Never>?
    }

    // MARK: - Making one

    /// The namespace the radio runs in and its identity has to be of: the app's with the household's own row.
    public static func radioNamespace(of app: ProximityNamespace) -> ProximityNamespace { app.forHouseholdCatchUps() }

    /// A radio for one open household. It starts nothing.
    ///
    /// - Parameters:
    ///   - namespace: The app's namespace.
    ///   - identity: This device's identity, built for ``radioNamespace(of:)``; with one of another namespace
    ///     ``start()`` refuses.
    ///   - household: The household.
    ///   - device: This device's keys, as the household knows them.
    ///   - desk: The desk over the open household. One radio a desk, and the gate its `mayRun` asks is
    ///     `HouseholdRunGate.mayRun`, which answers no in a cancelled task.
    public init(namespace: ProximityNamespace, identity: IdentityService, household: HouseholdID,
                device: HouseholdDeviceKeys, desk: any HouseholdCatchUpDesk) {
        let own = Self.radioNamespace(of: namespace)
        self.identity = identity
        identityIsOfNamespace = ProximityNamespaceGate.checkIdentity(
            identity, isOf: own, event: "household.catchUp.namespaceMismatch")
        self.household = household
        me = device
        self.desk = desk
        engine = ProximityPresenceSession(namespace: own)
        schedule = HouseholdTodaySchedule(me: device.signing)
        wireEngine()
    }

    isolated deinit {
        clockTask?.cancel()
        observationTask?.cancel()
        readingTask?.cancel()
        // R2: bounded by maxConnections.
        for connection in connections { Self.release(connection) }
        engine.stop()
    }

    private static func steadyClock() -> () -> TimeInterval {
        let start = ContinuousClock.now
        return { (ContinuousClock.now - start) / .seconds(1) }
    }

    // MARK: - On and off

    /// Starts looking for the household's devices. Does nothing while already started, and refuses where the
    /// identity is not the one the household knows this device by. On the air only once there is somebody to
    /// look for.
    public func start() {
        guard ProximityNamespaceGate.mayStart(
            identityIsOfNamespace: identityIsOfNamespace, event: "household.catchUp.namespaceMismatch") else { return }
        guard !isRunning, identityIsThisDevices() else { return }
        isRunning = true
        observationTask = ObservationLoop.start(
            on: self,
            tracking: { radio in
                _ = radio.connectionsRevision
                for connection in radio.connections { _ = connection.coordinator?.state }
            },
            onChange: { $0.lookAtConnections() })
        refresh()
        wakeInTime()
    }

    private func identityIsThisDevices() -> Bool {
        do {
            try identity.ensureProvisioned()
        } catch {
            FernletAuditLog.log("household.catchUp.identityUnavailable", context: ["error": String(describing: type(of: error))])
            return false
        }
        return identity.localSigningPublicKey == me.signing && identity.localKeyAgreementPublicKey == me.agreement
    }

    /// Stops at once: off the air, every connection ended, nobody here. What was already taken stays, and
    /// nothing is sent or taken afterwards.
    public func stop() {
        guard isRunning else { return }
        isRunning = false
        // Started again, the radio tries afresh before it says that something fails.
        failures = [:]
        clockTask?.cancel()
        clockTask = nil
        observationTask?.cancel()
        observationTask = nil
        readingTask?.cancel()
        readingTask = nil
        leaveTheAir()
        partners = [:]
    }

    /// Stops, and forgets the copy of this device's keys held here: part of "Delete everything".
    public func wipeIdentityForDeleteAll() throws {
        stop()
        try identity.wipe()
    }

    /// Reads again whom to look for: after the household was refreshed, after a block or an end to one, after
    /// somebody joined or left, and after the switch was turned. A connection with a device that is no longer
    /// looked for ends.
    public func refresh() {
        guard isRunning else { return }
        let number = beginReading()
        let desk = self.desk
        let now = nowProvider()
        readingTask?.cancel()
        readingTask = Task { [weak self] in
            let list = await desk.partners(now: now)
            // A desk asked in a cancelled task answers with nobody.
            guard !Task.isCancelled else { return }
            self?.take(list, reading: number)
        }
    }

    /// The person did something here that the others should hear of: those near are dialled in a few seconds.
    public func changedHere() {
        guard isRunning else { return }
        schedule.changedHere(now: uptime())
        wakeInTime()
    }

    // MARK: - The one timer

    /// Does whatever is due by now.
    func tick() {
        guard isRunning else { return }
        if !partners.isEmpty, IdentityService.presenceEpoch(at: nowProvider()) != tags?.epoch { changeCodes() }
        dropTheGone()
        endTheLate()
        dialWhoIsDue()
        wakeInTime()
    }

    /// Sets the timer for the next thing that will be due. Called after anything that may have moved it.
    func wakeInTime() {
        guard isRunning else { return }
        let wait = min(limits.longestSleep, max(limits.shortestSleep, secondsToNext()))
        let sleep = self.sleep
        clockTask?.cancel()
        clockTask = Task { [weak self] in
            do {
                try await sleep(wait)
            } catch {
                // Set again or stopped: whoever did that takes it from here.
                return
            }
            guard !Task.isCancelled else { return }
            self?.tick()
        }
    }

    private func secondsToNext() -> TimeInterval {
        let length = IdentityService.presenceEpochSeconds
        let toNewCodes = length - nowProvider().timeIntervalSince1970.truncatingRemainder(dividingBy: length) + 0.5
        let instants = connections.map(\.deadline) + sightings.values.compactMap { $0.lostAt.map { $0 + limits.lostGrace } }
            + (schedule.nextDue.map { [$0] } ?? [])
        return min(toNewCodes, (instants.min() ?? .infinity) - uptime())
    }

    /// Works out again who is here: only people the household still has in, met in this epoch or the last, so that
    /// somebody's repeated code cannot keep them here for long.
    func updateHere() {
        let epoch = IdentityService.presenceEpoch(at: nowProvider())
        let met = metInEpoch.filter { epoch <= $0.value + 1 }.keys
        let people = Set(met.compactMap { partners[$0] }.filter { $0.isIn && !$0.isOwn }.map(\.member))
        if people != here { here = people }
        tellOfTrouble()
    }

    // MARK: - From the engine

    /// Points the engine's hooks here, once. Each holds the radio weakly, since it owns the engine.
    private func wireEngine() {
        engine.onPeerDiscovered = { [weak self] peer, codes in self?.heard(peer, codes: codes) }
        engine.onPeerLost = { [weak self] peer in self?.lost(peer) }
        engine.resolveDialer = { [weak self] code in self?.answerDialler(code) }
        engine.onPeerChannelReady = { [weak self] channel in self?.connected(channel) }
        engine.onPeerDisconnected = { [weak self] peer, _ in self?.disconnected(peer) }
        // The listener or the browser could not start (the Local Network question, on the very first start) or
        // failed. The radio stops by its own account, and the run policy starts it again at its next turn.
        engine.onTransportError = { [weak self] _ in self?.stop() }
    }
}
