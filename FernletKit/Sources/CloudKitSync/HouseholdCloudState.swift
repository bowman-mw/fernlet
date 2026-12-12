// HouseholdCloudState.swift
// CloudKitSync
//
// What the household's carrier remembers between launches on this device: which account and which
// zones, and how far each has been read. No row, key, member name or sealed byte: those are the
// core's, in its own store. One small file with complete protection, left out of device backups, and
// wiped with the rest of the household.

import FernletFoundation
import Foundation

/// What the carrier remembers of one other person's shelf.
nonisolated struct HouseholdCloudPeerState: Codable, Equatable, Sendable {
    /// The zone and link the roster gave last.
    var zone: HouseholdCloudZone
    /// See ``zone``.
    var link: String
    /// Whether this account can see the zone, as far as this device knows.
    var isJoined = false
    /// Whether it has ever been read. A shelf that never was is only unreachable, never gone.
    var hasBeenRead = false
    /// Whether something changed there that has not been read yet.
    var needsReading = false
    /// How far it has been read.
    var position: Data?
    /// Why it is gone, when iCloud said so.
    var loss: HouseholdCloudLoss?
    /// Until when a loss is reported as "cannot be reached" (after sharing again).
    var graceUntil: Date?
    /// How many readings in a row ended with more to come.
    var partialReadings = 0
}

/// What the carrier remembers of one of this person's private zones.
nonisolated struct HouseholdCloudDrawerState: Codable, Equatable, Sendable {
    /// Whether this device has ever seen the zone.
    var hasBeenSeen = false
    /// How far it has been read.
    var position: Data?
}

/// Everything the carrier remembers.
nonisolated struct HouseholdCloudState: Codable, Equatable, Sendable {
    /// The form this build writes.
    static let currentVersion = 1

    /// The form.
    var version = HouseholdCloudState.currentVersion
    /// The first name of this person's shelf: which household, and who in it, this is about.
    var shelf: String
    /// The iCloud account's tag (`ICloudAccountTag`), when there was one to read.
    var accountTag: String?
    /// The record id Apple made for this person in this app.
    var account: String?
    /// The zone this person's shelf is in now.
    var ownZone: String?
    /// The link to its share.
    var ownLink: String?
    /// The version mark of its birth record, and iCloud's date on it: others mean the zone was made again.
    var birthTag: String?
    /// See ``birthTag``.
    var birthMadeAt: Date?
    /// Whether this device has ever seen the shelf. It never makes one again by itself.
    var hasSeenShelf = false
    /// How far the shelf has been read.
    var ownPosition: Data?
    /// Whether the next reading says that the shelf is gone: it was, and the core has not written down
    /// yet that it heard; or the person's other device moved it, and what this one wrote to the zone it
    /// left has to go up again.
    var saysGoneOnce = false
    /// Whether the waiting for the others after this sharing again has begun. Cleared once the core no
    /// longer asks for the shelf to be made again.
    var graceBegun = false
    /// Zones the shelf was moved out of, and when.
    var formerShelves: [String: Date] = [:]
    /// A zone the shelf is being moved to; not in use until everything has been copied.
    var movingTo: String?
    /// How far the changes among the zones others share have been followed.
    var sharedPosition: Data?
    /// The other people's shelves, by member id in hex.
    var peers: [String: HouseholdCloudPeerState] = [:]
    /// This person's private zones, by `HouseholdDrawerZone`.
    var drawers: [String: HouseholdCloudDrawerState] = [:]

    /// A state that remembers nothing yet.
    init(shelf: String) {
        self.shelf = shelf
    }
}

/// Where the carrier's state is kept.
nonisolated protocol HouseholdCloudStateKeeping: Sendable {
    /// What was kept, or `nil` when there is nothing this build can read.
    func load() -> HouseholdCloudState?
    /// Keeps it. Returns whether it was written.
    func save(_ state: HouseholdCloudState) -> Bool
    /// Forgets it. Returns whether it is gone.
    func wipe() -> Bool
}

/// The carrier's state as one file.
nonisolated struct HouseholdCloudStateFile: HouseholdCloudStateKeeping {
    /// The file's name (a frozen token).
    static let fileName = "HouseholdCloud.json"
    /// The largest file read back.
    static let maxBytes = 4 * 1024 * 1024
    /// The folder the file is in.
    let folder: URL

    /// The file in its ordinary place, or `nil` when there is no such folder.
    static func standard() -> HouseholdCloudStateFile? {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        return support.map { HouseholdCloudStateFile(folder: $0.appendingPathComponent("HouseholdCloud", isDirectory: true)) }
    }

    private var file: URL { folder.appendingPathComponent(Self.fileName) }

    func load() -> HouseholdCloudState? {
        guard let bytes = FileManager.default.contents(atPath: file.path), bytes.count <= Self.maxBytes else { return nil }
        do {
            let state = try JSONDecoder().decode(HouseholdCloudState.self, from: bytes)
            return state.version == HouseholdCloudState.currentVersion ? state : nil
        } catch {
            FernletAuditLog.log("household.cloud.stateUnreadable", context: ["errorType": "\(type(of: error))"])
            return nil
        }
    }

    func save(_ state: HouseholdCloudState) -> Bool {
        do {
            let bytes = try JSONEncoder().encode(state)
            guard bytes.count <= Self.maxBytes else { return false }
            try prepareFolder()
            try bytes.write(to: file, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            FernletAuditLog.log("household.cloud.stateNotSaved", context: ["errorType": "\(type(of: error))"])
            return false
        }
    }

    /// Makes the folder and keeps it out of device backups. A folder that cannot be kept out is not used.
    func prepareFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var kept = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try kept.setResourceValues(values)
    }

    func wipe() -> Bool {
        guard FileManager.default.fileExists(atPath: folder.path) else { return true }
        do {
            try FileManager.default.removeItem(at: folder)
            return true
        } catch {
            FernletAuditLog.log("household.cloud.stateNotWiped", context: ["errorType": "\(type(of: error))"])
            return false
        }
    }
}
