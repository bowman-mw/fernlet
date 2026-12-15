// HouseholdHouseFiles.swift
// Fernlet
//
// Which of the person's homes on the map is the household's (household step 4a): one small file beside the home gym's
// (`HouseholdGymFiles`). THIS DEVICE ONLY. The mark is a home's id and nothing else: no point, no label. It is in no setting, no
// iCloud record, no row, no export and no log; the others in the household can't see it. The file is in the household's own folder
// (out of device backups, complete protection), so it goes with the household: Delete Everything, Forget here and a new household
// remove it. In a decoy it is never read or written (a decoy has no homes either).
//
// THE RULE (``HouseholdHouseHome``): no home, none; one home, that one; two homes (`HomeBook.maxHomes`), the one picked here, and
// with none picked yet, or the picked one deleted, the person is asked when they tap a house. Cancel picks nothing: asked again next
// time.

import FernletFoundation
import FernletHousehold
import Foundation

/// Where the household's house stands among the person's homes, by the rule above. Home ids only: nothing here knows where a home is.
nonisolated enum HouseholdHouseHome: Equatable, Sendable {
    /// No home on the map: the house opens from the household page only.
    case none
    /// The household's home.
    case home(UUID)
    /// Two homes and none picked (or the picked one is gone): tapping either asks which, in this order.
    case asks([UUID])

    /// The rule, for the homes saved now (in their order) and the one picked on this device.
    init(homes: [UUID], picked: UUID?) {
        switch homes.count {
        case 0: self = .none
        case 1: self = .home(homes[0])
        default:
            if let picked, homes.contains(picked) {
                self = .home(picked)
            } else {
                self = .asks(homes)
            }
        }
    }

    /// The home the house stands at, when it is known.
    var home: UUID? {
        if case .home(let id) = self { return id }
        return nil
    }

    /// Whether the home `id` is a house to tap: the household's, or either while it asks.
    func opens(_ id: UUID) -> Bool {
        switch self {
        case .none: false
        case .home(let home): home == id
        case .asks(let homes): homes.contains(id)
        }
    }
}

/// What this device remembers of the household's house.
nonisolated struct HouseholdHouseRecord: Equatable {
    /// The household it is of, as hex: a mark of another household is no mark.
    var household: String
    /// The home picked as the household's; `nil` for none picked.
    var home: UUID?

    /// Nothing remembered yet.
    init(household: String, home: UUID? = nil) {
        self.household = household
        self.home = home
    }

    /// Whether there is nothing to keep.
    var isEmpty: Bool { home == nil }
}

nonisolated extension HouseholdHouseRecord: Codable {
    /// The file's keys. Each may be missing, so that one a later build adds or leaves out costs nothing.
    private enum CodingKeys: String, CodingKey {
        case household, home
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(household: try values.decodeIfPresent(String.self, forKey: .household) ?? "",
                  home: try values.decodeIfPresent(UUID.self, forKey: .home))
    }
}

/// The record in hand and where its file stands.
nonisolated struct HouseholdHouseKeeping {
    /// Where the household lives on this device; `nil` with none to write to.
    var location: HouseholdPlace?
    /// What is remembered; `nil` for nothing.
    var record: HouseholdHouseRecord?
    /// Whether the file was read, or found missing. Until then nothing is picked.
    var isRead = true
}

nonisolated extension HouseholdPlace {
    /// The file's name inside the household's folder.
    static let houseFileName = "HouseholdHouse.json"

    /// The file.
    var houseFile: URL { folder.appendingPathComponent(Self.houseFileName) }

    /// What reading the file came to.
    enum HouseReading {
        /// No file: nothing is picked.
        case missing
        /// It is there and can't be read now (the phone is locked). Not a "no": try again, and don't write over it.
        case unreadable
        /// It reads and is nothing this build understands.
        case undecodable
        /// What is remembered.
        case record(HouseholdHouseRecord)
    }

    /// Reads the file.
    func readHouse() -> HouseReading {
        guard FileManager.default.fileExists(atPath: houseFile.path) else { return .missing }
        guard let data = try? Data(contentsOf: houseFile) else { return .unreadable }
        do {
            return .record(try JSONDecoder().decode(HouseholdHouseRecord.self, from: data))
        } catch {
            FernletAuditLog.log("household.house.fileUnreadable", context: ["errorType": "\(type(of: error))"])
            return .undecodable
        }
    }

    /// Writes the record, or removes the file where there is nothing to keep. Only where the household's folder exists: after a
    /// wipe it is gone, and nothing makes it again.
    func saveHouse(_ record: HouseholdHouseRecord?) -> Bool {
        guard let record, !record.isEmpty else { return removeHouse() }
        guard FileManager.default.fileExists(atPath: folder.path) else { return false }
        do {
            try JSONEncoder().encode(record).write(to: houseFile, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            return false
        }
    }

    /// Removes the file. Returns whether it is gone.
    func removeHouse() -> Bool {
        guard FileManager.default.fileExists(atPath: houseFile.path) else { return true }
        do {
            try FileManager.default.removeItem(at: houseFile)
            return true
        } catch {
            return false
        }
    }
}
