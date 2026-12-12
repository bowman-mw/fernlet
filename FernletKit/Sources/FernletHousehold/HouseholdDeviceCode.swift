// HouseholdDeviceCode.swift
// FernletHousehold
//
// Adding one's own device by code (household step 2c; plan section 18, "Adding one's own device by
// code"). A person who is in adds a further device of theirs (an iPad, a new phone) by four codes the two
// devices show each other in turn, with no radio and nobody else present:
//
//   1  the new device: its two public keys, a random number (the run's), the time, a digest of (the
//      number, its account's record id, its two keys), what it is (iPhone or iPad); signed by it.
//   2  the device that is in: the core's add request and a digest of (the number, ITS OWN account's
//      record id, the new device's signing key) under another tag, signed, sealed to the new device's
//      agreement key. Both now know they are on one Apple Account: each worked its digest out from its
//      own account, and neither digest can be made from the other.
//   3  the new device, after its yes: its consent to exactly that request, with the number; signed.
//   4  the device that is in, after Face ID: sealed to the new device, the household id, the name key,
//      the WHOLE key ring and the signed `added` statement; signed. A moving code of numbered pieces.
//
// A fifth form, `again`, hands the same (ring, name key, the person's `added` statements, no new
// statement) to a device of the person that is already in and lost its keys or never scanned code 4.
//
// Everything here is plain values; signing and opening go through `HouseholdDeviceIdentity` like the
// core's others. A code lives five minutes. Codes 2 and 4 open only on the device whose keys code 1
// carried, so a photo of a screen gives nothing.
//
// Layout of every code (version 1): u8 version ‖ u8 step ‖ 16 the run's number ‖ the step's body. Each
// signature is over the code-signature purpose behind its length, then the version, the step and the
// number, then the step's fields (for a sealed step, the fields inside the seal and the recipient).

import CryptoKit
import FernletCrypto
import Foundation

/// Why a code was refused. A screen says which (spec section 15, "When the codes don't work").
public nonisolated enum HouseholdDeviceCodeError: Error, Equatable, Sendable {
    /// Not a household code at all, or a broken one.
    case malformed
    /// A code of another step than the one waited for.
    case notThisStep
    /// A code of another run, or with another number: "That isn't the code we're waiting for". Also a
    /// code 1 whose run the device that is in has answered already: each run is answered once.
    case anotherRun
    /// The two devices are on different Apple Accounts (their digests differ).
    case anotherAccount
    /// The code, or the run it belongs to, is more than five minutes old.
    case expired
    /// Sealed to another device: it does not open here.
    case notForThisDevice
    /// A signature did not verify, or a statement in it is not the one agreed to.
    case notGenuine
    /// The new device is in a household already.
    case alreadyInAHousehold
    /// The device that is in cannot hand anything over yet: it has not read its own shelf whole, its
    /// roster statements are not all on it, or the person has no shelf (no iCloud).
    case notReady
    /// The household refused the add (three devices in, this device not in, too many statements).
    case refused(HouseholdEditError)
}

/// What the codes share: their layout, the account digest and the seal.
public nonisolated enum HouseholdDeviceCode {
    /// The layout version every code begins with.
    static let version: UInt8 = 1
    /// How long a code, and a run, lives.
    public static let lifeSeconds: TimeInterval = 5 * 60
    /// How many bytes the run's random number is.
    public static let numberByteCount = 16
    /// The largest code, in bytes (a ring of 256 keys and the `added` statements fit).
    static let maxCodeBytes = 256 * 1024
    /// The largest text the add request carries for the new device's question (the household's and the
    /// person's names, as the app writes them).
    public static let maxDisplayBytes = 1024

    /// The steps, as their first bytes say.
    enum Step: UInt8 {
        case offer = 1
        case request = 2
        case consent = 3
        case keys = 4
        case again = 5
    }

    /// The account digest code 1 carries (inner tag 01): the run's number, the record id Apple made for
    /// the person in this app, and the new device's two public keys. A code carries this, never the id.
    /// It is bound to the keys, so a photo of code 1 lets no other device past the account check: a
    /// device that shows the photographed number and digest around keys of its own is on no account.
    static func offerDigest(number: Data, account: String, keys: HouseholdDeviceKeys) -> Data {
        HouseholdDigest.full(FernletCryptoPurpose.Hash.householdDeviceCodeV1,
                             [Data([0x01]), number, Data(account.utf8), keys.signing, keys.agreement])
    }

    /// The account digest code 2 carries (inner tag 03): the run's number, the record id of the account
    /// the device that is in is signed in to, and the new device's signing key. The device that is in
    /// works it out from its own account, so copying code 1's digest back proves nothing: it differs from
    /// it by its tag, and the new device works out the same from its own account to compare.
    static func requestDigest(number: Data, account: String, newDevice signingKey: Data) -> Data {
        HouseholdDigest.full(FernletCryptoPurpose.Hash.householdDeviceCodeV1,
                             [Data([0x03]), number, Data(account.utf8), signingKey])
    }

    /// Whether `date` is within a code's life of `now`, either side (the two clocks are the person's own).
    static func isFresh(_ date: Date, now: Date) -> Bool {
        abs(now.timeIntervalSince(date)) <= lifeSeconds
    }

    // MARK: - Layout

    /// The head every code begins with.
    static func head(_ step: Step, number: Data) -> Data {
        Data([version, step.rawValue]) + number
    }

    /// Reads a code's head: its step and the run's number. The rest is left in `reader`.
    static func readHead(_ code: Data, expecting step: Step,
                         into reader: inout HouseholdByteReader) throws(HouseholdDeviceCodeError) -> Data {
        guard code.count <= maxCodeBytes, code.count > 2 + numberByteCount else { throw .malformed }
        do {
            guard try reader.readByte() == version else { throw HouseholdDeviceCodeError.malformed }
            guard try reader.readByte() == step.rawValue else { throw HouseholdDeviceCodeError.notThisStep }
            return try reader.readFixed(numberByteCount)
        } catch let error as HouseholdDeviceCodeError {
            throw error
        } catch {
            throw .malformed
        }
    }

    /// The step a code is, or `nil` when it is not a household code.
    public static func step(of code: Data) -> UInt8? {
        guard code.count > 2, code.first == version else { return nil }
        return code[code.startIndex + 1]
    }

    /// The bytes a step's signature is over.
    static func transcript(_ head: Data, _ fields: Data) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendPurpose(FernletCryptoPurpose.Signature.householdDeviceCodeV1)
        writer.appendFixed(head)
        writer.appendFixed(fields)
        return writer.bytes
    }

    /// Whether `signature` is `signer`'s over a step's transcript.
    static func verifies(_ signature: Data, head: Data, fields: Data, signer: Data) -> Bool {
        HouseholdSignature.isValid(signature, over: transcript(head, fields), by: signer,
                                   purpose: FernletCryptoPurpose.Signature.householdDeviceCodeV1)
    }

    // MARK: - The seal

    /// Seals a step's plain bytes to the new device's agreement key with a fresh ephemeral key. Returns
    /// the ephemeral public key and the sealed box. The step's head and the recipient's signing key are
    /// the authenticated data, so a box opens only as the step and run it was sealed for.
    static func seal(_ plain: Data, to recipient: HouseholdDeviceKeys, step: Step,
                     number: Data) throws(HouseholdCryptoError) -> (ephemeral: Data, box: Data) {
        let ephemeral = Curve25519.KeyAgreement.PrivateKey()
        let ephemeralPublic = ephemeral.publicKey.rawRepresentation
        do {
            let peer = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: recipient.agreement)
            let secret = try ephemeral.sharedSecretFromKeyAgreement(with: peer)
            // purpose: FernletCryptoPurpose.KeyDerivation.householdDeviceCodeSealV1 derives the key (`sealingKey`).
            let key = sealingKey(secret, step: step, number: number, ephemeral: ephemeralPublic, recipient: recipient)
            let box = try ChaChaPoly.seal(plain, using: key, authenticating: head(step, number: number) + recipient.signing)
            return (ephemeralPublic, box.combined)
        } catch {
            throw .invalidKey
        }
    }

    /// Opens a sealed step with the secret the new device agreed with its ephemeral key.
    static func open(_ box: Data, secret: SharedSecret, step: Step, number: Data, ephemeral: Data,
                     recipient: HouseholdDeviceKeys) throws(HouseholdDeviceCodeError) -> Data {
        let key = sealingKey(secret, step: step, number: number, ephemeral: ephemeral, recipient: recipient)
        do {
            // purpose: FernletCryptoPurpose.KeyDerivation.householdDeviceCodeSealV1 derives the key (`sealingKey`).
            let sealed = try ChaChaPoly.SealedBox(combined: box)
            return try ChaChaPoly.open(sealed, using: key, authenticating: head(step, number: number) + recipient.signing)
        } catch {
            throw .notForThisDevice
        }
    }

    /// HKDF-SHA256 of the X25519 secret: salt the run's number; info the seal purpose, the step, the
    /// ephemeral key and the recipient's agreement key.
    private static func sealingKey(_ secret: SharedSecret, step: Step, number: Data, ephemeral: Data,
                                   recipient: HouseholdDeviceKeys) -> SymmetricKey {
        let purpose = FernletCryptoPurpose.KeyDerivation.householdDeviceCodeSealV1
        return secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: number,
                                              sharedInfo: purpose.data + Data([step.rawValue]) + ephemeral + recipient.agreement,
                                              outputByteCount: 32)
    }

    // MARK: - Small coding helpers

    /// Milliseconds since 1970, as the codes carry a time.
    static func milliseconds(_ date: Date) -> UInt64 {
        UInt64(max(0, date.timeIntervalSince1970 * 1000))
    }

    /// The date of a time the codes carry.
    static func date(_ milliseconds: UInt64) -> Date {
        Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    }

    /// Runs a read, turning a decoding error into ``HouseholdDeviceCodeError/malformed``.
    static func reading<T>(_ body: () throws(HouseholdDecodingError) -> T) throws(HouseholdDeviceCodeError) -> T {
        do {
            return try body()
        } catch {
            throw .malformed
        }
    }
}
