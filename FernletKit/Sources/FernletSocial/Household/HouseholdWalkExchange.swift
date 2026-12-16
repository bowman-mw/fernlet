// HouseholdWalkExchange.swift
// FernletSocial/Household
//
// Household step 4c, "walks together" (Household-4c-Walks-Build-Design-2026-12-15, sections 1 and 2): the hangout
// half. A walker's phone offers its walk to each person it is linked to directly, at the start and to anyone who
// links later within the first 15 minutes; says it is over at the end (or when it is full); and hears who joined.
// A finder's phone keeps the offers it was sent (at most eight, one per slot) until the walk is over, the walker's
// slot goes, the hangout ends, 15 minutes pass from the start, or the app clears them (a decoy, a wipe), and sends a
// join to the one walker it joins.
//
//   walker                                  finder
//   offer(walk:startedAt:) ── offer ──────▶ offers, onChanged
//   (a link made later, within 15 min) ─ offer ─▶
//                          ◀──── join ──── join(_:)
//   onJoined(name, key, walk)
//   over(walk:) ──────────── over ───────▶ offer dropped, onChanged
//
// Who: only someone linked directly (the mesh gate in `+Mesh.swift`: a committed, verified slot this phone has not
// blocked; never someone reached through another phone), and only when the app's `mayTalk` says yes for their key
// and fingerprint (not a blocked friend or household member, not one of this person's own devices, not in a decoy,
// the household gate open). Both ways: an offer is never sent to such a peer, and their messages are dropped.

import Foundation

/// The walks-together exchange in a hangout, both sides: the walk this phone offers and who joined it, and the walks
/// it was offered.
///
/// Built by the mesh composition (``FernletMeshFeatures/householdWalks``) over its mesh; the app sets ``mayTalk``,
/// ``onJoined`` and ``onChanged`` and calls ``offer(walk:startedAt:)``, ``over(walk:)``, ``join(_:)``, ``sweep()``
/// and ``clear()``. It keeps nothing on disk. `@MainActor`, like the mesh. Bounded (Power of 10): at most
/// ``maxOffers`` offers, ``maxLinksRead`` links read per send and ``maxJoinersRemembered`` joiners per walk.
@MainActor
public final class HouseholdWalkExchange {

    /// How long an offer lives, from the walk's start: 15 minutes. Also how long a walk is offered to a late link.
    public static let offerLifetime: TimeInterval = 15 * 60
    /// The most offers this phone keeps (up to 8 together).
    public static let maxOffers = 8
    /// The most links read for one send (the mesh's own slot cap is far lower).
    static let maxLinksRead = 32
    /// The most joiners one walk remembers, so each is told once (a walker takes seven).
    static let maxJoinersRemembered = 16

    // MARK: The app's

    /// Whether this phone may talk walks with a peer, by its verified signing key and fingerprint (the app: not a
    /// blocked friend or household member, not one of this person's own devices, not a decoy, the household gate
    /// open). Asked before every send and for every message received. No until the app sets it.
    public var mayTalk: (_ signingKey: Data, _ fingerprint: String?) -> Bool = { _, _ in false }
    /// Someone joined this phone's open walk: their name as the hangout shows it, their signing key and the walk id.
    /// Told once per person per walk.
    public var onJoined: ((_ name: String, _ signingKey: Data, _ walk: String) -> Void)?
    /// ``offers`` changed.
    public var onChanged: (() -> Void)?

    #if DEBUG
    /// Test seam: every message this exchange sends, with the recipient's slot. Debug builds only.
    var onSendForTesting: ((UUID, HouseholdWalkMessage) -> Void)?
    #endif

    // MARK: Seams

    /// The people this phone is linked to directly now, through the gate.
    private let links: () -> [HouseholdWalkLink]
    /// Sends one message to one link, sealed.
    private let deliver: (HouseholdWalkLink, HouseholdWalkMessage) -> Void
    /// The clock.
    private let now: () -> Date

    // MARK: State

    /// The walks offered to this phone, oldest first, one per slot, at most ``maxOffers``.
    private var held: [HouseholdWalkHangoutOffer] = []
    /// This phone's own open walk: its id and start; nil when none is offered.
    private var ownWalk: (walk: String, startedAt: Date)?
    /// The signing keys already told to the app as having joined ``ownWalk``.
    private var joiners: [Data] = []

    /// An exchange over its seams: the composition's goes through `init(mesh:meshHost:)`.
    ///
    /// - Parameters:
    ///   - links: The people linked directly now, through the gate.
    ///   - deliver: Sends one message, sealed.
    ///   - now: The clock.
    init(links: @escaping () -> [HouseholdWalkLink], deliver: @escaping (HouseholdWalkLink, HouseholdWalkMessage) -> Void,
         now: @escaping () -> Date) {
        self.links = links
        self.deliver = deliver
        self.now = now
    }

    // MARK: - Offers made to this phone

    /// The walks offered to this phone that are still open now: less than 15 minutes from their start, oldest first.
    public var offers: [HouseholdWalkHangoutOffer] {
        let instant = now()
        return held.filter { Self.isFresh($0.startedAt, at: instant) }
    }

    /// Drops the offers 15 minutes past their start; tells ``onChanged`` when any went.
    public func sweep() {
        let instant = now()
        let before = held.count
        held.removeAll { !Self.isFresh($0.startedAt, at: instant) }
        if held.count != before { onChanged?() }
    }

    /// Joins `offer`'s walk: sends the join to that walker's slot when the offer is still open, the walker is still
    /// linked by the same key and ``mayTalk`` says yes. Whether it was sent.
    @discardableResult
    public func join(_ offer: HouseholdWalkHangoutOffer) -> Bool {
        sweep()
        guard held.contains(offer), let link = currentLinks().first(where: { $0.slotID == offer.slotID }),
              link.signingKey == offer.signingKey, mayTalk(link.signingKey, link.fingerprint),
              let message = HouseholdWalkMessage(kind: .join, walk: offer.walk, startedAt: offer.startedAt) else {
            return false
        }
        send(message, to: link)
        return true
    }

    /// Forgets every offer and this phone's own walk (a decoy began or ended, a wipe, the household gate closed);
    /// tells ``onChanged`` when an offer went. Sends nothing.
    public func clear() {
        let hadOffers = !held.isEmpty
        held.removeAll()
        ownWalk = nil
        joiners.removeAll()
        if hadOffers { onChanged?() }
    }

    // MARK: - This phone's own walk

    /// Offers this phone's walk `walk` (32 hex characters), started at `startedAt`, to every person linked directly
    /// now whom ``mayTalk`` lets through, and remembers it so a person who links later within 15 minutes of the
    /// start is offered it too. A walk 15 minutes old or older, or a malformed id, is offered to nobody. How many it
    /// was sent to.
    @discardableResult
    public func offer(walk: String, startedAt: Date) -> Int {
        let id = walk.lowercased()
        guard Self.isFresh(startedAt, at: now()),
              let message = HouseholdWalkMessage(kind: .offer, walk: id, startedAt: startedAt) else { return 0 }
        if ownWalk?.walk != id { joiners.removeAll() }
        ownWalk = (id, startedAt)
        var sent = 0
        // R2: bounded by the links read (maxLinksRead).
        for link in currentLinks() where mayTalk(link.signingKey, link.fingerprint) {
            send(message, to: link)
            sent += 1
        }
        return sent
    }

    /// This phone's walk `walk` is over (ended, or full): every person linked directly whom ``mayTalk`` lets through
    /// is told, and it is no longer offered to anyone linking later. A walk that is not this phone's open one sends
    /// nothing. How many it was sent to.
    @discardableResult
    public func over(walk: String) -> Int {
        let id = walk.lowercased()
        guard let open = ownWalk, open.walk == id,
              let message = HouseholdWalkMessage(kind: .over, walk: id, startedAt: open.startedAt) else { return 0 }
        ownWalk = nil
        joiners.removeAll()
        var sent = 0
        // R2: bounded by the links read (maxLinksRead).
        for link in currentLinks() where mayTalk(link.signingKey, link.fingerprint) {
            send(message, to: link)
            sent += 1
        }
        return sent
    }

    // MARK: - The hangout's moments (the composition's)

    /// A person linked directly (a slot committed): offered this phone's walk when it is open, less than 15 minutes
    /// old, and ``mayTalk`` lets them through.
    ///
    /// - Parameter link: The link just made.
    func linked(_ link: HouseholdWalkLink) {
        guard let open = ownWalk, Self.isFresh(open.startedAt, at: now()), mayTalk(link.signingKey, link.fingerprint),
              let message = HouseholdWalkMessage(kind: .offer, walk: open.walk, startedAt: open.startedAt) else { return }
        send(message, to: link)
    }

    /// A slot was dropped: its walker's offer goes.
    ///
    /// - Parameter slotID: The dropped slot.
    func slotLeft(_ slotID: UUID) {
        let before = held.count
        held.removeAll { $0.slotID == slotID }
        if held.count != before { onChanged?() }
    }

    /// The hangout ended: every offer goes. This phone's own walk stays open, for a hangout within its 15 minutes.
    func sessionEnded() {
        let hadOffers = !held.isEmpty
        held.removeAll()
        if hadOffers { onChanged?() }
    }

    // MARK: - Receiving

    /// One received body from the peer with `signingKey` and `fingerprint`: dropped unless the peer is linked
    /// directly now by that key, ``mayTalk`` says yes and the body is a well-formed message; then by kind.
    ///
    /// - Parameters:
    ///   - plaintext: The opened body.
    ///   - signingKey: The sender's verified signing key.
    ///   - fingerprint: The sender's verified fingerprint.
    func receive(_ plaintext: Data, signingKey: Data, fingerprint: String) {
        guard let link = currentLinks().first(where: {
                  $0.signingKey == signingKey && $0.fingerprint.caseInsensitiveCompare(fingerprint) == .orderedSame
              }),
              mayTalk(link.signingKey, link.fingerprint),
              let message = HouseholdWalkMessage.decoded(from: plaintext) else { return }
        switch message.kind {
        case .offer: received(offer: message, from: link)
        case .over: receivedOver(message, from: link)
        case .join: receivedJoin(message, from: link)
        }
    }

    /// An offer: kept (in place of the slot's earlier one) while less than 15 minutes old by this phone's clock, the
    /// start capped at now; a new slot's offer is refused when ``maxOffers`` are held. The same walk offered again keeps
    /// its first start, so a re-sent offer never makes it "Just started" again.
    private func received(offer message: HouseholdWalkMessage, from link: HouseholdWalkLink) {
        let instant = now()
        held.removeAll { !Self.isFresh($0.startedAt, at: instant) }
        let earlier = held.first { $0.slotID == link.slotID && $0.walk == message.walk }?.startedAt
        let startedAt = min(earlier ?? message.startedAt, message.startedAt, instant)
        guard Self.isFresh(startedAt, at: instant) else { return }
        let offer = HouseholdWalkHangoutOffer(slotID: link.slotID, signingKey: link.signingKey, name: link.name,
                                              walk: message.walk, startedAt: startedAt)
        if let index = held.firstIndex(where: { $0.slotID == link.slotID }) {
            held[index] = offer
        } else {
            guard held.count < Self.maxOffers else { return }
            held.append(offer)
        }
        onChanged?()
    }

    /// An over: that slot's offer of that walk goes.
    private func receivedOver(_ message: HouseholdWalkMessage, from link: HouseholdWalkLink) {
        let before = held.count
        held.removeAll { $0.slotID == link.slotID && $0.walk == message.walk }
        if held.count != before { onChanged?() }
    }

    /// A join of this phone's open walk, less than 15 minutes from its start: the app is told once per person.
    private func receivedJoin(_ message: HouseholdWalkMessage, from link: HouseholdWalkLink) {
        guard let open = ownWalk, open.walk == message.walk, Self.isFresh(open.startedAt, at: now()),
              !joiners.contains(link.signingKey),
              joiners.count < Self.maxJoinersRemembered else { return }
        joiners.append(link.signingKey)
        onJoined?(link.name, link.signingKey, open.walk)
    }

    // MARK: - Helpers

    /// The links now, at most ``maxLinksRead``.
    private func currentLinks() -> ArraySlice<HouseholdWalkLink> {
        links().prefix(Self.maxLinksRead)
    }

    /// Sends `message` to `link`.
    private func send(_ message: HouseholdWalkMessage, to link: HouseholdWalkLink) {
        #if DEBUG
        onSendForTesting?(link.slotID, message)
        #endif
        deliver(link, message)
    }

    /// Whether a walk that started at `startedAt` is less than 15 minutes old at `instant`.
    static func isFresh(_ startedAt: Date, at instant: Date) -> Bool {
        instant.timeIntervalSince(startedAt) < offerLifetime
    }
}
