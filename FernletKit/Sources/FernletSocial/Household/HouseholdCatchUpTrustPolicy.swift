// HouseholdCatchUpTrustPolicy.swift
// FernletSocial/Household
//
// Who may speak on one connection of the household radio (household step 3a): the one device its code named,
// for as long as this phone looks for that device, and nobody else.
//
// ProximityKit asks this of every envelope before it looks at anything in it, the sealed introduction among
// them. That matters there: a sealed introduction is checked against the expected device's AGREEMENT key, which
// is a public key its sender merely writes down. The line's own seal (`HouseholdCatchUpSealedChannel`) lets nobody
// without one of the two devices' private keys get as far as that, and it says nothing of signing keys: that the
// connection is with the one signing key the roster has for that device is held here, and in the radio, which asks
// the same of whoever the coordinator says is there.

import Foundation
import ProximityKit

/// The trust policy of one connection: everybody but one device is refused. Keeps no record: one connection would
/// write several, and the log they go to is the one of the people this person trusted.
@MainActor
final class HouseholdCatchUpTrustPolicy: ProximityTrustPolicy {
    /// The signing key of the device the connection is with.
    private let device: Data
    /// Whether that device is still one this phone looks for.
    private let isPartner: () -> Bool

    /// The policy of a connection with `device`.
    init(device: Data, isPartner: @escaping () -> Bool) {
        self.device = device
        self.isPartner = isPartner
    }

    private func mayTalk(_ key: Data) -> Bool { key == device && isPartner() }

    /// Anybody else counts as revoked rather than blocked: the connection then ends at once, and its place is
    /// free again.
    func isRevokedProximitySigningKey(_ publicKey: Data) -> Bool { !mayTalk(publicKey) }

    /// The same question, so that no path takes a word from anybody else.
    func isBlockedProximitySigningKey(_ publicKey: Data) -> Bool { !mayTalk(publicKey) }

    /// Nobody is confirmed for being trusted: the radio commits by itself, once it has read the roster again.
    func isTrustedProximityPeer(signingPublicKey: Data) -> Bool { false }

    /// Nothing is kept.
    func recordSessionAudit(_ audit: ProximitySessionAudit) {}
}
