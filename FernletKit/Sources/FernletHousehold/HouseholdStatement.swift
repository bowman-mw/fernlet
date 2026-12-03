// HouseholdStatement.swift
// FernletHousehold
//
// One signed roster statement (plan section 2, "Roster", and section 4). A statement is the body of
// an authored `roster` row, so it is signed by its author's phone like any row, repeated by every
// phone on its own shelf, and still verifiable after its author's shelf is gone.
//
// A statement's id is a digest of who signed it, when, and what it says, so one id is one statement.
// That is what lets a `left` or `takenOut` name, by id, the statements of the ended phone that stay
// honoured: anything that phone signs afterwards, whatever stamp it puts on it, is not on the list.
//
// Body:  u8 type, then
//   founded   32 nonce ‖ 32 agreement key ‖ u32+n access
//   added     16 member ‖ 32 signing key ‖ 32 agreement key ‖ u32+n access ‖ u8 count ‖ count × 16
//             ids of the endings relied on ‖ u16+n the newcomer's consent
//   left      16 target ‖ u16 count ‖ count × 16 honoured ids
//   takenOut  as left
//   link      u32+n access

import FernletCrypto
import Foundation

/// What a roster statement says.
public nonisolated enum HouseholdStatementContent: Hashable, Sendable {
    /// "I founded this household with this phone."
    case founded(keys: HouseholdDeviceKeys, access: Data?)
    /// "This person's phone is in", signed by a host and consented to by the newcomer's phone.
    /// `after` names what the host relied on: for a phone hosted by the person's own phone, the
    /// `added` of that hosting phone; otherwise the endings of the person's earlier phones.
    case added(member: HouseholdMemberID, keys: HouseholdDeviceKeys, access: Data?, after: [HouseholdItemID])
    /// "My phone is out", by the member whose phone it is. Names what that phone signed that stays.
    case left(target: HouseholdItemID, honored: [HouseholdItemID])
    /// "That phone is out", by any member. Names what that phone signed that stays.
    case takenOut(target: HouseholdItemID, honored: [HouseholdItemID])
    /// "This is how to reach my shelf now."
    case link(access: Data)
}

/// A parsed roster statement and the signed row it came in.
public nonisolated struct HouseholdStatement: Hashable, Sendable {
    /// The statement's id: a digest of its signer, stamp and body.
    public let id: HouseholdItemID
    /// The member whose phone signed it.
    public let signerMember: HouseholdMemberID
    /// The signing key of the phone that signed it.
    public let signer: Data
    /// When it was signed, on the signer's clock.
    public let stamp: HouseholdStamp
    /// What it says.
    public let content: HouseholdStatementContent
    /// The signed row, kept so it can be passed on unchanged.
    public let row: HouseholdAuthoredRow

    /// The phone this statement puts in, for `founded` and `added`.
    public var addition: (member: HouseholdMemberID, keys: HouseholdDeviceKeys, access: Data?)? {
        switch content {
        case .founded(let keys, let access): return (signerMember, keys, access)
        case .added(let member, let keys, let access, _): return (member, keys, access)
        case .left, .takenOut, .link: return nil
        }
    }

    /// The `added` this statement ends and what it honours, for `left` and `takenOut`.
    public var ending: (target: HouseholdItemID, honored: [HouseholdItemID])? {
        switch content {
        case .left(let target, let honored), .takenOut(let target, let honored): return (target, honored)
        case .founded, .added, .link: return nil
        }
    }

    /// Reads a statement from a `roster` row, or returns `nil` when the row is not a well-formed
    /// statement: wrong kind or state, an id that is not the digest of its contents, a founding
    /// statement that does not match the household's id, or an `added` without the newcomer's consent.
    public init?(row: HouseholdAuthoredRow) {
        guard row.header.kind.known == .roster, row.header.state == .live,
              row.header.photoDigest == nil else { return nil }
        guard row.header.item == HouseholdStatement.id(signer: row.device, stamp: row.header.stamp,
                                                       body: row.body) else { return nil }
        guard let content = try? HouseholdStatementBody.read(row) else { return nil }
        id = row.header.item
        signerMember = row.author
        signer = row.device
        stamp = row.header.stamp
        self.content = content
        self.row = row
    }

    static func id(signer: Data, stamp: HouseholdStamp, body: Data) -> HouseholdItemID {
        var writer = HouseholdByteWriter()
        stamp.write(to: &writer)
        let purpose = FernletCryptoPurpose.Hash.householdStatementIDV1
        return HouseholdItemID(unchecked: HouseholdDigest.sixteen(purpose, [signer, writer.bytes, body]))
    }

    /// The id of the household a founding statement makes: a digest of the founder's phone, the
    /// founder's member id, the statement's stamp and its whole body (which carries a random nonce).
    /// A household therefore has exactly one founding statement: change anything in it and it founds
    /// another household.
    static func householdID(founder: Data, member: HouseholdMemberID, stamp: HouseholdStamp, body: Data) -> HouseholdID {
        var writer = HouseholdByteWriter()
        stamp.write(to: &writer)
        let purpose = FernletCryptoPurpose.Hash.householdIDV1
        return HouseholdID(unchecked: HouseholdDigest.sixteen(purpose, [founder, member.bytes, writer.bytes, body]))
    }

    /// Drafts the row for a statement body, with the id its contents give it.
    static func draft(body: Data, household: HouseholdID, author: HouseholdMemberID, device: Data,
                      stamp: HouseholdStamp) throws(HouseholdDecodingError) -> HouseholdAuthoredDraft {
        let header = HouseholdRowHeader(household: household, kind: HouseholdRowKind(.roster),
                                        item: id(signer: device, stamp: stamp, body: body), stamp: stamp)
        return try HouseholdAuthoredDraft(header: header, author: author, device: device, body: body)
    }
}

/// A newcomer's part of an `added` statement: what the host asks them to consent to.
public nonisolated struct HouseholdAddRequest: Hashable, Sendable {
    /// The household being joined.
    public let household: HouseholdID
    /// The signing key of the host's phone.
    public let host: Data
    /// The newcomer's member id: fresh, or their old one when they come back.
    public let member: HouseholdMemberID
    /// The newcomer's phone.
    public let keys: HouseholdDeviceKeys
    /// How to reach the newcomer's shelf, when they have one yet.
    public let access: Data?
    /// The stamp the statement will carry, from the host's clock.
    public let stamp: HouseholdStamp
    /// What the host relies on: the hosting phone's own `added` when the person's own phone hosts,
    /// otherwise the endings of the person's earlier phones. A statement's id is a digest of the
    /// statement, so only statements that already exist can be named: this is what shows, without
    /// trusting any stamp, that the person had gone before this phone was put in.
    public let after: [HouseholdItemID]

    /// The most endings one `added` may name.
    static let maxAfter = 24

    /// The bytes the newcomer's phone signs, under the roster purpose.
    public var consentTranscript: Data {
        var writer = HouseholdByteWriter()
        writer.appendPurpose(FernletCryptoPurpose.Signature.householdRosterV1)
        writer.appendFixed(household.bytes)
        writer.appendFixed(host)
        writer.appendFixed(member.bytes)
        writer.appendFixed(keys.signing)
        writer.appendFixed(keys.agreement)
        writer.appendData(access ?? Data())
        stamp.write(to: &writer)
        writer.appendByte(UInt8(truncatingIfNeeded: after.count))
        for id in after {
            writer.appendFixed(id.bytes)
        }
        return writer.bytes
    }
}

/// Reads and writes statement bodies.
nonisolated enum HouseholdStatementBody {
    private static let founded: UInt8 = 1
    private static let added: UInt8 = 2
    private static let left: UInt8 = 3
    private static let takenOut: UInt8 = 4
    private static let link: UInt8 = 5
    static let nonceByteCount = 32

    static func founded(nonce: Data, agreement: Data, access: Data?) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendByte(founded)
        writer.appendFixed(nonce)
        writer.appendFixed(agreement)
        writer.appendData(access ?? Data())
        return writer.bytes
    }

    static func added(_ request: HouseholdAddRequest, consent: Data) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendByte(added)
        writer.appendFixed(request.member.bytes)
        writer.appendFixed(request.keys.signing)
        writer.appendFixed(request.keys.agreement)
        writer.appendData(request.access ?? Data())
        let after = request.after.prefix(HouseholdAddRequest.maxAfter)
        writer.appendByte(UInt8(truncatingIfNeeded: after.count))
        for id in after {
            writer.appendFixed(id.bytes)
        }
        writer.appendUInt16(UInt16(truncatingIfNeeded: consent.count))
        writer.appendFixed(consent)
        return writer.bytes
    }

    static func ending(takenOut isTakenOut: Bool, target: HouseholdItemID, honored: [HouseholdItemID]) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendByte(isTakenOut ? takenOut : left)
        writer.appendFixed(target.bytes)
        let listed = honored.prefix(HouseholdBounds.maxHonoredStatements)
        writer.appendUInt16(UInt16(truncatingIfNeeded: listed.count))
        for id in listed {
            writer.appendFixed(id.bytes)
        }
        return writer.bytes
    }

    static func link(access: Data) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendByte(link)
        writer.appendData(access)
        return writer.bytes
    }

    static func read(_ row: HouseholdAuthoredRow) throws(HouseholdDecodingError) -> HouseholdStatementContent {
        var reader = HouseholdByteReader(row.body)
        let type = try reader.readByte()
        let content: HouseholdStatementContent
        switch type {
        case founded: content = try readFounded(&reader, row: row)
        case added: content = try readAdded(&reader, row: row)
        case left, takenOut: content = try readEnding(&reader, isTakenOut: type == takenOut)
        case link: content = .link(access: try reader.readData(limit: HouseholdBounds.maxAccessBytes))
        default: throw .malformed
        }
        try reader.finish()
        return content
    }

    private static func readFounded(_ reader: inout HouseholdByteReader,
                                    row: HouseholdAuthoredRow) throws(HouseholdDecodingError) -> HouseholdStatementContent {
        let nonce = try reader.readFixed(nonceByteCount)
        let agreement = try reader.readFixed(HouseholdDeviceKeys.keyByteCount)
        let access = try reader.readData(limit: HouseholdBounds.maxAccessBytes)
        let founded = HouseholdStatement.householdID(founder: row.device, member: row.author,
                                                     stamp: row.header.stamp, body: row.body)
        guard nonce.count == nonceByteCount, founded == row.header.household,
              row.author == HouseholdMemberID(firstPhone: row.device),
              let keys = HouseholdDeviceKeys(signing: row.device, agreement: agreement) else { throw .malformed }
        return .founded(keys: keys, access: access.isEmpty ? nil : access)
    }

    private static func readAdded(_ reader: inout HouseholdByteReader,
                                  row: HouseholdAuthoredRow) throws(HouseholdDecodingError) -> HouseholdStatementContent {
        guard let member = HouseholdMemberID(try reader.readFixed(HouseholdMemberID.byteCount)) else { throw .malformed }
        let signing = try reader.readFixed(HouseholdDeviceKeys.keyByteCount)
        let agreement = try reader.readFixed(HouseholdDeviceKeys.keyByteCount)
        let access = try reader.readData(limit: HouseholdBounds.maxAccessBytes)
        let afterCount = Int(try reader.readByte())
        guard afterCount <= HouseholdAddRequest.maxAfter else { throw .overLimit }
        var after: [HouseholdItemID] = []
        for _ in 0 ..< afterCount {
            guard let id = HouseholdItemID(try reader.readFixed(HouseholdItemID.byteCount)) else { throw .malformed }
            after.append(id)
        }
        let consent = try reader.readFixed(Int(try reader.readUInt16()))
        guard let keys = HouseholdDeviceKeys(signing: signing, agreement: agreement) else { throw .malformed }
        let request = HouseholdAddRequest(household: row.header.household, host: row.device, member: member,
                                          keys: keys, access: access.isEmpty ? nil : access,
                                          stamp: row.header.stamp, after: after)
        // purpose: FernletCryptoPurpose.Signature.householdRosterV1, the newcomer's consent.
        guard HouseholdSignature.isValid(consent, over: request.consentTranscript, by: signing,
                                         purpose: FernletCryptoPurpose.Signature.householdRosterV1) else {
            throw .malformed
        }
        return .added(member: member, keys: keys, access: request.access, after: after)
    }

    private static func readEnding(_ reader: inout HouseholdByteReader,
                                   isTakenOut: Bool) throws(HouseholdDecodingError) -> HouseholdStatementContent {
        guard let target = HouseholdItemID(try reader.readFixed(HouseholdItemID.byteCount)) else { throw .malformed }
        let count = Int(try reader.readUInt16())
        guard count <= HouseholdBounds.maxHonoredStatements else { throw .overLimit }
        var honored: [HouseholdItemID] = []
        honored.reserveCapacity(count)
        for _ in 0 ..< count {
            guard let id = HouseholdItemID(try reader.readFixed(HouseholdItemID.byteCount)) else { throw .malformed }
            honored.append(id)
        }
        return isTakenOut ? .takenOut(target: target, honored: honored) : .left(target: target, honored: honored)
    }
}
