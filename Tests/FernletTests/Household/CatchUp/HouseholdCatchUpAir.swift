// HouseholdCatchUpAir.swift
// What the household radio's tests run on (step 3a): phones with real identities, real introductions and real
// seals, on an air that is only memory. No test here starts Bonjour.

import FernletConnections
import FernletDomainModel
import FernletFoundation
import Foundation
import Synchronization
@testable import FernletHousehold
@testable import FernletSocial
@testable import ProximityKit

/// Waits until `condition` holds, for what runs in tasks of its own. Returns whether it came to hold. It gives up only
/// when `seconds` have gone by and it has looked `leastLooks` times. Time alone says nothing on GitHub's machine: with
/// thousands of tests waiting for the main actor, one turn there can take longer than `seconds`, and what is waited for
/// needs a few turns of its own. Each look waits for its turn behind them, so the looks count turns, however long one takes.
@MainActor
func comesTrue(within seconds: Double = 120, _ condition: () async -> Bool) async -> Bool {
    let leastLooks = 500
    let end = ContinuousClock.now + .seconds(seconds)
    var looks = 0
    while looks < leastLooks || ContinuousClock.now < end {
        if await condition() { return true }
        looks += 1
        do { try await Task.sleep(for: .milliseconds(2)) } catch { return await condition() }
    }
    return await condition()
}

/// Lets every task that can run now do so, where a test says that nothing happens.
@MainActor
func letThingsHappen() async {
    for _ in 0 ..< 40 {
        do { try await Task.sleep(for: .milliseconds(2)) } catch { return }
    }
}

// MARK: - The air

/// Everybody's radios within reach of each other.
@MainActor
final class CatchUpAir {
    fileprivate(set) var radios: [CatchUpAirRadio] = []
    /// Every frame sent, oldest first, with the name on the air of who sent it.
    private(set) var frames: [(from: String, data: Data)] = []
    /// Whether two phones are within reach of each other, by their labels.
    var isNear: (String, String) -> Bool = { _, _ in true }

    fileprivate func cameUp(_ radio: CatchUpAirRadio) {
        if !radios.contains(where: { $0 === radio }) { radios.append(radio) }
        for other in radios where other !== radio && isNear(radio.label, other.label) {
            other.hears(radio)
            radio.hears(other)
        }
    }

    fileprivate func wentDown(_ radio: CatchUpAirRadio) {
        radios.removeAll { $0 === radio }
        for other in radios { other.hearsNoMore(radio.advertisedName) }
    }

    fileprivate func radio(named name: String) -> CatchUpAirRadio? { radios.first { $0.advertisedName == name } }

    fileprivate func note(_ data: Data, from name: String) { frames.append((name, data)) }

    /// How many tunnels are open, each counted at both ends.
    var openEnds: Int { radios.reduce(0) { $0 + $1.tunnels.count } }
}

/// One phone's radio on that air: the engine's seam, as `FakePresenceRadioSession` is, with somebody at the other
/// end. Records travel as ProximityKit writes them and a dial goes through the other side's own door.
@MainActor
final class CatchUpAirRadio: PresenceRadioSession, NetworkChannelHost {
    struct Tunnel {
        let channel: NetworkPeerChannel
        let other: String
    }

    var onPeerDiscovered: ((PeerHandle) -> Void)?
    var onPeerLost: ((PeerHandle) -> Void)?
    var onPeerChannelReady: ((NetworkPeerChannel) -> Void)?
    var onPeerDisconnected: ((PeerHandle, String) -> Void)?
    var onTransportError: ((String) -> Void)?
    var resolveDialer: ((String) -> PeerHandle?)?

    let label: String
    private let air: CatchUpAir
    private(set) var advertisedName = ""
    private(set) var fields: [String: String] = [:]
    /// Every record put on the air, in order.
    private(set) var records: [(name: String, epoch: UInt64, codes: Set<String>)] = []
    private(set) var dials: [(name: String, code: String)] = []
    private(set) var refusals = 0
    /// Who is at the other end, by the name they had on the air when it was opened.
    fileprivate(set) var tunnels: [UUID: Tunnel] = [:]
    private var handles: [String: PeerHandle] = [:]
    /// Nothing arrives for a dial: the other side is there and does not answer.
    var answersNobody = false
    /// Each frame waits for this before it goes.
    var beforeSending: (() async -> Void)?

    init(label: String, air: CatchUpAir) {
        self.label = label
        self.air = air
    }

    func start(posture: PresenceEpochPosture, discoveryInfo: [String: String]) throws {
        goUp(posture, discoveryInfo)
    }

    func republish(posture: PresenceEpochPosture, discoveryInfo: [String: String]) {
        for other in air.radios where other !== self { other.hearsNoMore(advertisedName) }
        goUp(posture, discoveryInfo)
    }

    private func goUp(_ posture: PresenceEpochPosture, _ fields: [String: String]) {
        advertisedName = posture.instanceName
        self.fields = fields
        records.append((posture.instanceName, posture.epoch, PresenceAdvertisement.tags(from: fields)))
        air.cameUp(self)
    }

    /// Puts any record on the air, as a stranger's app could.
    func advertise(_ codes: Set<String>, as name: String) {
        advertisedName = name
        fields = PresenceAdvertisement.publishedFields(tags: Array(codes))
        air.cameUp(self)
    }

    func stop() {
        for peer in tunnels.values.map(\.channel.peer) { disconnectPeer(peer) }
        air.wentDown(self)
        handles = [:]
    }

    fileprivate func hears(_ other: CatchUpAirRadio) {
        let known = handles[other.advertisedName]
        let handle = PeerHandle(id: known?.id ?? UUID(), displayHint: other.advertisedName, discoveryInfo: other.fields,
                                advertisedFingerprint: nil, endpoint: known?.endpoint ?? PeerEndpointKey())
        handles[other.advertisedName] = handle
        onPeerDiscovered?(handle)
    }

    fileprivate func hearsNoMore(_ name: String) {
        if let handle = handles[name] { onPeerLost?(handle) }
    }

    /// What this phone knows a record by.
    func handle(of name: String) -> PeerHandle? { handles[name] }

    func dial(_ peer: PeerHandle, helloTag: String) {
        dials.append((peer.displayHint, helloTag))
        let name = peer.displayHint
        guard tunnels[peer.id] == nil else { return }
        Task { [weak self] in
            guard let self, let other = self.air.radio(named: name), !other.answersNobody else { return }
            guard let me = other.resolveDialer?(helloTag), other.tunnels[me.id] == nil, self.tunnels[peer.id] == nil else {
                other.refusals += 1
                return
            }
            let mine = self.channel(for: peer), theirs = other.channel(for: me)
            self.tunnels[peer.id] = Tunnel(channel: mine, other: other.advertisedName)
            other.tunnels[me.id] = Tunnel(channel: theirs, other: self.advertisedName)
            self.links[peer.id] = (other, me.id)
            other.links[me.id] = (self, peer.id)
            self.onPeerChannelReady?(mine)
            other.onPeerChannelReady?(theirs)
        }
    }

    /// The other end of each tunnel.
    private var links: [UUID: (radio: CatchUpAirRadio, id: UUID)] = [:]

    func disconnectPeer(_ peer: PeerHandle) {
        guard let tunnel = tunnels.removeValue(forKey: peer.id) else { return }
        tunnel.channel.notifyDisconnected(reason: "closed here")
        guard let link = links.removeValue(forKey: peer.id) else { return }
        // The other side hears of it a moment later, as it would.
        Task { link.radio.lostTunnel(link.id) }
    }

    /// The tunnel broke, whoever's fault it is.
    func lostTunnel(_ id: UUID) {
        links[id] = nil
        guard let tunnel = tunnels.removeValue(forKey: id) else { return }
        tunnel.channel.notifyDisconnected(reason: "closed there")
        onPeerDisconnected?(tunnel.channel.peer, "closed there")
    }

    func channel(for peer: PeerHandle) -> NetworkPeerChannel { NetworkPeerChannel(peer: peer, host: self) }

    func send(_ data: Data, to peer: PeerHandle, mode: PeerDeliveryMode) async throws {
        await beforeSending?()
        guard let link = links[peer.id] else { throw PeerTransportError.unexpectedState }
        air.note(data, from: advertisedName)
        link.radio.tunnels[link.id]?.channel.receive(data, at: Date())
    }

    func openTransferCount(for peer: PeerHandle) -> Int { 0 }
}

// MARK: - A desk whose answers the test writes

/// Stands in for the household core: says what it is told to, and writes down what it was asked.
actor ScriptedDesk: HouseholdCatchUpDesk {
    /// Where it can be made to wait.
    enum Step: Hashable { case partners, begin, receive }

    private(set) var list: [HouseholdTodayPartner]
    private(set) var begun: [Data] = []
    private(set) var received: [Data] = []
    private(set) var cuts: [Data] = []
    /// The line each `begin` came with.
    private(set) var lines: [Int] = []
    /// The most calls of `receive` there were at one time for one device.
    private(set) var mostAtOnce = 0
    private var now: [Data: Int] = [:]
    private var held: Set<Step> = []
    private var waiting: [CheckedContinuation<Void, Never>] = []
    var onBegin = HouseholdTodayReply(messages: [Data([1])])
    var onReceive: @Sendable (Data) -> HouseholdTodayReply = { _ in HouseholdTodayReply() }

    init(_ list: [HouseholdTodayPartner]) { self.list = list }

    func set(_ list: [HouseholdTodayPartner]) { self.list = list }
    func answerBegin(_ reply: HouseholdTodayReply) { onBegin = reply }
    func answer(_ answer: @escaping @Sendable (Data) -> HouseholdTodayReply) { onReceive = answer }
    func hold(_ step: Step) { held.insert(step) }
    var isWaiting: Bool { !waiting.isEmpty }

    func letGo() {
        held = []
        waiting.forEach { $0.resume() }
        waiting = []
    }

    private func pass(_ step: Step) async {
        guard held.contains(step) else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func partners(now: Date) async -> [HouseholdTodayPartner] {
        await pass(.partners)
        return list
    }

    func begin(with partner: Data, line: Int, now: Date) async -> HouseholdTodayReply {
        begun.append(partner)
        lines.append(line)
        await pass(.begin)
        return onBegin
    }

    func receive(_ message: Data, from partner: Data, line: Int, now date: Date) async -> HouseholdTodayReply {
        now[partner, default: 0] += 1
        mostAtOnce = max(mostAtOnce, now[partner] ?? 0)
        received.append(message)
        await pass(.receive)
        await Task.yield()
        now[partner, default: 0] -= 1
        return onReceive(message)
    }

    func cut(_ partner: Data, line: Int) { cuts.append(partner) }
}

// MARK: - Phones

/// One phone: an identity of its own on a keychain service of its own, the radio over it and its clocks.
@MainActor
final class CatchUpPhone {
    static let start = Date(timeIntervalSince1970: 1_800_000_000 + 100)

    let label: String
    let service: String
    let identity: IdentityService
    let keys: HouseholdDeviceKeys
    let air: CatchUpAir
    /// Every radio the engine brought up: one for each time it went on the air.
    private(set) var ups: [CatchUpAirRadio] = []
    private(set) var radio: HouseholdCatchUpRadio?
    /// The phone's date and its steady clock, which the test moves.
    var date = CatchUpPhone.start
    var seconds: TimeInterval = 0
    private(set) var caughtUp: [HouseholdMemberID] = []
    private(set) var learned = 0

    init(_ label: String, on air: CatchUpAir) throws {
        self.label = label
        self.air = air
        service = "com.fernlet.identity.test.household-catch-up.\(UUID().uuidString)"
        identity = IdentityService(namespace: HouseholdCatchUpRadio.radioNamespace(of: .fernlet), keychainService: service)
        try identity.ensureProvisioned()
        guard let keys = HouseholdDeviceKeys(signing: identity.localSigningPublicKey, agreement: identity.localKeyAgreementPublicKey) else {
            throw HouseholdCryptoError.identityUnavailable
        }
        self.keys = keys
    }

    func forget() { KeychainItem.deleteAll(service: service) }

    /// This phone as somebody to look for.
    func partner(_ member: HouseholdMemberID? = nil, isOwn: Bool = false, isIn: Bool = true) -> HouseholdTodayPartner {
        HouseholdTodayPartner(keys: keys, member: member ?? HouseholdMemberID(firstPhone: keys.signing), isOwn: isOwn, isIn: isIn)
    }

    @discardableResult
    func open(_ household: HouseholdID, _ desk: any HouseholdCatchUpDesk) -> HouseholdCatchUpRadio {
        let radio = HouseholdCatchUpRadio(namespace: .fernlet, identity: identity, household: household, device: keys, desk: desk)
        radio.nowProvider = { [weak self] in self?.date ?? CatchUpPhone.start }
        radio.uptime = { [weak self] in self?.seconds ?? 0 }
        // Time here is the test's, and a slow machine may take longer over an introduction than a phone would.
        radio.limits.coordinatorVerify = 0
        // The test calls tick() itself.
        radio.sleep = { _ in try await Task.sleep(for: .seconds(3600)) }
        radio.engine.makeRadio = { [unowned self] in
            let up = CatchUpAirRadio(label: label, air: air)
            ups.append(up)
            return up
        }
        radio.onCaughtUp = { [weak self] member, _ in self?.caughtUp.append(member) }
        radio.onLearned = { [weak self] in self?.learned += 1 }
        self.radio = radio
        return radio
    }

    func close() { radio = nil }

    /// Lets time pass on this phone.
    func pass(_ time: TimeInterval) {
        date += time
        seconds += time
        radio?.tick()
    }

    var up: CatchUpAirRadio? { ups.last }
    /// What is on the air of this phone now.
    var codes: Set<String> { up?.records.last?.codes ?? [] }
}

/// A household of such phones with real sessions, boards and desks, or only their identities and lists.
@MainActor
final class CatchUpHome {
    let air = CatchUpAir()
    private(set) var phones: [CatchUpPhone] = []
    var household = HouseholdID.random()
    /// The phones that say they are iPhones; set before they are opened.
    var iPhones: Set<String> = []
    private(set) var sessions: [String: HouseholdSession] = [:]
    private(set) var desks: [String: HouseholdTodayDesk] = [:]
    private(set) var gates: [String: HouseholdRunGate] = [:]
    private(set) var members: [String: HouseholdMemberID] = [:]
    let cloud = HouseholdFakeCloud()

    func phone(_ label: String) throws -> CatchUpPhone {
        let phone = try CatchUpPhone(label, on: air)
        phones.append(phone)
        return phone
    }

    func forget() {
        for phone in phones {
            phone.radio?.stop()
            phone.close()
            phone.forget()
        }
    }

    /// The first founds a household and puts the others in; "sam/ipad" is a further device of "sam", put in by
    /// Sam's own phone. At the end everybody has heard of everybody.
    func live(_ labels: [String]) async throws {
        for label in labels {
            let phone = try self.phone(label)
            let identity = try adapter(phone)
            if sessions.isEmpty {
                let draft = try HouseholdFoundingDraft(keys: phone.keys, access: Data(label.utf8), now: phone.date)
                let replica = try await identity.found(draft)
                household = replica.household
                open(label, phone, identity, replica, draft.member)
            } else {
                try await join(label, phone, identity)
            }
        }
        var statements: [Data] = []
        for session in sessions.values { statements += await session.replica.roster.statements.values.map(\.row.bytes) }
        for session in sessions.values { _ = await session.takeInPerson(statements, now: CatchUpPhone.start + 60) }
    }

    private func adapter(_ phone: CatchUpPhone) throws -> HouseholdProximityIdentity {
        guard let identity = HouseholdProximityIdentity(identity: phone.identity) else { throw HouseholdCryptoError.identityUnavailable }
        return identity
    }

    private func join(_ label: String, _ phone: CatchUpPhone, _ identity: HouseholdProximityIdentity) async throws {
        let owner = label.split(separator: "/").first.map(String.init) ?? label
        guard let hostLabel = label.contains("/") ? owner : phones.first?.label, let host = sessions[hostLabel] else { return }
        let member = label.contains("/") ? members[owner] ?? .random() : HouseholdMemberID(firstPhone: phone.keys.signing)
        var replica = try HouseholdReplica(joining: await host.replica.handover(), me: member, device: phone.keys, now: phone.date)
        let at = phone.date + 1
        let request = try await host.edit { try $0.makeAddRequest(member: member, keys: phone.keys, access: nil, now: at) }
        let statement = try await host.completeAdd(request, consent: try await identity.consent(to: request))
        replica.take(handedOver: [statement.bytes], now: at)
        open(label, phone, identity, replica, member)
    }

    private func open(_ label: String, _ phone: CatchUpPhone, _ identity: HouseholdProximityIdentity, _ replica: HouseholdReplica,
                      _ member: HouseholdMemberID) {
        let gate = HouseholdRunGate()
        gate.open()
        let session = HouseholdSession(replica: replica, identity: identity,
                                       transport: HouseholdFakeTransport(cloud: cloud, member: member.bytes, client: label), gate: gate)
        let board = HouseholdTodayBoard(household: replica.household, me: member, device: phone.keys.signing)
        let desk = HouseholdTodayDesk(board: board, session: session, store: HouseholdTodayMemoryStore(), isPhone: iPhones.contains(label), mayRun: { gate.mayRun })
        sessions[label] = session
        gates[label] = gate
        desks[label] = desk
        members[label] = member
        phone.open(household, desk)
    }

    func the(_ label: String) -> CatchUpPhone {
        guard let phone = phones.first(where: { $0.label == label }) else { preconditionFailure("no phone \(label)") }
        return phone
    }

    /// `label` puts a dish on the table.
    @discardableResult
    func cook(_ label: String, bytes: Int = 10) async throws -> HouseholdItemID {
        let item = HouseholdItemID.random()
        let now = the(label).date
        _ = try await desks[label]?.put(.dish, item: item, body: Data(count: bytes), keepUntil: now + 86_400, now: now)
        return item
    }

    func items(_ label: String) async -> Set<HouseholdItemID> {
        Set(await desks[label]?.board.held.values.map(\.row.header.item) ?? [])
    }

    /// Lets time pass for everybody, and what follows from it happen.
    func pass(_ time: TimeInterval) async {
        for phone in phones { phone.pass(time) }
        await letThingsHappen()
    }

    /// Nobody is connected to anybody.
    var isQuiet: Bool { phones.allSatisfy { $0.radio?.connections.isEmpty ?? true } && air.openEnds == 0 }
}
