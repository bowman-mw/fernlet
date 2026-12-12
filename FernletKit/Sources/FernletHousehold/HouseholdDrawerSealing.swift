// HouseholdDrawerSealing.swift
// FernletHousehold
//
// How a drawer row leaves the device (plan section 18): under a name that is an HMAC, padded to one of
// the same nine sizes a shelf's records have, and sealed with ChaChaPoly under a key only this
// household, this person and this zone lead to. Whoever stores the record learns a size and a time.
// Housemates hold the name key and could derive the key; they cannot reach the zone.
//
// Record name:     lower-case hex of HMAC-SHA256 under the name key, over
//                  u64+n purpose ‖ u8 zone ‖ 16 member ‖ u32+n kind token ‖ 16 item
// Key:             HKDF-SHA256 of the name key, salt the household id, info purpose ‖ u8 zone ‖ 16 member
// Sealed payload:  u8 version (1) ‖ ChaChaPoly combined (12 nonce ‖ ciphertext ‖ 16 tag)
// Plaintext:       u32 length ‖ row bytes ‖ zero padding, so that the whole payload is 1, 2, 4 … 256 KB
// Authenticated:   u64+n purpose ‖ 16 household ‖ 16 member ‖ u8 zone ‖ u32+n record name
//
// Frozen. The key, the label and the record names are the drawer's own, so a drawer row put on a shelf
// opens as nothing, and a shelf's row put in a drawer likewise.

import CryptoKit
import FernletCrypto
import FernletDomainModel
import FernletFoundation
import Foundation

/// What became of a record from a drawer zone.
nonisolated enum HouseholdDrawerOpening: Equatable, Sendable {
    /// It opened to a row that belongs under this name in this person's zone.
    case row(HouseholdDrawerRow)
    /// A newer Fernlet wrote it in a form this one cannot read at all. It is left as it is.
    case newer
    /// It did not open, did not parse, or is not what its name and zone say.
    case refused
}

/// Names, seals and opens the rows of one private zone of one person.
public nonisolated struct HouseholdDrawerSealer: Sendable {
    /// The payload's version byte.
    static let version: UInt8 = 1
    /// Version byte, nonce and tag.
    static let overhead = 1 + 12 + 16
    private static let lengthPrefix = 4

    /// The household.
    public let household: HouseholdID
    /// The person.
    public let member: HouseholdMemberID
    /// The zone.
    public let zone: HouseholdDrawerZone
    private let nameKey: SymmetricKey
    private let key: SymmetricKey

    /// Derives the zone's key from the household's name key.
    public init(namer: HouseholdRecordNamer, household: HouseholdID, member: HouseholdMemberID, zone: HouseholdDrawerZone) {
        self.household = household
        self.member = member
        self.zone = zone
        nameKey = SymmetricKey(data: namer.nameKey)
        key = Self.derivedKey(nameKey: nameKey, household: household, member: member, zone: zone)
    }

    /// The key a person's zone is sealed under.
    static func derivedKey(nameKey: SymmetricKey, household: HouseholdID, member: HouseholdMemberID,
                           zone: HouseholdDrawerZone) -> SymmetricKey {
        let purpose = FernletCryptoPurpose.KeyDerivation.householdDrawerKeyV1
        return HKDF<SHA256>.deriveKey(inputKeyMaterial: nameKey, salt: household.bytes,
                                      info: purpose.data + Data([zone.byte]) + member.bytes, outputByteCount: 32)
    }

    /// The record name of (kind, item) in this zone.
    public func name(kind: HouseholdDrawerKind, item: HouseholdItemID) -> String {
        var writer = HouseholdByteWriter()
        // purpose: the drawer's own record-name label leads the HMAC message.
        writer.appendPurpose(FernletCryptoPurpose.HMAC.householdDrawerRecordNameV1)
        writer.appendByte(zone.byte)
        writer.appendFixed(member.bytes)
        writer.appendData(Data(kind.token.utf8))
        writer.appendFixed(item.bytes)
        // purpose: FernletCryptoPurpose.HMAC.householdDrawerRecordNameV1, the first field of the message.
        let code = HMAC<SHA256>.authenticationCode(for: writer.bytes, using: nameKey)
        return HouseholdHex.string(Data(code))
    }

    /// Seals a row of this zone as the carrier stores it.
    public func seal(_ row: HouseholdDrawerRow, changeTag: String? = nil) throws(HouseholdCryptoError) -> HouseholdSealedDrawerRecord {
        guard belongs(row) else { throw .openFailed }
        let name = name(kind: row.kind, item: row.item)
        // The shelf's own sizes: its overhead is 16 bytes more, which here is padding.
        guard let size = HouseholdSealer.bucket(for: row.bytes.count) else { throw .tooLarge }
        var writer = HouseholdByteWriter()
        writer.appendData(row.bytes)
        writer.appendFixed(Data(count: size - Self.overhead - Self.lengthPrefix - row.bytes.count))
        do {
            let box = try ChaChaPoly.seal(writer.bytes, using: key, authenticating: authenticatedData(name: name))
            return HouseholdSealedDrawerRecord(name: name, payload: Data([Self.version]) + box.combined, changeTag: changeTag)
        } catch {
            throw .tooLarge
        }
    }

    /// Opens a record of this zone and checks that it is what its name says.
    func open(_ record: HouseholdSealedDrawerRecord) -> HouseholdDrawerOpening {
        guard let version = record.payload.first, version > 0,
              record.payload.count <= HouseholdBounds.maxPayloadBytes else { return .refused }
        guard version == Self.version else { return .newer }
        let bytes: Data
        do {
            let box = try ChaChaPoly.SealedBox(combined: record.payload.dropFirst())
            let padded = try ChaChaPoly.open(box, using: key, authenticating: authenticatedData(name: record.name))
            var reader = HouseholdByteReader(padded)
            bytes = try reader.readData(limit: HouseholdBounds.maxPayloadBytes)
        } catch {
            return .refused
        }
        do {
            let row = try HouseholdDrawerRow.decode(bytes)
            guard belongs(row), name(kind: row.kind, item: row.item) == record.name else { return .refused }
            return .row(row)
        } catch {
            return error == .unknownLayout ? .newer : .refused
        }
    }

    /// Whether a row says it is this household's, this person's and this zone's.
    func belongs(_ row: HouseholdDrawerRow) -> Bool {
        row.household == household && row.member == member && row.zone == zone
    }

    private func authenticatedData(name: String) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendPurpose(FernletCryptoPurpose.AEAD.householdDrawerRowV1)
        writer.appendFixed(household.bytes)
        writer.appendFixed(member.bytes)
        writer.appendByte(zone.byte)
        writer.appendData(Data(name.utf8))
        return writer.bytes
    }
}
