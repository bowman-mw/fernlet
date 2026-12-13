// HouseholdTodayKeys.swift
// FernletHousehold
//
// Which roster statements and key wraps a catch-up passes on (household step 3a). Somebody without iCloud
// has no other way to learn who is in, or to get a key.
//
// Both sides work out the wraps by the same rule from what they hold: for each device that is in, those of
// the two newest keys. So after one swap both lists are the same, and nothing is sent twice.

import Foundation

extension HouseholdReplica {
    /// The roster statements the holder of `ids` lacks, as signed: the ones that end something first, so that
    /// what did not fit can only make somebody look out who is in, never the other way round.
    func statementsLacked(by ids: [HouseholdItemID]) -> (rows: [Data], more: Bool) {
        let held = Set(ids)
        // A phone with a full roster can only make room for what counts.
        let onlyWhatCounts = held.count >= HouseholdBounds.maxRosterStatements
        let lacked = roster.statements.values
            .filter { !held.contains($0.id) && (!onlyWhatCounts || roster.view.validStatements.contains($0.id)) }
            .sorted { ($0.ending == nil ? 1 : 0, $0.id) < ($1.ending == nil ? 1 : 0, $1.id) }
        var rows: [Data] = []
        var bytes = 0
        for statement in lacked {
            bytes += statement.row.bytes.count
            guard bytes <= HouseholdTodayBounds.maxStatementBytes else { return (rows, true) }
            rows.append(statement.row.bytes)
        }
        return (rows, false)
    }

    /// The key wraps to pass on, by the wrap's item: for each device that is in, those of the two newest keys.
    func wrapsToPassOn() -> [HouseholdItemID: Data] {
        let view = roster.view
        let devices = Set(view.currentDevices.map(\.signing))
        var found: [Data: [WrapOfAKey]] = [:]
        // R2: bounded by the rows held (HouseholdBounds.maxRowsPerPhone).
        for name in rows.keys.sorted() {
            guard let row = rows[name], row.header.kind.known == .keyWrap, row.header.state == .live, rank(row).standing == 2,
                  row.bytes.count <= HouseholdTodayBounds.maxWrapRowBytes,
                  let wrap = WrapOfAKey(row, endedDigest: view.endedDigest), devices.contains(wrap.recipient),
                  found[wrap.recipient]?.contains(where: { $0.key == wrap.key }) != true else { continue }
            found[wrap.recipient, default: []].append(wrap)
        }
        var out: [HouseholdItemID: Data] = [:]
        for wraps in found.values {
            for wrap in wraps.sorted(by: { $1.isOlder(than: $0) }).prefix(HouseholdTodayBounds.maxWrapsPerDevice) {
                out[wrap.item] = wrap.bytes
            }
        }
        return out
    }
}

/// As much of a key wrap as it takes to put wraps in order. The certificate's signature is checked when a
/// wrap is opened, by the device it is for.
private nonisolated struct WrapOfAKey {
    let item: HouseholdItemID
    let bytes: Data
    let recipient: Data
    let key: HouseholdKeyID
    let number: UInt32
    /// Whether the key was made by somebody who saw the same people gone, so that it may still seal.
    let maySeal: Bool

    init?(_ row: HouseholdLastingRow, endedDigest: Data) {
        do {
            var reader = HouseholdByteReader(row.body)
            var certificate = HouseholdByteReader(try reader.readData(limit: 1024))
            let fields = try HouseholdKeyDraft.readFields(&certificate)
            let recipient = try reader.readFixed(HouseholdDeviceKeys.keyByteCount)
            guard row.header.item == HouseholdKeyWrap.item(key: fields.id, recipient: recipient) else { return nil }
            self.recipient = recipient
            key = fields.id
            number = fields.number
            maySeal = fields.ended == endedDigest
        } catch {
            return nil
        }
        item = row.header.item
        bytes = row.bytes
    }

    func isOlder(than other: WrapOfAKey) -> Bool {
        if maySeal != other.maySeal { return other.maySeal }
        if number != other.number { return number < other.number }
        return key < other.key
    }
}
