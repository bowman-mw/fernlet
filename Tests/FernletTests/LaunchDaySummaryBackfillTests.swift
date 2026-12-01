import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// Opening Fernlet no longer waits on day-summary model calls (state-machine map 2026-11-30,
/// `launch-ai#0`).
///
/// `prepare()` used to await the day-summary backfill and then the companion thought before the
/// launch screen went, and the per-run cap counted only successful summaries, so a run whose calls
/// failed or were rejected went on until the gate hit sleepy (30 calls), one call after another.
/// Owner's pick (2026-11-30): summaries are written in the background after launch, at most 10 tries
/// a run with failures counted; the companion thought waits at most 3 seconds, then the non-AI line.
@MainActor
struct LaunchDaySummaryBackfillTests {
    private static let loggedDay = FernletDay(date: "2026-11-01")
    private static func keys(_ count: Int) -> [String] {
        (1...count).map { String(format: "2026-10-%02d", $0) }
    }

    /// Every try counts, whether the model answers or not, so failing calls stop at the cap.
    @Test func failedTriesCountTowardTheCap() async {
        var calls = 0
        var stored: [String] = []
        let tries = await LaunchPreparationService.runDaySummaryBackfill(
            dayKeys: Self.keys(25),
            cap: LaunchPreparationService.daySummaryBackfillPerRunCap,
            dayNeedingSummary: { _ in Self.loggedDay },
            shouldStop: { false },
            mayStore: { true },
            summarize: { _ in calls += 1; return nil },
            store: { _, key in stored.append(key) }
        )
        #expect(LaunchPreparationService.daySummaryBackfillPerRunCap == 10)
        #expect(tries == 10)
        #expect(calls == 10)
        #expect(stored.isEmpty)
    }

    /// Successful tries are stored, most recent order preserved, and also stop at the cap.
    @Test func successesAreStoredUpToTheCap() async {
        var stored: [String] = []
        let keys = Self.keys(12)
        await LaunchPreparationService.runDaySummaryBackfill(
            dayKeys: keys, cap: 10,
            dayNeedingSummary: { _ in Self.loggedDay },
            shouldStop: { false },
            mayStore: { true },
            summarize: { _ in "A calm day." },
            store: { _, key in stored.append(key) }
        )
        #expect(stored == Array(keys.prefix(10)))
    }

    /// A day that needs no summary (already has one, or nothing logged) is skipped without a try.
    @Test func skippedDaysCostNoTry() async {
        var calls = 0
        let keys = Self.keys(20)
        let tries = await LaunchPreparationService.runDaySummaryBackfill(
            dayKeys: keys, cap: 10,
            dayNeedingSummary: { key in keys.firstIndex(of: key).map { $0.isMultiple(of: 2) } == true ? Self.loggedDay : nil },
            shouldStop: { false },
            mayStore: { true },
            summarize: { _ in calls += 1; return nil },
            store: { _, _ in }
        )
        #expect(tries == 10)
        #expect(calls == 10)
    }

    /// Once the gate would not dispatch (or a decoy or a wipe began), no further try is made.
    @Test func stopsBeforeATryOnceItShouldStop() async {
        var calls = 0
        let tries = await LaunchPreparationService.runDaySummaryBackfill(
            dayKeys: Self.keys(10), cap: 10,
            dayNeedingSummary: { _ in Self.loggedDay },
            shouldStop: { calls >= 3 },
            mayStore: { true },
            summarize: { _ in calls += 1; return "A calm day." },
            store: { _, _ in }
        )
        #expect(tries == 3)
    }

    /// An answer that comes back after a wipe or a decoy began is dropped, and the run ends.
    @Test func anAnswerAfterAWipeIsNotStored() async {
        var stored: [String] = []
        var wiped = false
        let tries = await LaunchPreparationService.runDaySummaryBackfill(
            dayKeys: Self.keys(5), cap: 10,
            dayNeedingSummary: { _ in Self.loggedDay },
            shouldStop: { false },
            mayStore: { !wiped },
            summarize: { _ in wiped = true; return "A calm day." },
            store: { _, key in stored.append(key) }
        )
        #expect(tries == 1)
        #expect(stored.isEmpty)
    }

    @Test func companionThoughtWaitsAtMostThreeSeconds() {
        #expect(LaunchPreparationService.companionThoughtBudget == .seconds(3))
    }

    /// The launch screen's `prepare` no longer awaits the backfill: it starts after `isDone`.
    @Test func prepareDoesNotAwaitTheBackfill() throws {
        let source = try RepoRoot.source("App/Fernlet/LaunchPreparationService.swift")
        let prepareStart = try #require(source.range(of: "func prepare(store: FernletStore) async {"))
        let prepareEnd = try #require(source.range(of: "// MARK: - Photowall", range: prepareStart.upperBound..<source.endIndex))
        let body = String(source[prepareStart.upperBound..<prepareEnd.lowerBound])
        #expect(!body.contains("await backfillDaySummaries"))
        let done = try #require(body.range(of: "isDone = true"))
        #expect(body[done.upperBound...].contains("startDaySummaryBackfill(for: store)"))
    }
}
