// HouseholdPersistence.swift
// FernletHousehold
//
// A replica as it is written down: its rows, what each shelf holds, a small block of state, and the
// secrets, which go to the keychain and nowhere else. `HouseholdLocalStore` keeps the first three in
// its own Core Data store (plan section 6); this file is the plain-value form both sides agree on.

import FernletDomainModel
import Foundation

/// A whole replica, for a first save or a restore.
public nonisolated struct HouseholdPersistedState: Equatable, Sendable {
    /// The small state: who this phone is, its clock, its standing, what it knows of each shelf.
    public var meta: Data
    /// The name key and the key ring. Keychain only.
    public var secrets: Data
    /// Every row, by record name, exactly as written.
    public var rows: [String: Data]
    /// What each shelf holds.
    public var holdings: [HouseholdHoldingKey: HouseholdHolding]

    /// Makes a state.
    public init(meta: Data, secrets: Data, rows: [String: Data], holdings: [HouseholdHoldingKey: HouseholdHolding]) {
        self.meta = meta
        self.secrets = secrets
        self.rows = rows
        self.holdings = holdings
    }
}

/// What changed in a replica since it was last written down. `nil` values are deletions.
public nonisolated struct HouseholdStoreChanges: Equatable, Sendable {
    /// The small state, when it changed.
    public var meta: Data?
    /// The secrets, when they changed.
    public var secrets: Data?
    /// Rows that changed, by record name.
    public var rows: [String: Data?] = [:]
    /// Shelf holdings that changed.
    public var holdings: [HouseholdHoldingKey: HouseholdHolding?] = [:]

    /// Whether there is nothing to write.
    public var isEmpty: Bool { meta == nil && secrets == nil && rows.isEmpty && holdings.isEmpty }
}

extension HouseholdReplica {
    /// The whole replica as it is written down.
    public var persistedState: HouseholdPersistedState {
        var flat: [HouseholdHoldingKey: HouseholdHolding] = [:]
        for (shelf, held) in holdings {
            for (name, holding) in held {
                flat[HouseholdHoldingKey(shelf: shelf, name: name)] = holding
            }
        }
        var written = rows.mapValues(\.bytes)
        for (name, row) in lastLive { written[HouseholdReplica.lastLivePrefix + name] = row.bytes }
        return HouseholdPersistedState(meta: encodedMeta(), secrets: encodedSecrets(), rows: written, holdings: flat)
    }

    /// What changed since the last call, and forgets that it did.
    public mutating func drainChanges() -> HouseholdStoreChanges {
        var changes = HouseholdStoreChanges()
        for name in dirtyRows {
            changes.rows[name] = .some(rows[name]?.bytes)
        }
        for key in dirtyHoldings {
            changes.holdings[key] = .some(holdings[key.shelf]?[key.name])
        }
        // Rows handed over ahead of their time: written down under a marked name, so a restart
        // does not lose what no shelf may carry.
        let ahead = Set(handedAhead.keys.map { HouseholdReplica.aheadPrefix + $0 })
        for name in ahead.union(aheadSaved) where ahead.contains(name) != aheadSaved.contains(name) {
            let row = handedAhead[String(name.dropFirst(HouseholdReplica.aheadPrefix.count))]
            changes.rows[name] = .some(row?.bytes)
        }
        aheadSaved = ahead
        drainLastLive(into: &changes)
        if isDirty || !changes.rows.isEmpty || !dirtyHoldings.isEmpty {
            changes.meta = encodedMeta()
            let secrets = encodedSecrets()
            if secrets != savedSecrets {
                changes.secrets = secrets
                savedSecrets = secrets
            }
        }
        dirtyRows = []
        dirtyHoldings = []
        isDirty = false
        return changes
    }

    /// Reads a replica back. Rows are not verified again: this phone verified each before storing it.
    public init(restoring state: HouseholdPersistedState) throws(HouseholdDecodingError) {
        var secrets = HouseholdByteReader(state.secrets)
        guard let namer = HouseholdRecordNamer(nameKey: try secrets.readFixed(HouseholdRecordNamer.keyByteCount)) else {
            throw .malformed
        }
        let ringBytes = try secrets.readData(limit: HouseholdBounds.maxPayloadBytes)
        var reader = HouseholdByteReader(state.meta)
        guard try reader.readByte() == HouseholdFormat.layout else { throw .unknownLayout }
        guard let household = HouseholdID(try reader.readFixed(HouseholdID.byteCount)),
              let me = HouseholdMemberID(try reader.readFixed(HouseholdMemberID.byteCount)),
              let device = HouseholdDeviceKeys(signing: try reader.readFixed(HouseholdDeviceKeys.keyByteCount),
                                               agreement: try reader.readFixed(HouseholdDeviceKeys.keyByteCount)) else {
            throw .malformed
        }
        // Secrets written since step 2c say whose they are: they must be this replica's, this device's.
        if secrets.remaining > 0 {
            guard try secrets.readFixed(HouseholdID.byteCount) == household.bytes,
                  try secrets.readFixed(HouseholdMemberID.byteCount) == me.bytes,
                  try secrets.readFixed(HouseholdDeviceKeys.keyByteCount) == device.signing else { throw .malformed }
            try secrets.finish()
        }
        self.init(household: household, me: me, device: device, namer: namer)
        ring = try HouseholdKeyRing(decoding: ringBytes)
        try readMeta(&reader)
        try restoreRows(state.rows)
        for (key, holding) in state.holdings {
            holdings[key.shelf, default: [:]][key.name] = holding
        }
        savedSecrets = state.secrets
        isDirty = false
    }

    private mutating func restoreRows(_ stored: [String: Data]) throws(HouseholdDecodingError) {
        var statements: [HouseholdStatement] = []
        for (name, bytes) in stored {
            let row = try HouseholdLastingRow.decode(bytes, verifying: false)
            if name.hasPrefix(HouseholdReplica.aheadPrefix) {
                handedAhead[String(name.dropFirst(HouseholdReplica.aheadPrefix.count))] = row
                aheadSaved.insert(name)
                continue
            }
            if name.hasPrefix(HouseholdReplica.lastLivePrefix) {
                let shared = String(name.dropFirst(HouseholdReplica.lastLivePrefix.count))
                lastLive[shared] = row
                lastLiveSaved[shared] = row.digest
                continue
            }
            rows[name] = row
            if case .authored(let authored) = row, authored.header.kind.known == .roster,
               let statement = HouseholdStatement(row: authored) {
                statements.append(statement)
            }
        }
        roster.insert(statements)
    }

    private func encodedSecrets() -> Data {
        var writer = HouseholdByteWriter()
        writer.appendFixed(namer.nameKey)
        writer.appendData(ring.encoded())
        // Step 2c, appended: whose they are (the household, the person and this device's signing key),
        // so that a device whose store is gone while the keychain kept these (Fernlet deleted and put
        // back) can begin again from its person's shelf, on this device only (`HouseholdKeptSecrets`).
        // Reading a whole replica back checks them.
        writer.appendFixed(household.bytes)
        writer.appendFixed(me.bytes)
        writer.appendFixed(device.signing)
        return writer.bytes
    }

    // MARK: - The small state

    private func encodedMeta() -> Data {
        var writer = HouseholdByteWriter()
        writer.appendByte(HouseholdFormat.layout)
        writer.appendFixed(household.bytes)
        writer.appendFixed(me.bytes)
        writer.appendFixed(device.signing)
        writer.appendFixed(device.agreement)
        clock.latest.write(to: &writer)
        HouseholdMetaCoding.write(status, to: &writer)
        writer.appendByte((recreateOwnShelf ? 1 : 0) | (storageIsFull ? 2 : 0) | (hasWaitingRecords ? 4 : 0) | (wasIn ? 8 : 0)
            | (ownShelfUsedByAnother ? 16 : 0) | (ownShelfIsStale ? 32 : 0))
        HouseholdMetaCoding.write(lastReadAt ?? Date(timeIntervalSince1970: 0), to: &writer)
        HouseholdMetaCoding.write(leavingSince ?? Date(timeIntervalSince1970: 0), to: &writer)
        HouseholdMetaCoding.write(learnedGone.keys.sorted().map(\.bytes), to: &writer)
        for member in learnedGone.keys.sorted() {
            HouseholdMetaCoding.write(learnedGone[member] ?? Date(timeIntervalSince1970: 0), to: &writer)
        }
        HouseholdMetaCoding.write(provisional.sorted().map { Data($0.utf8) }, to: &writer)
        HouseholdMetaCoding.write(blocked.sorted().map(\.bytes), to: &writer)
        writer.appendUInt32(UInt32(truncatingIfNeeded: shelves.count))
        for member in shelves.keys.sorted() {
            writer.appendFixed(member.bytes)
            HouseholdMetaCoding.write(shelves[member] ?? .readable, to: &writer)
        }
        HouseholdMetaCoding.write(orphanSince, to: &writer)
        HouseholdMetaCoding.write(finalRead.sorted().map(\.bytes), to: &writer)
        HouseholdMetaCoding.write(disabledParts.map(\.rawValue).sorted().map { Data($0.utf8) }, to: &writer)
        HouseholdMetaCoding.write(pendingOwn.sorted().map { Data($0.utf8) }, to: &writer)
        HouseholdMetaCoding.write(droppedNames.sorted().map { Data($0.utf8) }, to: &writer)
        HouseholdMetaCoding.write(staleShelves.sorted().map(\.bytes), to: &writer)
        HouseholdMetaCoding.write(heldBackOwn.sorted().map { Data($0.utf8) }, to: &writer)
        HouseholdMetaCoding.write(settledFormerPhones.sorted { $0.lexicographicallyPrecedes($1) }, to: &writer)
        let noticed = formerPhonesNoticed.keys.sorted { $0.lexicographicallyPrecedes($1) }
        HouseholdMetaCoding.write(noticed, to: &writer)
        for device in noticed {
            HouseholdMetaCoding.write(formerPhonesNoticed[device] ?? Date(timeIntervalSince1970: 0), to: &writer)
        }
        HouseholdMetaCoding.write(ownShelfCheckedAt ?? Date(timeIntervalSince1970: 0), to: &writer)
        HouseholdMetaCoding.write(echoDue, to: &writer)
        writer.appendByte(readersAreOwed ? 1 : 0)
        // Step 2c, appended: what each device this one added by code said it was.
        let kinds = addedDeviceKinds.keys.sorted { $0.lexicographicallyPrecedes($1) }
        HouseholdMetaCoding.write(kinds.map { $0 + Data([addedDeviceKinds[$0]?.rawValue ?? 0]) }, to: &writer)
        // Appended with the clock's beginning again.
        HouseholdMetaCoding.write(carrierDate ?? Date(timeIntervalSince1970: 0), to: &writer)
        return writer.bytes
    }

    /// Records that are waiting are not written down; a restart asks every shelf
    /// for everything once instead.
    private var hasWaitingRecords: Bool {
        needsEverything || turnedAwayWaiting || unopened.values.contains { !$0.isEmpty }
    }

    private mutating func readMeta(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) {
        clock = HouseholdClock(latest: try HouseholdStamp.read(from: &reader))
        status = try HouseholdMetaCoding.readStatus(&reader)
        let flags = try reader.readByte()
        recreateOwnShelf = flags & 1 != 0
        storageIsFull = flags & 2 != 0
        needsEverything = flags & 4 != 0
        wasIn = flags & 8 != 0
        ownShelfUsedByAnother = flags & 16 != 0
        ownShelfIsStale = flags & 32 != 0
        let read = try HouseholdMetaCoding.readDate(&reader)
        lastReadAt = read.timeIntervalSince1970 > 0 ? read : nil
        let leaving = try HouseholdMetaCoding.readDate(&reader)
        leavingSince = leaving.timeIntervalSince1970 > 0 ? leaving : nil
        for bytes in try HouseholdMetaCoding.readList(&reader) {
            let learned = try HouseholdMetaCoding.readDate(&reader)
            if let member = HouseholdMemberID(bytes) { learnedGone[member] = learned }
        }
        provisional = Set(try HouseholdMetaCoding.readList(&reader).map { String(decoding: $0, as: UTF8.self) })
        blocked = Set(try HouseholdMetaCoding.readList(&reader).compactMap { HouseholdMemberID($0) })
        let shelfCount = Int(try reader.readUInt32())
        guard shelfCount <= HouseholdBounds.maxRosterStatements else { throw .overLimit }
        for _ in 0 ..< shelfCount {
            guard let member = HouseholdMemberID(try reader.readFixed(HouseholdMemberID.byteCount)) else { throw .malformed }
            shelves[member] = try HouseholdMetaCoding.readStanding(&reader)
        }
        orphanSince = try HouseholdMetaCoding.readDates(&reader)
        finalRead = Set(try HouseholdMetaCoding.readList(&reader).compactMap { HouseholdMemberID($0) })
        let parts = try HouseholdMetaCoding.readList(&reader).map { String(decoding: $0, as: UTF8.self) }
        disabledParts = Set(parts.compactMap { HouseholdPart(rawValue: $0) })
        pendingOwn = Set(try HouseholdMetaCoding.readList(&reader).map { String(decoding: $0, as: UTF8.self) })
        droppedNames = Set(try HouseholdMetaCoding.readList(&reader).map { String(decoding: $0, as: UTF8.self) })
        staleShelves = Set(try HouseholdMetaCoding.readList(&reader).compactMap { HouseholdMemberID($0) })
        heldBackOwn = Set(try HouseholdMetaCoding.readList(&reader).map { String(decoding: $0, as: UTF8.self) })
        settledFormerPhones = Set(try HouseholdMetaCoding.readList(&reader))
        for device in try HouseholdMetaCoding.readList(&reader) {
            formerPhonesNoticed[device] = try HouseholdMetaCoding.readDate(&reader)
        }
        let checked = try HouseholdMetaCoding.readDate(&reader)
        ownShelfCheckedAt = checked.timeIntervalSince1970 > 0 ? checked : nil
        echoDue = try HouseholdMetaCoding.readDates(&reader)
        readersAreOwed = try reader.readByte() != 0
        // Written by step 2c and later; a state written down before has none.
        if reader.remaining > 0 {
            for entry in try HouseholdMetaCoding.readList(&reader) where entry.count == HouseholdDeviceKeys.keyByteCount + 1 {
                addedDeviceKinds[Data(entry.prefix(HouseholdDeviceKeys.keyByteCount))] = HouseholdDeviceKind(byte: entry[entry.endIndex - 1])
            }
        }
        if reader.remaining > 0 {
            let newest = try HouseholdMetaCoding.readDate(&reader)
            carrierDate = newest.timeIntervalSince1970 > 0 ? newest : nil
        }
        try reader.finish()
    }
}

extension HouseholdReplica {
    /// Marks, in the store, a row handed over ahead of its time. Not a record name: those are hex.
    static let aheadPrefix = "ahead."
    /// Marks, in the store, the last live form of an own row that was removed. Not a record name either.
    static let lastLivePrefix = "last."
}

/// The byte forms of the small state's pieces.
nonisolated enum HouseholdMetaCoding {
    static func write(_ date: Date, to writer: inout HouseholdByteWriter) {
        writer.appendUInt64(UInt64(max(0, date.timeIntervalSince1970 * 1000)))
    }

    static func readDate(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> Date {
        Date(timeIntervalSince1970: Double(try reader.readUInt64()) / 1000)
    }

    static func write(_ status: HouseholdStatus, to writer: inout HouseholdByteWriter) {
        switch status {
        case .active: writer.appendByte(0)
        case .ownShelfGone: writer.appendByte(1)
        case .suspended(let since):
            writer.appendByte(2)
            write(since, to: &writer)
        case .leaving: writer.appendByte(3)
        case .left(let at):
            writer.appendByte(4)
            write(at, to: &writer)
        case .takenOut(let at):
            writer.appendByte(5)
            write(at, to: &writer)
        case .askingToLeave(let since):
            writer.appendByte(6)
            write(since, to: &writer)
        }
    }

    static func readStatus(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> HouseholdStatus {
        switch try reader.readByte() {
        case 0: return .active
        case 1: return .ownShelfGone
        case 2: return .suspended(since: try readDate(&reader))
        case 3: return .leaving
        case 4: return .left(at: try readDate(&reader))
        case 5: return .takenOut(at: try readDate(&reader))
        case 6: return .askingToLeave(since: try readDate(&reader))
        default: throw .malformed
        }
    }

    static func write(_ standing: HouseholdShelfStanding, to writer: inout HouseholdByteWriter) {
        switch standing {
        case .readable: writer.appendByte(0)
        case .gone(let since):
            writer.appendByte(1)
            write(since, to: &writer)
        }
    }

    static func readStanding(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> HouseholdShelfStanding {
        switch try reader.readByte() {
        case 0: return .readable
        case 1: return .gone(since: try readDate(&reader))
        default: throw .malformed
        }
    }

    static func write(_ list: [Data], to writer: inout HouseholdByteWriter) {
        writer.appendUInt32(UInt32(truncatingIfNeeded: list.count))
        for entry in list {
            writer.appendData(entry)
        }
    }

    static func readList(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> [Data] {
        let count = Int(try reader.readUInt32())
        guard count <= HouseholdBounds.maxRowsPerPhone else { throw .overLimit }
        var out: [Data] = []
        for _ in 0 ..< count {
            out.append(try reader.readData(limit: 256))
        }
        return out
    }

    static func write(_ dates: [String: Date], to writer: inout HouseholdByteWriter) {
        writer.appendUInt32(UInt32(truncatingIfNeeded: dates.count))
        for name in dates.keys.sorted() {
            writer.appendData(Data(name.utf8))
            write(dates[name] ?? Date(timeIntervalSince1970: 0), to: &writer)
        }
    }

    static func readDates(_ reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> [String: Date] {
        let count = Int(try reader.readUInt32())
        guard count <= HouseholdBounds.maxRowsPerPhone else { throw .overLimit }
        var out: [String: Date] = [:]
        for _ in 0 ..< count {
            let name = String(decoding: try reader.readData(limit: 256), as: UTF8.self)
            out[name] = try readDate(&reader)
        }
        return out
    }
}
