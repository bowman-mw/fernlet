import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// Past days' scores are saved in the background after launch, with no AI (2026-12-12).
///
/// The rows were minted beside the AI day summaries until those ended, and the cycle trends, the data
/// export and the trainer export read them, so the pass outlived the summaries. It keeps their launch
/// rule (state-machine map 2026-11-30, `launch-ai#0`): the launch screen never waits on it, and a run
/// is capped.
@MainActor
struct LaunchDayScoreBackfillTests {
    private static func keys(_ count: Int) -> [String] {
        (1...count).map { String(format: "2026-10-%02d", $0) }
    }

    /// Days are saved in the order given, and stop at the cap.
    @Test func daysAreSavedUpToTheCap() async {
        var saved: [String] = []
        let keys = Self.keys(25)
        let count = await LaunchPreparationService.runDayScoreBackfill(
            dayKeys: keys, cap: LaunchPreparationService.dayScoreBackfillPerRunCap,
            needsScore: { _ in true }, shouldStop: { false }, record: { saved.append($0) }
        )
        #expect(LaunchPreparationService.dayScoreBackfillPerRunCap == 10)
        #expect(count == 10)
        #expect(saved == Array(keys.prefix(10)))
    }

    /// A day that needs no score (it has one, or nothing was logged) is skipped and costs nothing.
    @Test func skippedDaysDoNotCountTowardTheCap() async {
        var saved: [String] = []
        let keys = Self.keys(20)
        await LaunchPreparationService.runDayScoreBackfill(
            dayKeys: keys, cap: 10,
            needsScore: { $0 > "2026-10-10" }, shouldStop: { false }, record: { saved.append($0) }
        )
        #expect(saved == Array(keys.suffix(10)))
    }

    /// Once a decoy or a wipe has begun, no further day is saved.
    @Test func stopsOnceItShouldStop() async {
        var saved: [String] = []
        await LaunchPreparationService.runDayScoreBackfill(
            dayKeys: Self.keys(10), cap: 10,
            needsScore: { _ in true }, shouldStop: { saved.count >= 3 }, record: { saved.append($0) }
        )
        #expect(saved.count == 3)
    }

    @Test func companionThoughtWaitsAtMostThreeSeconds() {
        #expect(LaunchPreparationService.companionThoughtBudget == .seconds(3))
    }

    /// The launch screen's `prepare` does not await the pass: it starts after `isDone`. Nor does
    /// anything in the launch pipeline ask a model for a day summary any more.
    @Test func prepareDoesNotAwaitThePass() throws {
        let source = try RepoRoot.source("App/Fernlet/LaunchPreparationService.swift")
        let prepareStart = try #require(source.range(of: "func prepare(store: FernletStore) async {"))
        let prepareEnd = try #require(source.range(of: "// MARK: - Photowall", range: prepareStart.upperBound..<source.endIndex))
        let body = String(source[prepareStart.upperBound..<prepareEnd.lowerBound])
        let done = try #require(body.range(of: "isDone = true"))
        #expect(!body[..<done.lowerBound].contains("backfillDayScores"))
        #expect(body[done.upperBound...].contains("startDayScoreBackfill(for: store)"))
        #expect(body[done.upperBound...].contains("store.removeRetiredDaySummaryFile()"))
        #expect(source.components(separatedBy: "LanguageModelSession(").count - 1 == 1, "only the companion thought asks the model")
    }
}
