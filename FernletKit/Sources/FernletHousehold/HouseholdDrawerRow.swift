// HouseholdDrawerRow.swift
// FernletHousehold
//
// A row of a person's own drawer (plan section 18, "Private household things: the drawer"): Just you
// groceries, Mine tubs, answers, and who the person has blocked. It follows the person between their
// own devices and never goes through the household, and that is a property of the types: this is
// neither a lasting row nor a today row, and nothing that fills a shelf, a hand-over or a catch-up
// takes one (`HouseholdDrawerWallTests`). The one exception is the person's own: a block's row, as bytes,
// between two devices of theirs that meet (HouseholdDrawer+InPerson.swift, spec section 20).
//
// Row bytes, layout 1 (frozen):
//   u8  layout        u8  format        16  household     16  member        u8 zone (2 drawer, 3 blocks)
//   u8+n kind token   16  item          20  stamp         u8  state         u32+n body
//
// The zone bytes are `HouseholdOwnZone`'s. The stamp is 8 bytes of milliseconds, 4 of counter, 8 of
// tie-break. There is no signature: one account writes the zone, and nobody else can read it.

import FernletCrypto
import FernletDomainModel
import Foundation

/// The drawer row formats this build writes and reads. The drawer's own, so that a change to what a
/// shelf's rows hold never hides a person's private list, nor the other way round.
public nonisolated enum HouseholdDrawerFormat {
    /// The row's byte layout. Frozen. A row in another layout is left in the zone as it is.
    static let layout: UInt8 = 1
    /// The newest body format this build reads, and the one it writes. A row above it is kept, merged
    /// and passed on, and its body is not shown.
    public static let body: UInt8 = 1
}

/// The kinds of private thing this build knows. The raw values are the frozen tokens inside rows and
/// inside record names.
public nonisolated enum HouseholdKnownDrawerKind: String, CaseIterable, Sendable {
    /// What the person answered when asked to share a change, or about something that went away.
    case answer
    /// That "Have some?" was answered for a dish, on which device, and the meals it logged.
    case dishAnswer = "dish-answer"
    /// A line of the person's own grocery list.
    case justYou = "just-you"
    /// A tub in the fridge that is this person's alone.
    case mineTub = "mine-tub"
    /// Somebody this person blocked.
    case block

    /// The one zone rows of this kind live in.
    public var zone: HouseholdDrawerZone {
        switch self {
        case .answer, .dishAnswer, .justYou, .mineTub: return .drawer
        case .block: return .blocks
        }
    }
}

/// A drawer row's kind as written. May be one this build does not know: such a row is kept and passed
/// on, and shown nowhere.
public nonisolated struct HouseholdDrawerKind: Hashable, Sendable {
    /// The frozen ASCII token.
    public let token: String

    /// Wraps a token, or returns `nil` when it is empty, too long, or not lower-case ASCII letters,
    /// digits and hyphens.
    public init?(token: String) {
        let bytes = Array(token.utf8)
        guard !bytes.isEmpty, bytes.count <= HouseholdBounds.maxKindBytes else { return nil }
        guard bytes.allSatisfy(HouseholdDrawerKind.isTokenByte) else { return nil }
        self.token = token
    }

    /// The kind of a known case.
    public init(_ known: HouseholdKnownDrawerKind) {
        token = known.rawValue
    }

    /// The known kind this token names, or `nil` for one a later build added.
    public var known: HouseholdKnownDrawerKind? { HouseholdKnownDrawerKind(rawValue: token) }

    private static func isTokenByte(_ byte: UInt8) -> Bool {
        (byte >= 0x61 && byte <= 0x7a) || (byte >= 0x30 && byte <= 0x39) || byte == 0x2d
    }
}

extension HouseholdDrawerZone {
    /// The same zone among all of a person's own.
    public var ownZone: HouseholdOwnZone {
        switch self {
        case .drawer: return .drawer
        case .blocks: return .blocks
        }
    }

    /// The frozen byte that stands for the zone in rows, names and keys.
    var byte: UInt8 { ownZone.rawValue }

    /// The zone a frozen byte stands for.
    init?(byte: UInt8) {
        guard let zone = HouseholdDrawerZone.allCases.first(where: { $0.byte == byte }) else { return nil }
        self = zone
    }
}

/// One row of a person's own drawer.
public nonisolated struct HouseholdDrawerRow: Hashable, Sendable {
    /// The body format the writer used.
    public let format: UInt8
    /// The household the row belongs to.
    public let household: HouseholdID
    /// Whose drawer it is.
    public let member: HouseholdMemberID
    /// Which of the person's private zones it lives in.
    public let zone: HouseholdDrawerZone
    /// What the row is.
    public let kind: HouseholdDrawerKind
    /// Which thing it is.
    public let item: HouseholdItemID
    /// When it was written.
    public let stamp: HouseholdStamp
    /// Whether it is there. `cleared` is a thing of the basket that was carried in (`HouseholdDrawer+Clearing.swift`).
    public let state: HouseholdRowState
    /// The body, byte for byte.
    public let body: Data
    /// The row exactly as it was written.
    public let bytes: Data

    /// Writes a row.
    public init(format: UInt8 = HouseholdDrawerFormat.body, household: HouseholdID, member: HouseholdMemberID,
                zone: HouseholdDrawerZone, kind: HouseholdDrawerKind, item: HouseholdItemID, stamp: HouseholdStamp,
                state: HouseholdRowState = .live, body: Data) throws(HouseholdDecodingError) {
        guard body.count <= HouseholdBounds.maxBodyBytes else { throw .overLimit }
        // A kind this build knows lives in one zone: a block is never in the zone the sync switch stops.
        if let known = kind.known, known.zone != zone { throw .malformed }
        self.format = format
        self.household = household
        self.member = member
        self.zone = zone
        self.kind = kind
        self.item = item
        self.stamp = stamp
        self.state = state
        self.body = Data(body)
        var writer = HouseholdByteWriter()
        writer.appendByte(HouseholdDrawerFormat.layout)
        writer.appendByte(format)
        writer.appendFixed(household.bytes)
        writer.appendFixed(member.bytes)
        writer.appendByte(zone.byte)
        let token = Data(kind.token.utf8)
        writer.appendByte(UInt8(truncatingIfNeeded: token.count))
        writer.appendFixed(token)
        writer.appendFixed(item.bytes)
        stamp.write(to: &writer)
        writer.appendByte(state.rawValue)
        writer.appendData(body)
        bytes = writer.bytes
    }

    /// Reads a row: every byte of it, and nothing after it.
    public static func decode(_ bytes: Data) throws(HouseholdDecodingError) -> HouseholdDrawerRow {
        var reader = HouseholdByteReader(bytes)
        guard try reader.readByte() == HouseholdDrawerFormat.layout else { throw .unknownLayout }
        let format = try reader.readByte()
        guard format > 0 else { throw .malformed }
        guard let household = HouseholdID(try reader.readFixed(HouseholdID.byteCount)),
              let member = HouseholdMemberID(try reader.readFixed(HouseholdMemberID.byteCount)) else { throw .malformed }
        guard let zone = HouseholdDrawerZone(byte: try reader.readByte()) else { throw .malformed }
        let count = Int(try reader.readByte())
        guard count <= HouseholdBounds.maxKindBytes else { throw .overLimit }
        let token = String(decoding: try reader.readFixed(count), as: UTF8.self)
        guard let kind = HouseholdDrawerKind(token: token) else { throw .malformed }
        guard let item = HouseholdItemID(try reader.readFixed(HouseholdItemID.byteCount)) else { throw .malformed }
        let stamp = try HouseholdStamp.read(from: &reader)
        guard let state = HouseholdRowState(rawValue: try reader.readByte()) else { throw .malformed }
        let body = try reader.readData(limit: HouseholdBounds.maxBodyBytes)
        try reader.finish()
        return try HouseholdDrawerRow(format: format, household: household, member: member, zone: zone, kind: kind,
                                      item: item, stamp: stamp, state: state, body: body)
    }

    /// Whether this build may show the row: there, of a kind it knows, in a format it reads.
    public var isShown: Bool { state == .live && kind.known != nil && !isFromANewerFernlet }

    /// Whether a newer Fernlet wrote the body in a form this one would misread.
    public var isFromANewerFernlet: Bool { format > HouseholdDrawerFormat.body }

    /// Whether the row takes the place of another copy of the same item: the newest stamp, then the
    /// state, then the bytes, so every device picks alike.
    func beats(_ other: HouseholdDrawerRow) -> Bool {
        if stamp != other.stamp { return other.stamp < stamp }
        if state != other.state { return other.state.rawValue < state.rawValue }
        return other.bytes.lexicographicallyPrecedes(bytes)
    }

    /// What devices compare to tell whether the zone already holds these bytes. The leading part sets
    /// it apart from the same label's digests of a shelf's rows and photos.
    var digest: Data {
        HouseholdDigest.full(FernletCryptoPurpose.Hash.householdRowDigestV1, [Data([0x03]), bytes])
    }
}
