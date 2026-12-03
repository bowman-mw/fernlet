// HouseholdKeyRing.swift
// FernletHousehold
//
// The household's keys (plan section 4, "The key"): numbered 32-byte secrets, each with a certificate
// its maker signed, kept for good so old rows stay readable. The newest number seals new rows, then
// the larger key id, so two phones that change the key at once need no coordinator. A key reaches a
// phone as a wrap: the secret sealed to that phone's agreement key with a fresh ephemeral key.
//
// A certificate says who made a key and when. That is what stops a phone that passes a key on from
// claiming somebody else made it, and what lets every phone agree that a key made before someone left
// may not seal anything new.

import CryptoKit
import FernletCrypto
import Foundation

/// A key's public description, signed by the phone that made it.
public nonisolated struct HouseholdKeyCertificate: Hashable, Sendable {
    /// The key's number. A higher number is newer.
    public let number: UInt32
    /// The key's id.
    public let id: HouseholdKeyID
    /// The household the key belongs to.
    public let household: HouseholdID
    /// The member whose phone made the key.
    public let makerMember: HouseholdMemberID
    /// The signing key of the phone that made the key.
    public let maker: Data
    /// When the key was made, on its maker's clock.
    public let madeAt: HouseholdStamp
    /// SHA-256 over the commitment label and the secret, so a wrap cannot carry another secret.
    public let commitment: Data
    /// The roster's digest of every `added` that had ended when the key was made
    /// (``HouseholdRosterView/endedDigest``). The key may seal new rows only while a phone's own view
    /// gives the same digest: once anyone else goes, it no longer matches, whatever the clocks say.
    public let ended: Data
    /// The maker's signature.
    public let signature: Data
    /// The certificate exactly as written.
    public let bytes: Data

    /// Newest first: the higher number, then the larger id.
    public func isNewer(than other: HouseholdKeyCertificate) -> Bool {
        if number != other.number { return number > other.number }
        return other.id < id
    }

    /// Reads a certificate and checks its signature.
    public static func decode(_ bytes: Data) throws(HouseholdDecodingError) -> HouseholdKeyCertificate {
        var reader = HouseholdByteReader(bytes)
        let fields = try HouseholdKeyDraft.readFields(&reader)
        let unsignedCount = reader.consumed
        let signature = try reader.readFixed(Int(try reader.readUInt16()))
        try reader.finish()
        let transcript = HouseholdKeyDraft.transcript(unsigned: Data(bytes.prefix(unsignedCount)))
        let purpose = FernletCryptoPurpose.Signature.householdKeyCertificateV1
        guard HouseholdSignature.isValid(signature, over: transcript, by: fields.maker, purpose: purpose) else {
            throw .malformed
        }
        return HouseholdKeyCertificate(number: fields.number, id: fields.id, household: fields.household,
                                       makerMember: fields.makerMember, maker: fields.maker,
                                       madeAt: fields.madeAt, commitment: fields.commitment,
                                       ended: fields.ended, signature: signature, bytes: Data(bytes))
    }
}

/// A key that has been made and not yet signed by its maker.
public nonisolated struct HouseholdKeyDraft: Sendable {
    /// A certificate's fields before its signature.
    struct Fields {
        let number: UInt32
        let id: HouseholdKeyID
        let household: HouseholdID
        let makerMember: HouseholdMemberID
        let maker: Data
        let madeAt: HouseholdStamp
        let commitment: Data
        let ended: Data
    }

    private let secret: Data
    private let unsigned: Data

    /// Makes a fresh key: a random secret and id, the given number, made now by this phone, which
    /// sees `ended` as the roster's digest of everyone who has gone.
    public init(number: UInt32, household: HouseholdID, makerMember: HouseholdMemberID,
                maker: Data, madeAt: HouseholdStamp, ended: Data) {
        let secret = HouseholdRandom.bytes(HouseholdKey.secretByteCount)
        var writer = HouseholdByteWriter()
        writer.appendByte(HouseholdFormat.layout)
        writer.appendUInt32(number)
        writer.appendFixed(HouseholdKeyID.random().bytes)
        writer.appendFixed(household.bytes)
        writer.appendFixed(makerMember.bytes)
        writer.appendFixed(Data(maker.prefix(HouseholdDeviceKeys.keyByteCount)))
        madeAt.write(to: &writer)
        writer.appendFixed(HouseholdKey.commitment(to: secret))
        writer.appendFixed(Data(ended.prefix(SHA256.byteCount)) + Data(count: max(0, SHA256.byteCount - ended.count)))
        self.secret = secret
        unsigned = writer.bytes
    }

    /// The bytes the maker signs: the certificate purpose behind its length, then the fields.
    public var transcript: Data { HouseholdKeyDraft.transcript(unsigned: unsigned) }

    /// The finished key, given the maker's signature over ``transcript``.
    public func signed(with signature: Data) throws(HouseholdDecodingError) -> HouseholdKey {
        var writer = HouseholdByteWriter()
        writer.appendFixed(unsigned)
        writer.appendUInt16(UInt16(truncatingIfNeeded: signature.count))
        writer.appendFixed(signature)
        let certificate = try HouseholdKeyCertificate.decode(writer.bytes)
        guard let key = HouseholdKey(certificate: certificate, secret: secret) else { throw .malformed }
        return key
    }

    static func transcript(unsigned: Data) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendPurpose(FernletCryptoPurpose.Signature.householdKeyCertificateV1)
        writer.appendFixed(unsigned)
        return writer.bytes
    }

    static func readFields(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> Fields {
        guard try reader.readByte() == HouseholdFormat.layout else { throw .unknownLayout }
        let number = try reader.readUInt32()
        guard let id = HouseholdKeyID(try reader.readFixed(HouseholdKeyID.byteCount)),
              let household = HouseholdID(try reader.readFixed(HouseholdID.byteCount)),
              let makerMember = HouseholdMemberID(try reader.readFixed(HouseholdMemberID.byteCount)) else {
            throw .malformed
        }
        let maker = try reader.readFixed(HouseholdDeviceKeys.keyByteCount)
        let madeAt = try HouseholdStamp.read(from: &reader)
        let commitment = try reader.readFixed(SHA256.byteCount)
        let ended = try reader.readFixed(SHA256.byteCount)
        return Fields(number: number, id: id, household: household, makerMember: makerMember,
                      maker: maker, madeAt: madeAt, commitment: commitment, ended: ended)
    }
}

/// One key of the ring: its certificate and its secret.
public nonisolated struct HouseholdKey: Hashable, Sendable {
    /// How many bytes a secret is.
    public static let secretByteCount = 32
    /// Who made the key and when.
    public let certificate: HouseholdKeyCertificate
    /// The 32-byte secret.
    public let secret: Data

    /// Pairs a secret with its certificate, or returns `nil` when the secret is not the one the
    /// certificate commits to.
    public init?(certificate: HouseholdKeyCertificate, secret: Data) {
        guard secret.count == Self.secretByteCount,
              HouseholdKey.commitment(to: secret) == certificate.commitment else { return nil }
        self.certificate = certificate
        self.secret = Data(secret)
    }

    static func commitment(to secret: Data) -> Data {
        HouseholdDigest.full(FernletCryptoPurpose.Hash.householdKeyCommitmentV1, [Data([0x01]), secret])
    }
}

/// The keys this phone holds.
public nonisolated struct HouseholdKeyRing: Equatable, Sendable {
    /// Keys this phone can seal and open with, by id.
    public private(set) var keys: [HouseholdKeyID: HouseholdKey] = [:]

    /// An empty ring.
    public init() {}

    /// Adds a key. When the ring is full, the oldest key that `isInUse` says nothing needs is dropped
    /// to make room. Returns `false` when the ring already holds the key or nothing can be dropped.
    @discardableResult
    public mutating func add(_ key: HouseholdKey, isInUse: (HouseholdKeyID) -> Bool = { _ in true }) -> Bool {
        guard keys[key.certificate.id] == nil else { return false }
        if keys.count >= HouseholdBounds.maxKeys {
            let spare = keys.values.filter { !isInUse($0.certificate.id) }
            guard let oldest = spare.min(by: { $1.certificate.isNewer(than: $0.certificate) }) else { return false }
            keys[oldest.certificate.id] = nil
        }
        keys[key.certificate.id] = key
        return true
    }

    /// The number for the next key: one above the highest held, and never past the largest number.
    public var nextNumber: UInt32 {
        let highest = keys.values.map(\.certificate.number).max() ?? 0
        return highest == UInt32.max ? highest : highest + 1
    }

    /// The newest held key whose certificate passes `mayWrite`.
    public func newestKey(where mayWrite: (HouseholdKeyCertificate) -> Bool) -> HouseholdKey? {
        var best: HouseholdKey?
        for key in keys.values where mayWrite(key.certificate) {
            if let current = best, !key.certificate.isNewer(than: current.certificate) { continue }
            best = key
        }
        return best
    }

    /// Forgets every key, as leaving does.
    public mutating func forgetAll() {
        keys.removeAll()
    }

    /// The ring's keys as bytes, for the keychain and the hand-over to a newcomer.
    public func encoded() -> Data {
        var writer = HouseholdByteWriter()
        writer.appendByte(HouseholdFormat.layout)
        let ordered = keys.values.sorted { $0.certificate.id < $1.certificate.id }
        writer.appendUInt16(UInt16(truncatingIfNeeded: ordered.count))
        for key in ordered {
            writer.appendData(key.certificate.bytes)
            writer.appendFixed(key.secret)
        }
        return writer.bytes
    }

    /// Reads a ring written by ``encoded()``. Every certificate's signature and commitment is checked.
    public init(decoding bytes: Data) throws(HouseholdDecodingError) {
        var reader = HouseholdByteReader(bytes)
        guard try reader.readByte() == HouseholdFormat.layout else { throw .unknownLayout }
        let count = Int(try reader.readUInt16())
        guard count <= HouseholdBounds.maxKeys else { throw .overLimit }
        for _ in 0 ..< count {
            let certificate = try HouseholdKeyCertificate.decode(try reader.readData(limit: 1024))
            let secret = try reader.readFixed(HouseholdKey.secretByteCount)
            guard let key = HouseholdKey(certificate: certificate, secret: secret) else { throw .malformed }
            add(key)
        }
        try reader.finish()
    }
}

/// A key sealed to one phone: the body of a `key-wrap` row.
public nonisolated struct HouseholdKeyWrap: Hashable, Sendable {
    /// The key's certificate.
    public let certificate: HouseholdKeyCertificate
    /// The signing key of the phone the wrap is for.
    public let recipient: Data
    /// The ephemeral X25519 public key the secret was sealed with.
    public let ephemeral: Data
    /// The sealed secret.
    public let sealed: Data

    /// The wrap row's item id: one per (key, receiving phone).
    public var item: HouseholdItemID {
        HouseholdKeyWrap.item(key: certificate.id, recipient: recipient)
    }

    static func item(key: HouseholdKeyID, recipient: Data) -> HouseholdItemID {
        let purpose = FernletCryptoPurpose.Hash.householdKeyCommitmentV1
        return HouseholdItemID(unchecked: HouseholdDigest.sixteen(purpose, [Data([0x02]), key.bytes, recipient]))
    }

    /// Seals `key` to one phone with a fresh ephemeral key.
    public static func make(_ key: HouseholdKey, for recipient: HouseholdDeviceKeys) throws(HouseholdCryptoError) -> HouseholdKeyWrap {
        let ephemeral = Curve25519.KeyAgreement.PrivateKey()
        let ephemeralPublic = ephemeral.publicKey.rawRepresentation
        do {
            let peer = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: recipient.agreement)
            let secret = try ephemeral.sharedSecretFromKeyAgreement(with: peer)
            let wrapping = wrappingKey(secret, certificate: key.certificate, ephemeral: ephemeralPublic,
                                       recipient: recipient)
            // purpose: FernletCryptoPurpose.AEAD.householdKeyWrapV1 leads the authenticated data.
            let box = try ChaChaPoly.seal(key.secret, using: wrapping,
                                          authenticating: authenticatedData(key.certificate, recipient.signing))
            return HouseholdKeyWrap(certificate: key.certificate, recipient: recipient.signing,
                                    ephemeral: ephemeralPublic, sealed: box.combined)
        } catch {
            throw .invalidKey
        }
    }

    /// Opens the wrap with the secret this phone agreed with the wrap's ephemeral key.
    public func open(sharedSecret: SharedSecret, recipient: HouseholdDeviceKeys) throws(HouseholdCryptoError) -> HouseholdKey {
        guard recipient.signing == self.recipient else { throw .openFailed }
        let wrapping = HouseholdKeyWrap.wrappingKey(sharedSecret, certificate: certificate,
                                                    ephemeral: ephemeral, recipient: recipient)
        do {
            let box = try ChaChaPoly.SealedBox(combined: sealed)
            // purpose: FernletCryptoPurpose.AEAD.householdKeyWrapV1 leads the authenticated data.
            let secret = try ChaChaPoly.open(box, using: wrapping,
                                             authenticating: HouseholdKeyWrap.authenticatedData(certificate, self.recipient))
            guard let key = HouseholdKey(certificate: certificate, secret: secret) else { throw HouseholdCryptoError.openFailed }
            return key
        } catch {
            throw .openFailed
        }
    }

    /// The wrap as a row body.
    public var body: Data {
        var writer = HouseholdByteWriter()
        writer.appendData(certificate.bytes)
        writer.appendFixed(recipient)
        writer.appendFixed(ephemeral)
        writer.appendData(sealed)
        return writer.bytes
    }

    /// Reads a wrap from a row body.
    public static func decode(_ body: Data) throws(HouseholdDecodingError) -> HouseholdKeyWrap {
        var reader = HouseholdByteReader(body)
        let certificate = try HouseholdKeyCertificate.decode(try reader.readData(limit: 1024))
        let recipient = try reader.readFixed(HouseholdDeviceKeys.keyByteCount)
        let ephemeral = try reader.readFixed(HouseholdDeviceKeys.keyByteCount)
        let sealed = try reader.readData(limit: 256)
        try reader.finish()
        return HouseholdKeyWrap(certificate: certificate, recipient: recipient, ephemeral: ephemeral, sealed: sealed)
    }

    /// HKDF-SHA256 of the X25519 secret: salt the household id, info the key-wrap purpose, the
    /// ephemeral key and the receiving phone's agreement key.
    private static func wrappingKey(_ secret: SharedSecret, certificate: HouseholdKeyCertificate,
                                    ephemeral: Data, recipient: HouseholdDeviceKeys) -> SymmetricKey {
        let purpose = FernletCryptoPurpose.KeyDerivation.householdKeyWrapV1
        return secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: certificate.household.bytes,
                                              sharedInfo: purpose.data + ephemeral + recipient.agreement,
                                              outputByteCount: 32)
    }

    private static func authenticatedData(_ certificate: HouseholdKeyCertificate, _ recipient: Data) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendPurpose(FernletCryptoPurpose.AEAD.householdKeyWrapV1)
        writer.appendFixed(certificate.household.bytes)
        writer.appendData(certificate.bytes)
        writer.appendFixed(recipient)
        return writer.bytes
    }
}
