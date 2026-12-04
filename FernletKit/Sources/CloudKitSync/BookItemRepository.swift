// BookItemRepository.swift
// CloudKitSync
//
// Two devices, Step 2 (owner 2026-12-03, "Take all your picks"): the person's recipes, foods, goals,
// friends and settings leave the one synced record for `BookItemRecord` rows, one per item PER DEVICE.
// While they lived in the record, the phone and the iPad each wrote the whole record, and CloudKit keeps
// the last record written whole, so a save on one device dropped what the other had changed since it
// last heard from it. Now a device writes only its own row, and only for an item it changed; a read
// takes the newest row of each item; and a deleted recipe, food or goal gets a tombstone row of its own
// (kept for good, like `RowTombstones`) that no stale write from the other device can undo.
//
// Storage only: keys and payload bytes, never what is inside them. `BookItemCodec` makes the keys
// (`recipe:<uuid>`, `setting:<name>` …) and the bytes; `CoreDataFernletRepository` decides what to
// write, adopt and tombstone, and when.

import Foundation
import CoreData
import FernletFoundation

/// One item as its newest row holds it: the payload bytes, the row's date and the device that wrote it.
nonisolated struct BookItemRow: Equatable, Sendable {
    /// The item's bytes exactly as stored (a `BookItemCodec` envelope; never decoded here).
    var payload: Data
    /// When the row was written: the row's own date, which decides which row is newest.
    var updatedAt: Date
    /// The writing install's random device key (``SyncDeviceKey``); empty for a row that carries none,
    /// which no build writes.
    var deviceKey: String
}

/// One read of every book item row: the newest row per key, the tombstoned keys, and how many rows could
/// not be placed.
nonisolated struct BookItemRead: Equatable, Sendable {
    /// The newest row of each item key; a tombstoned key is never here.
    var rows: [String: BookItemRow]
    /// Every key with a tombstone row (recipe, food and goal ids, which are never reused).
    var tombstoned: Set<String>
    /// Rows skipped because they carry no key or no payload (audited by count, never deleted).
    var skipped: Int
}

/// The payload of one tombstone row: when the item was deleted and the row format, nothing of the item
/// itself, so a deletion still erases the item's content from the device and from iCloud.
///
/// Encoded through `RowPayloadCoders` (`{"deletedAt": ISO-8601, "format": 1}`). Never read back to
/// honour a deletion: the deleted key is taken from the row's `idString`, so a tombstone from a later
/// build whose payload this one cannot decode is still a deletion.
nonisolated struct BookItemTombstonePayload: Codable, Equatable, Sendable {
    /// The format this build writes. FROZEN.
    static let currentFormat = 1

    /// When the item was deleted.
    var deletedAt: Date
    /// The payload format number.
    var format: Int
}

/// Per-device, per-item row store for the book items (recipes, foods, goals, friends, settings), on
/// the mirrored `BookItemRecord` entity.
///
/// Each row is `idString` (the item key, or `"tombstone:" + key` for a deletion), `deviceKey` (the
/// writing install's ``SyncDeviceKey``), `payloadData` (bytes this type never looks into) and
/// `updatedAt`. The rules:
/// - **Own rows only.** ``write(_:)`` and ``adopt(_:)`` write this device's own row for a key (every
///   duplicate of it together; a new row when it has none), never another device's, so two devices
///   never write the same CloudKit record.
/// - **Newest wins.** ``loadIfReadable()`` takes, per key, the row with the greatest date (to the
///   millisecond, the grain CloudKit keeps), then the greatest device key, then the greater bytes, so
///   every device picks the same row. Row dates are written on that millisecond grid, and always at
///   least a millisecond after this device's own row for the key, so a clock that went back cannot
///   lose an edit to the device's own earlier row.
/// - **Tombstones.** ``tombstone(_:at:)`` writes one tombstone per key and hard-deletes every
///   device's live rows of it; a tombstoned key is never written again, and a read hard-deletes the
///   live rows another device's stale write brought back (the only write a read makes).
/// - **Reads never mint.** Only a write gives this install its device key.
///
/// Failures are environmental (a locked store, a full disk) and audited under the FROZEN `bookItem.*`
/// tokens; a failed save is rolled back and answers `false`, a failed read answers nil. MainActor-
/// isolated by the module default, on ``PersistenceController``'s view context.
struct BookItemRepository {
    /// The Core Data entity name. FROZEN: it is the CloudKit record type `CD_BookItemRecord`.
    static let entityName = "BookItemRecord"
    /// The `idString` prefix of a tombstone row; the deleted item's key follows it. FROZEN.
    static let tombstonePrefix = "tombstone:"

    private let controller: PersistenceController
    /// A device key fixed by the caller (tests that play two devices over one store), or nil for this
    /// install's own key, shared with the day rows.
    private let fixedDeviceKey: String?

    /// A repository over `controller` that writes as `deviceKey`, or as this install's own key when nil.
    init(controller: PersistenceController, deviceKey: String? = nil) {
        self.controller = controller
        self.fixedDeviceKey = deviceKey
    }

    // MARK: - Reading

    /// The newest row of every item that has no tombstone, every tombstoned key, and how many rows
    /// carried no key or no payload; nil when the rows could not be fetched (audited as
    /// `bookItem.fetch.failed`), so "could not read" is never taken for "no items".
    ///
    /// Live rows of a tombstoned key are left out and hard-deleted (healed); a failed heal is audited
    /// and retried by the next read. Nothing else is written, and no device key is minted.
    func loadIfReadable() -> BookItemRead? {
        let context = controller.container.viewContext
        let fetched: Fetched
        do {
            fetched = try fetch(keys: nil, in: context)
        } catch {
            PersistenceFailureAudit.record("bookItem.fetch.failed", error: error)
            return nil
        }
        var rows: [String: BookItemRow] = [:]
        var skipped = fetched.unplaced
        var revived: [NSManagedObject] = []
        // R2: bounded by the rows fetched.
        for (key, live) in fetched.live {
            guard !fetched.tombstoned.contains(key) else {
                revived += live.map(\.record)
                continue
            }
            let readable = live.compactMap(\.row)
            skipped += live.count - readable.count
            if let newest = Self.newest(of: readable) { rows[key] = newest }
        }
        heal(revived, in: context)
        if skipped > 0 {
            FernletAuditLog.log("bookItem.unreadableRows", context: ["count": "\(skipped)"])
        }
        return BookItemRead(rows: rows, tombstoned: fetched.tombstoned, skipped: skipped)
    }

    // MARK: - Writing

    /// Writes this device's own row for each key (every duplicate of it; a new row when it has none),
    /// dated by its `at` on the millisecond grid and at least a millisecond after this device's own row.
    /// A tombstoned key, or a key that is empty or itself a tombstone's, is skipped (audited by count as
    /// `bookItem.write.skippedDeleted`): a deleted recipe, food or goal is never written again. A row
    /// that already holds exactly these bytes and that date is not rewritten.
    ///
    /// - Returns: `false` when the fetch or save fails (rolled back, audited as `bookItem.write.failed`).
    func write(_ rows: [String: (payload: Data, at: Date)]) -> Bool {
        guard !rows.isEmpty else { return true }
        let context = controller.container.viewContext
        do {
            let fetched = try fetch(keys: Set(rows.keys), in: context)
            let writable = rows.filter { Self.isItemKey($0.key) && !fetched.tombstoned.contains($0.key) }
            if writable.count < rows.count {
                FernletAuditLog.log("bookItem.write.skippedDeleted", context: ["count": "\(rows.count - writable.count)"])
            }
            stageOwnRows(writable, over: fetched, in: context)
            if context.hasChanges {
                try context.save()
            }
            return true
        } catch {
            PersistenceFailureAudit.record("bookItem.write.failed", error: error)
            context.rollback()
            return false
        }
    }

    /// Deletes `keys` for good: one tombstone row per key that has none yet (dated `at`, written as this
    /// device), and every device's live rows of those keys hard-deleted, in one save.
    ///
    /// For recipe, food and goal keys only (ids that are never reused); the caller decides. An empty
    /// key or a tombstone's own key is ignored.
    ///
    /// - Returns: `false` when the fetch, encode or save fails (rolled back, audited as
    ///   `bookItem.tombstone.failed`).
    func tombstone(_ keys: Set<String>, at deletedAt: Date) -> Bool {
        let items = keys.filter(Self.isItemKey)
        guard !items.isEmpty else { return true }
        let context = controller.container.viewContext
        do {
            let fetched = try fetch(keys: items, in: context)
            let fresh = items.subtracting(fetched.tombstoned)
            if !fresh.isEmpty {
                let me = deviceKeyForWriting()
                let date = Self.rowDate(deletedAt, after: nil)
                let payload = try RowPayloadCoders.makeEncoder().encode(
                    BookItemTombstonePayload(deletedAt: date, format: BookItemTombstonePayload.currentFormat))
                // R2: bounded by the keys handed in.
                for key in fresh {
                    let record = NSEntityDescription.insertNewObject(forEntityName: Self.entityName, into: context)
                    record.setValue(Self.tombstonePrefix + key, forKey: "idString")
                    record.setValue(me, forKey: "deviceKey")
                    record.setValue(payload, forKey: "payloadData")
                    record.setValue(date, forKey: "updatedAt")
                }
            }
            // R2: bounded by the rows fetched for these keys.
            for live in items.flatMap({ fetched.live[$0] ?? [] }) {
                context.delete(live.record)
            }
            if context.hasChanges {
                try context.save()
            }
            return true
        } catch {
            PersistenceFailureAudit.record("bookItem.tombstone.failed", error: error)
            context.rollback()
            return false
        }
    }

    /// Copies items a record written without rows brings (an older build's, or this build's before the
    /// update) into this device's own rows, never over what the rows already say: a key gets a row only
    /// when it has no row and no tombstone, or when it is marked `replaceOlder`, its `at` is later than
    /// its newest row's date and its bytes differ from that row's. Nothing is ever deleted. Audited by
    /// count as `bookItem.adopt`.
    ///
    /// - Returns: `false` when the fetch or save fails (rolled back, audited as `bookItem.adopt.failed`).
    func adopt(_ rows: [String: (payload: Data, at: Date, replaceOlder: Bool)]) -> Bool {
        guard !rows.isEmpty else { return true }
        let context = controller.container.viewContext
        do {
            let fetched = try fetch(keys: Set(rows.keys), in: context)
            let chosen = Self.adoptionChoices(rows, over: fetched)
            FernletAuditLog.log("bookItem.adopt", context: [
                "written": "\(chosen.count)", "skipped": "\(rows.count - chosen.count)"
            ])
            stageOwnRows(chosen, over: fetched, in: context)
            if context.hasChanges {
                try context.save()
            }
            return true
        } catch {
            PersistenceFailureAudit.record("bookItem.adopt.failed", error: error)
            context.rollback()
            return false
        }
    }

    /// Removes every row and every tombstone, every device's: the Delete everything path. The device key
    /// is not touched here; the day rows' `deleteAll()` forgets it in the same purge.
    ///
    /// - Returns: `false` when the fetch or save fails (rolled back, audited as `bookItem.deleteAll.failed`).
    func deleteAll() -> Bool {
        let context = controller.container.viewContext
        let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
        do {
            // R2: bounded by the rows in the store.
            for record in try context.fetch(request) {
                context.delete(record)
            }
            if context.hasChanges {
                try context.save()
            }
            return true
        } catch {
            PersistenceFailureAudit.record("bookItem.deleteAll.failed", error: error)
            context.rollback()
            return false
        }
    }

    // MARK: - Rules (pure)

    /// Whether `key` may name an item row: not empty, and not itself a tombstone's `idString`.
    static func isItemKey(_ key: String) -> Bool {
        !key.isEmpty && !key.hasPrefix(tombstonePrefix)
    }

    /// The newest of `rows`: the greatest date to the millisecond, then the greatest device key, then the
    /// greater bytes, so every device that holds the same rows picks the same one.
    static func newest(of rows: [BookItemRow]) -> BookItemRow? {
        rows.max { older, newer in
            let (olderAt, newerAt) = (millis(older.updatedAt), millis(newer.updatedAt))
            guard olderAt == newerAt else { return olderAt < newerAt }
            guard older.deviceKey == newer.deviceKey else { return older.deviceKey < newer.deviceKey }
            return older.payload.lexicographicallyPrecedes(newer.payload)
        }
    }

    /// The date a row is written with: `at` rounded up onto the whole-millisecond grid CloudKit keeps (so
    /// the copy another device receives compares the same), and at least a millisecond after `own`, this
    /// device's newest row for the key.
    static func rowDate(_ at: Date, after own: Date?) -> Date {
        let wanted = millis(at, roundingUp: true)
        let afterOwn = own.map { millis($0) + 1 } ?? wanted
        return Date(timeIntervalSince1970: Double(max(wanted, afterOwn)) / 1000)
    }

    /// `date` in whole milliseconds since 1970: to the nearest, or up to the next whole millisecond when
    /// `roundingUp` (a date already on the grid, give or take the binary fraction, stays where it is).
    /// Clamped to about ±285,000 years, so a corrupt date can never trap the conversion.
    static func millis(_ date: Date, roundingUp: Bool = false) -> Int64 {
        let exact = date.timeIntervalSince1970 * 1000
        let value = roundingUp ? (exact - 0.01).rounded(.up) : exact.rounded()
        guard value.isFinite else { return -9_000_000_000_000_000 }
        return Int64(min(max(value, -9.0e18), 9.0e18))
    }

    /// The keys of `rows` that adoption writes, with the bytes and date each is written with (see
    /// ``adopt(_:)``).
    private static func adoptionChoices(_ rows: [String: (payload: Data, at: Date, replaceOlder: Bool)],
                                        over fetched: Fetched) -> [String: (payload: Data, at: Date)] {
        var chosen: [String: (payload: Data, at: Date)] = [:]
        // R2: bounded by the rows handed in.
        for (key, item) in rows where isItemKey(key) && !fetched.tombstoned.contains(key) {
            let live = fetched.live[key] ?? []
            guard !live.isEmpty else {
                chosen[key] = (item.payload, item.at)
                continue
            }
            let newestAt = live.map(\.updatedAt).max() ?? .distantPast
            guard item.replaceOlder, millis(item.at, roundingUp: true) > millis(newestAt),
                  newest(of: live.compactMap(\.row))?.payload != item.payload else { continue }
            chosen[key] = (item.payload, item.at)
        }
        return chosen
    }

    // MARK: - Rows

    /// One fetched live row: its object, writer, date and (when it has one) its payload.
    private struct LiveRow {
        let record: NSManagedObject
        let deviceKey: String
        let updatedAt: Date
        let payload: Data?

        /// The row as a reader sees it, or nil when it carries no payload.
        var row: BookItemRow? {
            payload.map { BookItemRow(payload: $0, updatedAt: updatedAt, deviceKey: deviceKey) }
        }
    }

    /// The fetched rows, sorted out: the live rows of each key, the tombstoned keys, and the rows that
    /// carry no key at all.
    private struct Fetched {
        var live: [String: [LiveRow]] = [:]
        var tombstoned: Set<String> = []
        var unplaced = 0
    }

    /// The rows of `keys` and their tombstones (every row when `keys` is nil), sorted out.
    private func fetch(keys: Set<String>?, in context: NSManagedObjectContext) throws -> Fetched {
        let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
        if let keys {
            request.predicate = NSPredicate(format: "idString IN %@", Array(keys) + keys.map { Self.tombstonePrefix + $0 })
        }
        request.returnsObjectsAsFaults = false
        var fetched = Fetched()
        // R2: bounded by the rows fetched.
        for record in try context.fetch(request) {
            guard let idString = record.value(forKey: "idString") as? String, !idString.isEmpty else {
                fetched.unplaced += 1
                continue
            }
            guard !idString.hasPrefix(Self.tombstonePrefix) else {
                fetched.tombstoned.insert(String(idString.dropFirst(Self.tombstonePrefix.count)))
                continue
            }
            fetched.live[idString, default: []].append(LiveRow(
                record: record,
                deviceKey: record.value(forKey: "deviceKey") as? String ?? "",
                updatedAt: record.value(forKey: "updatedAt") as? Date ?? .distantPast,
                payload: record.value(forKey: "payloadData") as? Data
            ))
        }
        return fetched
    }

    /// Stages this device's own row for each of `items` over the rows `fetched` holds (every duplicate of
    /// this device's row; a new row when it has none), minting this install's key only when there is
    /// something to write. A row that already holds exactly the bytes and date is left alone.
    private func stageOwnRows(_ items: [String: (payload: Data, at: Date)], over fetched: Fetched,
                              in context: NSManagedObjectContext) {
        guard !items.isEmpty else { return }
        let me = deviceKeyForWriting()
        // R2: bounded by the items handed in.
        for (key, item) in items {
            let own = (fetched.live[key] ?? []).filter { $0.deviceKey == me }
            let date = Self.rowDate(item.at, after: own.map(\.updatedAt).max())
            let targets = own.isEmpty
                ? [NSEntityDescription.insertNewObject(forEntityName: Self.entityName, into: context)]
                : own.map(\.record)
            // R2: bounded by this device's rows for one key (one, barring a duplicate).
            for record in targets {
                let unchanged = record.value(forKey: "payloadData") as? Data == item.payload
                    && record.value(forKey: "updatedAt") as? Date == date
                guard !unchanged else { continue }
                record.setValue(key, forKey: "idString")
                record.setValue(me, forKey: "deviceKey")
                record.setValue(item.payload, forKey: "payloadData")
                record.setValue(date, forKey: "updatedAt")
            }
        }
    }

    /// Hard-deletes live rows of tombstoned keys that another device's stale write brought back, in one
    /// save; audited by count only. A failed save is rolled back and audited, and the rows stay hidden,
    /// so the next read tries again.
    private func heal(_ records: [NSManagedObject], in context: NSManagedObjectContext) {
        guard !records.isEmpty else { return }
        // R2: bounded by the rows fetched.
        for record in records {
            context.delete(record)
        }
        do {
            try context.save()
            FernletAuditLog.log("bookItem.tombstone.healed", context: ["count": "\(records.count)"])
        } catch {
            PersistenceFailureAudit.record("bookItem.tombstone.heal.failed", error: error)
            context.rollback()
        }
    }

    /// The key this device writes as: the fixed one, or this install's own, minted on first use.
    private func deviceKeyForWriting() -> String {
        if let fixed = fixedDeviceKey, !fixed.isEmpty { return fixed }
        return SyncDeviceKey.forWriting(in: controller.localDefaults)
    }
}
