// HouseholdProximityIdentity.swift
// FernletSocial/Household
//
// Household step 2c, part 1: the phone's proximity identity as the household core needs it. The core
// (FernletHousehold) signs and agrees keys through `HouseholdDeviceIdentity` and never sees ProximityKit;
// this is the one adapter over ProximityKit's `IdentityService`, the live one the app's door built
// (never one of its own: KeyCustodyBoundaryTests holds every construction to the app's factory).
//
// ProximityKit's identity signs only under a `ProximityCryptographicPurpose`, so each FernletCrypto purpose
// the core signs under has a twin here, minted with `featureSignature(_:framing:)` and spelled and framed
// byte for byte as the registry entry, as `FernletFeatureSignatures` does for the activities and the
// moderation report. ProximityNamespaceGoldenTests' `hostSignatureTwins` holds each pair to the same
// spelling, framing and accepted bytes.

import CryptoKit
import FernletCrypto
import FernletHousehold
import Foundation
import ProximityKit

/// The labels the household core's signed transcripts are signed and verified under through ProximityKit's
/// `IdentityService`: a household row, a roster statement (a newcomer's consent inside an `added`) and a key's
/// certificate.
///
/// Each is minted with its host mint, `ProximityCryptographicPurpose.featureSignature(_:framing:)`, from a source
/// literal, `.lengthPrefixed` because the core writes its purpose as a transcript's first field behind a 64-bit
/// length. Each is spelled and framed exactly as the FernletCrypto registry entry the core frames the transcript
/// under, its twin until plan step C1 retires the twins. The spellings and framings are frozen protocol data: a
/// changed byte orphans every row, statement and key a household holds.
///
/// `nonisolated` against the module's `defaultIsolation(MainActor.self)`: inert `Sendable` value data.
public nonisolated enum HouseholdSignatureLabels {
    /// A household row's label, `fernlet.household.row.v1`, length-prefixed: the twin of
    /// `FernletCryptoPurpose.Signature.householdRowV1`.
    public nonisolated static let householdRowV1 = ProximityCryptographicPurpose.featureSignature(
        "fernlet.household.row.v1", framing: .lengthPrefixed)
    /// A roster statement's label (a newcomer's consent), `fernlet.household.roster.v1`, length-prefixed: the
    /// twin of `FernletCryptoPurpose.Signature.householdRosterV1`.
    public nonisolated static let householdRosterV1 = ProximityCryptographicPurpose.featureSignature(
        "fernlet.household.roster.v1", framing: .lengthPrefixed)
    /// A household key certificate's label, `fernlet.household.key-certificate.v1`, length-prefixed: the twin of
    /// `FernletCryptoPurpose.Signature.householdKeyCertificateV1`.
    public nonisolated static let householdKeyCertificateV1 = ProximityCryptographicPurpose.featureSignature(
        "fernlet.household.key-certificate.v1", framing: .lengthPrefixed)
    /// A device code's label (adding one's own device by four codes), `fernlet.household.device-code.v1`,
    /// length-prefixed: the twin of `FernletCryptoPurpose.Signature.householdDeviceCodeV1`.
    public nonisolated static let householdDeviceCodeV1 = ProximityCryptographicPurpose.featureSignature(
        "fernlet.household.device-code.v1", framing: .lengthPrefixed)
    /// A today row's label (what passes only in person: a dish on the table, what became of it, a walk),
    /// `fernlet.household.today-row.v1`, length-prefixed: the twin of
    /// `FernletCryptoPurpose.Signature.householdTodayRowV1`.
    public nonisolated static let householdTodayRowV1 = ProximityCryptographicPurpose.featureSignature(
        "fernlet.household.today-row.v1", framing: .lengthPrefixed)

    /// One FernletCrypto purpose the core signs under, beside the label the identity signs it under.
    public typealias Twin = (purpose: CryptographicPurpose, label: ProximityCryptographicPurpose)

    /// Every purpose the household core may sign under, beside its twin: one line a purpose. A further
    /// household signature is one more line here and one more row in ProximityNamespaceGoldenTests'
    /// `hostSignatureTwins`; a purpose with no line is never signed.
    public nonisolated static let twins: [Twin] = [
        (FernletCryptoPurpose.Signature.householdRowV1, householdRowV1),
        (FernletCryptoPurpose.Signature.householdRosterV1, householdRosterV1),
        (FernletCryptoPurpose.Signature.householdKeyCertificateV1, householdKeyCertificateV1),
        (FernletCryptoPurpose.Signature.householdDeviceCodeV1, householdDeviceCodeV1),
        (FernletCryptoPurpose.Signature.householdTodayRowV1, householdTodayRowV1)
    ]

    /// The label `purpose` is signed under, or nil for a purpose the household does not sign under.
    public nonisolated static func label(for purpose: CryptographicPurpose) -> ProximityCryptographicPurpose? {
        twins.first { $0.purpose == purpose }?.label
    }
}

/// This phone's proximity identity behind the household core's `HouseholdDeviceIdentity`: its two public keys,
/// a signature under a household purpose (through that purpose's ProximityKit twin), and the static key agreement
/// a key wrap sealed to this phone is opened with.
///
/// Holds the live `IdentityService` it is handed and builds none. The keys are read once, at construction, on the
/// main actor; every signature and agreement hops to the main actor, where the identity lives, and is refused
/// when the identity's key is no longer the one read (a wipe and a new identity since), so the core never gets a
/// signature by a key it did not name. A purpose with no twin is refused before the identity is asked.
public nonisolated struct HouseholdProximityIdentity: HouseholdDeviceIdentity {
    /// This phone's public keys, as read when the adapter was made.
    public let keys: HouseholdDeviceKeys

    /// The live identity. A main-actor class, so `Sendable`; only touched on the main actor.
    private let identity: IdentityService

    /// The adapter over `identity`, or nil when it holds no keys yet (not provisioned).
    ///
    /// - Parameter identity: The live identity the app's door built.
    @MainActor
    public init?(identity: IdentityService) {
        guard let keys = HouseholdDeviceKeys(signing: identity.localSigningPublicKey,
                                             agreement: identity.localKeyAgreementPublicKey) else { return nil }
        self.keys = keys
        self.identity = identity
    }

    /// Signs `transcript`, which begins with `purpose` behind its length, under `purpose`'s ProximityKit twin.
    ///
    /// - Throws: `HouseholdCryptoError.wrongPurpose` for a purpose with no twin or a transcript that does not
    ///   begin with it; `.identityUnavailable` when the identity cannot sign or its key changed.
    public func sign(_ transcript: Data, purpose: CryptographicPurpose) async throws -> Data {
        guard let label = HouseholdSignatureLabels.label(for: purpose),
              purpose.signingBytes(transcript) != nil else { throw HouseholdCryptoError.wrongPurpose }
        let identity = self.identity
        let signing = keys.signing
        return try await MainActor.run {
            guard identity.localSigningPublicKey == signing else { throw HouseholdCryptoError.identityUnavailable }
            do {
                return try identity.sign(transcript, purpose: label)
            } catch {
                throw HouseholdCryptoError.identityUnavailable
            }
        }
    }

    /// The X25519 secret between this phone's agreement key and `ephemeral`.
    ///
    /// - Throws: `HouseholdCryptoError.invalidKey` for a key that is not one, `.identityUnavailable` when the
    ///   identity holds no agreement key or it changed.
    public func sharedSecret(withEphemeralPublicKey ephemeral: Data) async throws -> SharedSecret {
        guard ephemeral.count == HouseholdDeviceKeys.keyByteCount else { throw HouseholdCryptoError.invalidKey }
        let identity = self.identity
        let agreement = keys.agreement
        return try await MainActor.run {
            guard identity.localKeyAgreementPublicKey == agreement else { throw HouseholdCryptoError.identityUnavailable }
            do {
                return try identity.staticKeyAgreement(withEphemeralPublicKey: ephemeral)
            } catch IdentityError.openFailed {
                throw HouseholdCryptoError.invalidKey
            } catch {
                throw HouseholdCryptoError.identityUnavailable
            }
        }
    }
}
