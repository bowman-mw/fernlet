import FernletConnections
import FernletDomainModel
import Foundation
import Observation
import ProximityKit

// MARK: - TapToConnectQuestion

/// "Start a hangout with Rae?": who the other phone revealed at the tap (World Friends §1.3, screen 2).
struct TapToConnectQuestion: Equatable {
    /// The name they appear as, sanitized for display; empty when they set none.
    let displayName: String
    /// Their companion's look, or `nil` when it did not decode (drawn as the standard look).
    let appearance: CompanionAppearance?
}

// MARK: - TapToConnectPresentation

/// What Home and Friends nearby draw for meeting someone new by tapping phones (§1.2–1.3), read straight off ProximityKit's
/// tap rendezvous (its observable state), so views never hold the radio and nothing is mirrored by hand.
@MainActor
@Observable
final class TapToConnectPresentation {
    @ObservationIgnored private let rendezvous: ProximityTapRendezvous
    /// Counts taps this phone measured, so a view plays the firm haptic once per tap.
    var tapCount = 0
    /// Counts the other person's Not now, so a view can show its gentle line once.
    var declinedThereCount = 0
    /// Counts hand-offs that ran out of time before the two phones linked (a tap both said yes to, or a road
    /// trip's catch-up), so Home can say "Couldn't connect." once (state map `tap-to-connect#0`).
    var handOffFailedCount = 0
    /// The person's answer; the controller routes it to the rendezvous.
    @ObservationIgnored var answer: (Bool) -> Void = { _ in }

    init(rendezvous: ProximityTapRendezvous) {
        self.rendezvous = rendezvous
    }

    /// Strength (0 far … 1 touching) of another listening Fernlet within about 3 m, or `nil`: the rings
    /// and the plate. Never a name, a companion or a direction.
    var closeness: Double? { rendezvous.closeness }
    /// The question, once both phones tapped.
    var question: TapToConnectQuestion? { rendezvous.question.map(TapToConnectController.question(from:)) }
    /// This person said Start hangout and the other has not answered yet.
    var isWaitingForPeer: Bool { rendezvous.isWaitingForPeer }
}

// MARK: - PendingTapHangout

/// A hangout both people said yes to, waiting for the mesh to link the two phones.
struct PendingTapHangout: Equatable {
    /// The other person's long-term signing key, the one key the narrowed doors add.
    let signingPublicKey: Data
    /// Its fingerprint, which the slot this hand-off commits must show.
    let fingerprint: String
    /// When the hand-off gives up.
    let expiresAt: Date
}

// MARK: - TapToConnectController

/// Runs the tap rendezvous for the store and hands a match to the hangout mesh (World Friends §1).
///
/// **Privacy (spec §1.5).** The rendezvous sends nothing identifying until both people say yes; this
/// controller adds the mesh half: ``meshDoorKeys(friends:)`` narrows the mesh's join doors to kept
/// friends plus the people a tap matched this launch, so no other stranger is admitted, sent an
/// identity introduction or a ranging token. The radio starts and stops only through ``apply(_:)``,
/// which the run-policy seams call (`ProximityRunSeams`).
///
/// **The hand-off.** On a match both phones start the hangout search (the run policy's discovery row
/// runs on Home and Friends while ``pendingHangout`` is set, and starts over: ``owesFreshSearch(in:)``), the narrowed doors admit the matched key, and
/// ``commitPendingSlot(in:)`` commits the slot whose fingerprint matches — the tap already happened, so
/// nobody taps twice. The pending hand-off ends when a peer commits or after ``handOffSeconds``. A road trip's one-tap
/// catch-up (World-RoadTrip-Spec PR 2) opens the same window for a kept friend presence hears nearby
/// (``beginKeptFriendHandOff(signingPublicKey:fingerprint:)``), with no tap and nothing remembered as met by tapping.
@MainActor
final class TapToConnectController {

    /// How long a matched pair has to link on the mesh.
    static let handOffSeconds: TimeInterval = 60
    /// Cap on the keys and fingerprints remembered from taps this launch (Power of 10 rule 3).
    static let maxRemembered = 32

    /// What Home draws.
    let presentation: TapToConnectPresentation
    /// The hand-off in progress, if any.
    private(set) var pendingHangout: PendingTapHangout?
    /// Whether a tap matched and no search has started for it yet (``owesFreshSearch(in:)``).
    private(set) var isFreshSearchOwed = false
    /// Fingerprints met by tapping phones this launch: Keep as friends? says so under the name.
    private(set) var metByTappingFingerprints: Set<String> = []
    /// Signing keys matched by a tap this launch, which the mesh's narrowed doors admit.
    private(set) var matchedSigningKeys: Set<Data> = []
    /// The X25519 keys of the people a tap matched this launch, newest first: the mesh's dial proof
    /// candidates beside the kept friends' (ProximityKit 0.2.0). Bounded by ``maxRemembered``.
    private(set) var matchedKeyAgreementKeys: [Data] = []
    /// Each tap match's X25519 key by its signing key, so blocking someone a tap matched drops them from
    /// the dial proof as well as the doors — a block names a signing key only (state map `friend-record#1`).
    /// Bounded by ``maxRemembered``, as the lists it pairs.
    private var matchedKeyAgreementBySigningKey: [Data: Data] = [:]
    /// Runs when a match or a hand-off ending should re-run the run policy.
    var onPolicyInputsChanged: (() -> Void)?

    private let rendezvous: ProximityTapRendezvous
    private let now: () -> Date
    /// The Low Power Mode observer (the rendezvous never runs in it, §1.4), removed in `deinit`.
    private var lowPowerObserver: (any NSObjectProtocol)?

    /// A controller over `rendezvous`, which the store builds on itself as the host.
    init(rendezvous: ProximityTapRendezvous, now: @escaping () -> Date = Date.init) {
        self.rendezvous = rendezvous
        self.now = now
        self.presentation = TapToConnectPresentation(rendezvous: rendezvous)
        presentation.answer = { [weak self] yes in self?.answer(yes) }
        rendezvous.onTap = { [weak self] in self?.presentation.tapCount += 1 }
        rendezvous.onMatched = { [weak self] match in self?.matched(match) }
        rendezvous.onEnded = { [weak self] end in
            if end == .declinedThere { self?.presentation.declinedThereCount += 1 }
        }
        lowPowerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.onPolicyInputsChanged?() }
        }
    }

    isolated deinit {
        if let lowPowerObserver { NotificationCenter.default.removeObserver(lowPowerObserver) }
    }

    /// The person's answer: Start hangout or Not now to the question, or Not now while waiting, which
    /// takes a yes back (the other phone sees the link end; nothing long-term was sent).
    private func answer(_ yes: Bool) {
        if !yes, rendezvous.isWaitingForPeer {
            rendezvous.withdraw()
        } else {
            rendezvous.answer(yes)
        }
    }

    /// Whether the rendezvous radio is up (the seams reconcile a listener that says otherwise).
    var isListening: Bool { rendezvous.isRunning }

    /// Whether a matched pair is still waiting for the mesh to link them, as of now.
    var isHangoutPending: Bool {
        guard let pendingHangout else { return false }
        return pendingHangout.expiresAt > now()
    }

    /// Starts or stops the rendezvous — the run-policy seams' one verb for it.
    func apply(_ state: ProximityRunState) {
        if state.isRunning { rendezvous.start() } else { rendezvous.stop() }
    }

    /// The keys the mesh's join doors admit: kept friends (neither blocked nor removed) and the people a
    /// tap matched this launch, unless blocked since (state-map finding friend-record#1: a block made
    /// mid-hangout must close the door to them too). Never `nil`: every stranger outside it is refused.
    func meshDoorKeys(friends: [ProximityTrustedPeerRecord]) -> Set<Data> {
        let kept = friends.filter { $0.blockedAt == nil && $0.revokedAt == nil }.map(\.signingPublicKey)
        let blocked = Set(friends.filter { $0.blockedAt != nil }.map(\.signingPublicKey))
        return Set(kept.prefix(Self.maxRemembered)).union(matchedSigningKeys.subtracting(blocked))
    }

    /// Commits the slot the pending hand-off is waiting for, once its identity introduction arrived.
    /// Returns whether it committed one.
    @discardableResult
    func commitPendingSlot(in manager: MeshNetworkManager) -> Bool {
        guard let pendingHangout, isHangoutPending else { return false }
        // R2: bounded by the mesh's slot cap.
        for slot in manager.slots {
            guard let identity = NearbyPersonCard.identity(in: slot.coordinator.state),
                  IdentityService.fingerprintsMatch(identity.fingerprint, pendingHangout.fingerprint) else { continue }
            manager.commitManualProximity(slotID: slot.id)
            return true
        }
        return false
    }

    /// Whether the run policy must start the search over for the tap that just matched. Not while the matched
    /// person already holds a slot (two kept friends on Friends nearby: ``commitPendingSlot(in:)`` commits it),
    /// nor while a slot has not said who it is yet and may be theirs; the hand-off's loop asks again.
    func owesFreshSearch(in manager: MeshNetworkManager) -> Bool {
        guard isFreshSearchOwed, isHangoutPending, let pendingHangout else { return false }
        // R2: bounded by the mesh's slot cap.
        return !manager.slots.contains { slot in
            guard let identity = NearbyPersonCard.identity(in: slot.coordinator.state) else { return true }
            return IdentityService.fingerprintsMatch(identity.fingerprint, pendingHangout.fingerprint)
        }
    }

    /// The hand-off's search has started: nothing more is owed.
    func freshSearchStarted() { isFreshSearchOwed = false }

    /// Ends the hand-off: the peer committed, or the time ran out — which the page in front then says once
    /// (``TapToConnectPresentation/handOffFailedCount``), so a yes never ends in silence.
    ///
    /// - Parameter linked: Whether a peer committed before the window closed.
    func endHandOff(linked: Bool) {
        guard pendingHangout != nil else { return }
        pendingHangout = nil
        isFreshSearchOwed = false
        if !linked { presentation.handOffFailedCount += 1 }
        onPolicyInputsChanged?()
    }

    private func matched(_ match: ProximityTapRendezvousMatch) {
        recordMatch(signingPublicKey: match.signingPublicKey, fingerprint: match.fingerprint,
                    keyAgreementPublicKey: match.keyAgreementPublicKey)
    }

    /// The mesh's dial-proof candidates (ProximityKit 0.2.0): the people a tap matched, newest first,
    /// then the kept friends (neither blocked nor removed), most recently seen first. The mesh proves
    /// the first 24 when it dials and answers any of them when it is dialed; nobody else is sent a key.
    /// A tap match blocked since is left out wherever the vault knows their X25519 key (a kept friend's
    /// record does; a stranger's block stub does not, and their door is closed by ``meshDoorKeys(friends:)``).
    func meshDialProofKeys(friends: [ProximityTrustedPeerRecord]) -> [Data] {
        let kept = friends
            .filter { $0.blockedAt == nil && $0.revokedAt == nil && !$0.keyAgreementPublicKey.isEmpty }
            .sorted { $0.lastSeenAt > $1.lastSeenAt }
            .map(\.keyAgreementPublicKey)
        let blockedSigning = friends.filter { $0.blockedAt != nil }.map(\.signingPublicKey)
        let blocked = Set(friends.filter { $0.blockedAt != nil }.map(\.keyAgreementPublicKey))
            .union(blockedSigning.compactMap { matchedKeyAgreementBySigningKey[$0] })
        return matchedKeyAgreementKeys.filter { !blocked.contains($0) } + Array(kept.prefix(Self.maxRemembered))
    }

    /// Both people said yes to `signingPublicKey`'s owner: remember them for the doors and for Keep as
    /// friends?, and open the hand-off window (also the seam a unit test drives a match through).
    func recordMatch(signingPublicKey: Data, fingerprint: String, keyAgreementPublicKey: Data = Data()) {
        if matchedSigningKeys.count < Self.maxRemembered { matchedSigningKeys.insert(signingPublicKey) }
        if !keyAgreementPublicKey.isEmpty, matchedKeyAgreementBySigningKey.count < Self.maxRemembered {
            matchedKeyAgreementBySigningKey[signingPublicKey] = keyAgreementPublicKey
        }
        if !keyAgreementPublicKey.isEmpty, !matchedKeyAgreementKeys.contains(keyAgreementPublicKey) {
            matchedKeyAgreementKeys = Array(([keyAgreementPublicKey] + matchedKeyAgreementKeys).prefix(Self.maxRemembered))
        }
        if metByTappingFingerprints.count < Self.maxRemembered { metByTappingFingerprints.insert(fingerprint) }
        isFreshSearchOwed = true
        pendingHangout = PendingTapHangout(
            signingPublicKey: signingPublicKey, fingerprint: fingerprint,
            expiresAt: now().addingTimeInterval(Self.handOffSeconds)
        )
        onPolicyInputsChanged?()
    }

    /// A kept friend's short hangout, asked for with one tap (World-RoadTrip-Spec §2.6, a road trip's catch-up):
    /// the same hand-off window as a tap match — discovery runs on Home and the friend's slot is committed once their
    /// introduction arrives — without remembering them as met by tapping (they are a friend already, so the mesh's
    /// doors admit them). Whether it opened; refused while another hand-off is pending.
    func beginKeptFriendHandOff(signingPublicKey: Data, fingerprint: String) -> Bool {
        guard !isHangoutPending else { return false }
        pendingHangout = PendingTapHangout(
            signingPublicKey: signingPublicKey, fingerprint: fingerprint,
            expiresAt: now().addingTimeInterval(Self.handOffSeconds)
        )
        onPolicyInputsChanged?()
        return true
    }

    /// The question as the sheet draws it: the name sanitized, the look decoded within its bound.
    static func question(from question: ProximityTapRendezvousQuestion) -> TapToConnectQuestion {
        let name = ProximityDisplayName.sanitized(question.displayName, maxLength: 32)
        let appearance = try? JSONDecoder().decode(CompanionAppearance.self, from: question.look)
        return TapToConnectQuestion(displayName: name, appearance: appearance)
    }

    /// This person's companion look for the reveal: the standard look in a decoy session.
    static func look(of appearance: CompanionAppearance, decoy: Bool) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        do {
            return try encoder.encode(decoy ? CompanionAppearance.standard : appearance)
        } catch {
            return Data()
        }
    }
}
