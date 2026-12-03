import CryptoKit
import FernletCrypto
import Foundation
@testable import FernletHousehold

/// A phone's identity held in memory, for tests: CryptoKit keys and nothing else.
struct TestHouseholdIdentity: HouseholdDeviceIdentity {
    let signingKey: Curve25519.Signing.PrivateKey
    let agreementKey: Curve25519.KeyAgreement.PrivateKey
    let keys: HouseholdDeviceKeys

    init() {
        let signing = Curve25519.Signing.PrivateKey()
        let agreement = Curve25519.KeyAgreement.PrivateKey()
        signingKey = signing
        agreementKey = agreement
        keys = HouseholdDeviceKeys(signing: signing.publicKey.rawRepresentation,
                                   agreement: agreement.publicKey.rawRepresentation)!
    }

    func sign(_ transcript: Data, purpose: CryptographicPurpose) async throws -> Data {
        guard let message = purpose.signingBytes(transcript) else { throw HouseholdCryptoError.wrongPurpose }
        return try signingKey.signature(for: message)
    }

    func sharedSecret(withEphemeralPublicKey ephemeral: Data) async throws -> SharedSecret {
        let peer = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: ephemeral)
        return try agreementKey.sharedSecretFromKeyAgreement(with: peer)
    }
}
