// ProximityTrustStore.swift
// FernletConnections
//
// The trust questions Fernlet's features ask of its durable trust records, outside any one session's
// policy: whether a signing key belongs to a peer the device remembers and has not removed, and whether
// it is blocked. ProximityKit declared this protocol until 0.5.0 although no code there asked it; it is
// Fernlet's own now, unchanged. `ProximityTrustVault` conforms, and FernletSocial's features ask it
// through `FernletSocialHost`, which also holds the heart-eligibility check that asks both questions
// beside the host's fingerprint block list.

import Foundation

/// The durable trust records, as the two questions Fernlet's features ask of them: is a signing key a
/// remembered, unrevoked peer, and is it blocked.
///
/// Asked through FernletSocial's `FernletSocialHost.proximityTrustStore` wherever a feature is for kept
/// friends only: the friend-state and moderation-report exchanges before they take in or send a payload,
/// and the heart-eligibility check, `FernletSocialHost.isTrustedUnblockedPeer(signingPublicKey:fingerprint:)`,
/// before a heart from or to a peer is recorded, in person (`PresenceManager`) or routed (the session
/// hearts' ledger judge). ProximityKit's `ProximityTrustPolicy` is a different thing: the rule one session's
/// coordinator consults while its connection runs, which for a friend session trusts every peer; this
/// store answers what the device remembers, whichever session is running.
///
/// The conformer is ``ProximityTrustVault``, which also mints, normalizes and keeps the trusted-peer
/// records and audit rows Fernlet's snapshot persists. Its answers must come from the same records as
/// `FernletSocialHost.trustedProximityPeers`, which `PresenceManager` reads for the friends it derives
/// presence tags and a heart connection's sealing key from.
///
/// Main-actor, like ProximityKit's `ProximityHost` and the features that ask it.
@MainActor
public protocol ProximityTrustStore: AnyObject {
    /// Whether `signingPublicKey` belongs to a peer the device remembers and has not removed.
    ///
    /// - Parameter signingPublicKey: The peer's Ed25519 signing key.
    /// - Returns: `true` for a remembered, unrevoked peer.
    func isTrustedProximityPeer(signingPublicKey: Data) -> Bool

    /// Whether `publicKey` is blocked.
    ///
    /// - Parameter publicKey: The peer's Ed25519 signing key.
    /// - Returns: `true` for a blocked key.
    func isBlockedProximitySigningKey(_ publicKey: Data) -> Bool
}
