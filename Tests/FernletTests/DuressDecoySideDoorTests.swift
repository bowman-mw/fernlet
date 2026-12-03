// DuressDecoySideDoorTests.swift
// FernletTests
//
// The private things a decoy still showed outside Private (owner's picks, 2026-12-03). Friends stay as
// they are, and deletes stay real; what comes from behind the code must not show, and a decoy can't
// change or delete what it hides.

import AIContext
import DiaryStore
import Foundation
import Testing
import FernletDomainModel
import FernletFoundation
import FernletPersistence
import LocalPersistence
import PrivateMediaStore
@testable import Fernlet

@MainActor
@Suite(.serialized)
struct DuressDecoySideDoorTests {

    private func dayKey(_ daysAgo: Int, from store: FernletStore) throws -> String {
        let today = try #require(FernletDate.date(fromDayKey: store.todayKey))
        return FernletDate.dayKey(for: try #require(Calendar.current.date(byAdding: .day, value: -daysAgo, to: today)))
    }

    /// A store with a hard few days behind it: tag-only check-ins, which need no keychain, and one memory.
    private func storeWithARealJournal() throws -> FernletStore {
        let store = makeTestStore()
        for daysAgo in 1...3 { store.addJournal(text: "", tag: .hard, date: try dayKey(daysAgo, from: store)) }
        store.logQuickMood(.hard)
        store.memories = [MemoryNote(category: "hard", text: "A real memory")]
        #expect(store.flushPendingSnapshotSave())
        return store
    }

    // MARK: - Core memory

    @Test func aDecoyShowsNoCoreMemoriesAndDeletesNone() throws {
        let store = try storeWithARealJournal()
        let real = try #require(store.memories.first)
        #expect(store.visibleMemories == [real])

        store.duressSessionActive = true
        #expect(store.visibleMemories.isEmpty)
        store.deleteMemory(real)
        store.updateMemory(real, category: "other", text: "changed")
        #expect(store.forgetMemories(ids: [real.id]) == 0)
        #expect(store.deleteAllMemories() == 0)
        store.setMemoryExtraction(enabled: false, deleteExisting: true)
        #expect(!store.shownMemoryExtraction, "the switch must answer on screen")

        store.duressSessionActive = false
        #expect(store.memories == [real], "a decoy changed or deleted a memory it hides")
        #expect(store.settings.memoryExtractionEnabled && store.shownMemoryExtraction)
    }

    @Test func aDecoyForgetsNoPatterns() throws {
        let store = try storeWithARealJournal()
        let before = store.settings.tierTwoLearnFrom
        store.duressSessionActive = true
        store.forgetPatterns()
        #expect(store.settings.tierTwoLearnFrom == before)
    }

    // MARK: - Day summary, export

    @Test func aDecoyShowsNoDaySummary() throws {
        let store = try storeWithARealJournal()
        let key = try dayKey(1, from: store)
        store.diary.storeDaySummary("A heavy day, gently carried.", for: key)
        let score = store.dailyHealthScore(for: key, day: store.loadDay(for: key))
        #expect(store.visibleDaySummary(of: score) == "A heavy day, gently carried.")
        store.duressSessionActive = true
        #expect(store.visibleDaySummary(of: score) == nil)
    }

    @Test func aDecoyExportHoldsOnlyWhatTheDecoyShows() throws {
        let store = try storeWithARealJournal()
        let yesterday = try dayKey(1, from: store)
        store.addWorkout(Workout(name: "Evening run", type: .upper, exercises: "", rpe: nil, notes: "", duration: 40,
                                 intensity: .moderate), date: yesterday)
        // After the workout: an edit to the day writes its score row afresh, without a summary.
        store.diary.storeDaySummary("A heavy day, gently carried.", for: yesterday)
        func json() throws -> String {
            String(decoding: try FernletStore.makeExportJSONEncoder().encode(store.buildDataExport()), as: UTF8.self)
        }
        let real = try json()
        let hard = "\"feeling\" : \"\(FeelingTag.hard.rawValue)\"", bright = "\"feeling\" : \"\(FeelingTag.bright.rawValue)\""
        for held in ["A real memory", "gently carried", hard] {
            #expect(real.contains(held), "precondition: the real export holds \(held)")
        }

        store.duressSessionActive = true
        store.logQuickMood(.bright)
        let decoy = try json()
        for hidden in ["A real memory", "gently carried", hard] {
            #expect(!decoy.contains(hidden), "a decoy's export held \(hidden)")
        }
        #expect(decoy.contains(bright), "the decoy's own check-in is missing")
        #expect(decoy.contains("Evening run"), "an ordinary log went missing")
    }

    // MARK: - Trends, calendar, counts, AI log

    /// The trends are the wrong journal's until the edge's own rebuild runs, so they are hidden first.
    @Test func moodTrendsNeverCrossTheDecoyEdge() async throws {
        let store = try storeWithARealJournal()
        func mood() -> String? { store.derivedSignals.first { $0.signalName == "moodTrend" }?.value }
        #expect(mood() == "needs gentleness" && store.moodNeedsGentleness)

        store.duressSessionActive = true
        #expect(mood() == nil, "the real trend showed before the rebuild")
        #expect(!store.signalDayProgress.contains { $0.signalName == "moodTrend" })
        #expect(!store.moodNeedsGentleness)
        await settle { mood() != nil }
        #expect(mood() == "insufficient data")

        store.duressSessionActive = false
        #expect(mood() == nil, "the decoy's trend showed after it ended")
        await settle { mood() != nil }
        #expect(mood() == "needs gentleness")
    }

    @Test func theDayCalendarShowsNoRealMood() throws {
        let store = try storeWithARealJournal()
        let key = try dayKey(1, from: store)
        #expect(store.calendarDays(for: [key]).first?.feeling == .hard)
        store.duressSessionActive = true
        #expect(store.calendarDays(for: [key]).first?.feeling == nil)
    }

    @Test func theStampBookCountsNoJournalMoments() throws {
        let store = try storeWithARealJournal()
        store.reconcileMilestones()
        #expect((store.visibleMilestoneCounts[.journal] ?? 0) > 0)
        let others = store.milestoneCounts.filter { $0.key != .journal }
        store.duressSessionActive = true
        #expect(store.visibleMilestoneCounts == others, "only the journal's own count goes")
        #expect((store.milestoneCounts[.journal] ?? 0) > 0, "the real count is untouched")
    }

    @Test func theAILogLeavesOutJournalCalls() {
        func entry(_ kind: String) -> AIAuditEntry {
            AIAuditEntry(timestamp: Date(), payloadKind: kind, destination: .onDeviceFoundationModels, includedFields: [])
        }
        let shown = AIAuditRow.withoutJournalCalls([entry("journal-memory-summary"), entry("recipe-extraction")])
        #expect(shown.map(\.payloadKind) == ["recipe-extraction"])
    }

    // MARK: - Tracking switches

    /// Both switches answer on screen, the surfaces stay hidden, and nothing real or stored moves.
    @Test func theTrackingSwitchesChangeNothingReal() throws {
        let store = makeTestStore()
        store.settings.periodTrackingVisible = true
        store.settings.intimacyTrackingVisible = true
        let encoder = FernletStore.makeExportJSONEncoder()
        let before = try encoder.encode(store.settings)

        store.duressSessionActive = true
        #expect(!store.shownPeriodTracking && !store.shownIntimacyTracking, "a switch read on over hidden surfaces")
        store.setPeriodTrackingVisible(true)
        store.setIntimacyTrackingVisible(true)
        #expect(store.shownPeriodTracking && store.shownIntimacyTracking)
        #expect(!store.isPeriodTrackingVisible && !store.isIntimacyTrackingVisible, "a decoy switch opened a surface")
        store.setPeriodTrackingVisible(false)
        store.setIntimacyTrackingVisible(false)
        #expect(try encoder.encode(store.settings) == before, "a decoy wrote a preference")

        store.duressSessionActive = false
        #expect(store.settings.periodTrackingVisible == true && store.settings.intimacyTrackingVisible)
        #expect(store.decoySwitches == DecoySwitches(), "a decoy's switch outlived it")
    }

    // MARK: - Progress photos

    /// The strip keeps the list it read; a list read in the other session shows nothing.
    @Test func aStripReadBeforeTheCodeShowsNothingAfterIt() {
        let record = ProgressPhotoRecord(id: UUID(), capturedAt: Date(), caption: "a real note")
        let real = ProgressPhotoSnapshot(records: [record], isDecoy: false)
        #expect(real.records(inDecoy: false) == [record])
        #expect(real.records(inDecoy: true).isEmpty, "the real dates and notes showed after the duress code")
        let decoy = ProgressPhotoSnapshot(records: [record], isDecoy: true)
        #expect(decoy.records(inDecoy: true) == [record])
        #expect(decoy.records(inDecoy: false).isEmpty, "a decoy's photo outlived it")
    }

    /// Waits for a short main-actor hop, bounded.
    private func settle(_ done: () -> Bool) async {
        for _ in 0..<200 where !done() {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}
