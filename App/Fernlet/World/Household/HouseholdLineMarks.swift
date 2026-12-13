// HouseholdLineMarks.swift
// Fernlet
//
// Which household lines this device has shown, and which were closed (household spec section 15: "Until you
// close it"; plan section 4: "which have been shown is a mark on this phone only, never a row"). A line is
// counted from when this device first saw it, never from a stamp, and keeps the names this device showed
// then. Lines already in the hand-over at joining, and the line on the devices that did the adding, are
// marked seen by the screens that do those things (`HouseholdState.markLinesSeen(_:)`).
//
// Kept in the household's own folder on this device (`Application Support/Household/`, out of device
// backups, complete protection), so it goes with the household: Delete Everything removes the folder.

import Foundation

/// One line's mark.
nonisolated struct HouseholdLineMark: Codable, Equatable, Sendable {
    /// When this device first showed the line.
    var firstSeen: Date
    /// Whether it was closed (or counts as seen).
    var isClosed = false
    /// The name of the person who added the device, as this device showed it then.
    var adder: String?
    /// The name of the person the device is for, as this device showed it then.
    var owner: String?
}

/// Every line mark this device keeps, by line id.
nonisolated struct HouseholdLineMarks: Codable, Equatable, Sendable {
    /// The most marks kept; past it the oldest go. Roster statements are bounded at 512, and the sharing
    /// setting changes rarely.
    static let maxMarks = 1_024
    /// The mark of the "iCloud sync is off" note, which is shown once.
    static let syncOffID = "sync-off"
    /// The id of the note the first arrow to Just you shows while iCloud sync is off here (step 3c).
    static let groceriesSyncNoteID = "groceries-sync-off"

    /// The marks, by line id.
    var marks: [String: HouseholdLineMark] = [:]

    /// Whether the line with this id was closed.
    func isClosed(_ id: String) -> Bool { marks[id]?.isClosed == true }

    /// Notes the lines shown now: each one seen for the first time gets its mark, with its names. Returns
    /// whether anything changed.
    mutating func noteShown(_ lines: [HouseholdLine], now: Date) -> Bool {
        var changed = false
        // R2: bounded by the lines one model holds (roster statements and one setting).
        for line in lines where marks[line.id] == nil {
            switch line {
            case .newDevice(let id, let adder, let owner):
                marks[id] = HouseholdLineMark(firstSeen: now, adder: adder, owner: owner)
            case .sharesBasics(let id):
                marks[id] = HouseholdLineMark(firstSeen: now)
            }
            changed = true
        }
        trim()
        return changed
    }

    /// Closes lines, or marks them seen before they ever show.
    mutating func close(_ ids: [String], now: Date) {
        // R2: bounded by the ids handed in, at most a model's lines.
        for id in ids {
            var mark = marks[id] ?? HouseholdLineMark(firstSeen: now)
            mark.isClosed = true
            marks[id] = mark
        }
        trim()
    }

    /// Drops the oldest marks past ``maxMarks``.
    private mutating func trim() {
        guard marks.count > Self.maxMarks else { return }
        let oldest = marks.sorted { $0.value.firstSeen < $1.value.firstSeen }.prefix(marks.count - Self.maxMarks)
        for (id, _) in oldest { marks[id] = nil }
    }
}

/// Where the household lives on this device, and the marks file beside its store.
nonisolated struct HouseholdPlace: Sendable {
    /// The store's folder inside Application Support: `HouseholdLocalStore`'s own (pinned by a test).
    static let folderName = "Household"
    /// The store file's name inside it (pinned by the same test).
    static let storeFileName = "Household.sqlite"
    /// The marks file's name inside it.
    static let marksFileName = "ClosedLines.json"

    /// The household's folder.
    let folder: URL

    /// The ordinary place, or `nil` when there is no Application Support folder.
    static var standard: HouseholdPlace? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            .map { HouseholdPlace(folder: $0.appendingPathComponent(folderName, isDirectory: true)) }
    }

    /// Whether a household store exists here. Asks without making one: opening `HouseholdLocalStore` would.
    var storeExists: Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(Self.storeFileName).path)
    }

    /// The marks file.
    var marksFile: URL { folder.appendingPathComponent(Self.marksFileName) }

    /// The marks kept here; none when there is no file or it does not read.
    func loadMarks() -> HouseholdLineMarks {
        guard let data = try? Data(contentsOf: marksFile),
              let marks = try? JSONDecoder().decode(HouseholdLineMarks.self, from: data) else { return HouseholdLineMarks() }
        return marks
    }

    /// Writes the marks down, only where the household's folder exists. Returns whether they are written.
    @discardableResult
    func saveMarks(_ marks: HouseholdLineMarks) -> Bool {
        guard FileManager.default.fileExists(atPath: folder.path) else { return false }
        do {
            let data = try JSONEncoder().encode(marks)
            try data.write(to: marksFile, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            return false
        }
    }

    /// Removes the marks file. Returns whether it is gone.
    func removeMarks() -> Bool {
        guard FileManager.default.fileExists(atPath: marksFile.path) else { return true }
        do {
            try FileManager.default.removeItem(at: marksFile)
            return true
        } catch {
            return false
        }
    }
}
