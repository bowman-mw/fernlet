// HouseholdFoodFiles.swift
// Fernlet
//
// Where this device keeps what the person did to their shared products and foods and has not gone up yet (household step
// 2e, `HouseholdFoodDesk`): one ledger beside the recipes' one (`HouseholdRecipeFiles`), with the foods of the waiting
// acts inside it. In the household's own folder (out of device backups, complete protection), so it goes with the
// household: Delete Everything, Forget here and a new household remove it.

import FernletFoundation
import FernletHousehold
import Foundation

nonisolated extension HouseholdPlace {
    /// The food ledger's file name inside the household's folder.
    static let foodLedgerFileName = "FoodLedger.json"

    /// The food ledger's file.
    var foodLedgerFile: URL { folder.appendingPathComponent(Self.foodLedgerFileName) }

    /// Removes the food ledger, with everything waiting in it. Returns whether it is gone.
    func removeFoodActs() -> Bool {
        guard FileManager.default.fileExists(atPath: foodLedgerFile.path) else { return true }
        do {
            try FileManager.default.removeItem(at: foodLedgerFile)
            return true
        } catch {
            return false
        }
    }
}

/// The food ledger on disk, in the household's folder.
@MainActor
final class HouseholdFoodFiles: HouseholdFoodFiling {
    private let place: HouseholdPlace

    /// The file in `place`. Nothing is made before the first act.
    init(place: HouseholdPlace) {
        self.place = place
    }

    func loadFoodLedger() -> HouseholdFoodLedger? {
        guard let data = try? Data(contentsOf: place.foodLedgerFile) else { return nil }
        do {
            return try JSONDecoder().decode(HouseholdFoodLedger.self, from: data)
        } catch {
            FernletAuditLog.log("household.foods.ledgerUnreadable", context: ["errorType": "\(type(of: error))"])
            return nil
        }
    }

    /// Writes only where the household's folder exists: after a wipe it is gone, and nothing makes it again.
    func saveFoodLedger(_ ledger: HouseholdFoodLedger) -> Bool {
        guard FileManager.default.fileExists(atPath: place.folder.path) else { return false }
        do {
            try JSONEncoder().encode(ledger).write(to: place.foodLedgerFile, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            return false
        }
    }
}
