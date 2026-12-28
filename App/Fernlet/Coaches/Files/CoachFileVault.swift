import CryptoKit
import FernletCoachPairing
import FernletCrypto
import FernletFoundation
import Foundation
import Synchronization

/// What coaches handed over as files, sealed on this phone: their videos of exercises, and the copies they gave with the clips in them.
///
/// **Only on this phone.** Everything is in one folder that no backup takes, sealed under a key that never leaves the phone, with complete data
/// protection. Nothing here is in an iCloud record, an export or the AI's reach.
///
/// A file is sealed a piece at a time (``HandOverFile/pieceBytes``). So a piece is safe as soon as it is written, a file goes on where it
/// stopped however Fernlet ended, and any part can be opened for playing without the rest. A piece is bound to the coach, the kind, the stored
/// file and its number.
///
/// The list says which files there are. It is written before the first piece and after the last, never between: how much of a file is
/// here is read off the disk. Everything can be called from any thread and is done one at a time; what follows a deletion finds nothing to write to.
nonisolated final class CoachFileVault: Sendable {
    /// The most files kept, of all coaches together.
    static let mostFiles = 2_000
    /// What stays free on the phone.
    static let spareBytes = 200 * 1_024 * 1_024
    /// Days after which what came of a file that never finished is let go.
    static let daysUnfinished = 60

    /// The nonce and the tag of one sealed piece.
    private static let sealBytes = 28
    private static let recordBytes = HandOverFile.pieceBytes + sealBytes
    private static let listName = "list.sealed"

    /// The list, and whether it has been read. An unread one is never written over.
    private struct Kept {
        var files: [CoachKeptFile]?
    }

    private let folder: URL?
    private let key: CoachFileKey
    private let freeBytes: @Sendable () -> Int64?
    private let kept = Mutex(Kept())

    /// - Parameters:
    ///   - folder: Its own folder; nil for the app's.
    ///   - freeBytes: How much room the phone has; nil when that can't be told, which stops nothing.
    init(folder: URL? = nil, key: CoachFileKey = .keychain(), freeBytes: (@Sendable () -> Int64?)? = nil) {
        let own = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Fernlet", isDirectory: true).appendingPathComponent("CoachFiles", isDirectory: true)
        (self.folder, self.key) = (own, key)
        self.freeBytes = freeBytes ?? { Self.room(at: own) }
    }

    private static func room(at folder: URL?) -> Int64? {
        guard let parent = folder?.deletingLastPathComponent() else { return nil }
        do {
            return try parent.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        } catch {
            FernletAuditLog.log("coachFiles.room.unknown")
            return nil
        }
    }

    // MARK: The list

    /// Every file, also those still coming.
    func files() throws -> [CoachKeptFile] { try kept.withLock { try list(&$0) } }

    private func list(_ kept: inout Kept) throws -> [CoachKeptFile] {
        if let files = kept.files { return files }
        let url = try place(Self.listName)
        guard FileManager.default.fileExists(atPath: url.path) else {
            kept.files = []
            return []
        }
        let sealed = try reading { try Data(contentsOf: url) }
        let secret = try key.read()
        do {
            let plain = try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: secret, authenticating: FernletCryptoPurpose.AEAD.coachFileIndexV1.data)
            let files = try JSONDecoder().decode([CoachKeptFile].self, from: plain)
            kept.files = files
            return files
        } catch {
            throw CoachFileProblem.damaged
        }
    }

    private func save(_ files: [CoachKeptFile], _ kept: inout Kept) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let secret = try key.read()
        try makeFolder()
        try writing {
            let sealed = try AES.GCM.seal(encoder.encode(files), using: secret, authenticating: FernletCryptoPurpose.AEAD.coachFileIndexV1.data).combined
            guard let sealed else { throw CoachFileProblem.unavailable }
            try sealed.write(to: place(Self.listName), options: [.atomic, .completeFileProtection])
        }
        kept.files = files
    }

    // MARK: A file that comes

    /// How much of exactly this file is here, in whole pieces. Nil when it is all here and saved.
    ///
    /// The same content under another id is saved under this one too, without coming again.
    func look(for file: HandOverFile, from coach: UUID, now: Date = Date()) throws -> Int? {
        guard let kind = CoachKeptFile.Kind(file.kind) else { throw CoachFileProblem.gone }
        return try kept.withLock { kept in
            var files = try list(&kept)
            let same = files.filter { $0.coachID == coach && $0.kind == kind && $0.hash == file.hash && $0.bytes == file.bytes }
            if let saved = same.first(where: \.isSaved) {
                if saved.id != file.id || files.contains(where: { $0.coachID == coach && $0.kind == kind && $0.id == file.id && $0.hash != file.hash }) {
                    files.removeAll { $0.coachID == coach && $0.kind == kind && $0.id == file.id && $0.blob != saved.blob }
                    if saved.id != file.id {
                        files.append(CoachKeptFile(coachID: coach, id: file.id, kind: kind, blob: saved.blob, bytes: file.bytes, hash: file.hash, date: now, isSaved: true))
                    }
                    try save(files, &kept)
                    sweep(files)
                }
                return nil
            }
            guard let coming = same.first(where: { $0.id == file.id }) else { return 0 }
            return try bytesHere(of: coming)
        }
    }

    /// Makes room for a new file, in place of anything unfinished under its id.
    ///
    /// - Parameter mayWrite: Asked once nobody else is at the files. Everything else finds nothing to write to after a ``reset()``, but this would
    ///   begin a new list.
    func begin(_ file: HandOverFile, from coach: UUID, now: Date = Date(), if mayWrite: () -> Bool = { true }) throws {
        guard let kind = CoachKeptFile.Kind(file.kind) else { throw CoachFileProblem.gone }
        try kept.withLock { kept in
            guard mayWrite() else { throw CoachFileProblem.gone }
            var files = try list(&kept)
            guard !files.contains(where: { $0.isOf(file, from: coach) && !$0.isSaved }) else { return }
            files.removeAll { $0.coachID == coach && $0.kind == kind && $0.id == file.id && !$0.isSaved }
            guard files.count < Self.mostFiles else { throw CoachFileProblem.noRoom }
            files.append(CoachKeptFile(coachID: coach, id: file.id, kind: kind, blob: UUID(), bytes: file.bytes, hash: file.hash, date: now))
            try save(files, &kept)
            sweep(files)
        }
    }

    /// Whether the phone has room for `bytes` more.
    func hasRoom(for bytes: Int) -> Bool { freeBytes().map { $0 >= Int64(bytes + Self.spareBytes) } ?? true }

    /// Seals one piece onto the end, and cuts off what is behind it.
    func write(_ bytes: Data, to file: HandOverFile, from coach: UUID, at offset: Int) throws {
        guard offset.isMultiple(of: HandOverFile.pieceBytes), offset + bytes.count <= file.bytes,
              bytes.count == min(HandOverFile.pieceBytes, file.bytes - offset) else { throw CoachFileProblem.outOfPlace }
        try kept.withLock { kept in
            guard let entry = try list(&kept).first(where: { $0.isOf(file, from: coach) && !$0.isSaved }) else { throw CoachFileProblem.gone }
            try append(bytes, to: entry, at: offset)
        }
    }

    /// The hash of all of it, read back from the disk.
    func hash(of file: HandOverFile, from coach: UUID) throws -> Data {
        guard let entry = try files().first(where: { $0.isOf(file, from: coach) && !$0.isSaved }) else { throw CoachFileProblem.gone }
        var sum = HandOverFileHash()
        for offset in stride(from: 0, to: entry.bytes, by: HandOverFile.pieceBytes) { sum.add(try piece(of: entry, at: offset)) }
        return sum.value
    }

    /// It is what the coach offered. An earlier one under its id goes now, not before.
    func finish(_ file: HandOverFile, from coach: UUID, now: Date = Date()) throws {
        try kept.withLock { kept in
            var files = try list(&kept)
            guard let place = files.firstIndex(where: { $0.isOf(file, from: coach) && !$0.isSaved }) else { throw CoachFileProblem.gone }
            var entry = files[place]
            (entry.isSaved, entry.date) = (true, now)
            files.removeAll { $0.coachID == coach && $0.kind == entry.kind && $0.id == entry.id }
            files.append(entry)
            try save(files, &kept)
            sweep(files)
        }
    }

    /// Keeps a small thing that came whole, such as a copy's document, in place of an earlier one with its id.
    func keep(_ bytes: Data, as kind: CoachKeptFile.Kind, id: UUID, from coach: UUID, now: Date = Date()) throws {
        guard !bytes.isEmpty, hasRoom(for: bytes.count) else { throw CoachFileProblem.noRoom }
        let entry = CoachKeptFile(coachID: coach, id: id, kind: kind, blob: UUID(), bytes: bytes.count, hash: Data(SHA256.hash(data: bytes)), date: now, isSaved: true)
        try kept.withLock { kept in
            var files = try list(&kept)
            files.removeAll { $0.coachID == coach && $0.kind == kind && $0.id == id }
            guard files.count < Self.mostFiles else { throw CoachFileProblem.noRoom }
            for offset in stride(from: 0, to: bytes.count, by: HandOverFile.pieceBytes) {
                let start = bytes.startIndex + offset
                try append(Data(bytes[start..<min(start + HandOverFile.pieceBytes, bytes.endIndex)]), to: entry, at: offset)
            }
            try save(files + [entry], &kept)
            sweep(files + [entry])
        }
    }

    // MARK: Reading

    /// The piece that starts at `offset`, opened in memory.
    func piece(of entry: CoachKeptFile, at offset: Int) throws -> Data {
        guard offset.isMultiple(of: HandOverFile.pieceBytes), (0..<entry.bytes).contains(offset) else { throw CoachFileProblem.outOfPlace }
        let number = offset / HandOverFile.pieceBytes, length = min(HandOverFile.pieceBytes, entry.bytes - offset)
        let url = try place(entry.blob.uuidString), secret = try key.read()
        guard FileManager.default.fileExists(atPath: url.path) else { throw CoachFileProblem.gone }
        let sealed = try reading {
            let handle = try FileHandle(forReadingFrom: url)
            defer { close(handle) }
            try handle.seek(toOffset: UInt64(number * Self.recordBytes))
            return try handle.read(upToCount: length + Self.sealBytes) ?? Data()
        }
        do {
            return try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: secret, authenticating: Self.purposeAndPlace(of: entry, number))
        } catch {
            throw CoachFileProblem.damaged
        }
    }

    /// All of a small one.
    func whole(_ entry: CoachKeptFile, most: Int) throws -> Data {
        guard entry.bytes <= most else { throw CoachFileProblem.damaged }
        var all = Data(capacity: entry.bytes)
        for offset in stride(from: 0, to: entry.bytes, by: HandOverFile.pieceBytes) { all.append(try piece(of: entry, at: offset)) }
        return all
    }

    // MARK: Deleting

    /// Deletes the files `isMeant` picks. Off the list first, so that a file that stays by accident is never shown again and goes at the next ``tidy(now:)``.
    func delete(where isMeant: (CoachKeptFile) -> Bool) throws {
        try kept.withLock { kept in
            let files = try list(&kept), left = files.filter { !isMeant($0) }
            guard left.count < files.count else { return }
            try save(left, &kept)
            sweep(left)
        }
    }

    /// Lets go of what never finished and of stored files that nothing on the list needs.
    func tidy(now: Date = Date()) throws {
        let oldest = now.addingTimeInterval(-Double(Self.daysUnfinished) * 86_400)
        try delete { !$0.isSaved && $0.date < oldest }
        try kept.withLock { sweep(try list(&$0)) }
    }

    /// Deletes everything and the key, also when nothing can be read. Both are tried.
    func reset() throws {
        try kept.withLock { kept in
            kept.files = nil
            var problem: (any Error)?
            do {
                guard let folder else { throw CoachFileProblem.unavailable }
                if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
            } catch {
                problem = error
            }
            try key.remove()
            if let problem { throw problem }
        }
    }

    // MARK: The disk

    /// Deletes every stored file that isn't in `files`. One that can't be deleted now goes another time.
    private func sweep(_ files: [CoachKeptFile]) {
        guard let folder, FileManager.default.fileExists(atPath: folder.path) else { return }
        let needed = Set(files.map(\.blob.uuidString)).union([Self.listName])
        do {
            for url in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where !needed.contains(url.lastPathComponent) {
                try FileManager.default.removeItem(at: url)
            }
        } catch {
            FernletAuditLog.log("coachFiles.sweep.failed")
        }
    }

    private func append(_ bytes: Data, to entry: CoachKeptFile, at offset: Int) throws {
        let number = offset / HandOverFile.pieceBytes, start = UInt64(number * Self.recordBytes)
        let url = try place(entry.blob.uuidString), secret = try key.read()
        try makeFolder()
        try writing {
            let sealed = try AES.GCM.seal(bytes, using: secret, authenticating: Self.purposeAndPlace(of: entry, number)).combined
            guard let sealed else { throw CoachFileProblem.unavailable }
            if !FileManager.default.fileExists(atPath: url.path) { try Data().write(to: url, options: [.completeFileProtection]) }
            let handle = try FileHandle(forWritingTo: url)
            defer { close(handle) }
            guard try handle.seekToEnd() >= start else { throw CoachFileProblem.outOfPlace }
            try handle.truncate(atOffset: start)
            try handle.write(contentsOf: sealed)
            try handle.synchronize()
        }
    }

    /// Whole pieces only: a piece that was cut off by a crash comes again.
    private func bytesHere(of entry: CoachKeptFile) throws -> Int {
        let url = try place(entry.blob.uuidString)
        guard FileManager.default.fileExists(atPath: url.path) else { return 0 }
        let size = try reading { try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int ?? 0 }
        let pieces = (entry.bytes + HandOverFile.pieceBytes - 1) / HandOverFile.pieceBytes
        return size >= entry.bytes + pieces * Self.sealBytes ? entry.bytes : min(size / Self.recordBytes, pieces - 1) * HandOverFile.pieceBytes
    }

    private static func purposeAndPlace(of entry: CoachKeptFile, _ number: Int) -> Data {
        // Every part has one length but the last, so no two places have the same bytes. FROZEN.
        FernletCryptoPurpose.AEAD.coachFilePieceV1.data + Data("\(entry.coachID.uuidString)|\(entry.blob.uuidString)|\(100 + Int(entry.kind.rawValue))|\(number)".utf8)
    }

    private func place(_ name: String) throws -> URL {
        guard let folder else { throw CoachFileProblem.unavailable }
        return folder.appendingPathComponent(name, isDirectory: false)
    }

    /// The folder's own mark keeps everything in it out of every backup.
    private func makeFolder() throws {
        guard let folder else { throw CoachFileProblem.unavailable }
        guard !FileManager.default.fileExists(atPath: folder.path) else { return }
        try writing { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete]) }
        BackupExclusion.apply(fileURL: folder, excluded: true)
    }

    private func close(_ handle: FileHandle) {
        do { try handle.close() } catch { FernletAuditLog.log("coachFiles.close.failed") }
    }

    private func reading<T>(_ body: () throws -> T) throws -> T {
        do { return try body() } catch let problem as CoachFileProblem { throw problem } catch {
            FernletAuditLog.log("coachFiles.read.failed")
            throw CoachFileProblem.unavailable
        }
    }

    private func writing(_ body: () throws -> Void) throws {
        do { try body() } catch let problem as CoachFileProblem { throw problem } catch {
            FernletAuditLog.log("coachFiles.write.failed")
            let isFull = (error as? CocoaError)?.code == .fileWriteOutOfSpace || (error as NSError).underlyingErrors.contains { ($0 as? POSIXError)?.code == .ENOSPC }
            throw isFull ? CoachFileProblem.noRoom : .unavailable
        }
    }
}
