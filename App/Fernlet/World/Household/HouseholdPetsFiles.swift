// HouseholdPetsFiles.swift
// Fernlet
//
// What this device remembers of the household's pets (household step 4b): one small file beside the house's (`HouseholdHouseFiles`).
// THIS DEVICE ONLY. Two things: this device's switch "Show when they've had a walk" (off at first), and the pets whose names were
// reported here (their items, as hex), which show as their kind word ("Dog") on this device from then on. Nothing is sent: the
// report and the switch are in no setting, no iCloud record, no row, no export and no log. The file is in the household's own folder
// (out of device backups, complete protection), so it goes with the household: Delete Everything, Forget here and a new household
// remove it. In a decoy it is never read or written.

import FernletFoundation
import FernletHousehold
import Foundation

/// What this device remembers of the household's pets.
nonisolated struct HouseholdPetsRecord: Equatable {
    /// The household it is of, as hex: a mark of another household is no mark.
    var household: String
    /// This device's switch "Show when they've had a walk": off at first.
    var walkLine = false
    /// The pets whose names were reported on this device, by item (hex), oldest first; at most ``maxReported``.
    var reported: [String] = []

    /// Reported pets kept at most (a household has at most six pets at a time; removed ones may stay a while).
    static let maxReported = 64

    /// Nothing remembered yet.
    init(household: String, walkLine: Bool = false, reported: [String] = []) {
        self.household = household
        self.walkLine = walkLine
        self.reported = Self.bounded(reported)
    }

    /// Whether there is nothing to keep.
    var isEmpty: Bool { !walkLine && reported.isEmpty }

    /// The pet `item` (hex) marked as reported here; the oldest go past ``maxReported``.
    mutating func report(_ item: String) {
        guard !reported.contains(item) else { return }
        reported = Self.bounded(reported + [item])
    }

    /// At most ``maxReported``, the newest kept, repeats left out.
    private static func bounded(_ items: [String]) -> [String] {
        var kept: [String] = []
        // R2: bounded by the items given.
        for item in items where !item.isEmpty && !kept.contains(item) { kept.append(item) }
        return Array(kept.suffix(maxReported))
    }
}

nonisolated extension HouseholdPetsRecord: Codable {
    /// The file's keys. Each may be missing, so that one a later build adds or leaves out costs nothing.
    private enum CodingKeys: String, CodingKey {
        case household, walkLine, reported
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // R3: the list comes from a file; held to its bound.
        self.init(household: try values.decodeIfPresent(String.self, forKey: .household) ?? "",
                  walkLine: try values.decodeIfPresent(Bool.self, forKey: .walkLine) ?? false,
                  reported: Array((try values.decodeIfPresent([String].self, forKey: .reported) ?? []).prefix(Self.maxReported * 2)))
    }
}

/// The record in hand and where its file stands.
nonisolated struct HouseholdPetsKeeping {
    /// Where the household lives on this device; `nil` with none to write to.
    var location: HouseholdPlace?
    /// What is remembered; `nil` for nothing.
    var record: HouseholdPetsRecord?
    /// Whether the file was read, or found missing. Until then the switch is off and nothing is reported.
    var isRead = true

    /// The record of the household `hex`: the one in hand when it is that household's, else an empty one.
    func record(of hex: String) -> HouseholdPetsRecord {
        guard let record, record.household == hex else { return HouseholdPetsRecord(household: hex) }
        return record
    }
}

nonisolated extension HouseholdPlace {
    /// The file's name inside the household's folder.
    static let petsFileName = "HouseholdPets.json"

    /// The file.
    var petsFile: URL { folder.appendingPathComponent(Self.petsFileName) }

    /// What reading the file came to.
    enum PetsReading {
        /// No file: the switch is off, nothing is reported.
        case missing
        /// It is there and can't be read now (the phone is locked). Not a "no": try again, and don't write over it.
        case unreadable
        /// It reads and is nothing this build understands.
        case undecodable
        /// What is remembered.
        case record(HouseholdPetsRecord)
    }

    /// Reads the file.
    func readPets() -> PetsReading {
        guard FileManager.default.fileExists(atPath: petsFile.path) else { return .missing }
        let data: Data
        do {
            data = try Data(contentsOf: petsFile)
        } catch {
            return .unreadable
        }
        do {
            return .record(try JSONDecoder().decode(HouseholdPetsRecord.self, from: data))
        } catch {
            FernletAuditLog.log("household.pets.fileUnreadable", context: ["errorType": "\(type(of: error))"])
            return .undecodable
        }
    }

    /// Writes the record, or removes the file where there is nothing to keep. Only where the household's folder exists: after a
    /// wipe it is gone, and nothing makes it again.
    func savePets(_ record: HouseholdPetsRecord?) -> Bool {
        guard let record, !record.isEmpty else { return removePets() }
        guard FileManager.default.fileExists(atPath: folder.path) else { return false }
        do {
            try JSONEncoder().encode(record).write(to: petsFile, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            return false
        }
    }

    /// Removes the file. Returns whether it is gone.
    func removePets() -> Bool {
        guard FileManager.default.fileExists(atPath: petsFile.path) else { return true }
        do {
            try FileManager.default.removeItem(at: petsFile)
            return true
        } catch {
            return false
        }
    }
}
