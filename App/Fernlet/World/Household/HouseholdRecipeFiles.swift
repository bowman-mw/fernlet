// HouseholdRecipeFiles.swift
// Fernlet
//
// Where this device keeps what the person did to their shared recipes and has not gone up yet (household step 2d,
// `HouseholdRecipeDesk`): the ledger, and the words and photos of waiting acts as files beside it. In the household's
// own folder (`Application Support/Household/`, out of device backups, complete protection), so it goes with the
// household: Delete Everything, Forget here and a new household remove it.

import FernletFoundation
import FernletHousehold
import Foundation

nonisolated extension HouseholdPlace {
    /// The ledger's file name inside the household's folder.
    static let recipeLedgerFileName = "RecipeLedger.json"
    /// The folder of the waiting acts' words and photos inside it.
    static let recipeActsFolderName = "RecipeActs"

    /// The ledger's file.
    var recipeLedgerFile: URL { folder.appendingPathComponent(Self.recipeLedgerFileName) }
    /// The acts' folder.
    var recipeActsFolder: URL { folder.appendingPathComponent(Self.recipeActsFolderName, isDirectory: true) }

    /// Removes the ledger and everything waiting. Returns whether it is gone.
    func removeRecipeActs() -> Bool {
        let files = FileManager.default
        var isGone = true
        // R2: two places.
        for url in [recipeLedgerFile, recipeActsFolder] where files.fileExists(atPath: url.path) {
            do { try files.removeItem(at: url) } catch { isGone = false }
        }
        return isGone
    }
}

/// The recipe ledger and the waiting acts, on disk in the household's folder.
@MainActor
final class HouseholdRecipeFiles: HouseholdRecipeFiling {
    private let place: HouseholdPlace

    /// Files in `place`. Nothing is made before the first act.
    init(place: HouseholdPlace) {
        self.place = place
    }

    func loadLedger() -> HouseholdRecipeLedger? {
        guard let data = try? Data(contentsOf: place.recipeLedgerFile) else { return nil }
        do {
            return try JSONDecoder().decode(HouseholdRecipeLedger.self, from: data)
        } catch {
            FernletAuditLog.log("household.recipes.ledgerUnreadable", context: ["errorType": "\(type(of: error))"])
            return nil
        }
    }

    func saveLedger(_ ledger: HouseholdRecipeLedger) -> Bool {
        do {
            return write(try JSONEncoder().encode(ledger), to: place.recipeLedgerFile)
        } catch {
            return false
        }
    }

    func savePart(_ bytes: Data, named name: String) -> Bool {
        guard isPartName(name), FileManager.default.fileExists(atPath: place.folder.path) else { return false }
        do {
            try FileManager.default.createDirectory(at: place.recipeActsFolder, withIntermediateDirectories: true)
        } catch {
            return false
        }
        return write(bytes, to: place.recipeActsFolder.appendingPathComponent(name))
    }

    func part(named name: String) -> Data? {
        guard isPartName(name) else { return nil }
        return try? Data(contentsOf: place.recipeActsFolder.appendingPathComponent(name))
    }

    func removeParts(except names: Set<String>) {
        let files = FileManager.default
        guard let held = try? files.contentsOfDirectory(atPath: place.recipeActsFolder.path) else { return }
        // R2: bounded by the files of the acts' own folder.
        for name in held where !names.contains(name) {
            do {
                try files.removeItem(at: place.recipeActsFolder.appendingPathComponent(name))
            } catch {
                FernletAuditLog.log("household.recipes.partNotRemoved", context: ["errorType": "\(type(of: error))"])
            }
        }
    }

    /// Writes only where the household's folder exists: after a wipe it is gone, and nothing makes it again.
    private func write(_ bytes: Data, to url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: place.folder.path) else { return false }
        do {
            try bytes.write(to: url, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            return false
        }
    }

    /// A part's name is one the desk made: letters, digits and hyphens, so it names a file in this folder only.
    private func isPartName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.allSatisfy { byte in
            (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x5a) || (byte >= 0x61 && byte <= 0x7a) || byte == 0x2d
        }
    }
}
