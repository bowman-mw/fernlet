// HouseholdGymPlanUse.swift
// Fernlet
//
// Whether a plan's sessions use what went from the home gym (household step 3d). Pure: two lists, the place and the sessions.
//
// USED means that the plan counted on it: an exercise could be done with the list as it was and can't now, or a weight it
// prescribes could be made of what was there and can't now. Something gone that the plan never touched asks nothing.

import FernletDomainModel
import FernletHousehold
import Foundation

/// What of the home gym some sessions use.
nonisolated struct HouseholdGymPlanUse {
    private let changes: HouseholdGymChanges
    private let before: WorkoutLocation
    private let now: WorkoutLocation

    /// Compares the household's list as it was `before` with `now`, both at `place`. `unit` is the person's.
    init(before: HouseholdGymList, now: HouseholdGymList, at place: WorkoutLocation, unit: LoadUnit) {
        changes = HouseholdGymList.changes(from: before, to: now)
        self.before = before.applied(to: place, unit: unit)
        self.now = now.applied(to: place, unit: unit)
    }

    /// What is gone and used by `sessions`, in the order things are listed in.
    func gone(from sessions: [WorkoutProgram.SessionSuggestion]) -> [HouseholdGymThing] {
        guard !changes.removed.isEmpty || !changes.changed.isEmpty else { return [] }
        var gone: Set<HouseholdGymThing> = []
        // R2: both bounded by one day's plan.
        for session in sessions.prefix(GuidedPlanRecord.maxSessions) {
            for step in session.exercises.prefix(GuidedPlanRecord.maxSteps) where step.fromCatalog {
                guard let exercise = WorkoutExerciseCatalog.exercise(named: step.name) else { continue }
                gone.formUnion(equipment(for: exercise))
                gone.formUnion(weights(for: step, exercise))
            }
        }
        return gone.sorted()
    }

    /// The equipment without which `exercise` can't be done any more.
    private func equipment(for exercise: ExerciseTarget) -> [HouseholdGymThing] {
        guard WorkoutSafetyFilter.hasEquipment(for: exercise, at: before), !WorkoutSafetyFilter.hasEquipment(for: exercise, at: now) else { return [] }
        let tools = [exercise.equipment] + exercise.alternativeEquipment, hasATool = tools.contains { now.has($0) }
        return changes.removed.filter { thing in
            guard let gear = thing.equipment else { return false }
            return exercise.requiredGear.contains(gear) || (!hasATool && tools.contains(gear.capability))
        }
    }

    /// The weights `step` prescribes a load of that can't be made any more.
    private func weights(for step: PrescribedExercise, _ exercise: ExerciseTarget) -> [HouseholdGymThing] {
        guard let guidance = step.guidance, let load = guidance.prescription, load.suggested > 0 else { return [] }
        let tool = guidance.equipment ?? exercise.equipment
        guard holds(before.weights, load, with: tool), !holds(now.weights, load, with: tool) else { return [] }
        func isLoad(_ weight: HouseholdGymWeight) -> Bool {
            abs(load.unit.converted(weight.value, from: weight.unit) - load.suggested) <= WorkoutLoadEngine.weightTolerance
        }
        return (changes.removed + changes.changed).filter { thing in
            switch (thing, tool) {
            case (.dumbbells(let weight), .dumbbell), (.kettlebell(let weight), .kettlebell): isLoad(weight)
            case (.bar, .barbell), (.plates, .barbell): true
            default: false
            }
        }
    }

    private func holds(_ weights: WorkoutWeightInventory, _ load: WeightPrescription, with tool: Equipment) -> Bool {
        weights.ladder(for: tool, in: load.unit)?.loads.contains { abs($0 - load.suggested) <= WorkoutLoadEngine.weightTolerance } ?? false
    }
}
