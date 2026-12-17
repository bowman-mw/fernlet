// HouseholdTodayMessage.swift
// FernletHousehold
//
// The six messages of a catch-up (household step 3a), in the core's own binary layout. Whoever carries
// them seals them to the one device they are for; here they are plain bytes from somebody else's phone,
// so every length and count is compared with its bound before anything is read by it.
//
//   u8 1 who         u16 version  u16 reader  16 household  u16 n: 16 statement id   anything a later build adds
//   u8 2 statements  u8 more (0 all, 1 some did not fit)  u16 n: u32+n roster row
//   u8 3 have        u16 n: 16 wrap id   u16 n: 45 entry (16 name, u8 rank, 20 stamp, 8 mark)
//   u8 4 rows        u8 place (0 more parts come, 1 the last, 2 the last and some did not fit)
//                    u16 n: u32+n wrap row   u16 n: u32+n today row
//   u8 5 done        u8 1 "this is an iPhone", 0 not said   anything a later build adds
//   u8 6 blocks      u16 n: u32+n row of the person's own blocks, each block and each unblock as stamped
//
// The second byte of `done` is there only in a talk in which both are in (step 3b): a roster-only talk ends with the one byte.
// It is the one thing a device says of itself, so that a housemate's can tell somebody who is there from an iPad that stayed at
// home. 0 says nothing: an iPad, and a device that doesn't know, are not told apart. A `done` without it, with another value or
// with more behind it is as good.
//
// `blocks` passes only between two devices of the same person, both in, just before their `have`: whom this person blocked
// or unblocked on either device, so that a block holds on both without iCloud (spec section 20). It is never sent to anybody
// else's device, and one that comes from anybody else's ends the talk.
//
// `who` is the one message sent before either side knows what the other can read. So it may grow: what a later build
// puts behind it is ignored, within the size a `who` may have, and from a build this one cannot talk to only the first
// three fields are read. `done` may grow in the same way. Every other message is read to its last byte.

import Foundation

/// One message of a catch-up between two devices.
nonisolated enum HouseholdTodayMessage: Equatable, Sendable {
    /// Where a part of the rows stands among the others.
    enum Place: UInt8, Sendable {
        case moreParts = 0
        case last = 1
        case lastAndSomeLeft = 2
    }

    /// Which household, and which roster statements are held.
    case who(version: UInt16, reader: UInt16, household: HouseholdID, statements: [HouseholdItemID])
    /// The statements the other lacks, as signed.
    case statements([Data], more: Bool)
    /// The key wraps and the rows that are held.
    case have(wraps: [HouseholdItemID], entries: [HouseholdTodayEntry])
    /// Wraps and rows the other lacks, as signed.
    case rows(wraps: [Data], rows: [Data], place: Place)
    /// Everything that came is written down. Also the last word where nothing but the roster was said.
    case done
    /// The same at the end of a whole talk, in which both are in: and this device is an iPhone, or doesn't say.
    case doneBetweenMembers(isPhone: Bool)
    /// Between two devices of the same person only: the rows of whom this person blocked and unblocked, as stamped.
    case blocks([Data])

    /// The version of the messages this build speaks.
    static let version: UInt16 = 1
    /// The oldest version that can read what this build sends.
    static let reader: UInt16 = 1

    /// The message as bytes.
    var encoded: Data {
        var writer = HouseholdByteWriter()
        switch self {
        case .who(let version, let reader, let household, let statements):
            writer.appendByte(1)
            writer.appendUInt16(version)
            writer.appendUInt16(reader)
            writer.appendFixed(household.bytes)
            Self.write(statements, to: &writer)
        case .statements(let rows, let more):
            writer.appendByte(2)
            writer.appendByte(more ? 1 : 0)
            Self.write(rows, to: &writer)
        case .have(let wraps, let entries):
            writer.appendByte(3)
            Self.write(wraps, to: &writer)
            writer.appendUInt16(UInt16(truncatingIfNeeded: entries.count))
            for entry in entries { entry.write(to: &writer) }
        case .rows(let wraps, let rows, let place):
            writer.appendByte(4)
            writer.appendByte(place.rawValue)
            Self.write(wraps, to: &writer)
            Self.write(rows, to: &writer)
        case .done:
            writer.appendByte(5)
        case .doneBetweenMembers(let isPhone):
            writer.appendByte(5)
            writer.appendByte(isPhone ? 1 : 0)
        case .blocks(let rows):
            writer.appendByte(6)
            Self.write(rows, to: &writer)
        }
        return writer.bytes
    }

    /// Reads a message: every byte of it, and nothing after it but for a `who` and a `done`.
    static func decode(_ bytes: Data) throws(HouseholdDecodingError) -> HouseholdTodayMessage {
        var reader = HouseholdByteReader(bytes)
        let message: HouseholdTodayMessage
        switch try reader.readByte() {
        case 1:
            try check(bytes, HouseholdTodayBounds.maxWhoBytes)
            return try readWho(&reader)
        case 2:
            try check(bytes, HouseholdTodayBounds.maxStatementsMessageBytes)
            let more = try reader.readByte()
            guard more <= 1 else { throw .malformed }
            let rows = try readRows(&reader, limit: HouseholdBounds.maxRosterStatements, rowLimit: HouseholdTodayBounds.maxStatementBytes)
            message = .statements(rows, more: more == 1)
        case 3:
            try check(bytes, HouseholdTodayBounds.maxHaveBytes)
            message = .have(wraps: try readIDs(&reader, limit: HouseholdTodayBounds.maxWraps), entries: try readEntries(&reader))
        case 4:
            try check(bytes, HouseholdTodayBounds.maxPartBytes)
            guard let place = Place(rawValue: try reader.readByte()) else { throw .malformed }
            let wraps = try readRows(&reader, limit: HouseholdTodayBounds.maxWraps, rowLimit: HouseholdTodayBounds.maxWrapRowBytes)
            let rows = try readRows(&reader, limit: HouseholdTodayBounds.maxEntries, rowLimit: HouseholdTodayBounds.maxRowBytes)
            message = .rows(wraps: wraps, rows: rows, place: place)
        case 5:
            try check(bytes, HouseholdTodayBounds.maxDoneBytes)
            return bytes.count == 1 ? .done : .doneBetweenMembers(isPhone: try reader.readByte() == 1)
        case 6:
            try check(bytes, HouseholdTodayBounds.maxOwnBlocksBytes)
            message = .blocks(try readRows(&reader, limit: HouseholdTodayBounds.maxOwnBlocks,
                                           rowLimit: HouseholdTodayBounds.maxOwnBlockRowBytes))
        default:
            throw .malformed
        }
        try reader.finish()
        return message
    }

    /// Reads a `who`, as much of it as this build knows.
    private static func readWho(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> HouseholdTodayMessage {
        let version = try reader.readUInt16()
        let oldest = try reader.readUInt16()
        guard let household = HouseholdID(try reader.readFixed(HouseholdID.byteCount)) else { throw .malformed }
        guard oldest <= Self.version else { return .who(version: version, reader: oldest, household: household, statements: []) }
        return .who(version: version, reader: oldest, household: household,
                    statements: try readIDs(&reader, limit: HouseholdBounds.maxRosterStatements))
    }

    private static func check(_ bytes: Data, _ limit: Int) throws(HouseholdDecodingError) {
        guard bytes.count <= limit else { throw .overLimit }
    }

    private static func write(_ ids: [HouseholdItemID], to writer: inout HouseholdByteWriter) {
        writer.appendUInt16(UInt16(truncatingIfNeeded: ids.count))
        for id in ids { writer.appendFixed(id.bytes) }
    }

    private static func write(_ rows: [Data], to writer: inout HouseholdByteWriter) {
        writer.appendUInt16(UInt16(truncatingIfNeeded: rows.count))
        for row in rows { writer.appendData(row) }
    }

    private static func readIDs(_ reader: inout HouseholdByteReader, limit: Int) throws(HouseholdDecodingError) -> [HouseholdItemID] {
        let count = Int(try reader.readUInt16())
        guard count <= limit else { throw .overLimit }
        var ids: [HouseholdItemID] = []
        // R2: bounded by `limit`, checked above.
        for _ in 0 ..< count {
            guard let id = HouseholdItemID(try reader.readFixed(HouseholdItemID.byteCount)) else { throw .malformed }
            ids.append(id)
        }
        return ids
    }

    private static func readEntries(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> [HouseholdTodayEntry] {
        let count = Int(try reader.readUInt16())
        guard count <= HouseholdTodayBounds.maxEntries else { throw .overLimit }
        var entries: [HouseholdTodayEntry] = []
        // R2: bounded by maxEntries, checked above.
        for _ in 0 ..< count { entries.append(try HouseholdTodayEntry.read(from: &reader)) }
        return entries
    }

    private static func readRows(_ reader: inout HouseholdByteReader, limit: Int,
                                 rowLimit: Int) throws(HouseholdDecodingError) -> [Data] {
        let count = Int(try reader.readUInt16())
        guard count <= limit else { throw .overLimit }
        var rows: [Data] = []
        // R2: bounded by `limit`, checked above.
        for _ in 0 ..< count { rows.append(try reader.readData(limit: rowLimit)) }
        return rows
    }

    /// Wraps and rows as the messages that carry them, each within a part's bound. Always at least one, which
    /// may be empty: the other side waits for a last part.
    static func parts(wraps: [Data], rows: [Data], leftSome: Bool) -> [HouseholdTodayMessage] {
        let room = HouseholdTodayBounds.maxPartBytes - 8
        var parts: [(wraps: [Data], rows: [Data])] = [([], [])]
        var bytes = 0
        for (isWrap, row) in wraps.map({ (true, $0) }) + rows.map({ (false, $0) }) {
            let size = row.count + 4
            if bytes + size > room {
                parts.append(([], []))
                bytes = 0
            }
            bytes += size
            if isWrap { parts[parts.count - 1].wraps.append(row) } else { parts[parts.count - 1].rows.append(row) }
        }
        return parts.enumerated().map { index, part in
            let place: Place = index < parts.count - 1 ? .moreParts : (leftSome ? .lastAndSomeLeft : .last)
            return .rows(wraps: part.wraps, rows: part.rows, place: place)
        }
    }
}
