import Foundation
import Testing
@testable import Fernlet

/// The Move root's earned-rest line (owner, 2026-12-01): on a rest day that counts toward the day,
/// one plain line with no number, and never beside the unwell day's rest copy.
@MainActor
struct MoveEarnedRestLineTests {

    @Test func theLineShowsOnlyOnARestDayThatCounts() {
        #expect(MoveRestDayCopy.showsEarnedRestLine(restingTodayCounts: true, needsRestToday: false, runUnderWay: false))
        #expect(!MoveRestDayCopy.showsEarnedRestLine(restingTodayCounts: false, needsRestToday: false, runUnderWay: false))
    }

    @Test func theLineNeverSitsBesideTheUnwellCopy() {
        #expect(!MoveRestDayCopy.showsEarnedRestLine(restingTodayCounts: true, needsRestToday: true, runUnderWay: false))
        #expect(!MoveRestDayCopy.showsEarnedRestLine(restingTodayCounts: false, needsRestToday: true, runUnderWay: false))
    }

    @Test func theLineStaysAwayWhileAGuidedRunIsUnderWay() {
        #expect(!MoveRestDayCopy.showsEarnedRestLine(restingTodayCounts: true, needsRestToday: false, runUnderWay: true))
    }

    @Test func theLineCarriesNoNumber() {
        let line = String(localized: MoveRestDayCopy.earnedRestLine)
        #expect(!line.isEmpty)
        let hasNumber = line.contains { $0.isNumber }
        #expect(!hasNumber, "the earned-rest line shows a number: \(line)")
        #expect(!line.contains("%"), "the earned-rest line has a placeholder: \(line)")
    }

    /// In the list the "never push" test reads (`SickReadinessTests.moveRestDayCopyNeverPushes`), so
    /// a later rewording is held to the same rule as the unwell lines.
    @Test func theLineIsHeldToTheNeverPushRule() {
        let lines = MoveRestDayCopy.all.map { String(localized: $0) }
        #expect(lines.contains(String(localized: MoveRestDayCopy.earnedRestLine)))
    }
}
