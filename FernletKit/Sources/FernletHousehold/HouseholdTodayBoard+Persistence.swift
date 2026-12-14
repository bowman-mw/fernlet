// HouseholdTodayBoard+Persistence.swift
// FernletHousehold
//
// The board as one device writes it down: one block in the household's own store, beside the drawer's,
// under a key of its own (household step 3a). That store is under complete protection, in no backup, and
// gone with the household; the block needs no table of its own and no wipe of its own.
//
// Block, layout 1:
//   u8 layout  u8 flags (1: the switch is off)  16 household  16 member  20 clock
//   u32 rows: u32+n row bytes          u32 rows waiting for the roster: u32+n row bytes
//
// The first two bytes stay where they are in every later layout, so that going back to this build never
// turns the switch on again for a person who turned it off.
//
// LOSING A BOARD IS NOTHING: everything on it is in the housemates' phones too, and dies within days. So
// a block that is damaged, or written by a newer Fernlet, is an empty board and never an error.

import Foundation

/// Keeps the board's one block.
public protocol HouseholdTodayStoring: Sendable {
    /// The block, or `nil` when there is none.
    func loadToday() throws -> Data?
    /// Keeps a block. Returning says that it is written.
    func saveToday(_ block: Data) throws
}

extension HouseholdLocalStore: HouseholdTodayStoring {
    /// The key the block is kept under, among the drawer's zones. Frozen.
    static let todayKey = "today"

    /// The board's block, or `nil` when there is none.
    public func loadToday() throws -> Data? { try loadBlock(Self.todayKey) }

    /// Keeps the board's block. When it fails what was kept before stays.
    public func saveToday(_ block: Data) throws { try saveBlock(block, key: Self.todayKey) }
}

extension HouseholdTodayBoard {
    private static let blockLayout: UInt8 = 1

    /// The board a store keeps, or an empty one. Throws only when the store itself cannot be read (the phone
    /// is locked), never for what the block holds.
    public static func stored(in store: any HouseholdTodayStoring, household: HouseholdID, me: HouseholdMemberID,
                              device: Data) throws -> HouseholdTodayBoard {
        let empty = HouseholdTodayBoard(household: household, me: me, device: device)
        guard let block = try store.loadToday() else { return empty }
        var board = empty
        do {
            try board.restore(block)
            return board
        } catch {
            board = empty
            // The switch is read all the same. Where not even that can be, it is off until the person says.
            board.isOn = block.dropFirst().first.map { $0 & 1 == 0 } ?? false
            return board
        }
    }

    /// The board as it is written down. What it refused is not in it.
    public var persisted: Data {
        var writer = HouseholdByteWriter()
        writer.appendByte(Self.blockLayout)
        writer.appendByte(isOn ? 0 : 1)
        writer.appendFixed(household.bytes)
        writer.appendFixed(me.bytes)
        clock.latest.write(to: &writer)
        for rows in [held.keys.sorted().compactMap { held[$0]?.row.bytes }, forTheRoster.map(\.row.bytes)] {
            writer.appendUInt32(UInt32(truncatingIfNeeded: rows.count))
            for bytes in rows { writer.appendData(bytes) }
        }
        return writer.bytes
    }

    private mutating func restore(_ block: Data) throws(HouseholdDecodingError) {
        var reader = HouseholdByteReader(block)
        guard try reader.readByte() == Self.blockLayout else { throw .unknownLayout }
        isOn = try reader.readByte() & 1 == 0
        guard try reader.readFixed(HouseholdID.byteCount) == household.bytes,
              try reader.readFixed(HouseholdMemberID.byteCount) == me.bytes else { throw .malformed }
        clock = HouseholdClock(latest: try HouseholdStamp.read(from: &reader))
        for row in try Self.readRows(&reader, limit: HouseholdTodayBounds.maxStoredRows, household: household) {
            held[row.mark.name] = row
        }
        forTheRoster = try Self.readRows(&reader, limit: HouseholdTodayBounds.maxRowsForTheRoster, household: household)
        try reader.finish()
    }

    /// Rows this device checked before it wrote them down.
    private static func readRows(_ reader: inout HouseholdByteReader, limit: Int,
                                 household: HouseholdID) throws(HouseholdDecodingError) -> [Held] {
        let count = Int(try reader.readUInt32())
        guard count <= limit else { throw .overLimit }
        var rows: [Held] = []
        // R2: bounded by `limit`, checked above.
        for _ in 0 ..< count {
            let row = try HouseholdTodayRow.decode(try reader.readData(limit: HouseholdTodayBounds.maxRowBytes), verifying: false)
            guard row.header.household == household else { throw .malformed }
            rows.append(Held(row))
        }
        return rows
    }
}
