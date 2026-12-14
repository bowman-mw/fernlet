// HouseholdCatchUpSealedChannel.swift
// FernletSocial/Household
//
// The line between two devices of a household (step 3a): ProximityKit's channel with everything on it sealed, from
// the first frame on, both ways.
//
// WHY. The connection under it is encrypted to whoever holds it, and it accepts any certificate. So somebody can
// stand between two phones that look for each other, answer each with the other's code, and pass their frames on.
// ProximityKit seals the introduction to the one device it is for; every envelope behind it carries the sender's
// two lasting public keys, the recipient's fingerprint, the payload's token and title in the clear, and a catch-up's
// first heartbeat would give them away. Inside this seal whoever passes the frames on learns how large they are, when
// they go and that these two belong together, and nothing that lasts.
//
// WHAT IT PROVES. The key comes from both devices' lasting agreement keys, so only those two can make a frame that
// opens, and whose it is and for whom is in what it authenticates: a frame sent back, or from another pair, does not
// open. One that does not open is dropped here and never reaches the coordinator. (`IdentityService.seal` would not do:
// with it anybody who knows a device's public key can seal to it.) It does not prove which SIGNING key the other side
// has, nor that a frame is new. Those stay where they are: the coordinator checks each envelope's signature, age and
// number, and the connection's trust policy takes no signing key but the one expected
// (`HouseholdCatchUpTrustPolicy`), so that a connection is still bound to that one key.
//
// ProximityKit has a seal of its own for every frame since 0.3.0 (`ProximityCoordinator.sealEveryFrame`), which
// only its own pair session can ask for. Once it is public this file can go, in a build in which both sides change.
//
//   frame: 12 nonce ‖ ciphertext ‖ 16 tag        ChaCha20-Poly1305
//   key: X25519 of the two agreement keys, HKDF-SHA256 under `fernlet.household.radio.line.v1`
//   authenticated: `fernlet.household.radio.frame.v1` ‖ 16 household ‖ 32 sender's signing key ‖ 32 recipient's

import Combine
import CryptoKit
import FernletConnections
import FernletCrypto
import FernletHousehold
import Foundation
import ProximityKit

extension IdentityService {
    /// The key this device and the one with `agreementKey` seal every frame between them under: ProximityKit's
    /// `pairSecret(with:purpose:)` under a salt of its own (`FernletFeaturePurposes.householdRadioLineV1`). The same on
    /// both sides.
    ///
    /// - Throws: `IdentityError.notProvisioned` with no key of one's own, `.invalidKeyData` for a key that is none, or
    ///   what the door throws.
    func householdRadioLineKey(with agreementKey: Data) throws -> SymmetricKey {
        guard !localKeyAgreementPublicKey.isEmpty else { throw IdentityError.notProvisioned }
        guard let theirs = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: agreementKey) else {
            throw IdentityError.invalidKeyData
        }
        return try pairSecret(with: theirs, purpose: FernletFeaturePurposes.householdRadioLineV1)
    }
}

/// The seal of one line: between this device and one other, in one household.
nonisolated struct HouseholdCatchUpLineSeal: Sendable {
    /// Bytes a frame is longer sealed than not.
    static let overhead = 12 + 16
    /// The largest frame taken. The largest message there is makes one of about 1.4 MB: ProximityKit writes an envelope as
    /// JSON, its sealed payload in base 64.
    static let maxFrameBytes = 2 * 1024 * 1024

    private let key: SymmetricKey
    private let household: HouseholdID
    /// This device's signing key.
    private let me: Data
    /// The other device's.
    private let other: Data

    /// The seal between the devices that sign with `me` and `other`, under the key only those two can work out.
    init(key: SymmetricKey, household: HouseholdID, me: Data, other: Data) {
        self.key = key
        self.household = household
        self.me = me
        self.other = other
    }

    /// A frame of this device's, for the other.
    func seal(_ frame: Data) throws -> Data {
        // purpose: FernletCryptoPurpose.AEAD.householdRadioFrameV1 leads the authenticated data.
        try ChaChaPoly.seal(frame, using: key, authenticating: authenticated(from: me, to: other)).combined
    }

    /// The frame the other device sealed for this one, or nil for anything else.
    func open(_ sealed: Data) -> Data? {
        guard sealed.count > Self.overhead, sealed.count <= Self.maxFrameBytes else { return nil }
        do {
            // purpose: FernletCryptoPurpose.AEAD.householdRadioFrameV1 leads the authenticated data.
            return try ChaChaPoly.open(try ChaChaPoly.SealedBox(combined: sealed), using: key, authenticating: authenticated(from: other, to: me))
        } catch {
            // Not the other device's: somebody else's frame, or a damaged one.
            return nil
        }
    }

    private func authenticated(from sender: Data, to recipient: Data) -> Data {
        FernletCryptoPurpose.AEAD.householdRadioFrameV1.data + household.bytes + sender + recipient
    }
}

/// ProximityKit's channel to one device with every frame on it sealed (``HouseholdCatchUpLineSeal``). What a coordinator
/// over it sends goes out sealed, and it hears only what that one device sealed for this one.
@MainActor
final class HouseholdCatchUpSealedChannel: ProximityPeerChannel {
    private let channel: any ProximityPeerChannel
    private let line: HouseholdCatchUpLineSeal
    /// Whether the radio has read the roster again and commits. Until then only introductions go out: a coordinator
    /// answers a heartbeat as soon as it knows who sends it, and the other side may commit first, so somebody blocked
    /// since the dial would be told once more that this phone is there. The answer is not owed: a heartbeat is sent as best
    /// effort, as nothing else is before the commit.
    var isCommitted = false

    /// `channel` with everything on it sealed by `line`.
    init(_ channel: any ProximityPeerChannel, line: HouseholdCatchUpLineSeal) {
        self.channel = channel
        self.line = line
    }

    var peer: PeerHandle { channel.peer }
    var state: AnyPublisher<PeerTransportState, Never> { channel.state }
    var connectedPeers: [PeerHandle] { channel.connectedPeers }

    /// What the other device sealed, opened. Anything else never gets further than here.
    var inbound: AnyPublisher<InboundPeerFrame, Never> {
        let line = self.line
        return channel.inbound.compactMap { frame in
            line.open(frame.data).map { opened in
                InboundPeerFrame(peer: frame.peer, data: opened, receivedAt: frame.receivedAt, bytesReceived: frame.bytesReceived)
            }
        }.eraseToAnyPublisher()
    }

    func send(_ data: Data, to peer: PeerHandle, mode: PeerDeliveryMode) async throws {
        guard isCommitted || mode == .reliable else { return }
        try await channel.send(try line.seal(data), to: peer, mode: mode)
    }

    func notifyConnected() { channel.notifyConnected() }
    func startAdvertising(discoveryInfo: [String: String]) async throws { try await channel.startAdvertising(discoveryInfo: discoveryInfo) }
    func startBrowsing() async throws { try await channel.startBrowsing() }
    func invite(_ peer: PeerHandle) async throws { try await channel.invite(peer) }
    func accept(_ invite: PeerPendingInvite) async throws { try await channel.accept(invite) }
    func disconnect() async { await channel.disconnect() }
}
