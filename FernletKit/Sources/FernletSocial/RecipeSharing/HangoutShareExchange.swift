// HangoutShareExchange.swift
// FernletSocial/RecipeSharing
//
// Recipes and workouts over a hangout's own link (owner, 2026-12-17). A hangout rests the nearby share
// radio, so that nobody has to wait for it to end to send something, a share to a person linked in the
// hangout goes over the link the hangout already has: sealed to their seat, as one envelope, arriving at
// once. This file is the mesh half, in the road trip's shape (`RoadTripExchange`): the two handlers on the
// mesh's payload token door, who can be reached, and the one send. What a share is, and every rule a
// received one is held to (size, format, rate, queue), stays the share manager's
// (`ProximityRecipeShareManager`), which this hands a received body to and which asks this to send.
//
// One envelope is enough. A recipe's body is at most 1 MiB with its picture
// (`ProximityRecipeSharePayload.maxWireBytes`); base64'd, sealed and base64'd again it is under 2 MiB, and
// the mesh's frame ceiling is 16 MiB for the whole signed envelope (a road trip photo's pieces are 1 MiB
// each for the same reason). A workout's is under 21 KiB.

import Foundation
import FernletDomainModel
import FernletFoundation
import ProximityKit

/// The hangout's link for recipe and workout shares: who a share can reach over it, the send, and the
/// gates a received one passes before the share manager sees it.
///
/// - **Who it reaches:** a committed slot whose transport-verified peer is not blocked and advertises the
///   `shares` capability (``reachablePeople()``). Not only kept friends: everyone in a hangout was let
///   into it, and the nearby radio takes a share from any phone the sender picks. A person on a Fernlet
///   from before this advertises nothing, is not listed, and keeps the radio's route.
/// - **A send** is sealed to the slot's verified key and answers whether it was handed to the link.
///   "Sent" keeps its meaning: handed over, never delivered.
/// - **A received share** passes, in order: ``isEnabledProvider`` (the app: never in a decoy),
///   ``takesSharesProvider`` (the person's nearby-shares switch), the block list, and that its sender is
///   the verified peer of a slot committed now. Then the share manager's own rules.
///
/// Built by the composition (``FernletMeshFeatures``) over its mesh, held weakly, and the features' host
/// holder. `@MainActor`, like the mesh and the frames that drive it. It keeps no state of its own.
@MainActor
public final class HangoutShareExchange {

    /// The most slots read for one answer (the mesh's own slot cap is far lower).
    static let maxSlotsRead = 32

    /// A person a share can reach over the hangout's link.
    public nonisolated struct Person: Equatable, Sendable {
        /// Their verified signing-key fingerprint.
        public let fingerprint: String
        /// The name they are linked under; empty when they withheld it.
        public let displayName: String

        /// A person.
        public init(fingerprint: String, displayName: String) {
            self.fingerprint = fingerprint
            self.displayName = displayName
        }
    }

    /// Whether shares may cross the hangout's link at all, either way (the app: never in a decoy
    /// session); nil means no.
    public var isEnabledProvider: (() -> Bool)?

    /// Whether this device takes a share somebody else began: the person's nearby-shares switch, which
    /// is about receiving unasked. It gates the `shares` advertisement and every receive, never a send;
    /// nil means no.
    public var takesSharesProvider: (() -> Bool)?

    /// A share that passed this exchange's gates: its payload type, the sender's name as the envelope
    /// signed it, the opened body, and the sender's verified identity. The share manager's.
    public var onShare: ((PayloadType, String, Data, ProximityCoordinator.PeerIdentity) -> Void)?

    /// Test seam: stands in for the mesh's send (no radio behind test slots), with the recipient's
    /// fingerprint and the payload's type, and answers what the send would.
    var sendForTesting: ((String, PayloadType, any Encodable) -> Bool)?

    /// The mesh the handlers are registered on and the sends go through. Weak: the composition owns it.
    private weak var mesh: MeshNetworkManager?

    /// The host the block question is put to and the namespace the capability is read in.
    private let meshHost: FernletMeshHost

    /// An exchange over `mesh` and `meshHost`.
    ///
    /// - Parameters:
    ///   - mesh: The composition's mesh, held weakly.
    ///   - meshHost: The features' host holder.
    init(mesh: MeshNetworkManager, meshHost: FernletMeshHost) {
        self.mesh = mesh
        self.meshHost = meshHost
    }

    /// Whether this device would take a share now: both gates open. What the `shares` capability follows.
    var takesShares: Bool {
        isEnabledProvider?() == true && takesSharesProvider?() == true
    }

    // MARK: - Inbound

    /// Registers the `.recipeShare` and `.workoutShare` handlers on the mesh's payload token door. The
    /// committed-slot gate has run; both tokens are sealed (in Fernlet's `payloads.sealingRequired`). The
    /// handlers hold this exchange weakly, so the mesh retaining them forms no cycle.
    ///
    /// - Parameter mesh: The mesh to register on: the composition's, while it is built.
    func registerHandlers(on mesh: MeshNetworkManager) {
        for type in [PayloadType.recipeShare, .workoutShare] {
            mesh.registerPayloadHandler(forToken: type.rawValue) { [weak self] envelope, plaintext, peer in
                guard let self, let peer else { return }
                self.receive(type, senderName: envelope.senderDisplayName, plaintext: plaintext, from: peer)
            }
        }
    }

    /// One received body from `peer`, through the gates, to the share manager.
    ///
    /// - Parameters:
    ///   - type: `.recipeShare` or `.workoutShare`.
    ///   - senderName: The sender's name as the envelope signed it; the linked name stands in when empty.
    ///   - plaintext: The opened body, not yet read.
    ///   - peer: The transport-verified sender.
    func receive(
        _ type: PayloadType, senderName: String, plaintext: Data, from peer: ProximityCoordinator.PeerIdentity
    ) {
        guard isEnabledProvider?() == true else { return }
        guard takesSharesProvider?() == true else {
            FernletAuditLog.log("mesh.shares.droppedSwitchOff")
            return
        }
        guard !meshHost.host.isBlockedFingerprint(peer.fingerprint), isLinked(peer) else {
            FernletAuditLog.log("mesh.shares.droppedUntrustedSender")
            return
        }
        onShare?(type, senderName.isEmpty ? peer.displayName : senderName, plaintext, peer)
    }

    // MARK: - Outbound

    /// The people a share can reach now, in the mesh's slot order, each once: the verified peers of the
    /// committed slots that are not blocked and advertise `shares`. Empty while the gate is closed.
    public func reachablePeople() -> [Person] {
        guard isEnabledProvider?() == true else { return [] }
        var people: [Person] = []
        // R2: bounded by the slots read.
        for target in reachableSlots()
        where !people.contains(where: { IdentityService.fingerprintsMatch($0.fingerprint, target.peer.fingerprint) }) {
            people.append(Person(fingerprint: target.peer.fingerprint, displayName: target.peer.displayName))
        }
        return people
    }

    /// Sends `payload` under `type` to `fingerprint`'s seat, sealed to its verified key.
    ///
    /// - Parameters:
    ///   - type: `.recipeShare` or `.workoutShare`.
    ///   - payload: The share's wire body, as the nearby radio sends it.
    ///   - fingerprint: One of ``reachablePeople()``.
    /// - Returns: Whether it was handed to the link; `false` when the person is out of reach, the gate
    ///   is closed, or the send failed. Never "delivered".
    public func send(_ type: PayloadType, _ payload: some Encodable, to fingerprint: String) async -> Bool {
        guard isEnabledProvider?() == true, type == .recipeShare || type == .workoutShare,
              let target = reachableSlots().first(where: {
                  IdentityService.fingerprintsMatch($0.peer.fingerprint, fingerprint)
              }) else { return false }
        if let sendForTesting { return sendForTesting(target.peer.fingerprint, type, payload) }
        guard let mesh else { return false }
        return await mesh.sendFeatureEnvelopeReportingResult(
            type.rawValue, encodable: payload, via: target.slot, sealed: true)
    }

    // MARK: - Who is linked

    /// The committed slots a share can reach, with their verified peers.
    private func reachableSlots() -> [(slot: PeerSlot, peer: ProximityCoordinator.PeerIdentity)] {
        linkedSlots().filter { target in
            target.peer.supports(ProximityCapability.shares.rawValue,
                                 in: meshHost.namespace.family.vocabulary.capabilities)
                && !meshHost.host.isBlockedFingerprint(target.peer.fingerprint)
        }
    }

    /// The committed slots, each with the verified peer its fingerprint names.
    private func linkedSlots() -> [(slot: PeerSlot, peer: ProximityCoordinator.PeerIdentity)] {
        guard let mesh else { return [] }
        return mesh.slots.prefix(Self.maxSlotsRead).compactMap { slot in
            guard let fingerprint = slot.fingerprint, let peer = Self.connectedPeer(slot.coordinator.state),
                  IdentityService.fingerprintsMatch(peer.fingerprint, fingerprint) else { return nil }
            return (slot, peer)
        }
    }

    /// Whether `peer` is the verified peer of a slot committed now, by key and by fingerprint.
    private func isLinked(_ peer: ProximityCoordinator.PeerIdentity) -> Bool {
        linkedSlots().contains {
            $0.peer.signingPublicKey == peer.signingPublicKey
                && IdentityService.fingerprintsMatch($0.peer.fingerprint, peer.fingerprint)
        }
    }

    /// The identity of a connected (committed) coordinator; nil in any other state.
    private static func connectedPeer(_ state: ProximityCoordinator.State) -> ProximityCoordinator.PeerIdentity? {
        switch state {
        case .connected(let peer), .transferring(let peer, _): return peer
        default: return nil
        }
    }
}
