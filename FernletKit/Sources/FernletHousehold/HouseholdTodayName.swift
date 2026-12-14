// HouseholdTodayName.swift
// FernletHousehold
//
// How two phones tell each other which today rows they hold without sending them (household step 3a):
// a short name for the place a row takes, and a mark of the very bytes that are in it.
//
// WHICH PLACE A ROW TAKES. One a writer for each thing: its kind, its owner, its item and who wrote it. For a
// dish and a walk the writer is the owner, so that is one a dish. What became of a dish is one fact whoever says
// it, and still each person's word has a place of its own; a screen reads the newest of them
// (`HouseholdTodayBoard.shown`). With one place for all, the word of somebody who has blocked someone, which only
// their own device may hand out, would take the cook's "gone" off a phone that could then tell nobody; and a
// housemate with a changed app could take anybody's word off every board. So nobody can write into a place of
// anybody else's, whatever the kind: for one a later build adds no older phone could even know that its writer had
// to be its owner.

import FernletCrypto
import Foundation

/// The short name of the place a today row takes: 16 bytes of a digest.
public nonisolated struct HouseholdTodayName: Hashable, Comparable, Sendable {
    /// How many bytes a name is.
    static let byteCount = 16
    /// The bytes.
    public let bytes: Data

    /// Wraps 16 bytes, or returns `nil` for any other length.
    init?(_ bytes: Data) {
        guard bytes.count == Self.byteCount else { return nil }
        self.bytes = Data(bytes)
    }

    /// The name of the place a row with these fields takes.
    init(household: HouseholdID, kind: HouseholdRowKind, owner: HouseholdMemberID, item: HouseholdItemID,
         author: HouseholdMemberID) {
        bytes = HouseholdDigest.sixteen(FernletCryptoPurpose.Hash.householdTodayKeyV1,
                                        [Data([0x01]), household.bytes, Data(kind.token.utf8), owner.bytes, item.bytes, author.bytes])
    }

    /// The name of the place `row` takes.
    init(_ row: HouseholdTodayRow) {
        self.init(household: row.header.household, kind: row.header.kind, owner: row.header.owner, item: row.header.item,
                  author: row.author)
    }

    /// The name of the dish a state speaks of.
    init(dishOf header: HouseholdTodayHeader) {
        self.init(household: header.household, kind: HouseholdRowKind(.dish), owner: header.owner, item: header.item,
                  author: header.owner)
    }

    /// Byte-wise order.
    public static func < (lhs: HouseholdTodayName, rhs: HouseholdTodayName) -> Bool {
        lhs.bytes.lexicographicallyPrecedes(rhs.bytes)
    }
}

/// One place and the first bytes of a digest of the row in it: which row, not only which thing. Two rows
/// may carry the same rank and stamp and differ (a device that signed twice), and without this each phone
/// would take the other's for its own and they would never agree.
nonisolated struct HouseholdTodayMark: Hashable, Sendable {
    /// How many bytes of the digest are kept: too many for anybody to make a second row with the same.
    static let checkByteCount = 8
    let name: HouseholdTodayName
    let check: Data

    init(name: HouseholdTodayName, check: Data) {
        self.name = name
        self.check = check
    }

    init(_ row: HouseholdTodayRow) {
        name = HouseholdTodayName(row)
        check = Data(HouseholdDigest.full(FernletCryptoPurpose.Hash.householdTodayKeyV1, [Data([0x02]), row.bytes])
            .prefix(Self.checkByteCount))
    }
}

/// One line of the list a phone sends of what it holds.
///
/// An entry with rank 0 and an empty stamp says "not this very row, and anything else is welcome". It stands for a
/// row the other phone has offered and need not offer again, and for one whose writer is out, which gives way to
/// any row by somebody who is in. That is what makes a room go quiet: what a phone will not take is not sent to
/// it again. A row whose writer the roster does not know is not listed: anybody can sign one in anybody's name.
public nonisolated struct HouseholdTodayEntry: Hashable, Sendable {
    /// How many bytes an entry is on the wire.
    static let byteCount = HouseholdTodayName.byteCount + 1 + HouseholdStamp.byteCount + HouseholdTodayMark.checkByteCount
    static let noStamp = HouseholdStamp(milliseconds: 0, counter: 0, tieBreak: 0)

    let mark: HouseholdTodayMark
    let rank: UInt8
    let stamp: HouseholdStamp

    /// "Not this very row": it was offered and need not be again, or it gives way to anything.
    static func notThisOne(_ mark: HouseholdTodayMark) -> HouseholdTodayEntry {
        HouseholdTodayEntry(mark: mark, rank: 0, stamp: noStamp)
    }

    /// Whether the phone that sent this means the very row with this mark, rank and stamp. All three are compared
    /// but where it says "not this very row": then there is only the mark.
    func isOf(_ other: HouseholdTodayMark, rank otherRank: UInt8, stamp otherStamp: HouseholdStamp) -> Bool {
        mark == other && ((rank == 0 && stamp == Self.noStamp) || (rank == otherRank && stamp == otherStamp))
    }

    /// Whether the phone that sent this already has something better than a row of this rank and stamp.
    /// The same rank and stamp is not better: the two rows are then told apart by their bytes, by whoever
    /// holds both.
    func isBetter(thanRank otherRank: UInt8, stamp otherStamp: HouseholdStamp) -> Bool {
        if rank != otherRank { return otherRank < rank }
        return otherStamp < stamp
    }

    func write(to writer: inout HouseholdByteWriter) {
        writer.appendFixed(mark.name.bytes)
        writer.appendByte(rank)
        stamp.write(to: &writer)
        writer.appendFixed(mark.check)
    }

    static func read(from reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> HouseholdTodayEntry {
        guard let name = HouseholdTodayName(try reader.readFixed(HouseholdTodayName.byteCount)) else { throw .malformed }
        let rank = try reader.readByte()
        let stamp = try HouseholdStamp.read(from: &reader)
        let check = try reader.readFixed(HouseholdTodayMark.checkByteCount)
        return HouseholdTodayEntry(mark: HouseholdTodayMark(name: name, check: check), rank: rank, stamp: stamp)
    }
}
