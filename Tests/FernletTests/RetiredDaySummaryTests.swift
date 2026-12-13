import Foundation
import Testing
import CloudKitSync
import DiaryStore
import FernletFoundation
import FernletDomainModel
import FernletPersistence
@testable import Fernlet

/// The AI day summaries are gone (owner's pick 2026-12-12: "Plain text"). What older builds left on a
/// phone never shows, is cleared, and still decodes; the saved day scores they were kept beside go on.
///
/// Every file here lives in its own temporary directory — never `RetiredDaySummaryFile.production`,
/// which is the simulator's real Application Support folder.
@MainActor
@Suite
struct RetiredDaySummaryTests {
    /// A summary no other fixture writes, so finding it in encoded output can only mean a leftover.
    private static let sentinel = "Sentinel summary: a gentle day of oats and a long walk."
    private static let pastKey = "2026-10-13"

    // MARK: - Old rows

    @Test func anOldRowWithASummaryStillDecodesAndIsStoredWithoutIt() throws {
        let score = DailyHealthScore(dateKey: Self.pastKey, score: 0.6, companionState: .okay,
                                     daySummaryText: Self.sentinel, computedAt: .now)
        let decoded = try JSONDecoder().decode(DailyHealthScore.self, from: JSONEncoder().encode(score))
        #expect(decoded.daySummaryText == Self.sentinel, "the key an older build wrote no longer decodes")
        let stored = FernletSnapshot.storedDailyScores([score])
        #expect(stored.allSatisfy { $0.daySummaryText == nil })
        #expect(stored.first?.score == 0.6)     // the row itself still syncs
    }

    /// A blob a much older build left summaries in: they are gone from memory at once, and the next
    /// save rewrites the stored copy without them.
    @Test func aLegacyBlobsSummariesAreClearedAndTheBlobRewritten() throws {
        let date = try Self.date("2026-10-14")
        let first = makeTestStoreWithRepositories(date: date)
        #expect(first.repository.saveSnapshot(Self.withOldSummary(first.repository.loadSnapshot(todayKey: "2026-10-14"))))

        let upgraded = makeStoreSharingStores(date: date, repository: first.repository, narratives: first.narratives)
        let row = try #require(upgraded.dailyScores.first { $0.dateKey == Self.pastKey })
        #expect(row.daySummaryText == nil)
        #expect(row.score == 0.7, "clearing the summary changed the score")
        #expect(upgraded.flushPendingSnapshotSave())
        #expect(first.repository.loadSnapshot(todayKey: "2026-10-14").dailyScores.allSatisfy { $0.daySummaryText == nil })
    }

    /// Another device on an older build cannot bring one back through iCloud.
    @Test func aSyncedSummaryIsNotAdopted() throws {
        let built = makeTestStoreWithRepositories(date: try Self.date("2026-10-14"))
        built.store.diary.applyDiarySlice(Self.withOldSummary(built.repository.loadSnapshot(todayKey: "2026-10-14")))
        let row = try #require(built.store.dailyScores.first { $0.dateKey == Self.pastKey })
        #expect(row.daySummaryText == nil)
    }

    @Test func theDataExportCarriesNoSummary() throws {
        let store = makeTestStore(date: try Self.date("2026-10-14"))
        store.setBottleCount(2, date: Self.pastKey)
        store.dailyScores = [DailyHealthScore(dateKey: Self.pastKey, score: 0.7, companionState: .okay,
                                              daySummaryText: Self.sentinel, computedAt: .now)]
        let day = try #require(store.buildDataExport().days.first { $0.day == Self.pastKey })
        #expect(day.wellbeing?.score == 0.7)
        #expect(day.wellbeing?.summary == nil)
    }

    // MARK: - The old file

    @Test func theOldFolderIsRemovedAndAMissingOneIsFine() throws {
        let file = RetiredDaySummaryFile(directory: Self.uniqueDirectory())
        #expect(file.remove(), "nothing to remove is not a failure")
        try Self.writeOldFile(in: file.directory)
        #expect(file.remove())
        #expect(!FileManager.default.fileExists(atPath: file.directory.path))
    }

    /// The folder must be the one older builds wrote to, or their summaries stay on the phone for good.
    @Test func theOldFolderIsWhereOlderBuildsWrote() {
        #expect(Array(RetiredDaySummaryFile.defaultDirectory().pathComponents.suffix(2))
                == ["Application Support", "FernletDeviceDaySummaries"])
    }

    @Test func theLaunchPassRemovesTheOldFolder() throws {
        let store = makeTestStore()
        #expect(store.retiredDaySummaryFile == nil, "a store that is not the launch path's touches no file")
        let file = RetiredDaySummaryFile(directory: Self.uniqueDirectory())
        try Self.writeOldFile(in: file.directory)
        store.retiredDaySummaryFile = file
        store.removeRetiredDaySummaryFile()
        #expect(!FileManager.default.fileExists(atPath: file.directory.path))
    }

    @Test func deleteEverythingRemovesTheOldFolder() async throws {
        let store = makeTestStore(date: try Self.date("2026-10-14"))
        let file = RetiredDaySummaryFile(directory: Self.uniqueDirectory())
        try Self.writeOldFile(in: file.directory)
        store.retiredDaySummaryFile = file
        store.recordDayScore(for: Self.pastKey)

        let outcome = await store.deleteAllData(includingHealthKitSamples: false)

        #expect(!outcome.incompleteStores.contains("your day summaries"))
        #expect(!FileManager.default.fileExists(atPath: file.directory.path))
        #expect(store.dailyScores.isEmpty)
    }

    // MARK: - The saved score, without the summary

    /// A day is saved once: a second pass leaves the row as it is.
    @Test func aPastDaysScoreIsSavedOnce() throws {
        let built = makeTestStoreWithRepositories(date: try Self.date("2026-10-14"))
        built.store.setSleep(hours: 8, quality: .good, note: "", date: Self.pastKey)
        built.store.recordDayScore(for: Self.pastKey)
        let first = try #require(built.store.dailyScores.first { $0.dateKey == Self.pastKey })
        #expect(first.score == built.store.score(for: built.store.loadDay(for: Self.pastKey)))
        built.store.recordDayScore(for: Self.pastKey)
        #expect(built.store.dailyScores == [first])
        #expect(built.store.flushPendingSnapshotSave())
        #expect(built.repository.loadSnapshot(todayKey: "2026-10-14").dailyScores.map(\.dateKey) == [Self.pastKey])
    }

    /// Every kind of Edit day change scores a saved day again. Phones with no on-device model had no
    /// saved rows before 2026-12-12, so their past days always followed an edit; they still must.
    @Test func everyEditToASavedDayScoresItAgain() throws {
        let store = makeTestStore(date: try Self.date("2026-10-14"))
        let past = Self.pastKey
        store.recordDayScore(for: past)
        func row() throws -> DailyHealthScore { try #require(store.dailyScores.first { $0.dateKey == past }) }
        let id = try row().id
        let edits: [(String, () -> Void)] = [
            ("sleep", { store.setSleep(hours: 8, quality: .great, note: "", date: past) }),
            ("water", { store.setBottleCount(4, date: past) }),
            ("care tasks", { store.setPersonalCareTaskIDs(["teethAM"], date: past) }),
            ("journal", { store.addJournal(text: "A long walk by the river.", tag: .good, date: past) }),
        ]
        for (name, edit) in edits {
            let before = try row()
            edit()
            let after = try row()
            #expect(after.score != before.score, "the \(name) edit did not move the saved score")
            #expect(after.score == store.score(for: store.loadDay(for: past)), "\(name)")
            #expect(after.id == id)
        }
        // Saving Edit day with nothing changed keeps the row: the formulas may have moved since.
        let kept = try row()
        store.setBottleCount(4, date: past)
        store.setPersonalCareTaskIDs(["teethAM"], date: past)
        store.setSleep(hours: 8, quality: .great, note: "", date: past)
        #expect(try row() == kept)
    }

    // MARK: - Fixtures

    private static func withOldSummary(_ snapshot: FernletSnapshot) -> FernletSnapshot {
        var old = snapshot
        old.dailyScores = [DailyHealthScore(dateKey: pastKey, score: 0.7, companionState: .okay,
                                            daySummaryText: sentinel, computedAt: .now)]
        return old
    }

    /// The file as builds from 2026-10-15 to 2026-12-12 wrote it.
    private static func writeOldFile(in directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(["days": [pastKey: sentinel]])
            .write(to: directory.appendingPathComponent("day-summaries.json"))
    }

    private static func date(_ key: String) throws -> Date {
        try #require(FernletDate.date(fromDayKey: key))
    }

    private static func uniqueDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("fernlet-day-summaries-\(UUID().uuidString)", isDirectory: true)
    }
}
