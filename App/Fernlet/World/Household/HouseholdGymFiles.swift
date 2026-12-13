// HouseholdGymFiles.swift
// Fernlet
//
// Which place of the person's uses the household's home gym on this device, and what it last held (household step 3d): one small
// file beside the food ledger (`HouseholdFoodFiles`). THIS DEVICE ONLY. The mark is in no setting, no iCloud record, no export and
// no log; the others in the household can't see it either. The file is in the household's own folder (out of device backups,
// complete protection), so it goes with the household: Delete Everything, Forget here and a new household remove it.
//
// WHY THE LIST IS IN IT. Today's plan and the Move tab are there before the household is opened, and with no household to ask (its
// store locked, its keys gone, the part just switched on again) training goes on with the list as it was last used.
//
// READ ONCE, before today's plan is restored, and only where the file exists. A file that is there and can't be read now (the phone
// is locked) is a state of its own: today's plan is left alone until it reads. In a decoy the file is not read at all.

import FernletDomainModel
import FernletFoundation
import FernletHousehold
import Foundation

/// What today's plan is being asked about: something it uses went from the home gym by somebody else's doing.
nonisolated struct HouseholdGymAsked: Codable, Equatable {
    /// The day of the plan.
    var dayKey: String
    /// The list as it was before the first of the changes that are asked about.
    var list: HouseholdGymList
}

/// What this device remembers of the home gym.
nonisolated struct HouseholdGymRecord: Equatable {
    /// The household it is of.
    var household: String
    /// That household's name when it was last shown; `nil` for one without a name that may be shown.
    var name: String?
    /// The place that uses the household's list here.
    var place: UUID?
    /// Whether that place had a list of its own when it became the household's, or has been given one since.
    var hasOwnList = true
    /// The household's list as it was last used for ``place``.
    var list = HouseholdGymList()
    /// What of it the person knows: what is on ``list`` and not here is "New here".
    var seen = HouseholdGymList()
    /// The home gym is switched off on this device: the place uses its own list, and is the household's again after.
    var isSuspended = false
    /// It was switched on again and the list as it is now has not been read since.
    var waitsForReading = false
    /// What today's plan is asked about.
    var asked: HouseholdGymAsked?
    /// The note on Your spaces after this device left.
    var left: HouseholdGymLeftNote?

    /// Nothing remembered yet.
    init(household: String) { self.household = household }

    /// Whether there is nothing to keep.
    var isEmpty: Bool { place == nil && left == nil && !isSuspended && !waitsForReading }

    /// Forgets the place and everything about its list. What was noted about leaving stays.
    mutating func forgetPlace() {
        place = nil
        hasOwnList = true
        list = HouseholdGymList()
        seen = HouseholdGymList()
        asked = nil
    }
}

nonisolated extension HouseholdGymRecord: Codable {
    /// The file's keys. Each may be missing, so that one a later build adds or leaves out costs nothing.
    private enum CodingKeys: String, CodingKey {
        case household, name, place, hasOwnList, list, seen, isSuspended, waitsForReading, asked, left
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(household: try values.decodeIfPresent(String.self, forKey: .household) ?? "")
        name = try values.decodeIfPresent(String.self, forKey: .name)
        place = try values.decodeIfPresent(UUID.self, forKey: .place)
        hasOwnList = try values.decodeIfPresent(Bool.self, forKey: .hasOwnList) ?? true
        list = try values.decodeIfPresent(HouseholdGymList.self, forKey: .list) ?? HouseholdGymList()
        seen = try values.decodeIfPresent(HouseholdGymList.self, forKey: .seen) ?? list
        isSuspended = try values.decodeIfPresent(Bool.self, forKey: .isSuspended) ?? false
        waitsForReading = try values.decodeIfPresent(Bool.self, forKey: .waitsForReading) ?? false
        asked = try values.decodeIfPresent(HouseholdGymAsked.self, forKey: .asked)
        left = try values.decodeIfPresent(HouseholdGymLeftNote.self, forKey: .left)
    }
}

/// The record in hand and where its file stands.
nonisolated struct HouseholdGymKeeping {
    /// Where the household lives on this device; `nil` with none to write to (a household in memory).
    var location: HouseholdPlace?
    /// What is remembered; `nil` for nothing.
    var record: HouseholdGymRecord?
    /// Whether the file was read, or found missing. Until then nothing is known of it.
    var isRead = true
    /// Whether the last write failed (the phone was locked): the next time in front writes again.
    var needsWrite = false
}

nonisolated extension HouseholdPlace {
    /// The file's name inside the household's folder.
    static let gymFileName = "HouseholdGym.json"

    /// The file.
    var gymFile: URL { folder.appendingPathComponent(Self.gymFileName) }

    /// What reading the file came to.
    enum GymReading {
        /// No file: nothing is remembered.
        case missing
        /// It is there and can't be read now. Not a "no": try again, and don't write over it.
        case unreadable
        /// It reads and is nothing this build understands.
        case undecodable
        /// What is remembered.
        case record(HouseholdGymRecord)
    }

    /// Reads the file.
    func readGym() -> GymReading {
        guard FileManager.default.fileExists(atPath: gymFile.path) else { return .missing }
        guard let data = try? Data(contentsOf: gymFile) else { return .unreadable }
        do {
            return .record(try JSONDecoder().decode(HouseholdGymRecord.self, from: data))
        } catch {
            FernletAuditLog.log("household.gym.fileUnreadable", context: ["errorType": "\(type(of: error))"])
            return .undecodable
        }
    }

    /// Writes the record, or removes the file where there is nothing to keep. Only where the household's folder exists: after a
    /// wipe it is gone, and nothing makes it again.
    func saveGym(_ record: HouseholdGymRecord?) -> Bool {
        guard let record, !record.isEmpty else { return removeGym() }
        guard FileManager.default.fileExists(atPath: folder.path) else { return false }
        do {
            try JSONEncoder().encode(record).write(to: gymFile, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            return false
        }
    }

    /// Removes the file. Returns whether it is gone.
    func removeGym() -> Bool {
        guard FileManager.default.fileExists(atPath: gymFile.path) else { return true }
        do {
            try FileManager.default.removeItem(at: gymFile)
            return true
        } catch {
            return false
        }
    }
}
