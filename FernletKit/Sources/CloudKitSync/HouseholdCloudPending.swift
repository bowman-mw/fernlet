// HouseholdCloudPending.swift
// CloudKitSync
//
// What the household still owes an iCloud account, written down before it is tried: a Delete Everything,
// which outlives the wipe that wrote it, and the goings. Each is bound to the account it belongs to. Under
// any other account it waits.
//
// WHERE. A Delete Everything is one small value in the app's defaults, as it outlives every file the wipe
// removes. The goings are one small file in a folder of their own: the carrier forgets its state when its
// household goes, and what a going still owes the account must outlive that.

import CryptoKit
import FernletFoundation
import Foundation
import Synchronization

/// A short one-way mark of an iCloud account, to tell whether the one signed in now is the one something
/// was written down under. Not an id of anybody's: it cannot be turned back.
nonisolated enum HouseholdAccountMark {
    /// How many bytes of the digest are kept, as ``ICloudAccountTag`` does.
    static let byteCount = 16
    /// What a mark made from a record id begins with, so it is never taken for a tag.
    static let recordPrefix = "r-"

    /// The mark of an account by the record id Apple made for its person in this app.
    static func mark(ofAccount recordName: String) -> String {
        recordPrefix + SHA256.hash(data: Data(recordName.utf8)).prefix(byteCount).map { String(format: "%02x", $0) }.joined()
    }

    /// Whether `mark` is the account's with this tag and record id.
    static func matches(_ mark: String, tag: String?, account recordName: String) -> Bool {
        mark.hasPrefix(recordPrefix) ? mark == self.mark(ofAccount: recordName) : mark == tag
    }
}

// MARK: - Delete Everything

/// A Delete Everything that still has to reach iCloud: when it was tapped, and under which account.
/// Nothing else.
public nonisolated struct HouseholdWipeRecord: Codable, Equatable, Sendable {
    /// When it was tapped: by this device's clock, and by iCloud's from the first try on that could read it.
    public var tappedAt: Date
    /// Whether ``tappedAt`` is by iCloud's clock. Corrected once, at the first try: a clock set right
    /// between two tries must not move the tap.
    public var isByCloudClock = false
    /// The account's mark: its tag where one could be read, and otherwise the mark of its record id.
    public var account: String
    /// The mark of its record id as well, where that could be asked: the tag of an account can be
    /// unreadable for a while, and the record is not to wait for it.
    public var recordMark: String?
    /// Set once this device joined a household after the tap: the account listens for that one now, so
    /// its subscription and the shares it reads are not a Delete Everything's to end any more. Its zones
    /// still go, by their birth, as before.
    public var keepsListening = false

    /// Whether this is the account signed in now.
    func isFor(tag: String?, account recordName: String) -> Bool {
        HouseholdAccountMark.matches(account, tag: tag, account: recordName)
            || recordMark == HouseholdAccountMark.mark(ofAccount: recordName)
    }

    /// Whether `other` was written down for the same account.
    func isSameAccount(as other: HouseholdWipeRecord) -> Bool {
        account == other.account || (recordMark != nil && recordMark == other.recordMark)
    }
}

/// Where Delete Everything records are kept. They outlive the wipe.
protocol HouseholdWipeRecordKeeping: Sendable {
    /// The records that are still to be carried out, one an account.
    nonisolated func load() -> [HouseholdWipeRecord]
    /// Replaces them. Returns whether they were written.
    nonisolated func save(_ records: [HouseholdWipeRecord]) -> Bool
    /// Reads, changes and writes them as one step, so that a tap written down at once and a try under
    /// way cannot write over each other. Returns whether they were written.
    nonisolated func update(_ change: ([HouseholdWipeRecord]) -> [HouseholdWipeRecord]) -> Bool
}

extension HouseholdWipeRecordKeeping {
    /// For a keeper that only one caller uses at a time (a test's).
    nonisolated func update(_ change: ([HouseholdWipeRecord]) -> [HouseholdWipeRecord]) -> Bool {
        save(change(load()))
    }
}

/// The records as one value in the app's defaults.
nonisolated struct HouseholdWipeDefaults: HouseholdWipeRecordKeeping {
    /// Accounts remembered at once: the newest.
    static let maxRecords = 4
    /// The defaults key (a frozen token).
    static let key = "fernlet.household.pendingAccountWipe"
    /// Which defaults; `nil` for the app's own. A suite's name rather than an object, so the value is sendable.
    let suiteName: String?

    private var defaults: UserDefaults { suiteName.flatMap { UserDefaults(suiteName: $0) } ?? .standard }
    /// One reading and writing of the value at a time, in this process.
    private static let turn = Mutex(0)

    func update(_ change: ([HouseholdWipeRecord]) -> [HouseholdWipeRecord]) -> Bool {
        Self.turn.withLock { _ in save(change(load())) }
    }

    func load() -> [HouseholdWipeRecord] {
        guard let bytes = defaults.data(forKey: Self.key) else { return [] }
        do {
            return Array(try JSONDecoder().decode([HouseholdWipeRecord].self, from: bytes).prefix(Self.maxRecords))
        } catch {
            FernletAuditLog.log("household.wipe.recordUnreadable", context: ["errorType": "\(type(of: error))"])
            return []
        }
    }

    func save(_ records: [HouseholdWipeRecord]) -> Bool {
        guard !records.isEmpty else {
            defaults.removeObject(forKey: Self.key)
            return true
        }
        do {
            let newest = records.sorted { $0.tappedAt > $1.tappedAt }.prefix(Self.maxRecords)
            defaults.set(try JSONEncoder().encode(Array(newest)), forKey: Self.key)
            return true
        } catch {
            FernletAuditLog.log("household.wipe.recordNotKept", context: ["errorType": "\(type(of: error))"])
            return false
        }
    }
}

// MARK: - Goings

/// A going that still owes the account something, and what is needed to tell, 30 days on, whether the
/// shelf is in use again. The file holds the newest; ``earlier`` holds those before it.
nonisolated struct HouseholdGoingRecord: Codable, Equatable, Sendable {
    /// Goings remembered at once, the newest included.
    static let maxGoings = 4

    /// The coming-in that ended.
    var joining: Data
    /// The account's mark.
    var account: String
    /// The shelf's names, newest last.
    var shelves: [String]
    /// The two private zones.
    var drawer: String
    /// See ``drawer``.
    var blocks: String
    /// Accounts whose ways in this build reads only the owner of (a later version's): their shelves are
    /// left only while the account holds no other household's shelf.
    var owners: [String]
    /// When this device learned that its person is out.
    var learnedAt: Date
    /// The newest of iCloud's own dates on the shelf's records, as they were then.
    var newest: Date?
    /// Whether the shelf's dates have been looked at at all, and once more.
    var looks = 0
    /// Whether the subscriptions are gone, or not this going's to remove any more.
    var subscriptionsDone = false
    /// Whether the others' shelves are left.
    var sharesDone = false
    /// Whether the shelf is in use again: nothing more is done for this going.
    var isDropped = false
    /// The others' shelves to leave, each by its zone: the same people can share another household's
    /// shelf with this account, and that one is not this going's.
    var shares: [HouseholdCloudZone] = []
    /// When iCloud says each shelf was made, as the first look found it. Another date is another shelf.
    var births: [String: Date] = [:]
    /// Whether this device has since come into another household, whose core will never ask for this
    /// shelf's deletion: the keeper does it by itself, on the same conditions.
    var deletesItself = false
    /// Whether nothing more is owed. Such a record keeps only its coming-in, so that being told of the
    /// same going again begins nothing.
    var isOver = false
    /// The goings before this one, newest first, each with nothing of its own here.
    var earlier: [HouseholdGoingRecord] = []

    /// What is left of a going that owes nothing any more: no housemate's anything, and no date.
    var stripped: HouseholdGoingRecord {
        HouseholdGoingRecord(joining: joining, account: "", shelves: [], drawer: "", blocks: "", owners: [],
                             learnedAt: .distantPast, isOver: true)
    }

    /// Whether anything of it is still to be done.
    var owesSomething: Bool { !isOver && !isDropped }
}

/// Where the goings are kept: with what else the carrier remembers, and wiped with Delete Everything.
protocol HouseholdGoingRecordKeeping: Sendable {
    /// The newest going, with the earlier ones inside it, if there is one.
    nonisolated func loadGoing() -> HouseholdGoingRecord?
    /// Replaces them, or forgets them. Returns whether that was written.
    nonisolated func saveGoing(_ record: HouseholdGoingRecord?) -> Bool
}

/// The goings as one file in a folder of their own, left out of device backups.
nonisolated struct HouseholdGoingFile: HouseholdGoingRecordKeeping {
    /// The file's name (a frozen token).
    static let fileName = "HouseholdGoing.json"
    /// The largest file read back.
    static let maxBytes = 256 * 1024
    /// The folder the file is in.
    let folder: URL

    /// The file in its ordinary place, beside the carrier's, or `nil` when there is no such folder.
    static func standard() -> HouseholdGoingFile? { HouseholdCloudStateFile.standard()?.goingFile }

    private var file: URL { folder.appendingPathComponent(Self.fileName) }

    func loadGoing() -> HouseholdGoingRecord? {
        guard let bytes = FileManager.default.contents(atPath: file.path), bytes.count <= Self.maxBytes else { return nil }
        do {
            return try JSONDecoder().decode(HouseholdGoingRecord.self, from: bytes)
        } catch {
            FernletAuditLog.log("household.cloud.goingUnreadable", context: ["errorType": "\(type(of: error))"])
            return nil
        }
    }

    func saveGoing(_ record: HouseholdGoingRecord?) -> Bool {
        do {
            guard let record else {
                if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
                return true
            }
            let bytes = try JSONEncoder().encode(record)
            guard bytes.count <= Self.maxBytes else { return false }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var kept = folder
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try kept.setResourceValues(values)
            try bytes.write(to: file, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            FernletAuditLog.log("household.cloud.goingNotKept", context: ["errorType": "\(type(of: error))"])
            return false
        }
    }

    /// Removes the folder. Returns whether it is gone.
    func wipe() -> Bool {
        guard FileManager.default.fileExists(atPath: folder.path) else { return true }
        do {
            try FileManager.default.removeItem(at: folder)
            return true
        } catch {
            FernletAuditLog.log("household.cloud.goingNotWiped", context: ["errorType": "\(type(of: error))"])
            return false
        }
    }
}

extension HouseholdCloudStateFile: HouseholdGoingRecordKeeping {
    /// The goings beside the carrier's state, in a folder of their own that ``wipe()`` leaves alone (a
    /// frozen name: the state folder's own, and `-going`).
    var goingFile: HouseholdGoingFile {
        HouseholdGoingFile(folder: folder.deletingLastPathComponent().appendingPathComponent(folder.lastPathComponent + "-going",
                                                                                             isDirectory: true))
    }

    func loadGoing() -> HouseholdGoingRecord? { goingFile.loadGoing() }

    func saveGoing(_ record: HouseholdGoingRecord?) -> Bool { goingFile.saveGoing(record) }
}
