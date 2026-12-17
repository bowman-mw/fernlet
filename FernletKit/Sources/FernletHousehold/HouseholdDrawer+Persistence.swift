// HouseholdDrawer+Persistence.swift
// FernletHousehold
//
// A drawer as one device writes it down, in one block: for the household's own store, which is complete
// protection, in no backup, and gone with the household. The name key and the zone's key are not in it.
//
// Block, layout 1:
//   u8 layout  16 household  16 member  u8 zone  20 clock  u8 flags  u64 last read  u64 last read whole
//   u32 rows: u32+n row bytes
//   u32 holdings: 64 name  u8 flags  [32 digest]  [20 stamp]  [u32+n version mark]  u64 since
//   u32 seen: 64 name      u32 pending: 64 name
//   [u64 newest iCloud modification date]   (absent in blocks an earlier build wrote)

import FernletDomainModel
import Foundation

/// Keeps one block for each of a person's private zones.
public protocol HouseholdDrawerStoring: Sendable {
    /// The block kept for a zone, or `nil` when there is none.
    func loadDrawer(_ zone: HouseholdDrawerZone) throws -> Data?
    /// Keeps a block. Returning says that it is written.
    func saveDrawer(_ data: Data, zone: HouseholdDrawerZone) throws
}

extension HouseholdDrawer {
    private static let layout: UInt8 = 1

    /// The drawer a store keeps, or an empty one.
    public static func stored(in store: any HouseholdDrawerStoring, sealer: HouseholdDrawerSealer,
                              isOn: Bool) throws -> HouseholdDrawer {
        guard let data = try store.loadDrawer(sealer.zone) else { return HouseholdDrawer(sealer: sealer, isOn: isOn) }
        return try HouseholdDrawer(restoring: data, sealer: sealer, isOn: isOn)
    }

    /// The drawer as it is written down. What is waiting is not in it: the next reading after a restart
    /// is of everything.
    public var persisted: Data {
        var writer = HouseholdByteWriter()
        writer.appendByte(Self.layout)
        writer.appendFixed(sealer.household.bytes)
        writer.appendFixed(sealer.member.bytes)
        writer.appendByte(zone.byte)
        clock.latest.write(to: &writer)
        let readsEverything = needsEverything || turnedAway || !waiting.isEmpty
        writer.appendByte((isGone ? 1 : 0) | (makesAgain ? 2 : 0) | (hasSeenZone ? 4 : 0) | (readsEverything ? 8 : 0))
        HouseholdMetaCoding.write(lastReadAt ?? Date(timeIntervalSince1970: 0), to: &writer)
        HouseholdMetaCoding.write(lastWholeReadAt ?? Date(timeIntervalSince1970: 0), to: &writer)
        writer.appendUInt32(UInt32(truncatingIfNeeded: rows.count))
        for name in rows.keys.sorted() {
            writer.appendData(rows[name]?.bytes ?? Data())
        }
        writer.appendUInt32(UInt32(truncatingIfNeeded: holdings.count))
        for name in holdings.keys.sorted() {
            if let holding = holdings[name] { Self.write(holding, name: name, to: &writer) }
        }
        for names in [seen.filter { rows[$0] != nil || holdings[$0] != nil }, pending] {
            writer.appendUInt32(UInt32(truncatingIfNeeded: names.count))
            for name in names.sorted() { writer.appendFixed(Data(name.utf8)) }
        }
        HouseholdMetaCoding.write(carrierDate ?? Date(timeIntervalSince1970: 0), to: &writer)
        return writer.bytes
    }

    /// Reads a drawer back. Anything that is not exactly this person's block is refused.
    public init(restoring data: Data, sealer: HouseholdDrawerSealer, isOn: Bool) throws(HouseholdDecodingError) {
        self.init(sealer: sealer, isOn: isOn)
        var reader = HouseholdByteReader(data)
        guard try reader.readByte() == Self.layout else { throw .unknownLayout }
        guard try reader.readFixed(HouseholdID.byteCount) == sealer.household.bytes,
              try reader.readFixed(HouseholdMemberID.byteCount) == sealer.member.bytes,
              try reader.readByte() == sealer.zone.byte else { throw .malformed }
        clock = HouseholdClock(latest: try HouseholdStamp.read(from: &reader))
        let flags = try reader.readByte()
        guard flags < 16 else { throw .malformed }
        isGone = flags & 1 != 0
        makesAgain = flags & 2 != 0
        hasSeenZone = flags & 4 != 0
        needsEverything = flags & 8 != 0
        let read = try HouseholdMetaCoding.readDate(&reader)
        lastReadAt = read.timeIntervalSince1970 > 0 ? read : nil
        let whole = try HouseholdMetaCoding.readDate(&reader)
        lastWholeReadAt = whole.timeIntervalSince1970 > 0 ? whole : nil
        // R2: bounded by maxRows, checked in readCount.
        for _ in 0 ..< (try Self.readCount(&reader, limit: Self.maxRows)) {
            let row = try HouseholdDrawerRow.decode(try reader.readData(limit: HouseholdBounds.maxPayloadBytes))
            guard sealer.belongs(row) else { throw .malformed }
            rows[sealer.name(kind: row.kind, item: row.item)] = row
        }
        // R2: bounded by maxHoldings and the rows, checked in readCount.
        for _ in 0 ..< (try Self.readCount(&reader, limit: Self.maxHoldings + Self.maxRows)) {
            let name = try Self.readName(&reader)
            holdings[name] = try Self.readHolding(&reader)
        }
        seen = try Self.readNames(&reader)
        pending = try Self.readNames(&reader)
        // Added after layout 1 first shipped in Debug builds: a block that ends at `pending` still loads.
        if reader.remaining > 0 {
            let newest = try HouseholdMetaCoding.readDate(&reader)
            carrierDate = newest.timeIntervalSince1970 > 0 ? newest : nil
        }
        try reader.finish()
    }

    private static func write(_ holding: HouseholdDrawerHolding, name: String, to writer: inout HouseholdByteWriter) {
        let tag = holding.changeTag.map { Data($0.utf8) }.flatMap { $0.count <= maxTagBytes ? $0 : nil }
        writer.appendFixed(Data(name.utf8))
        writer.appendByte((holding.digest == nil ? 0 : 1) | (holding.stamp == nil ? 0 : 2) | (tag == nil ? 0 : 4)
            | (holding.isNewer ? 8 : 0))
        if let digest = holding.digest { writer.appendFixed(digest) }
        holding.stamp?.write(to: &writer)
        if let tag { writer.appendData(tag) }
        HouseholdMetaCoding.write(holding.since, to: &writer)
    }

    private static func readHolding(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> HouseholdDrawerHolding {
        let flags = try reader.readByte()
        guard flags < 16 else { throw .malformed }
        var holding = HouseholdDrawerHolding(digest: nil, stamp: nil, changeTag: nil, isNewer: flags & 8 != 0,
                                             since: Date(timeIntervalSince1970: 0))
        if flags & 1 != 0 { holding.digest = try reader.readFixed(32) }
        if flags & 2 != 0 { holding.stamp = try HouseholdStamp.read(from: &reader) }
        if flags & 4 != 0 { holding.changeTag = String(decoding: try reader.readData(limit: maxTagBytes), as: UTF8.self) }
        holding.since = try HouseholdMetaCoding.readDate(&reader)
        return holding
    }

    private static func readCount(_ reader: inout HouseholdByteReader, limit: Int) throws(HouseholdDecodingError) -> Int {
        let count = Int(try reader.readUInt32())
        guard count <= limit else { throw .overLimit }
        return count
    }

    private static func readName(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> String {
        let bytes = try reader.readFixed(nameByteCount)
        guard isRecordName(bytes) else { throw .malformed }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func readNames(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> Set<String> {
        var names = Set<String>()
        // R2: bounded by maxHoldings and the rows, checked in readCount.
        for _ in 0 ..< (try readCount(&reader, limit: maxHoldings + maxRows)) {
            names.insert(try readName(&reader))
        }
        return names
    }
}
