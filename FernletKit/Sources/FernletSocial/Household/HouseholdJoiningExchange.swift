// HouseholdJoiningExchange.swift
// FernletSocial/Household
//
// Household step 2c, part 2: joining a household in person, over the hangout mesh (plan section 4, "Joining, in a
// hangout", steps 1 to 5; step 6, what to put in, is 2d's). One object plays both sides: the host's phone asks the
// people it picks and adds whoever says yes; an asked phone shows the ask, answers, and joins.
//
//   host                                     asked
//   ask(…) ───────────── ask ──────────────▶ onAsked            (already in one: told here only, no answer)
//                       ◀──── answer ──────── answer(…)          (yes: name, look, account mark)
//   sessionForYes (founds at the first yes)
//   ───────────────── handover ────────────▶ replica made, the host checked in it, prepareShelf
//                       ◀──── ready ───────── the way in to the new shelf
//   makeAddRequest (a new device: prepareReplacingAdd, the old devices' take-outs signed and held, not kept)
//   ───────────────── request ─────────────▶ the consent written here and signed
//                       ◀──── consent ───────
//   completeAdd (or completeReplacingAdd: the take-outs kept with it), onStatus(.joined)
//   ───────────────── added ───────────────▶ take, onJoined
//
// Who: only someone this phone is linked to directly, committed and verified, not blocked, who advertises the
// `household` capability (`links`, the mesh's gate in `+Mesh.swift`): anyone in the hangout whose phone is linked to
// yours (the owner's pick), not only kept friends. Every message both ways goes through that gate.
// What the asker learns: Joined or Not yet, never a no and never "in another household".
// Ends: the hangout ends (`endAll`), the asker stops (`stopAsking`), or five minutes pass (`sweep`, run at every
// message and call). Each step is taken once: a message for any other step is a replay and is dropped.

import FernletCrypto
import FernletFoundation
import FernletHousehold
import Foundation
import ProximityKit

/// A household's joining in a hangout, both sides of it: the asks this phone sends and the people it adds, and
/// the asks it is sent and the household it joins.
///
/// Built by the mesh composition (``FernletMeshFeatures/household``) over its mesh and identity; the app wires the
/// closures below as it wires ``RoadTripExchange``'s and calls ``ask(_:to:)``, ``stopAsking(_:)``,
/// ``answer(_:joins:as:account:)``, ``sweep()`` and ``endAll()``. It keeps nothing on disk: an ask lives for five
/// minutes at most, in memory, and the joined replica is handed to the app (``onJoined``), which keeps it.
/// `@MainActor`, like the mesh; the work that takes time (the replica, the session, the shelf, the signatures)
/// runs in tasks it spawns through the host's pinning helper and comes back here between steps.
@MainActor
public final class HouseholdJoiningExchange {

    /// How long an ask lives, from when it was sent or came: five minutes.
    public static let askLifetime: TimeInterval = 5 * 60
    /// The least time between two asks taken from one host: a second within it is dropped.
    static let askInterval: TimeInterval = 20
    /// The most ask rounds this phone keeps open as the host.
    static let maxRounds = 4
    /// The most asks this phone keeps open as the person asked.
    static let maxGuests = 8
    /// How many ended asks are remembered, so a replayed one is dropped.
    static let maxRemembered = 64

    // MARK: The app's

    /// Whether joining may run at all (the app: switched on, not a decoy, not paused by age); nil means no.
    public var isEnabledProvider: (() -> Bool)?
    /// The household a yes is added to, made at the first yes when there is none yet ("Maple Street starts with
    /// the first yes"); nil refuses the yes. Two yeses can ask at once, the second while the first is still making
    /// it: both must get the same household.
    public var sessionForYes: (@MainActor (_ askID: UUID, _ fingerprint: String,
                                           _ person: HouseholdJoinPerson) async -> HouseholdSession?)?
    /// Whether two ways in name one iCloud account (the app: `HouseholdCloudWayIn.isSameAccount`). Nil refuses
    /// every join: an account that cannot be compared is never let in. A person with neither an account mark nor
    /// a way in has no iCloud and is let in (owner's answer 5); the app gives the same closure to the session it
    /// makes over the joined replica, which compares the way in that person announces later.
    public var accountsMatch: ((_ lhs: Data?, _ rhs: Data?) -> Bool)?
    /// A person asked moved to Joined (the host's "Asked Rae and Sam" screen); everyone else is Not yet.
    public var onStatus: ((_ askID: UUID, _ fingerprint: String, _ status: HouseholdJoinStatus) -> Void)?
    /// This phone could not add a person who said yes (the host's own prompts); they see the ask end.
    public var onRefused: ((_ askID: UUID, _ fingerprint: String, _ refusal: HouseholdJoinRefusal) -> Void)?
    /// Whether this phone is in a household already; nil counts as yes (an unwired phone joins nothing). Asked when an
    /// ask comes and again at every step of a yes up to its signature: one begun here meanwhile ends the joining.
    public var isInAHouseholdProvider: (() -> Bool)?
    /// An ask came (the ask dialog, or "You're in Cedar House" when ``HouseholdJoinIncomingAsk/isInAnotherHousehold``).
    public var onAsked: ((HouseholdJoinIncomingAsk) -> Void)?
    /// An ask this phone was shown ended without joining: the asker stopped, the hangout ended, five minutes
    /// passed, or the household could not take this phone.
    public var onAskEnded: ((_ askID: UUID, _ fingerprint: String) -> Void)?
    /// Makes this person's empty shelf for the household just handed over and returns its way in (the app:
    /// `transport.prepareShelf(replica.ownZoneNames)`); nil, or no closure, joins without one.
    public var prepareShelf: (@MainActor (HouseholdReplica) async -> Data?)?
    /// Waits, a bounded time, until the roster says how this phone's own shelf is reached (the app, after founding: the
    /// shelf is made by the first refresh). A statement signed before that would hand the newcomer no way to it.
    public var untilOwnShelfIsLinked: (@MainActor () async -> Void)?
    /// This phone is in: the replica, with the household, its keys, its roster and what was handed over, for the
    /// app to keep and run a session over.
    public var onJoined: ((_ askID: UUID, _ fingerprint: String, _ replica: HouseholdReplica) -> Void)?

    #if DEBUG
    /// Test seam: every message this exchange sends, with the recipient's fingerprint. Debug builds only.
    var onSendForTesting: ((String, HouseholdJoinPayload) -> Void)?
    #endif

    // MARK: Seams

    /// The people this phone is linked to directly now, through the gate.
    let links: () -> [HouseholdJoinLink]
    /// Sends one message to one link, sealed.
    private let deliver: (HouseholdJoinLink, HouseholdJoinPayload) -> Void
    /// Runs one piece of async work (the host's pinning helper in the app).
    private let spawn: (@escaping @MainActor () async -> Void) -> Void
    /// This phone's household identity, or nil while it has none.
    private let identity: () -> (any HouseholdDeviceIdentity)?
    /// The clock.
    let now: () -> Date

    // MARK: State

    /// The rounds this phone asked, by id.
    var rounds: [UUID: HouseholdJoinRound] = [:]
    /// The asks this phone was sent, by id.
    var guests: [UUID: HouseholdJoinGuest] = [:]
    /// When an ask was last taken from each host, by lowercased fingerprint.
    private var lastAskFrom: [String: Date] = [:]
    /// Asks that ended, oldest first, so a replayed one is dropped.
    private var ended: [UUID] = []

    /// An exchange over its seams: the composition's goes through ``init(mesh:meshHost:identity:)``.
    ///
    /// - Parameters:
    ///   - links: The people linked directly now, through the gate.
    ///   - deliver: Sends one message, sealed.
    ///   - spawn: Runs async work.
    ///   - identity: This phone's household identity.
    ///   - now: The clock.
    init(links: @escaping () -> [HouseholdJoinLink], deliver: @escaping (HouseholdJoinLink, HouseholdJoinPayload) -> Void,
         spawn: @escaping (@escaping @MainActor () async -> Void) -> Void,
         identity: @escaping () -> (any HouseholdDeviceIdentity)?, now: @escaping () -> Date = Date.init) {
        self.links = links
        self.deliver = deliver
        self.spawn = spawn
        self.identity = identity
        self.now = now
    }

    // MARK: - Both sides

    /// Whether joining may run now.
    var isEnabled: Bool { isEnabledProvider?() == true }

    /// The people an ask can reach now: the verified fingerprints of everyone linked directly.
    public func reachablePeople() -> [String] {
        guard isEnabled else { return [] }
        return links().map(\.fingerprint)
    }

    /// One received body from `peer`, through the gate: joining is on, `peer` is linked directly now with the keys
    /// it was verified with, and the body is well formed within its bound.
    ///
    /// - Parameters:
    ///   - plaintext: The opened body.
    ///   - peer: The transport-verified sender.
    func receive(_ plaintext: Data, from peer: ProximityCoordinator.PeerIdentity) {
        guard isEnabled else { return }
        guard let link = link(for: peer.fingerprint), link.signingKey == peer.signingPublicKey,
              link.agreementKey == peer.keyAgreementPublicKey else {
            FernletAuditLog.log("mesh.household.droppedUnlinkedSender")
            return
        }
        guard let payload = HouseholdJoinPayload.decoded(from: plaintext) else {
            FernletAuditLog.log("mesh.household.droppedMalformed")
            return
        }
        receive(payload, from: link)
    }

    /// One well-formed message from a linked person, to the side it is for.
    func receive(_ payload: HouseholdJoinPayload, from link: HouseholdJoinLink) {
        guard isEnabled else { return }
        sweep()
        if payload.kind.isFromHost {
            receiveAsGuest(payload, from: link)
        } else {
            receiveAsHost(payload, from: link)
        }
    }

    /// Ends every ask that has run out: the host's people still open are told, the asked phone's asks end.
    public func sweep() {
        let instant = now()
        // R2: bounded by the rounds kept (maxRounds).
        for round in rounds.values where instant.timeIntervalSince(round.startedAt) > Self.askLifetime {
            endRound(round.id, telling: true)
        }
        // R2: bounded by the asks kept (maxGuests).
        for guest in guests.values where instant.timeIntervalSince(guest.receivedAt) > Self.askLifetime {
            endGuest(guest.id, tell: true)
        }
    }

    /// The hangout ended, a decoy began or the household is being wiped: every ask ends here, nothing is sent (the
    /// links are gone), and the asked phone's open asks are reported ended.
    public func endAll() {
        let open = Array(guests.keys)
        rounds.removeAll()
        // R2: bounded by the asks kept (maxGuests).
        for id in open { endGuest(id, tell: true) }
        lastAskFrom.removeAll()
    }

    /// The link to `fingerprint` now, if any.
    func link(for fingerprint: String) -> HouseholdJoinLink? {
        links().first { IdentityService.fingerprintsMatch($0.fingerprint, fingerprint) }
    }

    /// Sends `payload` to `link` when it is still linked (and with the same keys). Whether it went.
    @discardableResult
    func send(_ payload: HouseholdJoinPayload, to link: HouseholdJoinLink) -> Bool {
        guard isEnabled, payload.isWellFormed, let current = self.link(for: link.fingerprint),
              current.signingKey == link.signingKey else { return false }
        #if DEBUG
        onSendForTesting?(current.fingerprint, payload)
        #endif
        deliver(current, payload)
        return true
    }

    /// Runs `work` through the spawn seam.
    func run(_ work: @escaping @MainActor () async -> Void) {
        spawn(work)
    }

    /// This phone's household identity now: the adapter over the composition's live identity, the one a
    /// `HouseholdSession` on this phone signs with. Nil while the identity holds no keys.
    public func deviceIdentity() -> (any HouseholdDeviceIdentity)? {
        identity()
    }

    /// Notes that `id` ended, so a replay of it is dropped.
    func remember(_ id: UUID) {
        if ended.count >= Self.maxRemembered { ended.removeFirst(ended.count - Self.maxRemembered + 1) }
        ended.append(id)
    }

    /// Whether `id` ended here before.
    func hasEnded(_ id: UUID) -> Bool { ended.contains(id) }

    /// Notes that an ask came from `link` now; false when one came from them within ``askInterval``.
    func takeAskClock(from link: HouseholdJoinLink) -> Bool {
        let instant = now()
        if let last = lastAskFrom[link.key], instant.timeIntervalSince(last) < Self.askInterval { return false }
        if lastAskFrom.count >= Self.maxRemembered { lastAskFrom.removeAll() }
        lastAskFrom[link.key] = instant
        return true
    }
}
