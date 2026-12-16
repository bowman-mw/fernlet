// HouseholdWalksFiles.swift
// Fernlet
//
// What this device remembers of walks together (household step 4c): one small file beside the pets' (`HouseholdPetsFiles`).
// THIS DEVICE ONLY: the switch "Let people join" (off at first, then remembered). Nothing of it is sent, and it is in no setting,
// no iCloud record, no row, no export and no log. The file is in the household's own folder (out of device backups, complete
// protection), so it goes with the household: Delete Everything, Forget here and a new household remove it. In a decoy it is never
// read or written.

import FernletFoundation
import FernletHousehold
import Foundation

/// What this device remembers of walks together.
nonisolated struct HouseholdWalksRecord: Equatable, Codable {
    /// The household it is of, as hex: a switch of another household is no switch.
    var household: String
    /// This device's switch "Let people join": off at first.
    var letJoin = false

    /// Nothing remembered yet.
    init(household: String, letJoin: Bool = false) {
        self.household = household
        self.letJoin = letJoin
    }

    /// The file's keys. Each may be missing, so that one a later build adds or leaves out costs nothing.
    private enum CodingKeys: String, CodingKey {
        case household, letJoin
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(household: try values.decodeIfPresent(String.self, forKey: .household) ?? "",
                  letJoin: try values.decodeIfPresent(Bool.self, forKey: .letJoin) ?? false)
    }

    /// Whether there is nothing to keep.
    var isEmpty: Bool { !letJoin }
}

/// The record in hand and where its file stands.
nonisolated struct HouseholdWalksKeeping {
    /// Where the household lives on this device; `nil` with none to write to.
    var location: HouseholdPlace?
    /// What is remembered; `nil` for nothing.
    var record: HouseholdWalksRecord?
    /// Whether the file was read, or found missing. Until then the switch is off.
    var isRead = true

    /// The record of the household `hex`: the one in hand when it is that household's, else an empty one.
    func record(of hex: String) -> HouseholdWalksRecord {
        guard let record, record.household == hex else { return HouseholdWalksRecord(household: hex) }
        return record
    }
}

nonisolated extension HouseholdPlace {
    /// The file's name inside the household's folder.
    static let walksFileName = "HouseholdWalks.json"

    /// The file.
    var walksFile: URL { folder.appendingPathComponent(Self.walksFileName) }

    /// What reading the file came to.
    enum WalksReading {
        /// No file: the switch is off.
        case missing
        /// It is there and can't be read now (the phone is locked). Not a "no": try again, and don't write over it.
        case unreadable
        /// It reads and is nothing this build understands.
        case undecodable
        /// What is remembered.
        case record(HouseholdWalksRecord)
    }

    /// Reads the file.
    func readWalks() -> WalksReading {
        guard FileManager.default.fileExists(atPath: walksFile.path) else { return .missing }
        let data: Data
        do {
            data = try Data(contentsOf: walksFile)
        } catch {
            return .unreadable
        }
        do {
            return .record(try JSONDecoder().decode(HouseholdWalksRecord.self, from: data))
        } catch {
            FernletAuditLog.log("household.walks.fileUnreadable", context: ["errorType": "\(type(of: error))"])
            return .undecodable
        }
    }

    /// Writes the record, or removes the file where there is nothing to keep. Only where the household's folder exists: after a
    /// wipe it is gone, and nothing makes it again.
    func saveWalks(_ record: HouseholdWalksRecord?) -> Bool {
        guard let record, !record.isEmpty else { return removeWalks() }
        guard FileManager.default.fileExists(atPath: folder.path) else { return false }
        do {
            try JSONEncoder().encode(record).write(to: walksFile, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            return false
        }
    }

    /// Removes the file. Returns whether it is gone.
    func removeWalks() -> Bool {
        guard FileManager.default.fileExists(atPath: walksFile.path) else { return true }
        do {
            try FileManager.default.removeItem(at: walksFile)
            return true
        } catch {
            return false
        }
    }
}
