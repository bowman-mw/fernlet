// HouseholdJoiningExchange+Mesh.swift
// FernletSocial/Household
//
// Household step 2c, part 2: the joining exchange over the composition's mesh. The gate is a committed, verified,
// direct link to a person this phone has not blocked who advertises the `household` capability: a slot with its
// fingerprint set, its coordinator connected, the two fingerprints matching. It is NOT road trips' kept-friend gate
// (`isTrustedUnblockedPeer`): the owner picked "anyone in the hangout whose phone is linked to yours", and a
// roommate met that day is not a kept friend yet. A person reached only through someone else, a pre-commit
// candidate and a blocked key or fingerprint are not links. Every send is sealed to the slot's verified key over the
// captured-slot feature send, through the host's pinning helper; nothing rides the routed store.

import FernletDomainModel
import FernletFoundation
import Foundation
import ProximityKit

extension HouseholdJoiningExchange {

    /// The composition's exchange over `mesh`, its features' host holder and the live identity.
    ///
    /// - Parameters:
    ///   - mesh: The composition's mesh, held weakly.
    ///   - meshHost: The features' host holder: the block questions, the namespace the capability is read in and
    ///     the one helper that pins the host for a spawned task.
    ///   - identity: The live identity the composition holds; the household identity is made over it when needed.
    convenience init(mesh: MeshNetworkManager, meshHost: FernletMeshHost, identity: IdentityService) {
        let gate = HouseholdJoinMeshGate(mesh: mesh, meshHost: meshHost)
        self.init(links: { gate.links().map(\.link) },
                  deliver: { link, payload in gate.deliver(payload, to: link) },
                  spawn: { work in meshHost.spawnHostPinned { await work() } },
                  identity: { HouseholdProximityIdentity(identity: identity) })
    }

    /// Registers the `.householdJoin` handler on the mesh's payload token door. The committed-slot gate has run; the
    /// handler requires the sender to be a link now, by key and fingerprint, and a well-formed body within its
    /// bound. Sealed (in Fernlet's `payloads.sealingRequired`). The handler holds this exchange weakly.
    ///
    /// - Parameter mesh: The mesh to register on: the composition's, while it is built.
    func registerHandler(on mesh: MeshNetworkManager) {
        mesh.registerPayloadHandler(forToken: PayloadType.householdJoin.rawValue) { [weak self] _, plaintext, peer in
            guard let self, let peer else { return }
            self.receive(plaintext, from: peer)
        }
    }
}

/// The mesh half of joining's gate: which slots are links, and the one sealed send.
@MainActor
final class HouseholdJoinMeshGate {
    /// The most slots read (the mesh's own cap is far lower).
    static let maxSlotsRead = 32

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
    func links() -> [(slot: PeerSlot, link: HouseholdJoinLink)] {
        guard let mesh else { return [] }
        let capabilities = meshHost.namespace.family.vocabulary.capabilities
        let host = meshHost.host
        return mesh.slots.prefix(Self.maxSlotsRead).compactMap { slot in
            let link = Self.link(slotFingerprint: slot.fingerprint, state: slot.coordinator.state,
                                 capabilities: capabilities) { peer in
                host.proximityTrustStore.isBlockedProximitySigningKey(peer.signingPublicKey)
                    || host.isBlockedFingerprint(peer.fingerprint)
            }
            return link.map { (slot, $0) }
        }
    }

    /// Sends `payload` to `link`'s slot, sealed to its verified key, in a task that pins the host.
    func deliver(_ payload: HouseholdJoinPayload, to link: HouseholdJoinLink) {
        guard let target = links().first(where: { $0.link == link }) else { return }
        let slot = target.slot
        meshHost.spawnHostPinned { [weak self] in
            guard let mesh = self?.mesh else { return }
            await mesh.sendFeatureEnvelope(PayloadType.householdJoin.rawValue, encodable: payload, via: slot, sealed: true)
        }
    }

    /// The link a slot is, or nil: its fingerprint is set (committed), its coordinator is connected (or
    /// transferring) with the peer it verified, the two fingerprints match, the peer advertises `household`, and it
    /// is not blocked.
    ///
    /// - Parameters:
    ///   - slotFingerprint: The slot's fingerprint, set at its commit.
    ///   - state: The slot coordinator's state.
    ///   - capabilities: The host namespace's capability rules.
    ///   - isBlocked: Whether this phone has blocked the peer, by key or by fingerprint.
    static func link(slotFingerprint: String?, state: ProximityCoordinator.State,
                     capabilities: ProximityNamespace.Capabilities,
                     isBlocked: (ProximityCoordinator.PeerIdentity) -> Bool) -> HouseholdJoinLink? {
        guard let slotFingerprint else { return nil }
        let peer: ProximityCoordinator.PeerIdentity
        switch state {
        case .connected(let connected), .transferring(let connected, _): peer = connected
        default: return nil
        }
        guard IdentityService.fingerprintsMatch(peer.fingerprint, slotFingerprint),
              peer.supports(ProximityCapability.household.rawValue, in: capabilities), !isBlocked(peer) else { return nil }
        return HouseholdJoinLink(fingerprint: slotFingerprint, signingKey: peer.signingPublicKey,
                                 agreementKey: peer.keyAgreementPublicKey)
    }
}
