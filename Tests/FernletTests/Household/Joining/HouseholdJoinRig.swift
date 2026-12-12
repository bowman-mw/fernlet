import CryptoKit
import FernletConnections
import FernletCrypto
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
@testable import FernletHousehold
@testable import FernletSocial
@testable import ProximityKit

/// One simulated phone in a hangout: a real ProximityKit identity on a keychain service of its own, the household
/// identity adapter over it, a joining exchange whose seams the rig drives, and what the exchange told the app.
@MainActor
final class JoinPhone {
    let name: String
    let keychainService: String
    let identityService: IdentityService
    let identity: HouseholdProximityIdentity
    let exchange: HouseholdJoiningExchange
    /// The household this phone is in (the host's, or one made over a joined replica).
    var session: HouseholdSession?
    /// What this phone's `prepareShelf` answers (its way in); nil joins without one.
    var wayIn: Data?
    /// Whether the app answers "in a household" whatever `session` says.
    var saysInAHousehold = false

    var asked: [HouseholdJoinIncomingAsk] = []
    var endedAsks: [UUID] = []
    var joined: HouseholdReplica?
    var statuses: [String: HouseholdJoinStatus] = [:]
    var refusals: [HouseholdJoinRefusal] = []
    var sent: [HouseholdJoinPayload] = []

    var fingerprint: String { IdentityService.fingerprint(of: identity.keys.signing) }
    var member: HouseholdMemberID { HouseholdMemberID(firstPhone: identity.keys.signing) }

    init(name: String, rig: JoinRig) throws {
        self.name = name
        keychainService = "com.fernlet.identity.test.household-join.\(UUID().uuidString)"
        identityService = IdentityService(namespace: .fernlet, keychainService: keychainService)
        try identityService.ensureProvisioned()
        guard let identity = HouseholdProximityIdentity(identity: identityService) else {
            throw HouseholdCryptoError.identityUnavailable
        }
        self.identity = identity
        exchange = HouseholdJoiningExchange(
            links: { [weak rig] in rig?.links(of: name) ?? [] },
            deliver: { [weak rig] link, payload in rig?.deliver(payload, from: name, to: link) },
            spawn: { work in Task { await work() } },
            identity: { identity },
            now: { [weak rig] in rig?.clock ?? Date() })
        wire()
    }

    /// The app's closures, as the app would wire them, writing down what they were told.
    private func wire() {
        exchange.isEnabledProvider = { true }
        exchange.accountsMatch = { lhs, rhs in lhs != nil && lhs == rhs }
        exchange.isInAHouseholdProvider = { [weak self] in
            guard let self else { return true }
            return self.saysInAHousehold || self.session != nil
        }
        exchange.sessionForYes = { [weak self] _, _, _ in self?.session }
        exchange.prepareShelf = { [weak self] _ in self?.wayIn }
        exchange.onAsked = { [weak self] incoming in self?.asked.append(incoming) }
        exchange.onAskEnded = { [weak self] id, _ in self?.endedAsks.append(id) }
        exchange.onJoined = { [weak self] _, _, replica in self?.joined = replica }
        exchange.onStatus = { [weak self] _, fingerprint, status in self?.statuses[fingerprint.lowercased()] = status }
        exchange.onRefused = { [weak self] _, _, refusal in self?.refusals.append(refusal) }
        exchange.onSendForTesting = { [weak self] _, payload in self?.sent.append(payload) }
    }

    /// How many messages of `kind` this phone sent.
    func sentCount(_ kind: HouseholdJoinPayload.Kind) -> Int { sent.filter { $0.kind == kind }.count }

    /// This phone as the peer it is to everyone it is linked to: its verified keys and fingerprint.
    var peerIdentity: ProximityCoordinator.PeerIdentity {
        ProximityCoordinator.PeerIdentity(
            id: UUID(), displayName: name, signingPublicKey: identity.keys.signing,
            keyAgreementPublicKey: identity.keys.agreement, fingerprint: fingerprint, rangingMode: .rssi,
            firstSeenAt: Date(timeIntervalSince1970: 1_800_000_000),
            capabilities: [ProximityCapability.household.rawValue])
    }

    /// This phone as a link.
    var link: HouseholdJoinLink {
        HouseholdJoinLink(fingerprint: fingerprint, signingKey: identity.keys.signing, agreementKey: identity.keys.agreement)
    }
}

/// A hangout of simulated phones: who is linked to whom directly, the one clock, the fake iCloud the households
/// write to, and the radio between phones: every message is encoded, may be changed in flight, and is delivered
/// later through the receiving exchange's own door (the gate and the decode).
@MainActor
final class JoinRig {
    let cloud = HouseholdFakeCloud()
    var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private(set) var phones: [String: JoinPhone] = [:]
    /// Undirected direct links, as "a|b" with the names sorted.
    private var linked: Set<String> = []
    /// Changes a message in flight (a tampering radio); nil delivers it as sent.
    var tamper: ((HouseholdJoinPayload) -> HouseholdJoinPayload)?
    /// Every message delivered, oldest first, with its sender and recipient.
    private(set) var delivered: [(from: String, to: String, payload: HouseholdJoinPayload)] = []

    /// A phone named `name`.
    @discardableResult
    func phone(_ name: String) throws -> JoinPhone {
        if let phone = phones[name] { return phone }
        let phone = try JoinPhone(name: name, rig: self)
        phones[name] = phone
        return phone
    }

    /// The phone named `name`, which must exist.
    func the(_ name: String) -> JoinPhone {
        guard let phone = phones[name] else { preconditionFailure("no phone \(name)") }
        return phone
    }

    /// Links `a` and `b` directly.
    func link(_ a: String, _ b: String) { linked.insert(Self.pair(a, b)) }

    /// Unlinks `a` and `b` (out of reach, or one blocked the other: the gate drops them both ways).
    func unlink(_ a: String, _ b: String) { linked.remove(Self.pair(a, b)) }

    private static func pair(_ a: String, _ b: String) -> String { [a, b].sorted().joined(separator: "|") }

    /// The links `name` has now.
    func links(of name: String) -> [HouseholdJoinLink] {
        phones.values.filter { $0.name != name && linked.contains(Self.pair(name, $0.name)) }
            .sorted { $0.name < $1.name }.map(\.link)
    }

    /// The radio: `payload` from `sender` to the phone `link` names, encoded, changed by ``tamper``, and handed
    /// to that phone's exchange later through its door.
    func deliver(_ payload: HouseholdJoinPayload, from sender: String, to link: HouseholdJoinLink) {
        guard let target = phones.values.first(where: { $0.fingerprint == link.fingerprint }),
              let senderPhone = phones[sender] else { return }
        let changed = tamper?(payload) ?? payload
        guard let bytes = try? JSONEncoder().encode(changed) else { return }
        delivered.append((sender, target.name, changed))
        let peer = senderPhone.peerIdentity
        Task { @MainActor in target.exchange.receive(bytes, from: peer) }
    }

    /// Hands `payload` to `recipient` again, as if `sender` sent it (a replay).
    func replay(_ payload: HouseholdJoinPayload, from sender: String, to recipient: String) {
        guard let bytes = try? JSONEncoder().encode(payload) else { return }
        the(recipient).exchange.receive(bytes, from: the(sender).peerIdentity)
    }

    /// The last message of `kind` delivered from `sender`.
    func lastDelivered(_ kind: HouseholdJoinPayload.Kind, from sender: String) -> HouseholdJoinPayload? {
        delivered.last { $0.from == sender && $0.payload.kind == kind }?.payload
    }

    /// Waits until `condition` holds, or about ten seconds. Whether it held.
    @discardableResult
    func settle(_ condition: () -> Bool) async -> Bool {
        // R2: bounded by 2,000 waits of 5 ms.
        for _ in 0 ..< 2_000 {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return condition()
    }

    /// Lets every message in flight land (a quiet period), for checks that something did NOT happen.
    func quiesce() async {
        // R2: bounded by 40 waits of 5 ms.
        for _ in 0 ..< 40 { try? await Task.sleep(nanoseconds: 5_000_000) }
    }

    /// Founds a household on `name`'s phone, its account `account`.
    @discardableResult
    func found(_ name: String, account: String) async throws -> HouseholdSession {
        let phone = the(name)
        let draft = try HouseholdFoundingDraft(keys: phone.identity.keys, access: Data(account.utf8), now: clock)
        let replica = try await phone.identity.found(draft)
        let session = makeSession(replica, for: phone)
        phone.session = session
        return session
    }

    /// A session over `replica` on `phone`, writing to the fake iCloud.
    func makeSession(_ replica: HouseholdReplica, for phone: JoinPhone) -> HouseholdSession {
        let transport = HouseholdFakeTransport(cloud: cloud, member: replica.me.bytes, client: phone.name)
        return HouseholdSession(replica: replica, identity: phone.identity, transport: transport)
    }

    /// An ask from `host`'s phone, as its household stands: Maple Street, sharing most meals.
    func ask(from host: String, asMember: HouseholdJoinMember? = nil) -> HouseholdJoinAsk {
        HouseholdJoinAsk(householdName: "Maple Street", host: HouseholdJoinPerson(name: host, look: nil),
                         residents: [HouseholdJoinPerson(name: host, look: Data([1, 2, 3]))], alsoAsked: [],
                         sharing: .mostMeals, asMember: asMember)
    }

    /// Forgets every phone's keychain rows.
    func forget() {
        // R2: bounded by the rig's phones.
        for phone in phones.values { KeychainItem.deleteAll(service: phone.keychainService) }
    }
}

/// Adds a phone straight through the core (no hangout): the test identity's consent to the host's request.
func coreAdd(_ person: TestHouseholdIdentity, as member: HouseholdMemberID? = nil, to session: HouseholdSession,
             account: String, at now: Date) async throws {
    let member = member ?? HouseholdMemberID(firstPhone: person.keys.signing)
    let keys = person.keys
    let request = try await session.edit { replica in
        try replica.makeAddRequest(member: member, keys: keys, access: Data(account.utf8), now: now)
    }
    let consent = try await person.consent(to: request)
    _ = try await session.completeAdd(request, consent: consent)
}
