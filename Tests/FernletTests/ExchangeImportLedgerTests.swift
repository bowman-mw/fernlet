import Foundation
import Testing
@testable import Fernlet

/// Replays can arrive after the canonical write succeeds but before Shortcuts receives its result.
/// These tests pin the metadata-only ledger that makes that retry return the original import.
@MainActor
struct ExchangeImportLedgerTests {
    @Test func replayUsesTheOriginalResultAndResetErasesIt() throws {
        let ledger = ExchangeImportLedger(fileURL: temporaryLedgerURL())
        let packetID = UUID()
        let hash = String(repeating: "a", count: 64)

        try ledger.record(packetID: packetID, hash: hash, resultID: "recipe-result", kind: .recipe)
        #expect(try ledger.result(for: packetID, hash: hash)?.resultID == "recipe-result")
        try ledger.record(packetID: packetID, hash: hash, resultID: "replacement-result", kind: .recipe)
        #expect(try ledger.result(for: packetID, hash: hash)?.resultID == "replacement-result")
        try ledger.reset()
        #expect(try ledger.result(for: packetID, hash: hash) == nil)
    }

    @Test func ledgerCapsPersistentReplayRecords() throws {
        let fileURL = temporaryLedgerURL()
        let ledger = ExchangeImportLedger(fileURL: fileURL)
        let hash = String(repeating: "b", count: 64)

        for index in 0..<(ExchangeImportLedger.maxEntries + 10) {
            try ledger.record(packetID: UUID(), hash: hash, resultID: "result-\(index)", kind: .workoutPlan)
        }
        let data = try Data(contentsOf: fileURL)
        let entries = try JSONDecoder().decode([ExchangeImportLedgerEntry].self, from: data)

        #expect(entries.count == ExchangeImportLedger.maxEntries)
        #expect(entries.first?.resultID == "result-\(ExchangeImportLedger.maxEntries + 9)")
        try ledger.reset()
    }

    /// A plan someone sent, added again for another week (owner 2026-12-16): the second Add is a new
    /// import, not a replay of the first, while the same day still replays.
    @Test func aPlanReusedOnAnotherDayIsANewImport() throws {
        let ledger = ExchangeImportLedger(fileURL: temporaryLedgerURL())
        let packetID = UUID()
        let hash = String(repeating: "c", count: 64)

        try ledger.record(packetID: packetID, hash: hash, resultID: "week-1", kind: .workoutPlan, startDayKey: "2026-12-07")
        #expect(try ledger.result(for: packetID, hash: hash, startDayKey: "2026-12-07")?.resultID == "week-1")
        #expect(try ledger.result(for: packetID, hash: hash, startDayKey: "2026-12-16") == nil)

        try ledger.record(packetID: packetID, hash: hash, resultID: "week-2", kind: .workoutPlan, startDayKey: "2026-12-16")
        #expect(try ledger.result(for: packetID, hash: hash, startDayKey: "2026-12-16")?.resultID == "week-2")
        #expect(try ledger.result(for: packetID, hash: hash, startDayKey: "2026-12-07")?.resultID == "week-1")
        try ledger.reset()
    }

    /// An entry written before start days were kept decodes with none, and never blocks a plan's import.
    @Test func anEntryFromBeforeStartDaysNeverBlocksAPlan() throws {
        let fileURL = temporaryLedgerURL()
        let packetID = UUID()
        let hash = String(repeating: "d", count: 64)
        let legacy = """
        [{"hash":"\(hash)","importedAt":0,"kind":"workoutPlan","packetID":"\(packetID.uuidString)","resultID":"old"}]
        """
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(legacy.utf8).write(to: fileURL)
        let ledger = ExchangeImportLedger(fileURL: fileURL)

        #expect(try ledger.result(for: packetID, hash: hash)?.resultID == "old")
        #expect(try ledger.result(for: packetID, hash: hash, startDayKey: "2026-12-16") == nil)
        try ledger.reset()
    }

    /// The Messages plan review opens on the sender's day only while it is ahead, today otherwise.
    @Test func thePlanReviewStartsTodayForAPlanOpenedLate() throws {
        let source = try RepoRoot.source("App/Fernlet/MessagesWorkoutPlanImportReviewSheet.swift")
        #expect(source.contains("FriendWorkoutReviewSheet.startDayKey(suggested: record.suggestedStartDayKey, today: today)"))
        let service = try RepoRoot.source("App/Fernlet/ExchangeIntentService.swift")
        #expect(service.contains("return max(dayKey, today)"))
    }

    private func temporaryLedgerURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("ExchangeImportLedger.json", isDirectory: false)
    }
}
