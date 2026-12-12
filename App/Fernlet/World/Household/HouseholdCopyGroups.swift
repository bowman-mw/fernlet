// HouseholdCopyGroups.swift
// Fernlet
//
// Which recipes of the book came from a household when the person left it, as groups named after it (household step 2d,
// spec section 16: "Copies go to their own group, From Maple Street"): on the device that made them, and nowhere else.
// Kept beside the household's folder and not in it, because that folder goes with the household. Complete protection, out
// of device backups; Delete Everything removes it (`HouseholdWipe.run`). The recipes themselves are the person's own, in
// the book like any other, and nothing here is needed to read or change one.

import FernletDomainModel
import FernletFoundation
import FernletHousehold
import Foundation

/// The groups of copies this device made.
nonisolated struct HouseholdCopyGroups: Sendable {
    /// The folder's name inside Application Support.
    static let folderName = "HouseholdCopies"
    /// The file's name inside it.
    static let fileName = "Groups.json"
    /// The most groups kept; past it the oldest goes, and its recipes stay in the book.
    static let maxGroups = 8

    /// The folder.
    let folder: URL

    /// The ordinary place, or `nil` when there is no Application Support folder.
    static var standard: HouseholdCopyGroups? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            .map { HouseholdCopyGroups(folder: $0.appendingPathComponent(folderName, isDirectory: true)) }
    }

    private var file: URL { folder.appendingPathComponent(Self.fileName) }

    /// The groups, newest first; none when there are none or they can't be read.
    func load() -> [HouseholdCopyGroup] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([HouseholdCopyGroup].self, from: data)) ?? []
    }

    /// Adds a group. Copies made again from the same household, under the same ids, take the place of the older mark.
    func add(_ group: HouseholdCopyGroup) {
        let ids = Set(group.copies.map(\.id))
        var group = group
        // Written again after it was stopped halfway: the same group, whole.
        let begun = load().first { $0.household == group.household && abs(group.madeAt.timeIntervalSince($0.madeAt)) < 24 * 60 * 60 }
        group.copies += (begun?.copies ?? []).filter { !ids.contains($0.id) }
        let all = Set(group.copies.map(\.id))
        let kept = load().map { held in
            var held = held
            held.copies.removeAll { all.contains($0.id) }
            return held
        }.filter { !$0.copies.isEmpty }
        save(Array(([group] + kept).prefix(Self.maxGroups)))
    }

    private func save(_ groups: [HouseholdCopyGroup]) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(groups)
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            BackupExclusion.apply(fileURL: folder, excluded: true)
        } catch {
            FernletAuditLog.log("household.copies.groupNotKept", context: ["errorType": "\(type(of: error))"])
        }
    }

    /// Notes that the line about the copies was closed.
    func markRead() {
        var groups = load()
        guard groups.contains(where: { $0.isRead != true }) else { return }
        for index in groups.indices { groups[index].isRead = true }
        save(groups)
    }

    /// The name a group's sign and line say: the household's, or "Household" where it had none here.
    static func name(_ group: HouseholdCopyGroup) -> String {
        group.household ?? AddressedCopy.plain(HouseholdCopy.title)
    }

    /// Removes every group's mark. Returns whether it is gone.
    func remove() -> Bool {
        guard FileManager.default.fileExists(atPath: folder.path) else { return true }
        do {
            try FileManager.default.removeItem(at: folder)
            return true
        } catch {
            return false
        }
    }
}
