// CardioLadderAppTests.swift
// FernletTests
//
// The app's half of cardio that builds up (watch plan step 5, section D, 2026-12-19): the day history it is
// read from, the line on today's workout, and which workouts are cardio and nothing else.

import Foundation
import Testing
import FernletDomainModel
import FernletFoundation
@testable import Fernlet

@MainActor
@Suite struct CardioLadderAppTests {

    private static let todayKey = "2026-12-19"

    private func day(_ key: String, _ line: String, guided: Bool = true) -> (String, FernletDay) {
        var day = FernletDay(date: key)
        day.workouts = [Workout(name: "Easy cardio", type: .cardio, exercises: line, rpe: nil, notes: "", duration: 20,
                                loggedFromGuidedSession: guided ? true : nil, intensity: .moderate,
                                cardioPartResults: [CardioPartResult(paceToken: "easy", seconds: 20 * 60)], cardioFeel: .easy)]
        return (key, day)
    }

    private func session(_ line: String, kind: SessionKind = .cardio) -> WorkoutProgram.SessionSuggestion {
        WorkoutProgram.SessionSuggestion(
            title: "Easy cardio", timeLabel: "", kind: kind,
            exercises: [PrescribedExercise(name: line, sets: 0, reps: "", role: .accessory, fromCatalog: false)],
            suggestion: WorkoutSuggestion(name: "Easy cardio", exercises: line, notes: "")
        )
    }

    // MARK: The history

    @Test func pastGuidedCardioIsReadAndTodaysIsNot() {
        let days = Dictionary(uniqueKeysWithValues: [
            day("2026-12-16", "Easy cardio - 20 min"), day("2026-12-09", "Easy cardio - 15 min"),
            day("2026-12-10", "Easy cardio - 20 min", guided: false), day(Self.todayKey, "Easy cardio - 25 min"),
            day("2026-12-20", "Easy cardio - 40 min"),
        ])
        let entries = CardioLadderHistory.entries(days: days, todayKey: Self.todayKey)
        #expect(entries.map(\.daysAgo) == [10, 3])
        #expect(entries.map(\.outcome) == [.easy, .easy])
        #expect(CardioLadderHistory.entries(days: days, todayKey: "not a day").isEmpty)
    }

    // MARK: The line on today's workout

    @Test func todaysWorkoutSaysMoreOrLessOnlyWhenTheLengthChanged() {
        let days = Dictionary(uniqueKeysWithValues: [day("2026-12-16", "Easy cardio - 20 min")])
        func change(_ session: WorkoutProgram.SessionSuggestion) -> CardioLadder.Change? {
            CardioLadderHistory.change(for: session, entries: CardioLadderHistory.entries(days: days, todayKey: Self.todayKey))
        }
        #expect(change(session("Stationary bike - 25 min easy")) == .more)
        #expect(change(session("Easy cardio - 15 min")) == .less)
        #expect(change(session("Easy cardio - 20 min")) == nil)
        #expect(change(session("Seated mobility - 15 min", kind: .mobility)) == nil)
        #expect(change(session("Easy cardio - 25 min", kind: .sport)) == nil)
        #expect(String(localized: CardioLadder.Change.more.line) == "A little more than last time")
        #expect(String(localized: CardioLadder.Change.less.line) == "A little less than last time")
    }

    // MARK: Cardio and nothing else

    private func step(
        _ name: String, sets: Int = 1, hold: Int? = nil, block: String? = nil,
        segment: Bool = false
    ) -> GuidedWorkoutRunState.Exercise {
        GuidedWorkoutRunState.Exercise(
            name: name, sets: sets, reps: "", roleRaw: "accessory", fromCatalog: !segment, restSeconds: 0, holdSeconds: hold,
            blockRaw: block ?? GuidedWorkoutRunState.BlockToken.lifting,
            segment: segment ? GuidedWorkoutRunState.Segment(paceRaw: "easy", round: nil, rounds: nil, descriptor: "Easy cardio - 20 min") : nil
        )
    }

    private func isCardioOnly(_ steps: [GuidedWorkoutRunState.Exercise]) -> Bool {
        GuidedWorkoutRunState(
            sessionID: UUID(), committedDayKey: Self.todayKey, intensityRaw: "moderate", title: "Easy cardio",
            suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: "cardio", exercises: steps
        ).isCardioOnly
    }

    @Test func aLiftMakesItMoreThanCardio() {
        typealias Block = GuidedWorkoutRunState.BlockToken
        let cardio = step("Easy cardio", hold: 1_200, block: Block.cardio, segment: true)
        #expect(isCardioOnly([cardio]))
        #expect(!isCardioOnly([]))
        #expect(!isCardioOnly([step("Bench press", sets: 3)]))
        #expect(!isCardioOnly([step("Bench press", sets: 3), cardio]))
        // A held plank or carry in the lifting part is a lift, and so is a coach's own exercise.
        #expect(!isCardioOnly([step("Plank", sets: 3, hold: 40), cardio]))
        #expect(!isCardioOnly([step("Farmer's carry", sets: 3, hold: 40), cardio]))
        #expect(!isCardioOnly([step("Coach's special", sets: 3), cardio]))
        // Activation, a warm-up, a cool-down, a stretch in any part and a line only marked done are not.
        #expect(isCardioOnly([step("Plank", sets: 2, hold: 20, block: Block.activation), cardio]))
        #expect(isCardioOnly([step("Calf stretch", hold: 30, block: Block.warmUp), cardio, step("Calf stretch", hold: 45, block: Block.coolDown)]))
        #expect(isCardioOnly([cardio, step("Calf stretch", sets: 2, hold: 30)]))
        #expect(isCardioOnly([step("Foam roll everything", sets: 0), cardio]))
    }
}
