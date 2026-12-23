// GuidedUsualRestTests.swift
// FernletTests
//
// "Your usual rest" (watch plan step 5, R1): the runner gives a lift the rest the person really takes, unless
// someone set one.

import Foundation
import Testing
import FernletDomainModel
import FernletFoundation
@testable import Fernlet

@MainActor
@Suite(.serialized) struct GuidedUsualRestTests {
    private let lift = "Bench press"

    private func workout(_ results: [ExerciseResult]) -> Workout {
        Workout(name: "Push", type: .upper, exercises: "", rpe: nil, notes: "", duration: nil,
                loggedFromGuidedSession: true, intensity: .moderate, exerciseResults: results)
    }

    private func result(rest: Int?, check: CalibrationStep? = nil) -> ExerciseResult {
        ExerciseResult(name: lift, prescribedSets: 3, targetReps: 8, calibration: check, restSeconds: rest)
    }

    private func step(override: Int? = nil, block: SessionBlock = .lifting) -> PrescribedExercise {
        PrescribedExercise(name: lift, sets: 3, reps: "8", role: .main, fromCatalog: true, restSecondsOverride: override, block: block)
    }

    private func session(_ step: PrescribedExercise) -> WorkoutProgram.SessionSuggestion {
        WorkoutProgram.SessionSuggestion(title: "Push", timeLabel: "", kind: .strength, exercises: [step],
                                         suggestion: WorkoutSuggestion(name: "Push", exercises: step.line, notes: ""))
    }

    /// The recommended rest for the lift under `goal`.
    private func recommended(_ goal: GoalType) -> Int {
        WorkoutRestGuidance.restSeconds(forExerciseNamed: lift, role: .main, goal: goal)
    }

    /// A store whose last three days each rested `rest` seconds.
    private func store(resting rest: (FernletStore) -> Int) -> FernletStore {
        let store = makeTestStore()
        let seconds = rest(store)
        for daysAgo in 1...3 {
            let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
            store.addWorkout(workout([result(rest: seconds)]), date: FernletDate.dayKey(for: date))
        }
        return store
    }

    @Test func theNewestFourWorkoutsAreReadOneRestEach() {
        let days = (1...6).map { FernletDay(date: "2026-12-0\($0)", workouts: [workout([result(rest: 60 + $0), result(rest: 200)])]) }
        let key = WorkoutExerciseCatalog.normalizedName(lift)
        #expect(WorkoutUsualRests(days: days.shuffled()).taken[key] == [66, 65, 64, 63])
        let others = FernletDay(date: "2026-12-09", workouts: [workout([result(rest: nil), result(rest: 240, check: .ramp)])])
        #expect(WorkoutUsualRests(days: [others]).taken.isEmpty, "no rest timed, and a strength check's own")
    }

    @Test func aRunRestsAsLongAsThePersonDoes() throws {
        let store = store { min(self.recommended($0.settings.selectedGoal) + 45, WorkoutRestGuidance.maximumSeconds) }
        let usual = min(recommended(store.settings.selectedGoal) + 45, WorkoutRestGuidance.maximumSeconds)
        let run = try #require(store.guidedRunExercises(for: session(step())).first)
        #expect(run.restSeconds == usual && run.restIsLearned == true)
    }

    @Test func aRestSomeoneSetWins() throws {
        let store = store { min(self.recommended($0.settings.selectedGoal) + 45, WorkoutRestGuidance.maximumSeconds) }
        let run = try #require(store.guidedRunExercises(for: session(step(override: 75))).first)
        #expect(run.restSeconds == 75 && run.restIsLearned == nil)
    }

    @Test func theRecommendedRestStandsWithNothingLearned() throws {
        let store = store { self.recommended($0.settings.selectedGoal) + 10 }
        let run = try #require(store.guidedRunExercises(for: session(step())).first)
        #expect(run.restSeconds == recommended(store.settings.selectedGoal) && run.restIsLearned == nil)
    }

    @Test func theSameMoveAsActivationWorkKeepsItsShortRest() {
        let days = (1...3).map { FernletDay(date: "2026-12-0\($0)", workouts: [workout([result(rest: 290)])]) }
        let rests = WorkoutUsualRests(days: days)
        #expect(rests.learned(for: step(block: .activation), goal: .wellness) == nil)
        #expect(rests.learned(for: step(), goal: .wellness) == 290)
    }

    /// "Not now" on a strength check brings back the lift's usual sets: their rest is the learned one too.
    @Test func theUsualSetsBehindACheckRestTheSame() throws {
        let goal = GoalType.wellness
        let days = (1...3).map { FernletDay(date: "2026-12-0\($0)", workouts: [workout([result(rest: 290)])]) }
        var run = GuidedWorkoutRunState.Exercise(name: lift, sets: 1, reps: "5", roleRaw: "main", fromCatalog: true, restSeconds: 300)
        run.tracking = GuidedWorkoutRunState.Tracking(
            targetReps: 5, askReasonOnOverride: false, calibrationRaw: "test", easierSession: false, compoundsBefore: 0
        )
        run.tracking?.usual = GuidedWorkoutRunState.Tracking.UsualSets(sets: 3, reps: 8, restSeconds: recommended(goal))
        WorkoutUsualRests(days: days).apply(to: &run, for: step(override: 300), goal: goal)
        #expect(run.restSeconds == 300 && run.restIsLearned == nil, "the check keeps its own")
        #expect(run.tracking?.usual?.restSeconds == 290 && run.tracking?.usual?.restIsLearned == true)
    }

    @Test func aRunFromBeforeDecodesWithoutTheFlag() throws {
        let old = GuidedWorkoutRunState.Exercise(name: lift, sets: 3, reps: "8", roleRaw: "main", fromCatalog: true, restSeconds: 90)
        let data = try JSONEncoder().encode(old)
        #expect(!String(decoding: data, as: UTF8.self).contains("restIsLearned"))
        #expect(try JSONDecoder().decode(GuidedWorkoutRunState.Exercise.self, from: data).restIsLearned == nil)
    }
}
