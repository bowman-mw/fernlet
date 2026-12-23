// WorkoutPack+Download.swift
// FernletDomainModel — which copy of the workout pack the app serves: the downloaded one when it is
// valid and newer, else the bundled one, whole, never a mix (build step 4 of the exercises-as-a-pack
// design; WorkoutPack/README.md, "Which copy the app uses").
//
// This module never downloads anything and knows nothing of Background Assets: the app hands over the
// folder the system unpacked (`AppleHostedWorkoutPack` in the app target).

import Foundation
import FernletFoundation
import Synchronization

public nonisolated extension WorkoutPack {
    /// The downloaded pack's folder, as offered before the first read of ``served``.
    private static let offer = Mutex<Offer>(Offer())

    /// What ``served`` chooses from, and whether it has chosen.
    private struct Offer: Sendable {
        var folder: URL?
        var isTaken = false
    }

    /// The copy the whole app serves, chosen once per process on first use and never changed after: the
    /// catalogs built from it are resolved once too, so a pack that arrives while the app runs is taken
    /// at the next launch.
    static let served: WorkoutPackContents? = {
        let folder = offer.withLock { offer in
            offer.isTaken = true
            return offer.folder
        }
        guard let bundled else { return nil }
        return newest(downloaded: folder, bundled: bundled, copies: copiesFolder, localizations: textLocalizations)
    }()

    /// Offers the folder of a downloaded pack (nil when none is on the device) to ``served``. Call it at
    /// launch, before anything reads the catalog. An offer after ``served`` has chosen changes nothing,
    /// leaves an audit line and returns false.
    @discardableResult
    static func offerDownloaded(_ folder: URL?) -> Bool {
        let isInTime = offer.withLock { offer in
            guard !offer.isTaken else { return false }
            offer.folder = folder
            return true
        }
        if !isInTime { FernletAuditLog.log("workout.pack.download.offeredLate") }
        return isInTime
    }

    /// Where the app keeps its own copy of the downloaded pack, or nil when there is no Caches folder.
    /// Caches, because iOS may clear it while the app is not running and the pack itself can refill it.
    internal static var copiesFolder: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("WorkoutPack", isDirectory: true)
    }

    /// The newest valid copy: the pack in `downloaded` when it is newer than `bundled` and has no fault,
    /// else `bundled`. A pack that is present but not used leaves ONE audit line,
    /// `workout.pack.download.notUsed`, with the reason; a missing pack leaves none.
    internal static func newest(downloaded: URL?, bundled: WorkoutPackContents, copies: URL?,
                                localizations: [String]) -> WorkoutPackContents {
        guard let downloaded else { return bundled }
        let reason: String
        do {
            guard let copies else { throw WorkoutPackError.unreadable("Caches") }
            let pack = try WorkoutPackCopy(folder: copies)
                .contents(of: downloaded, over: bundled, localizations: localizations)
            FernletAuditLog.log("workout.pack.download.serving", context: ["version": String(pack.packVersion)])
            return pack
        } catch let error as WorkoutPackError {
            reason = error.reason
        } catch {
            reason = error.localizedDescription
        }
        FernletAuditLog.log("workout.pack.download.notUsed", context: ["reason": reason])
        return bundled
    }
}

/// The app's own copy of the downloaded pack, which it checks and then reads from.
///
/// iOS may replace or delete a downloaded pack while the app runs, and a pack update keeps its file names.
/// Motions and stills are read on demand, so reading them from the system's folder could mix two versions.
/// The copy is the app's alone: nothing changes it before the next launch chooses again. On APFS it is a
/// clone, so it takes next to no space of its own.
nonisolated struct WorkoutPackCopy {
    /// The folder that holds the copy (and, for a moment, the one being checked).
    let folder: URL

    private var current: URL { folder.appendingPathComponent("current", isDirectory: true) }
    private var incoming: URL { folder.appendingPathComponent("incoming", isDirectory: true) }

    /// The pack in `downloaded`, read from this copy, which is made or replaced when it is not already the
    /// same pack. Throws when the pack is not newer than `bundled` or has any fault.
    func contents(of downloaded: URL, over bundled: WorkoutPackContents,
                  localizations: [String]) throws -> WorkoutPackContents {
        // The version first: after an app update the bundled copy is usually as new, and nothing is copied.
        let version = try WorkoutPackManifest.read(downloaded.appendingPathComponent(WorkoutPack.manifestFile)).packVersion
        guard version > bundled.packVersion else { throw WorkoutPackError.notNewer(version) }
        if isCurrent(downloaded) {
            do {
                return try check(current, over: bundled, localizations: localizations)
            } catch let error as WorkoutPackError {
                // The copy went bad, not necessarily the pack: make it again below.
                FernletAuditLog.log("workout.pack.copy.damaged", context: ["reason": error.reason])
            }
        }
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        if files.fileExists(atPath: incoming.path) { try files.removeItem(at: incoming) }
        try files.copyItem(at: downloaded, to: incoming)
        do {
            _ = try check(incoming, over: bundled, localizations: localizations)
        } catch {
            try files.removeItem(at: incoming)
            throw error
        }
        if files.fileExists(atPath: current.path) { try files.removeItem(at: current) }
        try files.moveItem(at: incoming, to: current)
        // Read again from its final place, since the contents keep the folder they were read from.
        return try WorkoutPack.load(from: current, localizations: localizations)
    }

    /// Whether the copy was made from the pack in `downloaded`: the same manifest, which names every
    /// file's hash.
    private func isCurrent(_ downloaded: URL) -> Bool {
        FileManager.default.contentsEqual(
            atPath: current.appendingPathComponent(WorkoutPack.manifestFile).path,
            andPath: downloaded.appendingPathComponent(WorkoutPack.manifestFile).path)
    }

    /// Reads the pack in `pack` whole, every motion and still hashed, and holds it to the bundled names,
    /// their ids and the version.
    private func check(_ pack: URL, over bundled: WorkoutPackContents,
                       localizations: [String]) throws -> WorkoutPackContents {
        let contents = try WorkoutPack.load(from: pack, localizations: localizations)
        guard contents.packVersion > bundled.packVersion else { throw WorkoutPackError.notNewer(contents.packVersion) }
        try WorkoutPackCheck.keepsNames(bundled.names, in: contents.names)
        try WorkoutPackCheck.keepsIDs(bundled.animations, in: contents.animations)
        try WorkoutPackCheck.media(contents.animations, manifest: contents.reader.manifest)
        try contents.reader.checkEveryFile()
        return contents
    }
}
