// ProximityRecipeShareManager.swift
// FernletSocial/RecipeSharing
//
// Fernlet's recipe sharing over ProximityKit's one-to-one pair session (ProximityKit plan step A0.7).
// The mechanism (discovery on the recipe radio, the two-device cap, the identity handshake, the
// status line and its clock, the send outcome) is the session's, run under Fernlet's recipe profile,
// FernletConnections' `ProximityPairProfile.recipeShare(in:)`; what is the recipe's is here: the
// payload and its signed summary, the inbound rules, and the English the share sheet shows, rendered
// from the session's typed status and events by the renderer at the foot of this file.
//
// Since 2026-12-17 the one manager shares workouts too, over the same radio (`ProximityShareLane.swift`),
// and sends to a person linked in a hangout over the hangout's own link (`ProximityHangoutShares.swift`).

import FernletConnections
import FernletDomainModel
import FernletFoundation
import Foundation
import Observation
import ProximityKit

// Pure diagnostics value type + a stateless ring-buffer helper — explicitly
// `nonisolated` so they are NOT swept into the target's `defaultIsolation(MainActor.self)`.
// They hold no main-actor state, so keeping them nonisolated preserves their off-main
// usability under Swift 6 mode (behaviour-identical to the prior Swift 5 language mode).
// Mirrors WI-9's nonisolated wire types; the @MainActor manager below still uses them freely.
/// One timestamped, identity-free line in a proximity manager's diagnostics ring.
///
/// Shared display shape across the recipe-share and presence managers' diagnostic surfaces;
/// messages never carry fingerprints or keys.
public struct ProximityRecipeShareDiagnosticEvent: Identifiable, Equatable {
    public nonisolated let id: UUID
    public nonisolated let timestamp: Date
    public nonisolated let message: String

    public nonisolated init(id: UUID = UUID(), timestamp: Date = Date(), message: String) {
        self.id = id
        self.timestamp = timestamp
        self.message = message
    }
}

/// Stateless ring-buffer helper for the diagnostics event list: append and trim to the newest
/// `maxEvents`.
///
/// Pure and `nonisolated` so any isolation domain can use it; both the recipe-share and
/// presence managers funnel their `recordDiagnostic` through it.
public enum ProximityRecipeShareDiagnostics {
    public nonisolated static let maxEvents = 40

    public nonisolated static func appending(
        _ event: ProximityRecipeShareDiagnosticEvent,
        to events: [ProximityRecipeShareDiagnosticEvent],
        maxCount: Int = maxEvents
    ) -> [ProximityRecipeShareDiagnosticEvent] {
        guard maxCount > 0 else { return [] }
        return Array((events + [event]).suffix(maxCount))
    }
}

/// Fernlet's recipe sharing over a pair session: sends a recipe to a nearby Fernlet and queues the
/// recipes nearby Fernlets send, for the user to review. It does the same for workouts, on the same
/// radio (2026-12-17; for five days before that a second instance on a radio of its own): the radio's
/// record says this phone takes a workout, and a workout is offered only to a row whose record says so
/// (`ProximityShareLane.swift`). A person linked in a hangout is listed first and sent to over the
/// hangout's own link, never twice (`ProximityHangoutShares.swift`).
///
/// The mechanism (discovery on the recipe radio, the hard two-device cap, verification, the status
/// line and its 2.5 s clear, and the send outcome) is its session's, a `ProximityPairSession` under
/// Fernlet's recipe profile (FernletConnections' `ProximityPairProfile.recipeShare(in:)`, on the host's
/// own namespace). This manager adds what is the recipe's: the payload, its format and the signed
/// summary, the English it shows, and the inbound rules (a 1 MiB size gate before decoding, the format
/// and version check, the 512 KiB image drop, the review clamps, a 3 s per-sender rate limit and an
/// eight-share queue). Lifecycle is owned by the app (ContentView gates on tab/scene/lock).
/// `@MainActor @Observable`.
///
/// Every observable it publishes about a send is its session's, read through: ``nearbyRecipients``,
/// ``sendState`` (the session's typed status, rendered), ``lastShareOutcome`` and
/// ``engagedRecipientID``; so a view observing this manager re-renders on the session's writes. Its
/// own state is the diagnostics list and the inbound queue. Every share the user begins ends in exactly
/// one ``lastShareOutcome``. **Sent is not received**: `sent` means the sealed payload was handed to
/// the transport, and nothing ever comes back from the other device.
///
/// The English the share sheet shows, the ``SendState`` line and each diagnostic, is rendered from the
/// session's typed status and events in one place, the renderer at the foot of this file
/// (`sendState(for:)`, `statusMessage(for:)`, `diagnostic(for:)`), byte for byte the sentences the
/// share sheet and its tests read; the receive handler's four lines are its own. The failure
/// sentences are display copy, resolved through `FernletSocialCopy.RecipeShare` in this device's
/// language; the diagnostics are the developer's debug-tools log and stay English.
@MainActor
@Observable
public final class ProximityRecipeShareManager: ProximityPayloadHandling {
    /// The observable send pipeline's STATUS LINE: connecting → sending → sent, or a failure
    /// message; `idle` between sends.
    ///
    /// Display copy, not a record: every terminal state is reset to `.idle` 2.5 s later (the pair
    /// session's clock), and `failed`'s message is an English sentence, rendered from the session's
    /// typed status by `sendState(for:)`. A surface that has to stay up until the user dismisses it,
    /// or has to be translated, reads ``lastShareOutcome`` instead. `sent` carries the same meaning as
    /// `ProximityPairSendOutcome.Result.sent`: handed to the transport, never "delivered".
    public enum SendState: Equatable {
        case idle
        case connecting(recipientName: String)
        case sending(recipientName: String)
        case sent(recipientName: String)
        case failed(message: String)
    }

    /// The picker's rows for a recipe: the people linked in a hangout first (``hangoutRows()``), then
    /// the pair session's nearby peers, sorted by name, each re-filed under its verified fingerprint (and
    /// the name it disclosed, if it disclosed one) once its pairing verifies, leaving out a radio row
    /// that is a person the hangout already lists. See ``nearbyRecipients(for:)``.
    public var nearbyRecipients: [ProximityPairPeer] { nearbyRecipients(for: .recipe) }
    /// The status line the share sheet shows: the pair session's typed status rendered (see
    /// ``SendState``), or "sending" while a share is on its way over a hangout's link.
    public var sendState: SendState {
        if let sending = hangoutSending { return .sending(recipientName: sending.displayName) }
        return Self.sendState(for: pairSession.status, lane: sendLane)
    }
    /// How the most recent share the user began ended — the value the share sheet's confirmation
    /// is built from: the pair session's last send outcome.
    ///
    /// Published exactly once per share, at its terminal moment. Unlike ``sendState`` it is never
    /// auto-cleared, carries a frozen cause instead of English, and gets a fresh
    /// `ProximityPairSendOutcome.id` every time. Cleared at the start of each send and by
    /// ``wipeIdentityForDeleteAll()``. A teardown (`stop()`, a search restart) that ends a share still
    /// in flight publishes `interrupted` or `sendIncomplete` here, so an observer that was NOT waiting
    /// on that share (the sheet that is itself closing) must ignore it.
    ///
    /// A share that went over a hangout's link publishes here on the same terms, as the same type: `sent`
    /// once the sealed envelope was handed to the link, `recipientUnavailable` when the person had left
    /// it, `sendIncomplete` when the hand-over failed.
    public var lastShareOutcome: ProximityPairSendOutcome? {
        lastSendWentOverHangout ? hangoutOutcome : pairSession.lastSendOutcome
    }
    /// The diagnostics list: the pair session's events, rendered, and the receive handler's own lines,
    /// in the order they happened, capped at ``ProximityRecipeShareDiagnostics/maxEvents``.
    public private(set) var diagnosticEvents: [ProximityRecipeShareDiagnosticEvent] = []
    /// R6: read-only outside this file — the cap (`maxPendingShares`) and the dedup live in this
    /// file's writers, and the two `dismissRecipeShare` methods cover the external mutation need.
    public private(set) var pendingRecipeShares: [PendingProximityRecipeShare] = []
    /// The workouts that wait for review, under the same cap and rules. Always empty on the recipe lane.
    public private(set) var pendingWorkoutShares: [PendingProximityWorkoutShare] = []
    /// The recipient the pair session is currently engaged with — connecting to, sending to, or
    /// holding the (hard-capped, one-at-a-time) verified connection with. The share sheet disables
    /// every other recipient row while this is set; nil when idle.
    public var engagedRecipientID: UUID? { hangoutSending?.id ?? pairSession.engagedPeerID }
    /// Whether the listener is up right now: the pair session's own account (see
    /// `ProximityPairSession/isListening`), which the app's run-policy seam reads.
    public var isListening: Bool { pairSession.isListening }

    /// The pair session this manager drives, under Fernlet's recipe profile: built once, at
    /// construction, with this manager as its payload handler and its event sink.
    @ObservationIgnored let pairSession: ProximityPairSession
    /// The host's protocol identity, the pair session's: the receive handler coerces a sender's name
    /// under its peer-name policy. `nonisolated`: inert `Sendable` value data.
    @ObservationIgnored nonisolated let namespace: ProximityNamespace
    /// What the share now under way, or the last one, is: the status line and the diagnostics name it.
    /// A recipe until a workout is sent.
    @ObservationIgnored var sendLane: ProximityShareLane = .recipe
    /// Whether a received packet's bytes are a workout the app can review. The app answers: this module
    /// doesn't link FernletExchange. Refuses everything until the app sets it.
    @ObservationIgnored public var acceptsWorkoutPacket: @MainActor (Data) -> Bool = { _ in false }
    @ObservationIgnored private var lastAcceptedBySender: [String: Date] = [:]

    /// The hangout's link, once the app's mesh is built (`ProximityHangoutShares.swift`). Weak: the
    /// mesh's composition owns it. Nil lists nobody from a hangout.
    @ObservationIgnored public weak var hangoutShares: HangoutShareExchange?
    /// The hangout row a share is going to right now, which the sheet shows as engaged.
    var hangoutSending: ProximityPairPeer?
    /// How the last share over a hangout's link ended.
    var hangoutOutcome: ProximityPairSendOutcome?
    /// Whether the share now under way, or the last one, went over a hangout's link: which of the two
    /// outcomes ``lastShareOutcome`` reads.
    var lastSendWentOverHangout = false
    /// Counts the shares begun over a hangout's link, so an older one's ending is not published over a
    /// newer one's.
    @ObservationIgnored var hangoutSendSerial = 0
    /// The friend-tag tokens of this epoch and its neighbours, each to that kept friend's fingerprint:
    /// how a radio row is known to be a person a hangout already lists (``isHangoutPerson(_:among:)``).
    @ObservationIgnored var friendFingerprintsByTag: [String: String] = [:]

    private static let maxPendingShares = 8
    private static let perSenderRateLimitSeconds: TimeInterval = 3

    /// The recipe-share manager for `store`: a pair session over the host under Fernlet's recipe
    /// profile on the host's own namespace, `ProximityPairProfile.recipeShare(in:)`.
    public convenience init(store: any ProximityHost) {
        self.init(pairSession: ProximityPairSession(
            host: store, profile: .recipeShare(in: store.proximityNamespace)))
    }

    /// The manager over a built `pairSession`: it becomes the session's payload handler (the recipe
    /// and workout envelopes its pairings verify come here) and its event sink (each event is rendered
    /// and appended to the diagnostics list, synchronously, in the order the session acts). The sink
    /// captures this manager weakly: the manager holds the session.
    ///
    /// - Parameters:
    ///   - pairSession: The session it drives.
    ///   - acceptsWorkoutPacket: Whether a received packet's bytes are a workout the app can review.
    ///     Called after the size, format and version checks; a packet it refuses is never held.
    init(
        pairSession: ProximityPairSession, acceptsWorkoutPacket: @escaping @MainActor (Data) -> Bool = { _ in false }
    ) {
        self.acceptsWorkoutPacket = acceptsWorkoutPacket
        self.pairSession = pairSession
        self.namespace = pairSession.namespace
        pairSession.payloadHandler = self
        pairSession.onEvent = { [weak self] event in
            guard let self else { return }
            self.recordDiagnostic(Self.diagnostic(for: event, lane: self.sendLane))
        }
        pairSession.resolveFriendName = { [weak self] tags in
            self?.friendName(matching: tags)
        }
        pairSession.resolveFriend = { [weak self] tags in
            self?.friend(matching: tags)
        }
    }

    /// Ends the name-disclosure rotation if the manager is released without `stop()` (the production
    /// instance never is: it lives on the store for the process). `isolated`: the handle is main-actor
    /// state.
    isolated deinit {
        nameDisclosureRotationTask?.cancel()
    }

    // MARK: - Who sees your name (SEC-L29)

    /// Whether the recipe radio shows this device's name to everyone nearby: the pair session's
    /// account of the last ``applyNameDisclosure(toEveryone:friends:identity:at:)``. `false` by default.
    public var advertisesNameToEveryone: Bool { pairSession.advertisesNameToEveryone }

    /// The friend-tag tokens this epoch's kept friends may advertise, each to that friend's name, across
    /// the epoch beside this one on either side (a friend's record lags by a rotation, and clocks skew).
    @ObservationIgnored private var friendNamesByTag: [String: String] = [:]

    /// The same tokens to the two keys held for that friend, for the friends whose own tag this device
    /// advertises and no others: a friend's phone recognizes this one by that tag, so both phones reach the
    /// same answer and seal what they say to each other (``friend(matching:)``).
    @ObservationIgnored private var friendsByTag: [String: ProximityPairFriend] = [:]

    /// The epoch the friend tags were last derived at.
    @ObservationIgnored private(set) var nameDisclosureEpoch: UInt64?

    /// The friend tags last handed to the pair session: what says whether an epoch changed the record.
    @ObservationIgnored private var advertisedFriendTags: Set<String> = []

    /// An epoch began and left the record as it was (no friends kept), so the radio still wears the last
    /// epoch's name: ``rotatePostureIfOwed()`` asks for a new one until the pair session gives it.
    @ObservationIgnored private(set) var postureRotationIsOwed = false

    /// Sets who sees this device's name on the recipe radio (SEC-L29, decided 2026-11-13 as option c),
    /// and derives this epoch's friend tags.
    ///
    /// The radio never advertises the name unless `toEveryone` is set (Settings › Nearby friends,
    /// off by default). It advertises instead one rotating tag per kept friend (at most
    /// `maxAdvertisedFriendTags`, most recently seen first), derived with
    /// `IdentityService.recipeFriendTag(for:epoch:)`, so a kept friend's phone names this row from
    /// its own records and a stranger's sees no name at all.
    ///
    /// - Parameters:
    ///   - toEveryone: The person's "Show my name to everyone nearby" switch.
    ///   - friends: The trust vault's records; only kept, unblocked friends with key material count.
    ///   - identity: The identity the tags are derived under.
    ///   - now: The instant whose presence epoch the tags are for.
    public func applyNameDisclosure(
        toEveryone: Bool,
        friends: [ProximityTrustedPeerRecord],
        identity: IdentityService,
        at now: Date
    ) {
        let epoch = IdentityService.presenceEpoch(at: now)
        // Presence's own eligibility rule, so the two radios agree on who a friend is.
        let eligible = PresenceManager.eligibleFriends(in: friends)
        var own: Set<String> = []
        var names: [String: String] = [:]
        var fingerprints: [String: String] = [:]
        var recognized: [String: ProximityPairFriend] = [:]
        // A tag that cannot be derived (an unprovisioned identity, a malformed friend key) leaves that
        // friend unnamed; the failures are counted and logged once per pass (R7), never per friend.
        var failures = 0
        var lastFailure: (any Error)?
        for friend in eligible.prefix(Self.maxAdvertisedFriendTags) {
            do {
                own.insert(try identity.recipeFriendTag(for: friend.keyAgreementPublicKey, epoch: epoch)
                    .base64EncodedString())
            } catch {
                failures += 1
                lastFailure = error
            }
        }
        for (index, friend) in eligible.prefix(Self.maxMatchedFriends).enumerated() {
            for candidate in [epoch &- 1, epoch, epoch &+ 1] {
                do {
                    let tag = try identity.recipeFriendTag(for: friend.keyAgreementPublicKey, epoch: candidate)
                    names[tag.base64EncodedString()] = friend.displayName
                    fingerprints[tag.base64EncodedString()] = friend.fingerprint
                    if index < Self.maxAdvertisedFriendTags {
                        recognized[tag.base64EncodedString()] = ProximityPairFriend(
                            signingPublicKey: friend.signingPublicKey,
                            keyAgreementPublicKey: friend.keyAgreementPublicKey)
                    }
                } catch {
                    failures += 1
                    lastFailure = error
                }
            }
        }
        if let lastFailure {
            // Count and error type only: never a key, a tag or a friend's name.
            FernletAuditLog.log(
                "recipe.nameDisclosure.tagDerivationFailed",
                context: ["failures": String(failures), "error": String(describing: lastFailure)]
            )
        }
        friendNamesByTag = names
        friendFingerprintsByTag = fingerprints
        friendsByTag = recognized
        publishNameDisclosure(toEveryone: toEveryone, friendTags: own, epoch: epoch)
    }

    /// Hands the record to the pair session, and sees that a new epoch renames the radio either way.
    ///
    /// A changed record re-registers the radio under a fresh name by itself, which is what friend tags do
    /// at every epoch. With no friends kept the record is the same one every time, so that
    /// epoch owes the radio a rotation of its own.
    private func publishNameDisclosure(toEveryone: Bool, friendTags: Set<String>, epoch: UInt64) {
        let recordChanged = toEveryone != advertisesNameToEveryone || friendTags != advertisedFriendTags
        let epochChanged = nameDisclosureEpoch != nil && nameDisclosureEpoch != epoch
        advertisedFriendTags = friendTags
        nameDisclosureEpoch = epoch
        pairSession.setNameDisclosure(toEveryone: toEveryone, friendTags: friendTags)
        if recordChanged {
            postureRotationIsOwed = false
        } else if epochChanged {
            postureRotationIsOwed = true
        }
        rotatePostureIfOwed()
    }

    /// Asks the pair session for the rotation an epoch owes, if one does. It declines during a connection
    /// attempt, and the rotation loop asks again at its next step.
    func rotatePostureIfOwed() {
        guard postureRotationIsOwed else { return }
        postureRotationIsOwed = !pairSession.rotatePosture()
    }

    /// The kept friend's name one of `tags` names, or nil. Ties (two friends matched by one record,
    /// which only a collision could do) resolve to the alphabetically first name, so the answer is a
    /// function of the record alone.
    func friendName(matching tags: Set<String>) -> String? {
        tags.sorted().compactMap { friendNamesByTag[$0] }.sorted().first
    }

    /// The kept friend one of `tags` belongs to, with the keys this device holds for them, or nil. The pair
    /// session shows this device's lasting identity only to such a friend, sealed, or to a phone the person
    /// picked; anyone else who connects meets a throwaway one and no name. A record matching two friends is
    /// neither's (each friend shares one tag with this device), so it is answered as a stranger's.
    func friend(matching tags: Set<String>) -> ProximityPairFriend? {
        let matches = tags.compactMap { friendsByTag[$0] }
        guard let first = matches.first, matches.allSatisfy({ $0 == first }) else { return nil }
        return first
    }

    /// Friend tags the recipe record carries: ProximityKit's own cap on the pair record's tags.
    nonisolated static let maxAdvertisedFriendTags = 24

    /// Friends this device matches a browsed record against (Power of 10 rule 2: the derivation is
    /// three HMACs a friend, so the roster this reads is bounded too).
    nonisolated static let maxMatchedFriends = 256

    /// Delete-all seam (Docs/PrivacyWipeCoverage.md): the pair session's, which drops the last
    /// share's outcome and the live share's context, then clears its in-memory identity key cache;
    /// keychain rows are shared with the mesh/presence instances (idempotent).
    /// The recipes and workouts waiting for review go too, first, so a wipe that throws keeps neither.
    public func wipeIdentityForDeleteAll() throws {
        pendingRecipeShares.removeAll()
        pendingWorkoutShares.removeAll()
        forgetHangoutSends()
        friendFingerprintsByTag.removeAll()
        try pairSession.wipeIdentityForDeleteAll()
    }

    /// Brings the recipe radio up (the pair session's `start()`), with this epoch's name disclosure
    /// applied first, so the first record on the air is already the right one, and the epoch rotation
    /// armed.
    public func start() {
        refreshNameDisclosure()
        pairSession.start()
        startNameDisclosureRotation()
    }

    /// Stands the recipe radio down (the pair session's `stop()`): a share still in flight is
    /// published as `interrupted` or `sendIncomplete`.
    public func stop() {
        nameDisclosureRotationTask?.cancel()
        nameDisclosureRotationTask = nil
        pairSession.stop()
    }

    /// What ``refreshNameDisclosure(at:)`` reads: the person's switch, the trust vault and the identity
    /// the tags are derived under. Set once by the host, capturing it weakly; nil leaves the record as
    /// the pair session's default (no name, no tags).
    public struct NameDisclosureInputs {
        /// "Show my name to everyone nearby".
        public let toEveryone: Bool
        /// The trust vault's records.
        public let friends: [ProximityTrustedPeerRecord]
        /// The identity the tags are derived under.
        public let identity: IdentityService

        /// The inputs.
        public init(toEveryone: Bool, friends: [ProximityTrustedPeerRecord], identity: IdentityService) {
            self.toEveryone = toEveryone
            self.friends = friends
            self.identity = identity
        }
    }

    /// The host's source of ``NameDisclosureInputs``.
    @ObservationIgnored public var nameDisclosureInputs: (() -> NameDisclosureInputs?)?

    /// The rotation loop's handle: one sleep to the next presence-epoch boundary, then a refresh.
    @ObservationIgnored private var nameDisclosureRotationTask: Task<Void, Never>?

    /// Re-reads ``nameDisclosureInputs`` and applies them: the host calls it when the switch or the
    /// roster changes, and the radio's own start and epoch rotation call it.
    public func refreshNameDisclosure(at now: Date = Date()) {
        guard let inputs = nameDisclosureInputs?() else { return }
        applyNameDisclosure(
            toEveryone: inputs.toEveryone, friends: inputs.friends, identity: inputs.identity, at: now)
    }

    /// Arms the epoch rotation: each pass sleeps to the next 900 s boundary (at most
    /// ``maxRotationStepSeconds``, so a coalesced timer is late by one step, not a whole epoch) and
    /// re-derives the tags, which re-registers the radio under a fresh posture; with no friends kept the
    /// refresh asks for that posture instead, and a step that finds one still owed asks again.
    private func startNameDisclosureRotation() {
        nameDisclosureRotationTask?.cancel()
        nameDisclosureRotationTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let now = Date().timeIntervalSince1970
                let into = now.truncatingRemainder(dividingBy: IdentityService.presenceEpochSeconds)
                let step = min(Self.maxRotationStepSeconds, max(1, IdentityService.presenceEpochSeconds - into + 0.5))
                do { try await Task.sleep(for: .seconds(step)) } catch { return }
                guard let self else { return }
                if self.nameDisclosureEpoch != IdentityService.presenceEpoch(at: Date()) {
                    self.refreshNameDisclosure()
                } else {
                    self.rotatePostureIfOwed()
                }
            }
        }
    }

    /// The longest one rotation sleep runs: presence's own 30 s step.
    nonisolated static let maxRotationStepSeconds: TimeInterval = 30

    /// Restarts the search (the pair session's `refreshDiscovery()`); refused visibly while paired.
    public func refreshDiscovery() {
        pairSession.refreshDiscovery()
    }

    /// Sends `payload` to the picked row through the recipe pair session: the token
    /// `fernlet.recipe.share.v1`, the summary `Recipe share` over the recipe's ingredient count, the
    /// recipe's title as the send's subject, and the payload's JSON from a default `JSONEncoder`,
    /// encoded when the pairing has verified.
    ///
    /// Every way this share can end publishes exactly one ``lastShareOutcome``; the previous outcome
    /// is cleared first.
    ///
    /// A row that is a person linked in a hangout (``hangoutRows()``) is sent to over the hangout's link
    /// (``sendOverHangout(_:_:subject:to:)``), on the same terms.
    public func sendRecipeShare(_ payload: ProximityRecipeSharePayload, to recipient: ProximityPairPeer) {
        sendLane = .recipe
        if Self.isHangoutRow(recipient) {
            sendOverHangout(.recipeShare, payload, subject: payload.recipe.title, to: recipient)
            return
        }
        lastSendWentOverHangout = false
        let outgoing = ProximityPairSession.Outgoing(
            payloadTypeToken: PayloadType.recipeShare.rawValue,
            // DO NOT LOCALIZE "Recipe share" — it is signed into the envelope's canonical bytes and
            // rendered in the RECEIVING device's Connection Inspector, so translating it here would
            // put the sender's language in a stranger's audit log. The recipient-facing consent copy
            // is built on the receiving side and is free to localize; this is not it. See
            // `ProximityIdentityEnvelope.payloadSummary`.
            summary: PayloadSummary(
                title: "Recipe share",
                subtitle: nil,
                itemCount: payload.recipe.ingredientCount
            ),
            subject: payload.recipe.title,
            encode: { try JSONEncoder().encode(payload) }
        )
        pairSession.send(outgoing, to: recipient)
    }

    public func dismissRecipeShare(_ share: PendingProximityRecipeShare) {
        pendingRecipeShares.removeAll { $0.id == share.id }
    }

    public func dismissRecipeShare(id: UUID) {
        pendingRecipeShares.removeAll { $0.id == id }
    }

    /// Drops every waiting recipe and workout from the sender with `fingerprint`: they were blocked.
    public func dismissShares(fromFingerprint fingerprint: String) {
        pendingRecipeShares.removeAll { share in
            share.senderFingerprint.map { IdentityService.fingerprintsMatch($0, fingerprint) } ?? false
        }
        pendingWorkoutShares.removeAll { share in
            share.senderFingerprint.map { IdentityService.fingerprintsMatch($0, fingerprint) } ?? false
        }
    }

    /// Drops a waiting workout: added, or declined.
    public func dismissWorkoutShare(id: UUID) {
        pendingWorkoutShares.removeAll { $0.id == id }
    }

    public func proximityCoordinator(
        _ coordinator: ProximityCoordinator,
        didReceive envelope: ProximityIdentityEnvelope,
        plaintext: Data,
        from peer: ProximityCoordinator.PeerIdentity?
    ) {
        receive(envelope.payloadType, senderName: envelope.senderDisplayName, plaintext: plaintext, from: peer,
                keyLasts: !pairSession.peerKeyMayBeTemporary(on: coordinator))
    }

    /// One verified share, from the radio or from a hangout's link, to its lane's inbound rules. Any
    /// other payload is ignored, not read.
    ///
    /// - Parameters:
    ///   - payloadType: What the envelope was signed as; nil for a token this build doesn't know.
    ///   - senderName: The sender's name as the envelope signed it, raw.
    ///   - plaintext: The opened body, not yet read.
    ///   - peer: The sender's verified identity, when there is one.
    ///   - keyLasts: Whether the sender's key is one they will show again, so the share may carry it.
    func receive(
        _ payloadType: PayloadType?, senderName: String, plaintext: Data, from peer: ProximityCoordinator.PeerIdentity?,
        keyLasts: Bool = false
    ) {
        switch payloadType {
        case .recipeShare: receiveRecipe(senderName: senderName, plaintext: plaintext, from: peer, keyLasts: keyLasts)
        case .workoutShare: receiveWorkout(senderName: senderName, plaintext: plaintext, from: peer, keyLasts: keyLasts)
        default: break
        }
    }

    /// The name `peer` showed with a share, or nil when they showed none a person should read: nothing, an
    /// identifier, or the floor a hangout's row already stood in for a missing name.
    func shownName(_ raw: String, of peer: ProximityCoordinator.PeerIdentity?) -> String? {
        let name = PeerNameDisplay.personName(raw, fingerprint: peer?.fingerprint, in: namespace)
        return name == namespace.installation.peerNames.floor ? nil : name
    }

    /// The recipe lane's inbound rules.
    private func receiveRecipe(
        senderName rawSenderName: String, plaintext: Data, from peer: ProximityCoordinator.PeerIdentity?,
        keyLasts: Bool
    ) {
        // Size gate BEFORE the decoder: the transport floor is 16 MiB, and JSONDecoder on a
        // multi-megabyte body is itself the denial-of-service. An honest share is far under 1 MiB
        // (see ProximityRecipeSharePayload.maxWireBytes for the derivation).
        // Peer-supplied name, rendered in the review sheet and every diagnostic below: coerce ONCE
        // here (control/zero-width/bidi out, the host's peer-name cap). Never coerce it before
        // `verify` — the raw field is signature-covered.
        let senderName = ProximityDisplayName.peerDisplayName(rawSenderName, in: namespace)
        guard plaintext.count <= ProximityRecipeSharePayload.maxWireBytes else {
            recordDiagnostic("Dropped an oversized recipe share from \(senderName).")
            return
        }
        guard let decoded = try? JSONDecoder().decode(ProximityRecipeSharePayload.self, from: plaintext),
              decoded.format == "fernlet.proximity.recipe",
              decoded.version == 1 else { return }
        // Enforce the wire image cap AT THE DOOR, not just at import time: the pending queue holds
        // payloads until the user reviews them, and the sealed-frame layer alone would let a
        // hostile peer park multi-MB images (bytes an honest sender never produces) in memory.
        // clampedForReview() bounds the strings the review sheet renders for the same reason.
        let payload = decoded.droppingOversizeImage().clampedForReview()

        let now: Date
        switch admitSender(named: rawSenderName, from: peer, waiting: pendingRecipeShares.count) {
        case .accepted(let date):
            now = date
        case .rateLimited:
            recordDiagnostic("Rate-limited recipe share from \(senderName).")
            return
        case .queueFull:
            recordDiagnostic("Dropped recipe share from \(senderName): queue full.")
            return
        }
        let pending = PendingProximityRecipeShare(
            senderDisplayName: senderName,
            senderFingerprint: peer?.fingerprint,
            senderShownName: shownName(rawSenderName, of: peer),
            senderSigningPublicKey: keyLasts ? peer?.signingPublicKey : nil,
            receivedAt: now,
            payload: payload
        )
        pendingRecipeShares.removeAll { $0.id == pending.id }
        pendingRecipeShares.insert(pending, at: 0)
        if pendingRecipeShares.count > Self.maxPendingShares {
            pendingRecipeShares = Array(pendingRecipeShares.prefix(Self.maxPendingShares))
        }
        recordDiagnostic("Received recipe share from \(senderName).")
    }

    /// What ``admitSender(named:from:waiting:)`` answered.
    enum SenderAdmission: Equatable {
        /// Take the share, accepted at this moment.
        case accepted(Date)
        /// The sender's last share was under ``perSenderRateLimitSeconds`` ago.
        case rateLimited
        /// ``maxPendingShares`` already wait.
        case queueFull
    }

    /// The two rules both lanes hold a sender to, the rate limit and the queue cap; an accepted share
    /// starts the sender's next wait.
    ///
    /// - Parameters:
    ///   - rawSenderName: The sender's name as the verified envelope signed it.
    ///   - peer: The sender's verified identity, when there is one.
    ///   - waiting: How many shares the lane already holds for review.
    func admitSender(
        named rawSenderName: String, from peer: ProximityCoordinator.PeerIdentity?, waiting: Int
    ) -> SenderAdmission {
        // DELIBERATELY RAW: this is the per-sender RATE-LIMIT key, never rendered. Sanitizing it
        // would collapse distinct unfingerprinted senders — names differing only by a zero-width
        // character — into one bucket, which is the opposite of what the limiter is for.
        let senderFP = peer?.fingerprint ?? rawSenderName
        let now = Date()
        if let lastAccepted = lastAcceptedBySender[senderFP],
           now.timeIntervalSince(lastAccepted) < Self.perSenderRateLimitSeconds {
            return .rateLimited
        }
        guard waiting < Self.maxPendingShares else { return .queueFull }
        // R3: prune before inserting — entries older than the rate-limit window gate nothing, so
        // without this the map grows one entry per distinct sender for the manager's lifetime.
        lastAcceptedBySender = lastAcceptedBySender.filter {
            now.timeIntervalSince($0.value) < Self.perSenderRateLimitSeconds
        }
        lastAcceptedBySender[senderFP] = now
        return .accepted(now)
    }

    /// Adds an admitted workout to the queue, in place of the same payload already waiting.
    func queue(_ share: PendingProximityWorkoutShare) {
        pendingWorkoutShares.removeAll { $0.id == share.id }
        pendingWorkoutShares.insert(share, at: 0)
    }

    /// Appends one line to the capped diagnostics list: a rendered pair-session event, or one of the
    /// receive handler's own lines.
    func recordDiagnostic(_ message: String) {
        diagnosticEvents = ProximityRecipeShareDiagnostics.appending(
            ProximityRecipeShareDiagnosticEvent(message: message),
            to: diagnosticEvents
        )
    }
}

// MARK: - The English the share sheet shows

/// The renderer: where the pair session's typed status and events become English, the status line and
/// every diagnostic the session's events add; the receive handler's four diagnostics are its own
/// literals, written where it decides.
///
/// Every sentence is a frozen literal the share sheet renders as written (the status line through
/// `Text(verbatim:)`, each diagnostic as its own string) and the recipe battery asserts by substring,
/// so each is byte for byte the sentence the mechanism once composed at its site. The switches are
/// exhaustive with no `default`: a new ``ProximityPairSession/Status/Failure`` or
/// ``ProximityPairSession/Event`` case is a build error here until it has its sentence.
/// `FernletFeatureGoldenTests` 31e renders every case with distinct arguments against its frozen
/// sentence.
extension ProximityRecipeShareManager {

    /// The status line the share sheet shows for `status`: the same case with the same name, and a
    /// failure's sentence from ``statusMessage(for:)``.
    static func sendState(for status: ProximityPairSession.Status) -> SendState {
        switch status {
        case .idle: return .idle
        case .connecting(let name): return .connecting(recipientName: name)
        case .sending(let name): return .sending(recipientName: name)
        case .sent(let name): return .sent(recipientName: name)
        case .failed(let failure): return .failed(message: statusMessage(for: failure))
        }
    }

    /// The status line's sentence for `failure`.
    static func statusMessage(for failure: ProximityPairSession.Status.Failure) -> String {
        switch failure {
        case .searchRefusedWhilePaired(let name):
            return FernletSocialCopy.RecipeShare.pairedAlready(name)
        case .recipientUnavailable:
            return FernletSocialCopy.RecipeShare.recipientUnavailable
        case .connectingToAnother:
            return FernletSocialCopy.RecipeShare.connectingToAnother
        case .pairedWithAnother(let name):
            return FernletSocialCopy.RecipeShare.pairedWithAnother(name)
        case .noAnswer(let name):
            return FernletSocialCopy.RecipeShare.noAnswer(name)
        case .couldNotConnect(let name):
            return FernletSocialCopy.RecipeShare.couldNotConnect(name)
        case .duplicateSend, .sendFailed:
            return FernletSocialCopy.RecipeShare.couldNotSend
        }
    }

    /// The diagnostics line for `event`; a radio failure's message is the radio's own, verbatim.
    static func diagnostic(for event: ProximityPairSession.Event) -> String {
        switch event {
        case .discoveryStarted: return "Recipe share discovery started."
        case .discoveryStopped: return "Recipe share discovery stopped."
        case .discoveryRefreshed: return "Recipe share discovery refreshed."
        case .listeningWillRetry: return "Recipe share radio failed to start — listening will retry on the next app event."
        case .radioDidNotStart(let error): return "The recipe share radio could not start: \(error)"
        case .radioFailed(let message): return message
        case .searchSkippedWhilePaired(let name): return "Search skipped — already paired with \(name)."
        case .connecting(let name): return "Connecting to \(name)."
        case .recipientUnavailable(let name): return "Recipe share failed: \(name) is no longer available."
        case .connectingToAnother(let name): return "Refused share to \(name): another connection attempt is in flight."
        case .sendRefusedWhilePaired(recipientName: let recipient, pairedWith: let name):
            return "Refused share to \(recipient): already paired with \(name)."
        case .noAnswer(let name): return "Connect timeout: \(name) did not answer."
        case .couldNotConnect(let name):
            return "Recipe share to \(name) ended before sending: the connection closed during setup."
        case .sending(subject: let subject, recipientName: let name): return "Sending \(subject) to \(name)."
        case .duplicateSendRefused(let subject): return "Refused a second send of \(subject)."
        case .completionNotCounted: return "A send completed against a newer share record — completion not counted."
        case .sent(subject: let subject, recipientName: let name): return "Sent \(subject) to \(name)."
        case .sendFailed(let name): return "Recipe share failed while sending to \(name)."
        case .outcomeSuperseded: return "A share outcome arrived for a superseded share — not shown."
        case .discovered(let name): return "Discovered \(name)."
        case .lost(let name): return "\(name) is no longer nearby."
        case .disconnected(let name): return "\(name) disconnected."
        case .turnedAway(let name): return "Turned away \(name) — recipe sharing links two Fernlets at a time."
        case .channelOpened(let name): return "Secure recipe-share channel opened with \(name)."
        case .closedToOthers(let name): return "Recipe sharing closed to others while paired with \(name)."
        case .confirming: return "Recipe share recipient verified; confirming selected recipient."
        case .verified(let name): return "Verified \(name)."
        case .reopened: return "Recipe sharing reopened to nearby Fernlets."
        case .droppedStalled(let name): return "Dropped stalled connection to \(name)."
        }
    }
}
