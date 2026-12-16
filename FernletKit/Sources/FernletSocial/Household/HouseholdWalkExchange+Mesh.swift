// HouseholdWalkExchange+Mesh.swift
// FernletSocial/Household
//
// Household step 4c: the walk exchange over the composition's mesh. The gate is a committed, verified, direct link
// to a person this phone has not blocked: a slot with its fingerprint set, its coordinator connected, the two
// fingerprints matching, neither the key nor the fingerprint blocked. Unlike joining's gate it asks for no
// capability: a build from before 4c drops the unknown token, so an offer sent to it is lost and nothing else
// happens. A person reached only through someone else (`sessionParticipants`) is never a link. Every send is sealed
// to the slot's verified key over the captured-slot feature send, through the host's pinning helper; nothing rides
// the routed store. The name an offer shows is the hangout's (the session roster's, disclosed after the commit),
// through `PeerNameDisplay.firstName`, so a fingerprint is never shown as a name.

import FernletConnections
import FernletDomainModel
import Foundation
import ProximityKit

extension HouseholdWalkExchange {

    /// The composition's exchange over `mesh` and its features' host holder.
    ///
    /// - Parameters:
    ///   - mesh: The composition's mesh, held weakly.
    ///   - meshHost: The features' host holder: the block questions, the namespace and the pinning helper.
    convenience init(mesh: MeshNetworkManager, meshHost: FernletMeshHost) {
        let gate = HouseholdWalkMeshGate(mesh: mesh, meshHost: meshHost)
        self.init(links: { gate.links().map(\.link) },
                  deliver: { link, message in gate.deliver(message, to: link) },
                  now: { Date() })
    }

    /// Registers the `.householdWalk` handler on the mesh's payload token door. The committed-slot gate has run; the
    /// exchange requires the sender to be a link now, by key and fingerprint, that ``mayTalk`` lets through, and a
    /// well-formed body within its bound. Sealed (in Fernlet's `payloads.sealingRequired`). The handler holds this
    /// exchange weakly.
    ///
    /// - Parameter mesh: The mesh to register on: the composition's, while it is built.
    func registerHandler(on mesh: MeshNetworkManager) {
        mesh.registerPayloadHandler(forToken: PayloadType.householdWalk.rawValue) { [weak self] _, plaintext, peer in
            guard let self, let peer else { return }
            self.receive(plaintext, signingKey: peer.signingPublicKey, fingerprint: peer.fingerprint)
        }
    }

    /// A slot committed: its peer, when it is a link, is offered this phone's walk if one is open and fresh.
    ///
    /// - Parameters:
    ///   - slot: The committed seat, as it stood at the commit.
    ///   - peer: Its peer's verified identity.
    ///   - meshHost: The features' host holder, for the block questions and the name.
    ///   - mesh: The mesh, for the name the roster holds.
    func slotCommitted(_ slot: PeerSlot, peer: ProximityCoordinator.PeerIdentity, meshHost: FernletMeshHost,
                       mesh: MeshNetworkManager) {
        let host = meshHost.host
        guard let link = HouseholdWalkMeshGate.link(
            slotID: slot.id, slotFingerprint: slot.fingerprint, peer: peer,
            name: HouseholdWalkMeshGate.name(of: peer, mesh: mesh, namespace: meshHost.namespace),
            isBlocked: { host.proximityTrustStore.isBlockedProximitySigningKey($0.signingPublicKey)
                || host.isBlockedFingerprint($0.fingerprint) }) else { return }
        linked(link)
    }
}

/// The mesh half of the walk exchange's gate: which slots are links, and the one sealed send.
@MainActor
final class HouseholdWalkMeshGate {
    /// The mesh. Weak: the composition owns it.
    private weak var mesh: MeshNetworkManager?
    /// The features' host holder.
    private let meshHost: FernletMeshHost

    /// A gate over `mesh` and `meshHost`.
    init(mesh: MeshNetworkManager, meshHost: FernletMeshHost) {
        self.mesh = mesh
        self.meshHost = meshHost
    }

    /// The committed slots that are links now, with the link each is, in the mesh's slot order.
    func links() -> [(slot: PeerSlot, link: HouseholdWalkLink)] {
        guard let mesh else { return [] }
        let host = meshHost.host
        let namespace = meshHost.namespace
        return mesh.slots.prefix(HouseholdWalkExchange.maxLinksRead).compactMap { slot in
            guard let peer = Self.connectedPeer(slot.coordinator.state) else { return nil }
            let link = Self.link(slotID: slot.id, slotFingerprint: slot.fingerprint, peer: peer,
                                 name: Self.name(of: peer, mesh: mesh, namespace: namespace)) { peer in
                host.proximityTrustStore.isBlockedProximitySigningKey(peer.signingPublicKey)
                    || host.isBlockedFingerprint(peer.fingerprint)
            }
            return link.map { (slot, $0) }
        }
    }

    /// Sends `message` to `link`'s slot, sealed to its verified key, in a task that pins the host. A slot that is
    /// no longer that link (gone, or another key) is sent nothing.
    func deliver(_ message: HouseholdWalkMessage, to link: HouseholdWalkLink) {
        guard let target = links().first(where: { $0.link.slotID == link.slotID && $0.link.signingKey == link.signingKey })
        else { return }
        let slot = target.slot
        meshHost.spawnHostPinned { [weak self] in
            guard let mesh = self?.mesh else { return }
            await mesh.sendFeatureEnvelope(PayloadType.householdWalk.rawValue, encodable: message, via: slot, sealed: true)
        }
    }

    /// The link a committed slot's peer is, or nil: the slot's fingerprint is set and matches the peer's, and the
    /// peer is not blocked by key or fingerprint. No capability is asked for.
    ///
    /// - Parameters:
    ///   - slotID: The slot's id.
    ///   - slotFingerprint: The slot's fingerprint, set at its commit.
    ///   - peer: The peer the slot's coordinator verified.
    ///   - name: The name the hangout shows for the peer.
    ///   - isBlocked: Whether this phone has blocked the peer, by key or by fingerprint.
    static func link(slotID: UUID, slotFingerprint: String?, peer: ProximityCoordinator.PeerIdentity, name: String,
                     isBlocked: (ProximityCoordinator.PeerIdentity) -> Bool) -> HouseholdWalkLink? {
        guard let slotFingerprint, IdentityService.fingerprintsMatch(peer.fingerprint, slotFingerprint),
              !isBlocked(peer) else { return nil }
        return HouseholdWalkLink(slotID: slotID, signingKey: peer.signingPublicKey, fingerprint: slotFingerprint,
                                 name: name)
    }

    /// The identity of a connected (committed) coordinator; nil in any other state.
    static func connectedPeer(_ state: ProximityCoordinator.State) -> ProximityCoordinator.PeerIdentity? {
        switch state {
        case .connected(let peer), .transferring(let peer, _): return peer
        default: return nil
        }
    }

    /// The first name the hangout shows for `peer`: the session roster's name for them (disclosed after the
    /// commit), else the one they introduced, through the name filter (a placeholder when it is no name).
    static func name(of peer: ProximityCoordinator.PeerIdentity, mesh: MeshNetworkManager,
                     namespace: ProximityNamespace) -> String {
        let rostered = mesh.sessionRoster.first {
            IdentityService.fingerprintsMatch($0.fingerprint, peer.fingerprint)
        }?.displayName
        return PeerNameDisplay.firstName(rostered ?? peer.displayName, fingerprint: peer.fingerprint, in: namespace)
    }
}
