// HouseholdWalkExchangeTests.swift
// FernletTests/Household/Walks
//
// Household step 4c, the hangout half of walks together: the walk message's strict decode and bounds, and the
// exchange over fake links (as the joining exchange's tests drive theirs): who is offered a walk and who is heard
// (the app's `mayTalk`, both ways), when an offer goes (over, slot leave, session end, 15 minutes, clear), the
// eight-offer cap, a join only to the walker's slot, a late link offered the walk only within its 15 minutes, and the
// mesh gate (committed, verified, unblocked, no capability).

import Foundation
import Testing
import ProximityKit
@testable import FernletSocial

/// One fake hangout around one phone: the links it has now, the clock, and what it sent and was told.
@MainActor
final class WalkRig {
    var clock = Date(timeIntervalSince1970: 1_800_000_000)
    var links: [HouseholdWalkLink] = []
    /// Signing keys `mayTalk` refuses (blocked, own devices).
    var refused: Set<Data> = []
    private(set) var sent: [(slot: UUID, message: HouseholdWalkMessage)] = []
    private(set) var joined: [(name: String, key: Data, walk: String)] = []
    private(set) var changes = 0
    let exchange: HouseholdWalkExchange

    init() {
        var links: () -> [HouseholdWalkLink] = { [] }
        var deliver: (HouseholdWalkLink, HouseholdWalkMessage) -> Void = { _, _ in }
        var now: () -> Date = { Date() }
        exchange = HouseholdWalkExchange(links: { links() }, deliver: { deliver($0, $1) }, now: { now() })
        links = { [weak self] in self?.links ?? [] }
        deliver = { [weak self] link, message in self?.sent.append((link.slotID, message)) }
        now = { [weak self] in self?.clock ?? Date() }
        exchange.mayTalk = { [weak self] key, _ in !(self?.refused.contains(key) ?? true) }
        exchange.onJoined = { [weak self] name, key, walk in self?.joined.append((name, key, walk)) }
        exchange.onChanged = { [weak self] in self?.changes += 1 }
    }

    /// A link named `name` with a key of its own.
    @discardableResult
    func link(_ name: String) -> HouseholdWalkLink {
        let key = Data(name.utf8) + Data(repeating: 7, count: 32 - min(32, name.utf8.count))
        let link = HouseholdWalkLink(slotID: UUID(), signingKey: key, fingerprint: "fp-\(name)", name: name)
        links.append(link)
        return link
    }

    /// `message` received from `link`.
    func receive(_ message: HouseholdWalkMessage?, from link: HouseholdWalkLink) {
        guard let bytes = message?.encoded() else { return }
        exchange.receive(bytes, signingKey: link.signingKey, fingerprint: link.fingerprint)
    }

    /// Raw `text` received from `link`.
    func receive(raw text: String, from link: HouseholdWalkLink) {
        exchange.receive(Data(text.utf8), signingKey: link.signingKey, fingerprint: link.fingerprint)
    }

    /// The messages of `kind` sent, by slot.
    func sentSlots(_ kind: HouseholdWalkMessage.Kind) -> [UUID] { sent.filter { $0.message.kind == kind }.map(\.slot) }
}

@MainActor
struct HouseholdWalkExchangeTests {

    nonisolated static let walkA = String(repeating: "a", count: 32)
    nonisolated static let walkB = "0123456789abcdef0123456789abcdef"

    static func message(_ kind: HouseholdWalkMessage.Kind, _ walk: String = walkA, at start: Date) -> HouseholdWalkMessage? {
        HouseholdWalkMessage(kind: kind, walk: walk, startedAt: start)
    }

    // MARK: - The message

    /// A message round-trips, is the three keys only, and is far under 256 bytes.
    @Test func aMessageRoundTripsAsThreeKeys() throws {
        for kind in HouseholdWalkMessage.Kind.allCases {
            let message = try #require(HouseholdWalkMessage(kind: kind, walk: Self.walkB, startMilliseconds: 1_800_000_000_123))
            let bytes = try #require(message.encoded())
            #expect(bytes.count <= HouseholdWalkMessage.maxBytes)
            #expect(HouseholdWalkMessage.decoded(from: bytes) == message)
            let object = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            #expect(Set(object.keys) == ["k", "w", "s"])
        }
    }

    /// Anything but exactly `{k, w, s}` with a known kind, 32 lowercase hex and whole non-negative ms is refused.
    @Test func theDecodeRefusesEverythingElse() {
        let good = #"{"k":"offer","w":"\#(Self.walkB)","s":1800000000000}"#
        #expect(HouseholdWalkMessage.decoded(from: Data(good.utf8)) != nil)
        let bad = [
            #"{"k":"wave","w":"\#(Self.walkB)","s":1}"#, // unknown kind
            #"{"k":"OFFER","w":"\#(Self.walkB)","s":1}"#, // kinds are lowercase tokens
            #"{"k":"offer","w":"\#(Self.walkB.uppercased())","s":1}"#, // uppercase hex
            #"{"k":"offer","w":"0123456789abcdef0123456789abcdeg","s":1}"#, // not hex
            #"{"k":"offer","w":"0123456789abcdef0123456789abcde","s":1}"#, // 31 characters
            #"{"k":"offer","w":"0123456789abcdef0123456789abcdef0","s":1}"#, // 33 characters
            #"{"k":"offer","w":"\#(Self.walkB)","s":-1}"#, // negative start
            #"{"k":"offer","w":"\#(Self.walkB)","s":1.5}"#, // fraction
            #"{"k":"offer","w":"\#(Self.walkB)","s":"1"}"#, // a string start
            #"{"k":"offer","w":"\#(Self.walkB)","s":true}"#, // a Bool start
            #"{"k":"offer","w":"\#(Self.walkB)","s":1e30}"#, // past Int64
            #"{"k":"offer","w":"\#(Self.walkB)"}"#, // a key missing
            #"{"k":"offer","w":"\#(Self.walkB)","s":1,"n":"Mike"}"#, // an extra key
            #"["offer","\#(Self.walkB)",1]"#, // not an object
            ""
        ]
        for text in bad {
            #expect(HouseholdWalkMessage.decoded(from: Data(text.utf8)) == nil, "\(text)")
        }
        let padded = #"{"k":"offer","w":"\#(Self.walkB)","s":1}"# + String(repeating: " ", count: 256)
        #expect(HouseholdWalkMessage.decoded(from: Data(padded.utf8)) == nil, "over 256 bytes")
        #expect(HouseholdWalkMessage(kind: .offer, walk: "abc", startMilliseconds: 1) == nil)
        #expect(HouseholdWalkMessage(kind: .offer, walk: Self.walkB, startMilliseconds: -1) == nil)
    }

    // MARK: - Who is offered and heard

    /// A blocked person or one of my own devices (`mayTalk` false) is never sent an offer, an over, or a late offer,
    /// and nothing they send is taken.
    @Test func aPeerMayTalkRefusesIsNeverSentToOrHeard() throws {
        let rig = WalkRig()
        let rae = rig.link("rae"), own = rig.link("own")
        rig.refused = [own.signingKey]
        #expect(rig.exchange.offer(walk: Self.walkA, startedAt: rig.clock) == 1)
        #expect(rig.sentSlots(.offer) == [rae.slotID])
        let late = HouseholdWalkLink(slotID: UUID(), signingKey: own.signingKey, fingerprint: "fp-own2", name: "own")
        rig.exchange.linked(late)
        #expect(rig.exchange.over(walk: Self.walkA) == 1)
        #expect(!rig.sent.contains { $0.slot == own.slotID || $0.slot == late.slotID }, "never sent to")
        rig.receive(Self.message(.offer, Self.walkB, at: rig.clock), from: own)
        #expect(rig.exchange.offers.isEmpty, "an offer from them is dropped")
        _ = rig.exchange.offer(walk: Self.walkA, startedAt: rig.clock)
        rig.receive(Self.message(.join, at: rig.clock), from: own)
        #expect(rig.joined.isEmpty, "a join from them is dropped")
        rig.receive(Self.message(.join, at: rig.clock), from: rae)
        #expect(rig.joined.map(\.name) == ["rae"])
    }

    /// A message from someone not linked directly now (reached through someone else) is dropped, and so is one whose
    /// key is not the link's.
    @Test func onlyADirectLinkIsHeard() {
        let rig = WalkRig()
        let rae = rig.link("rae")
        let stranger = HouseholdWalkLink(slotID: UUID(), signingKey: Data(repeating: 9, count: 32), fingerprint: "fp-x",
                                         name: "x")
        rig.receive(Self.message(.offer, at: rig.clock), from: stranger)
        let forged = HouseholdWalkLink(slotID: rae.slotID, signingKey: Data(repeating: 9, count: 32),
                                       fingerprint: rae.fingerprint, name: "rae")
        rig.receive(Self.message(.offer, at: rig.clock), from: forged)
        #expect(rig.exchange.offers.isEmpty)
        rig.receive(Self.message(.offer, at: rig.clock), from: rae)
        #expect(rig.exchange.offers.map(\.name) == ["rae"])
    }

    /// With `mayTalk` never set, nothing is sent or taken.
    @Test func anUnwiredExchangeTalksToNobody() {
        let rig = WalkRig()
        rig.exchange.mayTalk = { _, _ in false }
        let rae = rig.link("rae")
        #expect(rig.exchange.offer(walk: Self.walkA, startedAt: rig.clock) == 0)
        rig.receive(Self.message(.offer, at: rig.clock), from: rae)
        #expect(rig.sent.isEmpty && rig.exchange.offers.isEmpty)
    }

    // MARK: - When an offer goes

    /// An offer goes at its walk's over (only that walk's, only from that slot), at the slot leaving, at the session
    /// ending, 15 minutes after its start, and at clear.
    @Test func anOfferGoesAtOverLeaveEndFifteenMinutesAndClear() {
        let rig = WalkRig()
        let rae = rig.link("rae"), sam = rig.link("sam")
        func offerBoth() {
            rig.receive(Self.message(.offer, at: rig.clock), from: rae)
            rig.receive(Self.message(.offer, Self.walkB, at: rig.clock), from: sam)
        }
        offerBoth()
        #expect(rig.exchange.offers.count == 2)
        rig.receive(Self.message(.over, Self.walkB, at: rig.clock), from: rae)
        #expect(rig.exchange.offers.count == 2, "another walk's over moves nothing")
        rig.receive(Self.message(.over, at: rig.clock), from: sam)
        #expect(rig.exchange.offers.count == 2, "an over from another slot moves nothing")
        rig.receive(Self.message(.over, at: rig.clock), from: rae)
        #expect(rig.exchange.offers.map(\.name) == ["sam"], "over")
        rig.exchange.slotLeft(sam.slotID)
        #expect(rig.exchange.offers.isEmpty, "slot leave")
        offerBoth()
        rig.exchange.sessionEnded()
        #expect(rig.exchange.offers.isEmpty, "session end")
        offerBoth()
        rig.clock += 14 * 60 + 59
        #expect(rig.exchange.offers.count == 2, "still open just under 15 minutes")
        rig.clock += 1
        #expect(rig.exchange.offers.isEmpty, "15 minutes after the start")
        let before = rig.changes
        rig.exchange.sweep()
        #expect(rig.changes == before + 1, "the sweep tells the app")
        offerBoth()
        rig.exchange.clear()
        #expect(rig.exchange.offers.isEmpty, "clear")
    }

    /// An offer whose start is 15 minutes old on arrival is not kept; a start in the future is capped at now, so it
    /// cannot outlive 15 minutes from its arrival.
    @Test func anOfferIsTimedByTheFindersClock() throws {
        let rig = WalkRig()
        let rae = rig.link("rae"), sam = rig.link("sam")
        rig.receive(Self.message(.offer, at: rig.clock - 15 * 60), from: rae)
        #expect(rig.exchange.offers.isEmpty)
        rig.receive(Self.message(.offer, at: rig.clock + 3600), from: sam)
        let offer = try #require(rig.exchange.offers.first)
        #expect(offer.startedAt == rig.clock)
        rig.clock += 15 * 60
        #expect(rig.exchange.offers.isEmpty)
    }

    /// At most eight offers are kept, one per slot: a slot's second offer replaces its first, a ninth slot's is
    /// refused.
    @Test func atMostEightOffersOnePerSlot() {
        let rig = WalkRig()
        let people = (0 ..< 9).map { rig.link("p\($0)") }
        for person in people { rig.receive(Self.message(.offer, at: rig.clock), from: person) }
        #expect(rig.exchange.offers.count == HouseholdWalkExchange.maxOffers)
        #expect(!rig.exchange.offers.contains { $0.slotID == people[8].slotID })
        rig.receive(Self.message(.offer, Self.walkB, at: rig.clock), from: people[0])
        #expect(rig.exchange.offers.count == 8)
        #expect(rig.exchange.offers.filter { $0.slotID == people[0].slotID }.map(\.walk) == [Self.walkB])
    }

    // MARK: - Joining

    /// A join goes only to the slot of the walker whose offer it is, carries that walk, and needs the walker still
    /// linked by the same key; the walker is told once per person.
    @Test func aJoinGoesOnlyToThatWalkersSlot() throws {
        let rig = WalkRig()
        let rae = rig.link("rae"), sam = rig.link("sam")
        rig.receive(Self.message(.offer, at: rig.clock), from: rae)
        let offer = try #require(rig.exchange.offers.first)
        #expect(rig.exchange.join(offer))
        #expect(rig.sent.count == 1)
        #expect(rig.sent.first?.slot == rae.slotID && rig.sent.first?.message.kind == .join)
        #expect(rig.sent.first?.message.walk == Self.walkA)
        #expect(!rig.sent.contains { $0.slot == sam.slotID })
        rig.links.removeAll { $0.slotID == rae.slotID }
        #expect(!rig.exchange.join(offer), "the walker is no longer linked")
        let gone = HouseholdWalkHangoutOffer(slotID: sam.slotID, signingKey: sam.signingKey, name: "sam",
                                             walk: Self.walkB, startedAt: rig.clock)
        #expect(!rig.exchange.join(gone), "an offer that was never made")

        let walker = WalkRig()
        let joiner = walker.link("rae")
        walker.exchange.offer(walk: Self.walkA, startedAt: walker.clock)
        walker.receive(Self.message(.join, Self.walkB, at: walker.clock), from: joiner)
        #expect(walker.joined.isEmpty, "a join of another walk")
        walker.receive(Self.message(.join, at: walker.clock), from: joiner)
        walker.receive(Self.message(.join, at: walker.clock), from: joiner)
        #expect(walker.joined.count == 1, "told once")
        #expect(walker.joined.first?.key == joiner.signingKey && walker.joined.first?.walk == Self.walkA)
        walker.exchange.over(walk: Self.walkA)
        walker.receive(Self.message(.join, at: walker.clock), from: walker.link("sam"))
        #expect(walker.joined.count == 1, "a join after over")
    }

    /// A join that comes 15 minutes and more after the walk's start is not heard (15:01).
    @Test func aJoinAfterFifteenMinutesIsIgnored() {
        let walker = WalkRig()
        let start = walker.clock
        walker.exchange.offer(walk: Self.walkA, startedAt: start)
        let rae = walker.link("rae"), sam = walker.link("sam")
        walker.clock = start + 14 * 60 + 59
        walker.receive(Self.message(.join, at: start), from: rae)
        #expect(walker.joined.count == 1, "14:59: heard")
        walker.clock = start + 15 * 60 + 1
        walker.receive(Self.message(.join, at: start), from: sam)
        #expect(walker.joined.count == 1, "15:01: not heard")
    }

    /// The same walk offered again takes the new time: a walk opened on the way stays joinable (owner, 2026-12-17).
    @Test func aReSentOfferTakesItsNewTime() throws {
        let rig = WalkRig()
        let rae = rig.link("rae")
        let start = rig.clock
        rig.receive(Self.message(.offer, at: start), from: rae)
        rig.clock += 300
        rig.receive(Self.message(.offer, at: start + 300), from: rae)
        #expect(rig.exchange.offers.count == 1)
        #expect(try #require(rig.exchange.offers.first).startedAt == start + 300)
        rig.receive(Self.message(.offer, Self.walkB, at: rig.clock), from: rae)
        #expect(rig.exchange.offers.map(\.walk) == [Self.walkB] && rig.exchange.offers.first?.startedAt == rig.clock,
                "a new walk of the slot starts afresh")
    }

    // MARK: - A late link

    /// Someone who links within 15 minutes of the start is offered the walk; after 15 minutes, or once it is over,
    /// not.
    @Test func aLateLinkIsOfferedTheWalkOnlyWithinFifteenMinutes() {
        let rig = WalkRig()
        let start = rig.clock
        #expect(rig.exchange.offer(walk: Self.walkA, startedAt: start) == 0)
        rig.clock += 14 * 60
        let rae = rig.link("rae")
        rig.exchange.linked(rae)
        #expect(rig.sentSlots(.offer) == [rae.slotID])
        #expect(rig.sent.first?.message.startedAt == start)
        rig.clock += 60
        let sam = rig.link("sam")
        rig.exchange.linked(sam)
        #expect(rig.sentSlots(.offer) == [rae.slotID], "15 minutes after the start")
        let other = WalkRig()
        other.exchange.offer(walk: Self.walkA, startedAt: other.clock)
        other.exchange.over(walk: Self.walkA)
        other.exchange.linked(other.link("rae"))
        #expect(other.sent.isEmpty, "over")
        #expect(other.exchange.offer(walk: Self.walkA, startedAt: other.clock - 15 * 60) == 0, "too old to offer")
    }

    // MARK: - The mesh gate

    /// The mesh gate: a link only when the slot is committed with the peer's fingerprint and the peer is not
    /// blocked; no capability is asked for.
    @Test func theMeshGateTakesACommittedVerifiedUnblockedSlotWithoutACapability() {
        let peer = ProximityCoordinator.PeerIdentity(
            id: UUID(), displayName: "Rae", signingPublicKey: Data(repeating: 1, count: 32),
            keyAgreementPublicKey: Data(repeating: 2, count: 32), fingerprint: "0123456789abcdef", rangingMode: .rssi,
            firstSeenAt: Date(timeIntervalSince1970: 1_800_000_000), capabilities: [])
        let slot = UUID()
        func link(_ fingerprint: String?, blocked: Bool = false) -> HouseholdWalkLink? {
            HouseholdWalkMeshGate.link(slotID: slot, slotFingerprint: fingerprint, peer: peer, name: "Rae") { _ in blocked }
        }
        #expect(link(peer.fingerprint) == HouseholdWalkLink(slotID: slot, signingKey: peer.signingPublicKey,
                                                          fingerprint: peer.fingerprint, name: "Rae"))
        #expect(link(nil) == nil, "not committed")
        #expect(link("fedcba9876543210") == nil, "someone else's slot")
        #expect(link(peer.fingerprint, blocked: true) == nil, "blocked")
        #expect(HouseholdWalkMeshGate.connectedPeer(.connected(peer: peer))?.fingerprint == peer.fingerprint)
        #expect(HouseholdWalkMeshGate.connectedPeer(.awaitingManualCommit(peer: peer)) == nil)
    }
}
