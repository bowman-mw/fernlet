// HouseholdGroceryFiles.swift
// Fernlet
//
// Where this device keeps which dinners it put on everyone's list without naming them (household step 3c,
// `HouseholdGroceryNotes`): one small file beside the food ledger (`HouseholdFoodFiles`). It holds the name of a recipe that
// isn't shared, so it is in the household's own folder (out of device backups, complete protection) and goes with the household:
// Delete Everything, Forget here and a new household remove it.

import FernletFoundation
import FernletHousehold
import Foundation

nonisolated extension HouseholdPlace {
    /// The notes' file name inside the household's folder.
    static let groceryNotesFileName = "GroceryNotes.json"

    /// The notes' file.
    var groceryNotesFile: URL { folder.appendingPathComponent(Self.groceryNotesFileName) }

    /// Removes the notes. Returns whether they are gone.
    func removeGroceryNotes() -> Bool {
        guard FileManager.default.fileExists(atPath: groceryNotesFile.path) else { return true }
        do {
            try FileManager.default.removeItem(at: groceryNotesFile)
            return true
        } catch {
            return false
        }
    }
}

/// The notes on disk, in the household's folder.
@MainActor
final class HouseholdGroceryFiles: HouseholdGroceryFiling {
    private let place: HouseholdPlace

    /// The file in `place`. Nothing is made before there is something to note.
    init(place: HouseholdPlace) {
        self.place = place
    }

    func loadGroceryNotes() -> HouseholdGroceryNotes? {
        guard let data = try? Data(contentsOf: place.groceryNotesFile) else { return nil }
        do {
            return try JSONDecoder().decode(HouseholdGroceryNotes.self, from: data)
        } catch {
            FernletAuditLog.log("household.groceries.notesUnreadable", context: ["errorType": "\(type(of: error))"])
            return nil
        }
    }

    /// Writes only where the household's folder exists: after a wipe it is gone, and nothing makes it again.
    func saveGroceryNotes(_ notes: HouseholdGroceryNotes) -> Bool {
        guard FileManager.default.fileExists(atPath: place.folder.path) else { return false }
        do {
            try JSONEncoder().encode(notes).write(to: place.groceryNotesFile, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            return false
        }
    }
}
