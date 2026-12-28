import CryptoKit
@testable import FernletCoachPairing
import Foundation
import Testing
@testable import Fernlet

/// A vault in a folder of its own.
struct CoachFileBench {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("coach-files-\(UUID().uuidString)/files", isDirectory: true)
    let key = CoachFileKey.inMemory()
    let coach = UUID()

    /// Another one each time over the same folder, as after a relaunch.
    func vault(free: Int64? = nil) -> CoachFileVault { CoachFileVault(folder: folder, key: key, freeBytes: { free }) }

    static func bytes(_ count: Int, _ seed: UInt8 = 1) -> Data { Data((0..<count).map { UInt8(truncatingIfNeeded: $0 / 7) &+ seed }) }

    static func file(_ bytes: Data, _ kind: HandOverFile.Kind = .coachVideo, id: UUID = UUID()) throws -> HandOverFile {
        try #require(HandOverFile(id: id, kind: kind, bytes: bytes.count, hash: Data(SHA256.hash(data: bytes))))
    }

    static func piece(_ bytes: Data, _ number: Int) -> Data {
        Data(bytes.dropFirst(number * HandOverFile.pieceBytes).prefix(HandOverFile.pieceBytes))
    }

    /// Brings over the pieces `numbers`.
    func bring(_ numbers: Range<Int>, of bytes: Data, as file: HandOverFile, to vault: CoachFileVault) throws {
        for number in numbers { try vault.write(Self.piece(bytes, number), to: file, from: coach, at: number * HandOverFile.pieceBytes) }
    }

    func save(_ bytes: Data, as file: HandOverFile, in vault: CoachFileVault) throws {
        try vault.begin(file, from: coach)
        try bring(0..<(bytes.count + HandOverFile.pieceBytes - 1) / HandOverFile.pieceBytes, of: bytes, as: file, to: vault)
        try vault.finish(file, from: coach)
    }

    func stored() throws -> [URL] { try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) }
}

struct CoachFileVaultTests {
    private let bench = CoachFileBench()
    private let content = CoachFileBench.bytes(3 * HandOverFile.pieceBytes + 500)

    @Test func aFileGoesOnWhereItStoppedAfterARelaunch() throws {
        let file = try CoachFileBench.file(content)
        #expect(try bench.vault().look(for: file, from: bench.coach) == 0)
        try bench.vault().begin(file, from: bench.coach)
        try bench.bring(0..<2, of: content, as: file, to: bench.vault())
        let later = bench.vault()
        #expect(try later.look(for: file, from: bench.coach) == 2 * HandOverFile.pieceBytes)
        try bench.bring(2..<4, of: content, as: file, to: later)
        #expect(try later.look(for: file, from: bench.coach) == content.count)
        #expect(try later.hash(of: file, from: bench.coach) == file.hash)
        try later.finish(file, from: bench.coach)
        #expect(try bench.vault().look(for: file, from: bench.coach) == nil)
        let entry = try #require(try bench.vault().files().first)
        #expect(try bench.vault().whole(entry, most: content.count) == content)
    }

    @Test func aPieceThatWasCutOffComesAgain() throws {
        let file = try CoachFileBench.file(content), vault = bench.vault()
        try vault.begin(file, from: bench.coach)
        try bench.bring(0..<2, of: content, as: file, to: vault)
        let url = try #require(try bench.stored().first { $0.lastPathComponent != "list.sealed" })
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: handle.seekToEnd() - 9)
        try handle.close()
        #expect(try vault.look(for: file, from: bench.coach) == HandOverFile.pieceBytes)
        try bench.bring(1..<4, of: content, as: file, to: vault)
        #expect(try vault.hash(of: file, from: bench.coach) == file.hash)
    }

    @Test func nothingReadableIsOnTheDiskAndNoBackupTakesIt() throws {
        let words = Data(String(repeating: "goblet squat ", count: 4_000).utf8), file = try CoachFileBench.file(words)
        try bench.save(words, as: file, in: bench.vault())
        for url in try bench.stored() {
            let raw = try Data(contentsOf: url)
            #expect(raw.range(of: Data("goblet".utf8)) == nil && raw.range(of: Data(bench.coach.uuidString.utf8)) == nil)
            #expect(!url.path.contains(bench.coach.uuidString) && !url.path.contains(file.id.uuidString))
        }
        #expect(try bench.folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(throws: (any Error).self) { try CoachFileVault(folder: bench.folder, key: .inMemory()).files() }
    }

    @Test func aPieceOpensOnlyInItsOwnPlace() throws {
        let file = try CoachFileBench.file(content), vault = bench.vault()
        try bench.save(content, as: file, in: vault)
        let url = try #require(try bench.stored().first { $0.lastPathComponent != "list.sealed" })
        let raw = try Data(contentsOf: url), record = HandOverFile.pieceBytes + 28
        try (raw[record..<2 * record] + raw[0..<record] + raw[(2 * record)...]).write(to: url)
        let entry = try #require(try vault.files().first)
        #expect(throws: CoachFileProblem.damaged) { try vault.piece(of: entry, at: 0) }
    }

    @Test func theSameContentUnderAnotherIDNeedsNoSecondTrip() throws {
        let first = try CoachFileBench.file(content), second = try CoachFileBench.file(content), vault = bench.vault()
        try bench.save(content, as: first, in: vault)
        #expect(try vault.look(for: second, from: bench.coach) == nil)
        #expect(try Set(vault.files().map(\.id)) == [first.id, second.id])
        #expect(try bench.stored().count == 2)
        try vault.delete { $0.id == first.id }
        let left = try #require(try vault.files().first)
        #expect(try vault.whole(left, most: content.count) == content)
        #expect(try vault.look(for: first, from: UUID()) == 0, "another coach's file is another file")
    }

    @Test func theOldVideoStaysUntilTheNewOneIsHere() throws {
        let old = try CoachFileBench.file(content), new = CoachFileBench.bytes(content.count, 9), vault = bench.vault()
        let next = try CoachFileBench.file(new, id: old.id)
        try bench.save(content, as: old, in: vault)
        #expect(try vault.look(for: next, from: bench.coach) == 0)
        try vault.begin(next, from: bench.coach)
        try bench.bring(0..<4, of: new, as: next, to: vault)
        #expect(try vault.files().first(where: \.isSaved)?.hash == old.hash)
        try vault.finish(next, from: bench.coach)
        #expect(try vault.files().map(\.hash) == [next.hash])
        #expect(try bench.stored().count == 2)
    }

    @Test func aPieceOutOfPlaceIsRefused() throws {
        let file = try CoachFileBench.file(content), vault = bench.vault()
        try vault.begin(file, from: bench.coach)
        #expect(throws: CoachFileProblem.outOfPlace) { try bench.bring(1..<2, of: content, as: file, to: vault) }
        #expect(throws: CoachFileProblem.outOfPlace) { try vault.write(Data([1]), to: file, from: bench.coach, at: 0) }
    }

    @Test func nothingIsWrittenAfterADeletion() throws {
        let file = try CoachFileBench.file(content), vault = bench.vault()
        try vault.begin(file, from: bench.coach)
        try bench.bring(0..<1, of: content, as: file, to: vault)
        try vault.reset()
        #expect(throws: CoachFileProblem.gone) { try bench.bring(1..<2, of: content, as: file, to: vault) }
        #expect(!FileManager.default.fileExists(atPath: bench.folder.path))
    }

    @Test func roomKeepsSomethingFree() {
        let spare = Int64(CoachFileVault.spareBytes)
        #expect(bench.vault(free: spare + 10).hasRoom(for: 10) && !bench.vault(free: spare + 10).hasRoom(for: 11))
        #expect(bench.vault().hasRoom(for: 11))
    }

    @Test func whatNeverFinishedIsLetGoAfterAWhile() throws {
        let file = try CoachFileBench.file(content), vault = bench.vault(), start = Date(timeIntervalSince1970: 1_000_000)
        try vault.begin(file, from: bench.coach, now: start)
        try bench.bring(0..<1, of: content, as: file, to: vault)
        try vault.tidy(now: start.addingTimeInterval(59 * 86_400))
        #expect(try vault.files().count == 1)
        try vault.tidy(now: start.addingTimeInterval(61 * 86_400))
        #expect(try vault.files().isEmpty && bench.stored().count == 1)
    }
}

@MainActor
@Suite(.coachMeetingOn)
struct CoachFilesTests {
    private let bench = CoachFileBench()

    private func copy(_ clips: [UUID]) throws -> HandOverItem {
        let day = try #require(CalendarDay(year: 2026, month: 12, day: 11))
        let shown = clips.map { CopyDocument.Clip(id: $0, day: day, angle: .side, milliseconds: 900) }
        return try CopyDocument(id: UUID(), made: 1_780_000_000, exercises: [.init(name: "Goblet squat", workOn: "Knees out", clips: shown)]).item()
    }

    @Test func aCopyGoesWithItsClipsButNotWithAnothers() throws {
        let files = CoachFiles(vault: bench.vault()), content = CoachFileBench.bytes(400), other = CoachFileBench.bytes(400, 3)
        let own = try CoachFileBench.file(content, .clip), shared = try CoachFileBench.file(other, .clip)
        let first = try copy([own.id, shared.id]), second = try copy([shared.id])
        #expect(try !files.keepCopy(first, from: bench.coach) && !files.keepCopy(second, from: bench.coach))
        #expect(try files.keepCopy(second, from: bench.coach), "the same copy again is no news")
        try bench.save(content, as: own, in: files.vault)
        try bench.save(other, as: shared, in: files.vault)
        files.refresh()
        #expect(files.isClipNamed(own.id, from: bench.coach) && !files.isClipNamed(own.id, from: UUID()))
        try files.deleteCopy(first.id, from: bench.coach)
        #expect(files.copies(from: bench.coach).map(\.id) == [second.id])
        #expect(files.copies(from: bench.coach).first?.clips.keys.map { $0 } == [shared.id])
        #expect(try files.vault.files().count == 2)
    }

    @Test func removingTheCoachTakesTheirFilesAndNoOneElses() throws {
        let files = CoachFiles(vault: bench.vault()), content = CoachFileBench.bytes(400), video = try CoachFileBench.file(content), another = UUID()
        try bench.save(content, as: video, in: files.vault)
        _ = try files.keepCopy(try copy([]), from: another)
        files.refresh()
        #expect(files.video(video.id, from: bench.coach) != nil && files.video(video.id, from: another) == nil)
        try files.deleteCopies(from: bench.coach)
        #expect(files.videos(from: bench.coach).count == 1)
        try files.deleteAll(from: bench.coach)
        #expect(files.videos(from: bench.coach).isEmpty && files.copies(from: another).count == 1)
    }
}
