//
//  WorkoutLearningRulesTests.swift
//  FernletTests
//
//  The rules a guided workout learns by (watch plan step 5): a lift's usual rest, a higher maximum heart rate
//  from cardio, and when a high heart rate while lifting says to ease off.
//

import Foundation
import Testing
import FernletDomainModel

private let now = Date(timeIntervalSince1970: 1_797_000_000)
private let day: TimeInterval = 86_400

@Suite struct WorkoutRestLearningTests {
    @Test(arguments: [
        ([120, 118, 90, 135], 120), // three of four longer: their middle
        ([60, 62, 120, 58, 300, 300], 60), // shorter, and only the newest four are read
        ([400, 420, 390], 300), // never past the runner's own limit
        ([5, 5, 5], 20)
    ])
    func aRestMovedOftenEnoughIsLearned(taken: [Int], learned: Int) {
        #expect(WorkoutRestLearning.learned(taken: taken, recommended: 90) == learned)
    }

    @Test(arguments: [
        [], [0, 0, 0, 0], [180, 180],
        [120, 90, 90, 135], // two of four
        [104, 104, 104], // 14 seconds is no move
        [120, 60, 120, 60], // no one direction
        [90, 91, 89, 120] // back near the recommendation: it is undone
    ])
    func theRecommendedRestStays(taken: [Int]) {
        #expect(WorkoutRestLearning.learned(taken: taken, recommended: 90) == nil)
    }
}

@Suite struct MaxHeartRateLearningTests {
    private func seen(_ daysAgo: Double, _ bpm: Int, held: Int = 20, maximum: Int = 180) -> CardioHeartRateEvidence {
        CardioHeartRateEvidence(date: now.addingTimeInterval(-daysAgo * day), highestSustainedBPM: bpm,
                                sustainedSeconds: held, effectiveMaximum: maximum, source: .phone)
    }

    private func candidate(_ evidence: [CardioHeartRateEvidence], current: Int = 180, after: Date? = nil) -> Int? {
        MaxHeartRateLearning.candidate(from: evidence, current: current, after: after, now: now)
    }

    @Test func threeDaysGiveTheLowerOfTheHighestAgreeingPair() {
        #expect(candidate([seen(1, 190), seen(3, 186), seen(9, 200)]) == 186)
        #expect(candidate([seen(9, 182), seen(1, 190), seen(3, 186)]) == 186, "in any order")
    }

    @Test func lessThanThatRaisesNothing() {
        #expect(candidate([]) == nil)
        #expect(candidate([seen(1, 190), seen(3, 186)]) == nil, "two days")
        #expect(candidate([seen(1, 190), seen(1, 188), seen(3, 186)]) == nil, "one day counts once")
        #expect(candidate([seen(1, 184), seen(3, 195), seen(9, 206)]) == nil, "no two agree")
        #expect(candidate([seen(1, 190), seen(3, 186), seen(200, 188)]) == nil, "too old")
        #expect(candidate([seen(1, 190), seen(3, 186), seen(-2, 188)]) == nil, "a day that has not been")
        #expect(candidate([seen(1, 190), seen(3, 186), seen(5, 188, held: 14)]) == nil, "not held long enough")
        #expect(candidate([seen(1, 225), seen(3, 224), seen(5, 223)]) == nil, "not believable")
    }

    @Test func itNeverLowersTheMaximumInUse() {
        #expect(candidate([seen(1, 190), seen(3, 186), seen(5, 184)], current: 185) == nil)
        #expect(candidate([seen(1, 190), seen(3, 188), seen(5, 186)], current: 185) == 188)
    }

    /// Undo and Reset must stick: the same days cannot raise it again.
    @Test func whatCameBeforeAnUndoIsNotCounted() {
        let days = [seen(1, 190), seen(3, 186), seen(5, 188)]
        #expect(candidate(days) == 188)
        #expect(candidate(days, after: now.addingTimeInterval(-2 * day)) == nil)
    }

    @Test func theEvidenceKeptIsBoundedAndCounts() {
        let many = (1...90).map { seen(Double($0), 190) }
        let kept = MaxHeartRateLearning.keeping(many, adding: seen(0, 191), now: now)
        #expect(kept.count == MaxHeartRateLearning.maxKept && kept.first?.highestSustainedBPM == 191)
        #expect(MaxHeartRateLearning.keeping([seen(200, 190)], adding: seen(0, 170), now: now).isEmpty)
    }

    /// An interval session has many parts: the day keeps its highest only, so a few busy days never push out
    /// the others.
    @Test func eachDayKeepsItsHighest() {
        let once = MaxHeartRateLearning.keeping([seen(3, 188)], adding: seen(3, 192), now: now)
        #expect(once == [seen(3, 192)])
        #expect(MaxHeartRateLearning.keeping(once, adding: seen(3, 186), now: now) == once)
    }

    @Test func whatWasLearnedOnlyRisesUntilThePersonGoesBack() {
        var learned = LearnedMaxHeartRate()
        #expect(learned.isEmpty)
        for one in [seen(1, 190), seen(3, 186), seen(5, 188)] { learned.add(one, now: now) }
        #expect(learned.candidate(current: 180, now: now) == 188)
        #expect(learned.learned == nil, "what was seen raises nothing by itself")

        learned.raise(to: 188)
        learned.raise(to: 184)
        learned.raise(to: 230)
        #expect(learned.learned == 188)

        learned.goBack(to: nil, at: now)
        #expect(learned.learned == nil && learned.evidence.isEmpty)
        // A watch can hand in an older day later: it still does not count.
        for one in [seen(1, 190), seen(3, 186), seen(5, 188)] { learned.add(one, now: now) }
        #expect(learned.evidence.isEmpty && learned.candidate(current: 180, now: now) == nil)
        #expect(!learned.isEmpty, "the moment they went back is kept")
    }

    /// One maximum everywhere: the typed one, else the higher of the estimate and the learned one.
    @Test(arguments: [
        (nil, 190, 190), (nil, 170, 180), (nil, nil, 180), (nil, 900, 180), (175, 190, 175), (195, nil, 195), (90, 190, 190)
    ] as [(Int?, Int?, Double)])
    func zonesStandOnOneMaximum(typed: Int?, learned: Int?, expected: Double) {
        let zones = HeartRateZones(age: 40, ownMaximum: typed, learnedMaximum: learned)
        #expect(abs(zones.maximumHeartRate - expected) < 1e-9)
        #expect(zones.isOwnMaximum == (typed.map { HeartRateZones.ownMaximumRange.contains($0) } ?? false))
    }

    @Test func aRateCountsOnceHeldFifteenSeconds() {
        var held = SustainedHeartRate()
        for second in 0...14 { held.add(bpm: 190, at: now.addingTimeInterval(Double(second))) }
        #expect(held.highest == nil)
        held.add(bpm: 188, at: now.addingTimeInterval(15))
        #expect(held.highest == 188, "the lowest of the stretch")
        held.add(bpm: 210, at: now.addingTimeInterval(16))
        #expect(held.highest == 188, "a spike is not held")
    }

    @Test func aGapStartsOverAndNonsenseIsIgnored() {
        var held = SustainedHeartRate()
        held.add(bpm: 200, at: now)
        held.add(bpm: 200, at: now.addingTimeInterval(20))
        #expect(held.highest == nil, "two peaks apart are not one effort")
        held.add(bpm: 900, at: now.addingTimeInterval(25))
        held.add(bpm: 10, at: now.addingTimeInterval(22))
        held.add(bpm: 201, at: now.addingTimeInterval(28))
        held.add(bpm: 202, at: now.addingTimeInterval(36))
        #expect(held.highest == 200)
    }
}

@Suite struct LiftHeartRateEasingTests {
    /// Readings every 5 seconds through a set of `seconds`.
    private func set(_ easing: inout LiftHeartRateEasing, _ lift: String, bpm: Int, seconds: Int, from start: Date) {
        for second in stride(from: 0, through: seconds, by: 5) {
            easing.reading(bpm, at: start.addingTimeInterval(Double(second)), maximum: 180, inSetOf: lift)
        }
        easing.setEnded()
    }

    @Test func oneHardSetSaysNothing() {
        var easing = LiftHeartRateEasing()
        set(&easing, "Squat", bpm: 165, seconds: 120, from: now)
        #expect(easing.signs == 1 && !easing.suggestsEasing && easing.hotLifts.isEmpty)
    }

    @Test func twoSignsSuggestEasingAndNameTheLifts() {
        var easing = LiftHeartRateEasing()
        set(&easing, "Squat", bpm: 165, seconds: 60, from: now)
        easing.restReading(150, at: now.addingTimeInterval(70))
        easing.restEnded(at: now.addingTimeInterval(72), maximum: 180, afterSetOf: "Squat")
        #expect(easing.suggestsEasing && easing.hotLifts == ["Squat"])
        set(&easing, "Row", bpm: 170, seconds: 40, from: now.addingTimeInterval(80))
        #expect(easing.hotLifts == ["Squat", "Row"])
    }

    @Test func belowTheMarksOrTooShortIsNoSign() {
        var easing = LiftHeartRateEasing()
        set(&easing, "Row", bpm: 161, seconds: 60, from: now)
        set(&easing, "Row", bpm: 165, seconds: 25, from: now.addingTimeInterval(100))
        easing.restReading(120, at: now.addingTimeInterval(140))
        easing.restEnded(at: now.addingTimeInterval(141), maximum: 180, afterSetOf: "Row")
        #expect(easing.signs == 0)
    }

    @Test func aGapOrAnOldReadingIsNoSign() {
        var easing = LiftHeartRateEasing()
        easing.reading(170, at: now, maximum: 180, inSetOf: "Row")
        easing.reading(170, at: now.addingTimeInterval(40), maximum: 180, inSetOf: "Row")
        easing.setEnded()
        easing.restReading(150, at: now.addingTimeInterval(50))
        easing.restEnded(at: now.addingTimeInterval(80), maximum: 180, afterSetOf: "Row")
        easing.restEnded(at: now.addingTimeInterval(51), maximum: 0, afterSetOf: "Row")
        #expect(easing.signs == 0)
    }
}
