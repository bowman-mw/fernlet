// WorkoutLastRepTests.swift
// FernletTests
//
// "How was the last rep?" (owner, 2026-12-22): what is stored and what older data reads as, how two sessions compare,
// and what a miss that got further does to the plan.

import Foundation
import Testing
@testable import FernletDomainModel
@testable import Fernlet

@Suite struct WorkoutLastRepTests {
    private func result(_ note: LastRepNote? = nil, reps: [Int]? = [6, 6, 6]) -> ExerciseResult {
        ExerciseResult(name: "Bench press", prescribedSets: 3, targetReps: 6, selectedWeight: 40, unit: .lb, actualReps: reps, lastRep: note)
    }

    private func sets(_ reps: [Int], _ weights: [Double]?, _ note: LastRepNote?, unit: LoadUnit = .lb) throws -> LastRepSession {
        try #require(LastRepSession(reps: reps, weights: weights, unit: unit, note: note))
    }

    /// Every set at 40 lb.
    private func sets(_ reps: [Int], _ note: LastRepNote?) throws -> LastRepSession {
        try sets(reps, reps.map { _ in 40 }, note)
    }

    // MARK: Stored

    /// The tokens are in people's records: a rename loses their answers.
    @Test func theTokensAreFrozen() {
        #expect(LastRepNote.allCases.map(\.rawValue)
            == ["easy", "clean", "slow", "missed", "missedBarely", "missedHalfway", "missedAlmost"])
        #expect(LastRepNote.allCases.map(\.effort) == [.easy, .good, .tough, .tough, .tough, .tough, .tough])
    }

    @Test func aNoteIsKeptWithItsEffortAndAnOldRecordHasNone() throws {
        let data = try JSONEncoder().encode(result(.missedHalfway))
        let back = try JSONDecoder().decode(ExerciseResult.self, from: data)
        #expect(back.lastRep == .missedHalfway && back.effort == .tough)

        let old = Data(#"{"name":"Bench press","prescribedSets":3,"targetReps":6,"effortToken":"good"}"#.utf8)
        let before = try JSONDecoder().decode(ExerciseResult.self, from: old)
        #expect(before.lastRep == nil && before.effort == .good && before.shownLastRep == .clean)
        let again = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(before)) as? [String: Any])
        #expect(again["lastRepToken"] == nil, "an old record gained a key")
    }

    @Test func anUnknownNoteIsKeptAndALaterEffortWins() throws {
        var newer = result(.slow)
        newer.lastRepToken = "grindy"
        let kept = try JSONDecoder().decode(ExerciseResult.self, from: JSONEncoder().encode(newer))
        #expect(kept.lastRepToken == "grindy" && kept.lastRep == nil && kept.effort == .tough)

        var editedByAnOlderBuild = result(.missedAlmost)
        editedByAnOlderBuild.effortToken = ExerciseEffort.easy.rawValue
        #expect(editedByAnOlderBuild.lastRep == nil && editedByAnOlderBuild.shownLastRep == .easy)
    }

    @Test func clearingTakesBothAndTheLastSetIsPutRightAlone() {
        var lift = result(.easy)
        lift.answerLastRep(nil)
        #expect(lift.lastRepToken == nil && lift.effortToken == nil)
        lift.recordLastSet(reps: 4)
        #expect(lift.repsPerSet == [6, 6, 4])
    }

    // MARK: Compared

    @Test func theSameSetsWithABetterLastRepAreProgress() throws {
        let slow = try sets([6, 6, 6], .slow)
        #expect(LastRepComparison(try sets([6, 6, 6], .clean), since: slow) == .cleaner)
        #expect(LastRepComparison(try sets([6, 6, 6], .easy), since: slow) == .easier)
        #expect(LastRepComparison(try sets([6, 6, 6], .easy), since: try sets([6, 6, 6], .clean)) == .easier)
        let missed = try sets([6, 6, 6], .missedBarely)
        #expect(LastRepComparison(try sets([6, 6, 6], .missedHalfway), since: missed) == .gotFurther(rep: 7))
        #expect(LastRepComparison(try sets([6, 6, 7], .missedBarely), since: missed) == .gotRep(7))
    }

    /// Nothing is said when it went no better, or when neither answer is clearly the better one.
    @Test func noBetterOrUnclearIsNeverProgress() throws {
        let pairs: [(LastRepNote, LastRepNote)] = [
            (.clean, .slow), (.easy, .clean), (.easy, .easy), (.slow, .missedAlmost), (.missedAlmost, .slow),
            (.missedHalfway, .missedBarely), (.missedHalfway, .missedHalfway), (.missed, .missedAlmost), (.missedBarely, .missed)
        ]
        for (before, now) in pairs {
            #expect(LastRepComparison(try sets([6, 6, 6], now), since: try sets([6, 6, 6], before)) == .notBetter, "\(before) then \(now)")
        }
        #expect(LastRepComparison(try sets([5, 6, 7], .clean), since: try sets([6, 6, 6], .missed)) == .notBetter, "an earlier set fell short")
        #expect(LastRepComparison(try sets([6, 6, 5], .easy), since: try sets([6, 6, 6], .slow)) == .notBetter)
    }

    @Test func otherWorkIsNotCompared() throws {
        let before = try sets([6, 6, 6], .slow)
        #expect(LastRepComparison(try sets([6, 6, 6], [45, 45, 45], .easy), since: before) == .nothingToCompare)
        #expect(LastRepComparison(try sets([6, 6], [40, 40], .easy), since: before) == .nothingToCompare)
        #expect(LastRepComparison(try sets([6, 6, 6], nil, .easy), since: before) == .nothingToCompare)
        #expect(LastRepComparison(try sets([6, 6, 6], .easy), since: nil) == .nothingToCompare)
        #expect(LastRepComparison(try sets([6, 6, 6], .easy), since: try sets([6, 6, 6], nil)) == .nothingToCompare)
        let kilos = LoadUnit.kg.converted(40, from: .lb)
        #expect(LastRepComparison(try sets([6, 6, 6], [kilos, kilos, kilos], .clean, unit: .kg), since: before) == .cleaner)
        #expect(LastRepComparison(try sets([6, 6, 6], nil, .clean), since: try sets([6, 6, 6], nil, .slow)) == .cleaner)
    }

    // MARK: Said

    @Test func theLinesReadAsApproved() throws {
        func line(_ resource: LocalizedStringResource?) -> String? {
            resource.map { var english = $0; english.locale = Locale(identifier: "en_US"); return String(localized: english) }
        }
        let halfway = try sets([6, 6, 6], .missedHalfway)
        #expect(line(LastRepWords.lastTime(halfway, perHand: false)) == "Last time: 40 lb × 6, rep 7 got halfway")
        #expect(line(LastRepWords.lastTime(try sets([6, 6, 6], .slow), perHand: false)) == "Last time: 40 lb × 6, last rep slow")
        #expect(LastRepWords.lastTime(try sets([6, 6, 6], nil), perHand: false) == nil)
        #expect(line(LastRepWords.remark(try sets([6, 6, 6], .clean), since: try sets([6, 6, 6], .slow), perHand: false))
            == "Same 40 lb × 6, with a cleaner last rep. That's progress.")
        #expect(line(LastRepWords.remark(halfway, since: try sets([6, 6, 6], .missedBarely), perHand: false))
            == "Rep 7 got further than last time. That's progress.")
        #expect(line(LastRepWords.remark(halfway, since: nil, perHand: false)) == "Rep 7 got halfway. Something to aim past next time.")
        #expect(LastRepWords.remark(try sets([6, 6, 6], .slow), since: try sets([6, 6, 6], .clean), perHand: false) == nil)
        #expect(LastRepWords.remark(try sets([6, 6, 6], .easy), since: nil, perHand: false) == nil)
    }
}

/// What the note does to the plan: only ever holds a load, never raises one.
@Suite struct LastRepPlanTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func exposure(_ day: Int, _ reps: [Int], _ note: LastRepNote? = nil, effort: ExerciseEffort? = nil) -> LiftExposure {
        LiftExposure(date: start.addingTimeInterval(Double(day) * 86_400), weight: 135, unit: .lb, targetReps: 8, repsPerSet: reps,
                     effort: note?.effort ?? effort, rangeLow: 125, rangeHigh: 145, structured: true, lastRep: note)
    }

    private func plan(_ history: [LiftExposure]) -> LiftPlan {
        WorkoutLoadEngine.plan(WorkoutLoadEngine.LiftInputs(
            scheme: RepScheme(low: 8, high: 12), baseSets: 3, exposures: history, equipment: .barbell,
            isLowerBody: false, defaultUnit: .lb, today: start.addingTimeInterval(30 * 86_400), tier: .beginner
        ))
    }

    @Test func aMissThatGotFurtherHoldsAndIsNotCounted() {
        let barely = exposure(24, [8, 8, 6], .missedBarely)
        let further = exposure(28, [8, 8, 6], .missedHalfway)
        #expect(plan([barely, further]).change == .same)
        #expect(plan([barely, further]).prescription?.suggested == 135)
        #expect(WorkoutLoadEngine.trailingMisses([barely, further]) == 1)
        #expect(plan([exposure(24, [8, 8, 6]), exposure(28, [8, 8, 7])]).change == .same, "one more rep is further too")
    }

    @Test func theSameMissAgainStillCounts() {
        let again = [exposure(24, [8, 8, 6], .missedHalfway), exposure(28, [8, 8, 6], .missedHalfway)]
        #expect(WorkoutLoadEngine.trailingMisses(again) == 2)
        #expect(plan(again).change != .same)
        let unsaid = [exposure(24, [8, 8, 6], .missed), exposure(28, [8, 8, 6], .missedAlmost)]
        #expect(WorkoutLoadEngine.trailingMisses(unsaid) == 2, "no reach to compare with")
        let shuffled = [exposure(24, [8, 7, 6], .missedBarely), exposure(28, [8, 6, 7], .missedAlmost)]
        #expect(WorkoutLoadEngine.trailingMisses(shuffled) == 2, "other reps")
    }

    /// The same session with a note plans exactly as with the effort the note counts as.
    @Test func aNoteNeverAsksForMoreThanItsEffort() {
        for reps in [[8, 8, 8], [8, 8, 6]] {
            for note in LastRepNote.allCases {
                let before = exposure(24, [8, 8, 8], effort: .easy)
                let noted = plan([before, exposure(28, reps, note)]), plain = plan([before, exposure(28, reps, effort: note.effort)])
                #expect(noted.prescription?.suggested == plain.prescription?.suggested && noted.reps == plain.reps, "\(note) \(reps)")
            }
        }
    }
}
