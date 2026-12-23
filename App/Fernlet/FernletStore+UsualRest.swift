//
//  FernletStore+UsualRest.swift
//  Fernlet
//
//  "Your usual rest" (watch plan step 5, R1): the runner rests a lift for as long as the person really does,
//  once three of its last four guided workouts say the same (`WorkoutRestLearning`).
//

import SwiftUI
import FernletDomainModel
import FernletUI

/// The rests the person took between each lift's sets in their last guided workouts, and the rest each step
/// gets from them.
///
/// Only a rest Fernlet chose can change: one the person or a coach set is an override, and wins. A strength
/// check's long rests say nothing about the lift's own, so they are left out.
struct WorkoutUsualRests {
    /// Each lift's rests, by normalized name: one a workout, newest first, ``WorkoutRestLearning/window`` at most.
    private(set) var taken: [String: [Int]] = [:]

    /// Reads them off the logged days.
    init(days: [FernletDay]) {
        for day in days.sorted(by: { $0.date > $1.date }) {
            for workout in day.workouts.sorted(by: { $0.completedAt > $1.completedAt }) {
                var seen: Set<String> = []
                for result in workout.exerciseResults ?? [] {
                    guard let rest = result.restSeconds, rest > 0, result.calibrationToken == nil else { continue }
                    let lift = WorkoutExerciseCatalog.normalizedName(result.name)
                    guard seen.insert(lift).inserted, taken[lift, default: []].count < WorkoutRestLearning.window else { continue }
                    taken[lift, default: []].append(rest)
                }
            }
        }
    }

    /// The learned rest for the lift `name`, or nil to keep `recommended`.
    func learned(for name: String, recommended: Int) -> Int? {
        guard let rests = taken[WorkoutExerciseCatalog.normalizedName(name)] else { return nil }
        return WorkoutRestLearning.learned(taken: rests, recommended: recommended)
    }

    /// The learned rest for a planned lift; nil for one whose rest was set, and for one learned nothing about.
    /// Only a working lift: the same move as activation work rests far less, and was never timed.
    func learned(for step: PrescribedExercise, goal: GoalType) -> Int? {
        guard step.restSecondsOverride == nil, step.block == .lifting, step.holdSeconds == nil else { return nil }
        return learned(for: step.name, recommended: WorkoutSessionTime.restSeconds(for: step, goal: goal))
    }

    /// Puts the learned rest on a run's step, and on the usual sets a strength check falls back to.
    func apply(to run: inout GuidedWorkoutRunState.Exercise, for step: PrescribedExercise, goal: GoalType) {
        if let rest = learned(for: step, goal: goal) {
            run.restSeconds = rest
            run.restIsLearned = true
        }
        let recommended = WorkoutRestGuidance.restSeconds(forExerciseNamed: step.name, role: step.role, goal: goal)
        if run.tracking?.usual?.restSeconds == recommended, let rest = learned(for: step.name, recommended: recommended) {
            run.tracking?.usual?.restSeconds = rest
            run.tracking?.usual?.restIsLearned = true
        }
    }
}

extension FernletStore {
    /// The rests the person took in their guided workouts so far.
    func usualRests() -> WorkoutUsualRests {
        WorkoutUsualRests(days: Array(loadDays().values))
    }
}

/// "Your usual rest" under the rest timer: only on a rest Fernlet learned, so a rest that changed by itself
/// does not look like a mistake.
struct GuidedUsualRestLine: View {
    /// The step being rested from (`GuidedWorkoutRunState.restedLift`).
    let exercise: GuidedWorkoutRunState.Exercise?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if exercise?.restIsLearned == true {
            Text("Your usual rest", comment: "Guided workout: the small line under the rest timer when Fernlet learned this rest from how long the person really rests.")
                .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.body)
                .foregroundStyle(look?.dim ?? Color.slate)
                .multilineTextAlignment(.center)
                .fernletWrappingText()
                .accessibilityIdentifier("workout.guided.usualRest")
        }
    }
}
