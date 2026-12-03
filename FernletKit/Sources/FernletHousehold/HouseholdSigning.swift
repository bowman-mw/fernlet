// HouseholdSigning.swift
// FernletHousehold
//
// Who signs, and how a signature is checked. The household uses the keys each phone already has (its
// proximity identity: Ed25519 and X25519, device-only, never synced; plan section 4, "Who signs").
// This module cannot see ProximityKit, so the phone's identity reaches it through the protocol below;
// the adapter over the real identity belongs to the step that adds joining.

import CryptoKit
import FernletCrypto
import Foundation

/// Why a household value could not be signed, sealed or opened.
public nonisolated enum HouseholdCryptoError: Error, Equatable, Sendable {
    /// The phone's identity could not sign or agree a key.
    case identityUnavailable
    /// A key was not 32 bytes, or not a valid curve point.
    case invalidKey
    /// A transcript did not begin with the purpose it was to be signed under.
    case wrongPurpose
    /// A sealed value did not open: wrong key, wrong record, or changed bytes.
    case openFailed
    /// A value was too large to seal.
    case tooLarge
    /// No key that may seal new rows is held.
    case noWriteKey
}

/// This phone's identity as the household core needs it: its two public keys, a signature under a
/// purpose, and a key agreement with an ephemeral key someone sealed a wrap to.
///
/// `async` because the real identity lives on the main actor behind the keychain.
public protocol HouseholdDeviceIdentity: Sendable {
    /// This phone's public keys.
    var keys: HouseholdDeviceKeys { get }
    /// Signs a transcript that begins with `purpose` behind its 64-bit length.
    func sign(_ transcript: Data, purpose: CryptographicPurpose) async throws -> Data
    /// The X25519 secret between this phone's agreement key and an ephemeral public key.
    func sharedSecret(withEphemeralPublicKey ephemeral: Data) async throws -> SharedSecret
}

extension HouseholdDeviceIdentity {
    /// Signs a drafted row with this phone's key.
    public func sign(_ draft: HouseholdAuthoredDraft) async throws -> HouseholdAuthoredRow {
        guard draft.device == keys.signing else { throw HouseholdCryptoError.invalidKey }
        let signature = try await sign(draft.transcript,
                                       purpose: FernletCryptoPurpose.Signature.householdRowV1)
        return try draft.signed(with: signature)
    }
}

/// Checks Ed25519 signatures made under a registered purpose.
nonisolated enum HouseholdSignature {
    /// Whether `signature` is `signingKey`'s signature over `transcript`, and the transcript begins
    /// with `purpose` in the framing the registry declares for it.
    static func isValid(_ signature: Data, over transcript: Data, by signingKey: Data,
                        purpose: CryptographicPurpose) -> Bool {
        guard let message = purpose.signingBytes(transcript) else { return false }
        guard let key = try? Curve25519.Signing.PublicKey(rawRepresentation: signingKey) else { return false }
        return key.isValidSignature(signature, for: message)
    }
}
