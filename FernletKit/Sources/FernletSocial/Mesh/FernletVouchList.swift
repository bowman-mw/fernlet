// FernletVouchList.swift
// FernletSocial/Mesh
//
// ProximityKit plan step A0.5.5 (seam S14's host half): the friend vouch list's content — the cache of
// lists committed peers sent, the Phase 2 broadcast gate, the list this device would send, the
// receive hygiene and the "Friend of " label. Since ProximityKit 0.5.0 the payload and its token are
// Fernlet's too, registered as a join message (`FernletVouchList.register(on:)`), which the composition
// (`FernletMeshFeatures`) does before the mesh can start. The mesh engine keeps the committed-slot gate, its
// `mesh.vouchList.droppedUncommittedSlot` line, the signature and both commit-time sends. The app reads
// ``FernletVouchList/vouchLabel(for:)`` alone.

import Foundation
import FernletDomainModel
import FernletFoundation
import ProximityKit

/// Sent after a verified handshake so peers can label strangers as "Friend of Aisha".
///
/// ProximityKit's own type until 0.5.0, moved here field for field: the four JSON keys are frozen, so a phone
/// on an older Fernlet reads this one's list and the other way around (`MeshFriendVouchListPayload` in
/// `FriendMintingTests` against ProximityKit 0.1.0's bytes).
public nonisolated struct MeshFriendVouchListPayload: Codable, Equatable, Sendable {
    /// Who vouches: the sender's own fingerprint, believed only when it is the verified sender's.
    public let voucherFingerprint: String
    /// The name the sender goes by, a peer's text.
    public let voucherDisplayName: String
    /// The fingerprints the sender keeps as friends.
    public let trustedFingerprints: [String]
    /// When the list lapses, by the sender's word.
    public let expiresAt: Date

    /// A list.
    public init(voucherFingerprint: String, voucherDisplayName: String, trustedFingerprints: [String], expiresAt: Date) {
        self.voucherFingerprint = voucherFingerprint
        self.voucherDisplayName = voucherDisplayName
        self.trustedFingerprints = trustedFingerprints
        self.expiresAt = expiresAt
    }
}

/// The friend vouch list's content: what this device would send a just-committed peer, and the labels
/// the lists committed peers sent compose ("Friend of Aisha").
///
/// A vouch list names the sender's whole trusted-peer graph, so both directions sit behind the Phase 2
/// gate (`isVouchListBroadcastEnabled`), off in shipping builds: nothing is built to send, and every
/// received list is dropped before it is cached. The cache is memory-only — never persisted across app
/// launches — and every cached list expires at most two hours after it was received.
///
/// Built by the composition (``FernletMeshFeatures``) over the features' host holder and the device
/// identity the mesh holds, and registered on the mesh as its join message (``register(on:)``). `@MainActor`, like the frames that drive it.
@MainActor
public final class FernletVouchList {

    /// voucherFingerprint → cached payload; never persisted across app launches
    private var vouchCache: [String: MeshFriendVouchListPayload] = [:]

    /// Phase 2 gate (Docs/Proximity-Mesh-Redesign-2026-07-10.md, "Phase 2 — Friend minting"):
    /// the vouch-list broadcast disclosed every unblocked trusted fingerprint to all session
    /// peers, and was dormant only because the trust vault had no production writers. Friend
    /// minting (Phase 2) is exactly what would have switched it on, so it is gated OFF here.
    /// Re-enable only with an explicit consent design for sharing the friend graph.
    var isVouchListBroadcastEnabled = false

    /// The host the trusted peers and the local display name are read from, and the namespace a
    /// voucher's name is sanitized under.
    private let meshHost: FernletMeshHost

    /// The device identity the mesh holds, whose fingerprint names this device as the voucher.
    private let identity: IdentityService

    /// A vouch list over `meshHost`'s host and `identity`.
    ///
    /// - Parameters:
    ///   - meshHost: The features' host holder.
    ///   - identity: The device identity the composition handed the mesh.
    init(meshHost: FernletMeshHost, identity: IdentityService) {
        self.meshHost = meshHost
        self.identity = identity
    }

    /// Returns a label like "Friend of Aisha" if any cached voucher lists this fingerprint as trusted.
    public func vouchLabel(for fingerprint: String) -> String? {
        let now = Date()
        return vouchCache.values
            .first { $0.expiresAt > now && $0.trustedFingerprints.contains(fingerprint) }
            .map { FernletSocialCopy.Session.friendOf($0.voucherDisplayName) }
    }

    /// The payload the mesh's vouch-list send would broadcast, or nil while the broadcast is disabled.
    /// Internal seam so tests can pin both the gate (default off ⇒ nil) and the machinery
    /// (forced on ⇒ correct fingerprint filtering) without a live transport.
    func vouchListPayloadForBroadcast() -> MeshFriendVouchListPayload? {
        guard isVouchListBroadcastEnabled else { return nil }
        let trusted = meshHost.host.trustedProximityPeers
            .filter { $0.blockedAt == nil && $0.revokedAt == nil }
            .map { $0.fingerprint }
        return MeshFriendVouchListPayload(
            voucherFingerprint: identity.localFingerprint,
            voucherDisplayName: displayName,
            trustedFingerprints: trusted,
            expiresAt: Date().addingTimeInterval(2 * 3600)
        )
    }

    /// Inbound counterpart of the Phase-2 vouch gate. While `isVouchListBroadcastEnabled` is
    /// off, inbound vouch lists are dropped wholesale — no cache write, no "Friend of …" label:
    /// the gate exists because vouch lists disclose a peer's friend graph without a consent
    /// design, and accepting/rendering them would keep that disclosure live on the receive side
    /// even with our own broadcast off. When enabled, the cached entry is hygiened: expiry is
    /// capped at the protocol's 2 h TTL (the wire value is sender-controlled) and the
    /// peer-supplied display name is sanitized before it is stored or rendered.
    /// Internal seam so tests can drive it without a live transport.
    func receiveVouchList(_ payload: MeshFriendVouchListPayload, senderFingerprint: String?) {
        guard isVouchListBroadcastEnabled else { return }
        guard payload.expiresAt > Date(),
              payload.voucherFingerprint == senderFingerprint else { return }
        let cappedExpiry = min(payload.expiresAt, Date().addingTimeInterval(2 * 3600))
        let name = ProximityDisplayName.peerDisplayName(payload.voucherDisplayName, in: meshHost.namespace)
        vouchCache[payload.voucherFingerprint] = MeshFriendVouchListPayload(
            voucherFingerprint: payload.voucherFingerprint,
            voucherDisplayName: name,
            trustedFingerprints: payload.trustedFingerprints,
            expiresAt: cappedExpiry
        )
    }

    /// Test seam: the cached (gated, capped, sanitized) vouch payload for a voucher, if any.
    func cachedVouchList(from voucherFingerprint: String) -> MeshFriendVouchListPayload? {
        vouchCache[voucherFingerprint]
    }

    /// The advertised local display name (shared coercion; see `PeerDisplayNames.swift`).
    private var displayName: String { meshHost.host.resolvedProximityDisplayName }

    /// Registers this list as what Fernlet says to each person let into the mesh, and as what it reads from each
    /// person who is in, under the token and the fields it has always had.
    ///
    /// Called by the composition before the mesh can start, so no first connection goes without. ProximityKit
    /// holds the closures and they hold this list strongly; the list never holds the mesh, so there is no cycle.
    ///
    /// - Parameter mesh: The mesh to register on.
    /// - Returns: Whether ProximityKit took it; `false` means nothing is sent or read.
    func register(on mesh: MeshNetworkManager) -> Bool {
        mesh.registerJoinMessage(
            forToken: PayloadType.meshFriendVouchList.rawValue,
            content: { self.vouchListPayloadForBroadcast() },
            handler: { _, plaintext, peer in self.receive(plaintext, from: peer?.fingerprint) })
    }

    /// Reads a list a committed peer sent. ProximityKit has checked the seat and the signature; the voucher is
    /// bound to `fingerprint`, the verified sender's, in ``receiveVouchList(_:senderFingerprint:)``. While the
    /// gate is off the bytes are not even decoded.
    ///
    /// - Parameters:
    ///   - plaintext: The payload's bytes, a peer's.
    ///   - fingerprint: The verified sender, or nil when ProximityKit credited none, which no list matches.
    func receive(_ plaintext: Data, from fingerprint: String?) {
        guard isVouchListBroadcastEnabled else { return }
        do {
            receiveVouchList(
                try JSONDecoder().decode(MeshFriendVouchListPayload.self, from: plaintext), senderFingerprint: fingerprint)
        } catch {
            FernletAuditLog.log("mesh.vouchList.undecodable")
        }
    }
}
