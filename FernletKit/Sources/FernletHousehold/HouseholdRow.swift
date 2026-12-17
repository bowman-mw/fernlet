// HouseholdRow.swift
// FernletHousehold
//
// The two kinds of lasting row (plan section 2, "There are two kinds of row"), as two Swift types,
// and the one byte layout both are stored in. A row's bytes are kept exactly as they arrived: a
// keeper passes on the author's signed bytes and never writes them again.
//
// Row bytes, layout 1 (frozen):
//   u8  layout            u16 format           u16 minReader        u8 class (1 authored, 2 joint)
//   16  household         u8+n kind token      [authored: 16 author, 32 device signing key]
//   16  item              20  stamp            u8 state             u8 photo flag [32 photo digest]
//   u32+n body            [authored: u16+n signature over the purpose and everything before it]
//
// TODAY ROWS ARE NOT LASTING ROWS. Dishes on the table, tubs and walks (step 3) pass only in person.
// They are a third Swift type (step 3a, in files of its own) that no function here takes, with class byte 3, which
// `HouseholdLastingRow.decode` refuses; `HouseholdTransporting` carries sealed lasting rows only.

import CryptoKit
import FernletCrypto
import Foundation

/// Whether a row is there, was cleared from a list, or was removed.
public nonisolated enum HouseholdRowState: UInt8, Sendable {
    /// The item is there.
    case live = 0
    /// The item was cleared from a list by a phone that saw it. A cleared row carries the stamp of
    /// the row it saw, so anything written after that still wins, and two phones clearing the same
    /// thing write the same row.
    case cleared = 1
    /// The item was removed. Removing is a value, never an absence.
    case removed = 2
}

/// What every lasting row carries, whoever wrote it.
public nonisolated struct HouseholdRowHeader: Hashable, Sendable {
    /// The body format the writer used.
    public let format: UInt16
    /// The lowest reader version that may show the body.
    public let minReader: UInt16
    /// The household the row belongs to.
    public let household: HouseholdID
    /// What the row is.
    public let kind: HouseholdRowKind
    /// Which thing it is.
    public let item: HouseholdItemID
    /// When it was written.
    public let stamp: HouseholdStamp
    /// Whether it is there, cleared or removed.
    public let state: HouseholdRowState
    /// The digest of the photo that belongs to the row, when it has one.
    public let photoDigest: Data?

    /// Makes a header.
    public init(format: UInt16 = HouseholdFormat.body, minReader: UInt16 = HouseholdFormat.reader,
                household: HouseholdID, kind: HouseholdRowKind, item: HouseholdItemID,
                stamp: HouseholdStamp, state: HouseholdRowState = .live, photoDigest: Data? = nil) {
        self.format = format
        self.minReader = minReader
        self.household = household
        self.kind = kind
        self.item = item
        self.stamp = stamp
        self.state = state
        self.photoDigest = photoDigest
    }

    /// Whether this build may show the row's body.
    public var isReadable: Bool { minReader <= HouseholdFormat.reader && kind.known != nil }

    /// The same header under another stamp.
    func dated(_ stamp: HouseholdStamp) -> HouseholdRowHeader {
        HouseholdRowHeader(format: format, minReader: minReader, household: household, kind: kind, item: item,
                           stamp: stamp, state: state, photoDigest: photoDigest)
    }
}

/// A row one person owns: signed by their phone, and identified by (author, item).
public nonisolated struct HouseholdAuthoredRow: Hashable, Sendable {
    /// What every row carries.
    public let header: HouseholdRowHeader
    /// The member who wrote it.
    public let author: HouseholdMemberID
    /// The signing key of the phone that wrote it.
    public let device: Data
    /// The body, byte for byte.
    public let body: Data
    /// The Ed25519 signature by `device`.
    public let signature: Data
    /// The row exactly as it was written, signature included.
    public let bytes: Data
}

/// A row everybody may write: no author, no device, no signature, identified by its item alone.
public nonisolated struct HouseholdJointRow: Hashable, Sendable {
    /// What every row carries.
    public let header: HouseholdRowHeader
    /// The body, byte for byte.
    public let body: Data
    /// The row exactly as it was written.
    public let bytes: Data

    /// Writes a joint row.
    public init(header: HouseholdRowHeader, body: Data) throws(HouseholdDecodingError) {
        guard body.count <= HouseholdBounds.maxBodyBytes else { throw .overLimit }
        // A kind this build knows to be one person's can never be written without that person's signature.
        guard header.kind.known?.rowClass != .authored else { throw .malformed }
        self.header = header
        self.body = Data(body)
        bytes = HouseholdRowLayout.prefix(header: header, rowClass: .joint, author: nil, device: nil,
                                          body: body)
    }

    fileprivate init(header: HouseholdRowHeader, body: Data, bytes: Data) {
        self.header = header
        self.body = body
        self.bytes = bytes
    }
}

/// An authored row before its author's phone has signed it.
public nonisolated struct HouseholdAuthoredDraft: Sendable {
    /// What every row carries.
    public let header: HouseholdRowHeader
    /// The member writing it.
    public let author: HouseholdMemberID
    /// The signing key of the phone writing it.
    public let device: Data
    /// The body.
    public let body: Data
    /// The row's bytes without a signature.
    let unsigned: Data

    /// Drafts an authored row.
    public init(header: HouseholdRowHeader, author: HouseholdMemberID, device: Data,
                body: Data) throws(HouseholdDecodingError) {
        guard device.count == HouseholdDeviceKeys.keyByteCount else { throw .malformed }
        guard body.count <= HouseholdBounds.maxBodyBytes else { throw .overLimit }
        self.header = header
        self.author = author
        self.device = Data(device)
        self.body = Data(body)
        unsigned = HouseholdRowLayout.prefix(header: header, rowClass: .authored, author: author,
                                             device: device, body: body)
    }

    /// The bytes the author's phone signs: the row purpose behind its length, then the unsigned row.
    public var transcript: Data {
        HouseholdRowLayout.transcript(unsigned: unsigned)
    }

    /// The finished row, given the signature over ``transcript``. Fails when the signature does not
    /// verify under the drafting phone's key.
    public func signed(with signature: Data) throws(HouseholdDecodingError) -> HouseholdAuthoredRow {
        var writer = HouseholdByteWriter()
        writer.appendFixed(unsigned)
        writer.appendUInt16(UInt16(truncatingIfNeeded: signature.count))
        writer.appendFixed(signature)
        guard case .authored(let row) = try HouseholdLastingRow.decode(writer.bytes) else {
            throw .malformed
        }
        return row
    }
}

/// A row that lasts: an authored row or a joint row, and nothing else.
public nonisolated enum HouseholdLastingRow: Hashable, Sendable {
    /// One person's row.
    case authored(HouseholdAuthoredRow)
    /// Everybody's row.
    case joint(HouseholdJointRow)

    /// What every row carries.
    public var header: HouseholdRowHeader {
        switch self {
        case .authored(let row): return row.header
        case .joint(let row): return row.header
        }
    }

    /// The row exactly as written.
    public var bytes: Data {
        switch self {
        case .authored(let row): return row.bytes
        case .joint(let row): return row.bytes
        }
    }

    /// The body, byte for byte.
    public var body: Data {
        switch self {
        case .authored(let row): return row.body
        case .joint(let row): return row.body
        }
    }

    /// The author, for an authored row.
    public var author: HouseholdMemberID? {
        guard case .authored(let row) = self else { return nil }
        return row.author
    }

    /// The row's class.
    public var rowClass: HouseholdRowClass {
        switch self {
        case .authored: return .authored
        case .joint: return .joint
        }
    }

    /// The digest phones compare to tell whether a shelf already holds these bytes.
    public var digest: Data {
        HouseholdDigest.full(FernletCryptoPurpose.Hash.householdRowDigestV1, [bytes])
    }

    /// Reads a row. An authored row's signature is checked here, so a `HouseholdAuthoredRow` value
    /// always carries a signature that verifies under the key it names; whether that key belongs to
    /// the author is the roster's question.
    public static func decode(_ bytes: Data) throws(HouseholdDecodingError) -> HouseholdLastingRow {
        try decode(bytes, verifying: true)
    }

    /// Reads a row. `verifying: false` is for rows this phone already verified and stored itself.
    static func decode(_ bytes: Data, verifying: Bool) throws(HouseholdDecodingError) -> HouseholdLastingRow {
        var reader = HouseholdByteReader(bytes)
        let parsed = try HouseholdRowLayout.readPrefix(&reader)
        let unsignedCount = reader.consumed
        switch parsed.rowClass {
        case .joint:
            try reader.finish()
            return .joint(HouseholdJointRow(header: parsed.header, body: parsed.body, bytes: Data(bytes)))
        case .authored:
            let signatureCount = Int(try reader.readUInt16())
            let signature = try reader.readFixed(signatureCount)
            try reader.finish()
            guard let author = parsed.author, let device = parsed.device else { throw .malformed }
            let transcript = HouseholdRowLayout.transcript(unsigned: Data(bytes.prefix(unsignedCount)))
            // purpose: FernletCryptoPurpose.Signature.householdRowV1, checked inside the verifier.
            guard !verifying || HouseholdSignature.isValid(signature, over: transcript, by: device,
                                                           purpose: FernletCryptoPurpose.Signature.householdRowV1) else {
                throw .malformed
            }
            return .authored(HouseholdAuthoredRow(header: parsed.header, author: author, device: device,
                                                  body: parsed.body, signature: signature,
                                                  bytes: Data(bytes)))
        }
    }
}

/// The row byte layout, in one place for writing and reading.
nonisolated enum HouseholdRowLayout {
    /// A row's parsed fields up to and including its body.
    struct Prefix {
        let header: HouseholdRowHeader
        let rowClass: HouseholdRowClass
        let author: HouseholdMemberID?
        let device: Data?
        let body: Data
    }

    static func prefix(header: HouseholdRowHeader, rowClass: HouseholdRowClass, author: HouseholdMemberID?,
                       device: Data?, body: Data) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendByte(HouseholdFormat.layout)
        writer.appendUInt16(header.format)
        writer.appendUInt16(header.minReader)
        writer.appendByte(rowClass.rawValue)
        writer.appendFixed(header.household.bytes)
        let token = Data(header.kind.token.utf8)
        writer.appendByte(UInt8(truncatingIfNeeded: token.count))
        writer.appendFixed(token)
        if let author, let device {
            writer.appendFixed(author.bytes)
            writer.appendFixed(device)
        }
        writer.appendFixed(header.item.bytes)
        header.stamp.write(to: &writer)
        writer.appendByte(header.state.rawValue)
        writer.appendByte(header.photoDigest == nil ? 0 : 1)
        if let photoDigest = header.photoDigest {
            writer.appendFixed(photoDigest)
        }
        writer.appendData(body)
        return writer.bytes
    }

    static func transcript(unsigned: Data) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendPurpose(FernletCryptoPurpose.Signature.householdRowV1)
        writer.appendFixed(unsigned)
        return writer.bytes
    }

    static func readPrefix(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> Prefix {
        guard try reader.readByte() == HouseholdFormat.layout else { throw .unknownLayout }
        let format = try reader.readUInt16()
        let minReader = try reader.readUInt16()
        guard let rowClass = HouseholdRowClass(rawValue: try reader.readByte()) else { throw .malformed }
        guard let household = HouseholdID(try reader.readFixed(HouseholdID.byteCount)) else { throw .malformed }
        let kind = try readKind(&reader)
        var author: HouseholdMemberID?
        var device: Data?
        if rowClass == .authored {
            author = HouseholdMemberID(try reader.readFixed(HouseholdMemberID.byteCount))
            device = try reader.readFixed(HouseholdDeviceKeys.keyByteCount)
        }
        guard let item = HouseholdItemID(try reader.readFixed(HouseholdItemID.byteCount)) else { throw .malformed }
        let stamp = try HouseholdStamp.read(from: &reader)
        guard let state = HouseholdRowState(rawValue: try reader.readByte()) else { throw .malformed }
        let photoDigest = try readPhotoDigest(&reader)
        let body = try reader.readData(limit: HouseholdBounds.maxBodyBytes)
        if let known = kind.known, known.rowClass != rowClass { throw .malformed }
        // A device's own row is its signer's and nobody else's: its item is a digest of the signing key.
        if kind.known == .device {
            guard let device, HouseholdDeviceRow.isWellFormed(item: item, device: device, photoDigest: photoDigest,
                                                              body: body) else { throw .malformed }
        }
        let header = HouseholdRowHeader(format: format, minReader: minReader, household: household,
                                        kind: kind, item: item, stamp: stamp, state: state,
                                        photoDigest: photoDigest)
        return Prefix(header: header, rowClass: rowClass, author: author, device: device, body: body)
    }

    private static func readKind(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> HouseholdRowKind {
        let count = Int(try reader.readByte())
        guard count <= HouseholdBounds.maxKindBytes else { throw .overLimit }
        let token = String(decoding: try reader.readFixed(count), as: UTF8.self)
        guard let kind = HouseholdRowKind(token: token) else { throw .malformed }
        return kind
    }

    private static func readPhotoDigest(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> Data? {
        let flag = try reader.readByte()
        guard flag <= 1 else { throw .malformed }
        guard flag == 1 else { return nil }
        return try reader.readFixed(SHA256.byteCount)
    }
}
