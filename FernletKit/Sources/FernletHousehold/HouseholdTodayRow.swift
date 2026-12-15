// HouseholdTodayRow.swift
// FernletHousehold
//
// The third kind of household row (household step 3a): a dish on the table, what became of it, a walk.
// It passes only in person, phone to phone, and dies by itself within days. It is a Swift type of its
// own, and neither lasting row: nothing that seals a row or hands one to a carrier takes it, so no
// today row can reach a shelf by accident (`HouseholdUnitTodayRowWallTests`).
//
// Row bytes, layout 1 (frozen from the first build; every later build writes the same header):
//   u8  layout        u16 format       u16 minReader     u8  class (3)
//   16  household     u8+n kind token  16  author        32  device signing key
//   16  owner         16  item         20  stamp         u64 keep until, in milliseconds
//   u8  rank          u8  value        u8  passing       u32+n body
//   u16+64 signature over the purpose and everything before it
//
// Expiry, merging and who may pass a row on are in the header and not in the body, because those rules
// cannot be taught to a build that has already shipped. Everything here comes from somebody else's
// phone: every number is bounded, or compared without arithmetic that could trap, before it is used.

import FernletCrypto
import Foundation

/// What every today row carries, whatever it is.
public nonisolated struct HouseholdTodayHeader: Hashable, Sendable {
    /// The body format the writer used.
    public let format: UInt16
    /// The lowest reader version that may show the body.
    public let minReader: UInt16
    /// The household the row belongs to.
    public let household: HouseholdID
    /// What the row is.
    public let kind: HouseholdRowKind
    /// Whose thing it is: the cook, or the walker.
    public let owner: HouseholdMemberID
    /// Which dish or walk it is.
    public let item: HouseholdItemID
    /// When it was written, by the writer's board's own clock.
    public let stamp: HouseholdStamp
    /// When every device drops it, in milliseconds since 1970.
    public let keepUntil: UInt64
    /// How much this body counts against another of the same thing (``HouseholdTodayRank``).
    public let rank: UInt8
    /// What a state says (``HouseholdTodayDishState``); 0 in everything else. A value this build does not
    /// know is kept and shown as nothing.
    public let value: UInt8
    /// Who may pass it on, as written. What it means is ``passing``.
    public let passingByte: UInt8

    /// Makes a header.
    public init(format: UInt16 = HouseholdTodayFormat.body, minReader: UInt16 = HouseholdTodayFormat.reader,
                household: HouseholdID, kind: HouseholdRowKind, owner: HouseholdMemberID, item: HouseholdItemID,
                stamp: HouseholdStamp, keepUntil: UInt64, rank: UInt8 = HouseholdTodayRank.plain, value: UInt8 = 0,
                passing: HouseholdTodayPassing = .anyone) {
        self.init(format: format, minReader: minReader, household: household, kind: kind, owner: owner, item: item,
                  stamp: stamp, keepUntil: keepUntil, rank: rank, value: value, passingByte: passing.rawValue)
    }

    init(format: UInt16, minReader: UInt16, household: HouseholdID, kind: HouseholdRowKind, owner: HouseholdMemberID,
         item: HouseholdItemID, stamp: HouseholdStamp, keepUntil: UInt64, rank: UInt8, value: UInt8, passingByte: UInt8) {
        self.format = format
        self.minReader = minReader
        self.household = household
        self.kind = kind
        self.owner = owner
        self.item = item
        self.stamp = stamp
        self.keepUntil = keepUntil
        self.rank = rank
        self.value = value
        self.passingByte = passingByte
    }

    /// Who may pass the row on.
    public var passing: HouseholdTodayPassing { HouseholdTodayPassing(byte: passingByte) }

    /// What became of the dish, for a state this build knows.
    public var dishState: HouseholdTodayDishState? {
        kind.today == .dishState ? HouseholdTodayDishState(rawValue: value) : nil
    }

    /// Whether this build may show the row's body.
    public var isReadable: Bool { minReader <= HouseholdTodayFormat.reader && kind.today != nil }

    /// Whether the row's time is over at `now`.
    public func isExpired(at now: Date) -> Bool { Double(keepUntil) <= now.timeIntervalSince1970 * 1000 }

    /// Whether the row may say what it says: what is true of a kind whoever wrote it, asked when a row is
    /// drafted and when one is read. No arithmetic on a number of the writer's can trap.
    func isWellFormed(author: HouseholdMemberID, bodyCount: Int) -> Bool {
        // One vocabulary of kinds for shelves and another for what passes in person.
        guard kind.known == nil else { return false }
        guard keepUntil <= stamp.milliseconds || keepUntil - stamp.milliseconds <= HouseholdTodayBounds.maxKeepMilliseconds else {
            return false
        }
        guard let today = kind.today else { return true }
        if today.isOwnersAlone, author != owner { return false }
        switch today {
        case .dish: return true
        // Step 4d: a "fridge" state may carry the tub's own small copy of its dish; every other state says only its value.
        case .dishState: return bodyCount == 0 || (value == HouseholdTodayDishState.fridge.rawValue && bodyCount <= HouseholdTodayBounds.maxStateBodyBytes)
        case .walk: return passing == .writerOnly
        // Nobody joins their own walk.
        case .walkJoin: return passing == .writerOnly && author != owner
        }
    }
}

/// A today row before its writer's device has signed it.
public nonisolated struct HouseholdTodayDraft: Sendable {
    /// What every today row carries.
    public let header: HouseholdTodayHeader
    /// The person writing it.
    public let author: HouseholdMemberID
    /// The signing key of the device writing it.
    public let device: Data
    /// The body.
    public let body: Data
    /// The row's bytes without a signature.
    let unsigned: Data

    /// Drafts a row. Refuses one that no device would read back.
    public init(header: HouseholdTodayHeader, author: HouseholdMemberID, device: Data,
                body: Data = Data()) throws(HouseholdDecodingError) {
        guard device.count == HouseholdDeviceKeys.keyByteCount else { throw .malformed }
        guard body.count <= HouseholdTodayBounds.maxBodyBytes else { throw .overLimit }
        guard header.isWellFormed(author: author, bodyCount: body.count) else { throw .malformed }
        self.header = header
        self.author = author
        self.device = Data(device)
        self.body = Data(body)
        unsigned = HouseholdTodayLayout.unsigned(header: header, author: author, device: device, body: body)
    }

    /// The bytes the writer's device signs: the today-row purpose behind its length, then the unsigned row.
    public var transcript: Data { HouseholdTodayLayout.transcript(unsigned: unsigned) }

    /// The finished row, given the signature over ``transcript``. Fails when the signature does not verify
    /// under the drafting device's key.
    public func signed(with signature: Data) throws(HouseholdDecodingError) -> HouseholdTodayRow {
        var writer = HouseholdByteWriter()
        writer.appendFixed(unsigned)
        writer.appendUInt16(UInt16(truncatingIfNeeded: signature.count))
        writer.appendFixed(signature)
        return try HouseholdTodayRow.decode(writer.bytes)
    }
}

/// A row that passes only in person: signed by the device that wrote it, and kept exactly as it came.
public nonisolated struct HouseholdTodayRow: Hashable, Sendable {
    /// What every today row carries.
    public let header: HouseholdTodayHeader
    /// The person who wrote it.
    public let author: HouseholdMemberID
    /// The signing key of the device that wrote it.
    public let device: Data
    /// The body, byte for byte.
    public let body: Data
    /// The Ed25519 signature by `device`.
    public let signature: Data
    /// The row exactly as it was written, signature included.
    public let bytes: Data

    /// Reads a row: every byte of it, and nothing after it. The signature is checked here, so a value
    /// always carries one that verifies under the key it names; whether that key belongs to the author is
    /// the roster's question.
    public static func decode(_ bytes: Data) throws(HouseholdDecodingError) -> HouseholdTodayRow {
        try decode(bytes, verifying: true)
    }

    /// Reads a row. `verifying: false` is for rows this device already verified and stored itself.
    static func decode(_ bytes: Data, verifying: Bool) throws(HouseholdDecodingError) -> HouseholdTodayRow {
        guard bytes.count <= HouseholdTodayBounds.maxRowBytes else { throw .overLimit }
        var reader = HouseholdByteReader(bytes)
        let fields = try HouseholdTodayLayout.readUnsigned(&reader)
        let unsignedCount = reader.consumed
        guard Int(try reader.readUInt16()) == HouseholdTodayBounds.signatureByteCount else { throw .malformed }
        let signature = try reader.readFixed(HouseholdTodayBounds.signatureByteCount)
        try reader.finish()
        let transcript = HouseholdTodayLayout.transcript(unsigned: Data(bytes.prefix(unsignedCount)))
        // purpose: FernletCryptoPurpose.Signature.householdTodayRowV1, checked inside the verifier.
        guard !verifying || HouseholdSignature.isValid(signature, over: transcript, by: fields.device,
                                                       purpose: FernletCryptoPurpose.Signature.householdTodayRowV1) else {
            throw .malformed
        }
        return HouseholdTodayRow(header: fields.header, author: fields.author, device: fields.device, body: fields.body,
                                 signature: signature, bytes: Data(bytes))
    }
}

/// The today row's byte layout, in one place for writing and reading.
nonisolated enum HouseholdTodayLayout {
    /// A row's fields before its signature.
    struct Fields {
        let header: HouseholdTodayHeader
        let author: HouseholdMemberID
        let device: Data
        let body: Data
    }

    static func unsigned(header: HouseholdTodayHeader, author: HouseholdMemberID, device: Data, body: Data) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendByte(HouseholdTodayFormat.layout)
        writer.appendUInt16(header.format)
        writer.appendUInt16(header.minReader)
        writer.appendByte(HouseholdTodayFormat.classByte)
        writer.appendFixed(header.household.bytes)
        let token = Data(header.kind.token.utf8)
        writer.appendByte(UInt8(truncatingIfNeeded: token.count))
        writer.appendFixed(token)
        writer.appendFixed(author.bytes)
        writer.appendFixed(device)
        writer.appendFixed(header.owner.bytes)
        writer.appendFixed(header.item.bytes)
        header.stamp.write(to: &writer)
        writer.appendUInt64(header.keepUntil)
        writer.appendByte(header.rank)
        writer.appendByte(header.value)
        writer.appendByte(header.passingByte)
        writer.appendData(body)
        return writer.bytes
    }

    static func transcript(unsigned: Data) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendPurpose(FernletCryptoPurpose.Signature.householdTodayRowV1)
        writer.appendFixed(unsigned)
        return writer.bytes
    }

    static func readUnsigned(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> Fields {
        guard try reader.readByte() == HouseholdTodayFormat.layout else { throw .unknownLayout }
        let format = try reader.readUInt16()
        let minReader = try reader.readUInt16()
        guard try reader.readByte() == HouseholdTodayFormat.classByte else { throw .malformed }
        guard let household = HouseholdID(try reader.readFixed(HouseholdID.byteCount)) else { throw .malformed }
        let tokenCount = Int(try reader.readByte())
        guard tokenCount <= HouseholdBounds.maxKindBytes else { throw .overLimit }
        let token = String(decoding: try reader.readFixed(tokenCount), as: UTF8.self)
        guard let kind = HouseholdRowKind(token: token) else { throw .malformed }
        guard let author = HouseholdMemberID(try reader.readFixed(HouseholdMemberID.byteCount)) else { throw .malformed }
        let device = try reader.readFixed(HouseholdDeviceKeys.keyByteCount)
        guard let owner = HouseholdMemberID(try reader.readFixed(HouseholdMemberID.byteCount)),
              let item = HouseholdItemID(try reader.readFixed(HouseholdItemID.byteCount)) else { throw .malformed }
        let stamp = try HouseholdStamp.read(from: &reader)
        let keepUntil = try reader.readUInt64()
        let rank = try reader.readByte()
        let value = try reader.readByte()
        let passingByte = try reader.readByte()
        let body = try reader.readData(limit: HouseholdTodayBounds.maxBodyBytes)
        let header = HouseholdTodayHeader(format: format, minReader: minReader, household: household, kind: kind,
                                          owner: owner, item: item, stamp: stamp, keepUntil: keepUntil, rank: rank,
                                          value: value, passingByte: passingByte)
        guard header.isWellFormed(author: author, bodyCount: body.count) else { throw .malformed }
        return Fields(header: header, author: author, device: device, body: body)
    }
}

extension HouseholdDeviceIdentity {
    /// Signs a drafted today row with this device's key.
    public func sign(_ draft: HouseholdTodayDraft) async throws -> HouseholdTodayRow {
        guard draft.device == keys.signing else { throw HouseholdCryptoError.invalidKey }
        let signature = try await sign(draft.transcript, purpose: FernletCryptoPurpose.Signature.householdTodayRowV1)
        return try draft.signed(with: signature)
    }
}
