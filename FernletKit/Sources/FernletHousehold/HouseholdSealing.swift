// HouseholdSealing.swift
// FernletHousehold
//
// How a row leaves the phone (plan sections 2 and 4): padded to a fixed size, sealed with ChaChaPoly
// under a key derived from the newest key of the ring, with the household, the shelf it is written
// to, the record's name and the key's id as authenticated data, and stored under a name that is an
// HMAC. Whoever stores the record learns one of nine sizes and nothing else, and cannot move a record
// to another shelf, name, household or key.
//
// Sealed payload:  u8 version (1) ‖ 16 key id ‖ ChaChaPoly combined (12 nonce ‖ ciphertext ‖ 16 tag)
// Plaintext:       u32 length ‖ row bytes ‖ zero padding, so that the whole payload is 1, 2, 4 … 256 KB

import CryptoKit
import FernletCrypto
import FernletFoundation
import Foundation

/// Names a household's records: an HMAC of (kind, author, item) under a name key made once with the
/// household and never changed, so names are stable and say nothing.
public nonisolated struct HouseholdRecordNamer: Sendable {
    /// How many bytes the name key is.
    public static let keyByteCount = 32
    private let key: SymmetricKey

    /// Wraps a 32-byte name key, or returns `nil` for any other length.
    public init?(nameKey: Data) {
        guard nameKey.count == Self.keyByteCount else { return nil }
        key = SymmetricKey(data: nameKey)
    }

    /// The name key's bytes, for the hand-over to a newcomer and the keychain.
    public var nameKey: Data { key.rawBytes }

    /// The record name of a row.
    public func name(for row: HouseholdLastingRow) -> String {
        name(kind: row.header.kind, author: row.author, item: row.header.item)
    }

    /// The record name of (kind, author, item); `author` is `nil` for a joint row.
    public func name(kind: HouseholdRowKind, author: HouseholdMemberID?, item: HouseholdItemID) -> String {
        var writer = HouseholdByteWriter()
        // purpose: the record-name label leads the HMAC message.
        writer.appendPurpose(FernletCryptoPurpose.HMAC.householdRecordNameV1)
        writer.appendByte(author == nil ? HouseholdRowClass.joint.rawValue : HouseholdRowClass.authored.rawValue)
        writer.appendData(Data(kind.token.utf8))
        if let author { writer.appendFixed(author.bytes) }
        writer.appendFixed(item.bytes)
        // purpose: FernletCryptoPurpose.HMAC.householdRecordNameV1, the first field of the message.
        let code = HMAC<SHA256>.authenticationCode(for: writer.bytes, using: key)
        return HouseholdHex.string(Data(code))
    }
}

/// Seals and opens rows and photos.
nonisolated enum HouseholdSealer {
    static let version: UInt8 = 1
    /// Version byte, key id, nonce and tag.
    static let overhead = 1 + HouseholdKeyID.byteCount + 12 + 16
    private static let lengthPrefix = 4

    /// The payload size a value of `count` bytes is padded to, or `nil` when it cannot fit.
    static func bucket(for count: Int) -> Int? {
        var size = HouseholdBounds.minPayloadBytes
        // R2: bounded by the nine doublings from 1 KB to 256 KB.
        for _ in 0 ..< 9 {
            if count + overhead + lengthPrefix <= size { return size }
            size *= 2
        }
        return nil
    }

    /// Seals a row for the record `name` under `key`.
    static func seal(_ rowBytes: Data, name: String, shelf: HouseholdMemberID, household: HouseholdID,
                     key: HouseholdKey) throws(HouseholdCryptoError) -> Data {
        try sealPadded(rowBytes, name: name, shelf: shelf, household: household, key: key,
                       purpose: FernletCryptoPurpose.AEAD.householdRowV1)
    }

    /// Seals a photo for the record `name` under `key`.
    static func sealPhoto(_ photo: Data, name: String, shelf: HouseholdMemberID, household: HouseholdID,
                          key: HouseholdKey) throws(HouseholdCryptoError) -> Data {
        guard photo.count <= HouseholdBounds.maxPhotoBytes else { throw .tooLarge }
        return try sealPadded(photo, name: name, shelf: shelf, household: household, key: key,
                              purpose: FernletCryptoPurpose.AEAD.householdPhotoV1)
    }

    /// The id of the key a payload says it was sealed under.
    static func keyID(ofPayload payload: Data) -> HouseholdKeyID? {
        guard payload.count >= overhead, payload.first == version else { return nil }
        return HouseholdKeyID(Data(payload.dropFirst().prefix(HouseholdKeyID.byteCount)))
    }

    /// Opens a sealed row.
    static func open(_ payload: Data, name: String, shelf: HouseholdMemberID, household: HouseholdID,
                     key: HouseholdKey) throws(HouseholdCryptoError) -> Data {
        try openPadded(payload, name: name, shelf: shelf, household: household, key: key,
                       purpose: FernletCryptoPurpose.AEAD.householdRowV1)
    }

    /// Opens a sealed photo.
    static func openPhoto(_ payload: Data, name: String, shelf: HouseholdMemberID, household: HouseholdID,
                          key: HouseholdKey) throws(HouseholdCryptoError) -> Data {
        try openPadded(payload, name: name, shelf: shelf, household: household, key: key,
                       purpose: FernletCryptoPurpose.AEAD.householdPhotoV1)
    }

    /// The digest a row's header carries for its photo.
    static func photoDigest(_ photo: Data) -> Data {
        HouseholdDigest.full(FernletCryptoPurpose.Hash.householdRowDigestV1, [Data([0x01]), photo])
    }

    private static func sealPadded(_ value: Data, name: String, shelf: HouseholdMemberID,
                                   household: HouseholdID, key: HouseholdKey,
                                   purpose: CryptographicPurpose) throws(HouseholdCryptoError) -> Data {
        guard let size = bucket(for: value.count) else { throw .tooLarge }
        var writer = HouseholdByteWriter()
        writer.appendData(value)
        writer.appendFixed(Data(count: size - overhead - lengthPrefix - value.count))
        let authenticated = authenticatedData(purpose: purpose, name: name, shelf: shelf, household: household,
                                              keyID: key.certificate.id)
        do {
            let box = try ChaChaPoly.seal(writer.bytes, using: sealingKey(key, household: household),
                                          authenticating: authenticated)
            var out = Data([version])
            out.append(key.certificate.id.bytes)
            out.append(box.combined)
            return out
        } catch {
            throw .tooLarge
        }
    }

    private static func openPadded(_ payload: Data, name: String, shelf: HouseholdMemberID,
                                   household: HouseholdID, key: HouseholdKey,
                                   purpose: CryptographicPurpose) throws(HouseholdCryptoError) -> Data {
        guard payload.count >= overhead, payload.count <= HouseholdBounds.maxPayloadBytes,
              keyID(ofPayload: payload) == key.certificate.id else { throw .openFailed }
        let authenticated = authenticatedData(purpose: purpose, name: name, shelf: shelf, household: household,
                                              keyID: key.certificate.id)
        do {
            let box = try ChaChaPoly.SealedBox(combined: payload.dropFirst(1 + HouseholdKeyID.byteCount))
            let padded = try ChaChaPoly.open(box, using: sealingKey(key, household: household),
                                             authenticating: authenticated)
            var reader = HouseholdByteReader(padded)
            return try reader.readData(limit: HouseholdBounds.maxPayloadBytes)
        } catch {
            throw .openFailed
        }
    }

    /// The ChaChaPoly key for one ring key: HKDF-SHA256, salt the household id, info the row-key
    /// purpose and the key's id.
    private static func sealingKey(_ key: HouseholdKey, household: HouseholdID) -> SymmetricKey {
        let purpose = FernletCryptoPurpose.KeyDerivation.householdRowKeyV1
        return HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: key.secret),
                                      salt: household.bytes,
                                      info: purpose.data + key.certificate.id.bytes,
                                      outputByteCount: 32)
    }

    private static func authenticatedData(purpose: CryptographicPurpose, name: String, shelf: HouseholdMemberID,
                                          household: HouseholdID, keyID: HouseholdKeyID) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendPurpose(purpose)
        writer.appendFixed(household.bytes)
        writer.appendFixed(shelf.bytes)
        writer.appendData(Data(name.utf8))
        writer.appendFixed(keyID.bytes)
        return writer.bytes
    }
}
