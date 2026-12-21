// WorkoutSupersetPairing.swift
// FernletDomainModel
//
// The planner pairs good matches (the owner's pick D, 2026-12-21): when a planner session holds two
// isolation accessories that work opposing muscles — Leg extension and Leg curl, a biceps curl and a
// triceps pushdown or extension, the Hip adduction and Hip abduction machines — it plans them as a
// superset (``WorkoutSupersets``). Always on, whatever the session length: pairing opposing muscles is good
// training, not only a way to save time. The time budget then counts the paired, shorter time.
//
// Opposition is read from the catalog: each lift's primary muscles, against a small frozen table of
// opposing muscles. Only isolation accessories pair — never a main lift (a lift standing in a main slot,
// eased or not), a core move, a timed hold, a warm-up set, a strength check's steps, or a step of another
// block. Each lift is in one pair at most, and a lift already in a group keeps its label.
//
// The members end up next to each other: when they are not, the later one moves up to sit right after the
// earlier one, but only across other accessory lifts — never past a main lift or a warm-up set. Which
// lifts the session holds is unchanged; only their labels and, at most, their order.
//
// It runs on the planner's own sessions only (`WorkoutProgram`'s session building), before the finishing
// pass's trims. An edited session — the plan editor's rows, an AI adjustment — is never paired again, so a
// pair the person unlinked stays unlinked. Pure and deterministic.

import Foundation

/// Pairs a planner session's opposing isolation accessories as supersets (this file's header).
public nonisolated enum WorkoutSupersetPairing {

    /// The muscles that oppose each other, FROZEN: the front and back of the thigh, the front and back of
    /// the upper arm, the inside and outside of the hip.
    public static let opposingMuscles: [(MuscleGroup, MuscleGroup)] = [
        (.quads, .hamstrings),
        (.biceps, .triceps),
        (.adductors, .abductors),
    ]

    /// A lifting block on its way through the pairing: its steps, with the catalog row behind each and
    /// whether each is one of the session's main lifts (both parallel to `steps`).
    public struct Lifting: Equatable {
        /// The steps in run order.
        public var steps: [PrescribedExercise]
        /// The catalog row behind each step; nil for a step the catalog does not know.
        public var targets: [ExerciseTarget?]
        /// Whether each step is one of the session's main lifts, which never pair or move.
        public var mainLift: [Bool]

        /// Creates a lifting block. `mainLift` left out, or of another length, is read from each step's role.
        public init(steps: [PrescribedExercise], targets: [ExerciseTarget?], mainLift: [Bool]? = nil) {
            self.steps = steps
            self.targets = targets
            self.mainLift = mainLift.flatMap { $0.count == steps.count ? $0 : nil } ?? steps.map { $0.role == .main }
        }
    }

    /// Whether lifts `first` and `second` work opposing muscles (``opposingMuscles``): one's primary muscles
    /// hold one side of a pair, the other's the other side, and they share no primary muscle.
    public static func opposes(_ first: ExerciseTarget, _ second: ExerciseTarget) -> Bool {
        guard first.primaryMuscles.isDisjoint(with: second.primaryMuscles) else { return false }
        return opposingMuscles.contains { front, back in
            (first.primaryMuscles.contains(front) && second.primaryMuscles.contains(back))
                || (first.primaryMuscles.contains(back) && second.primaryMuscles.contains(front))
        }
    }

    /// Whether `step` may be paired: an isolation accessory of the lifting block, counted in reps, from the
    /// catalog, not a main lift, not yet in a group, and not a warm-up set or a strength check's step.
    public static func canPair(_ step: PrescribedExercise, target: ExerciseTarget?, isMainLift: Bool) -> Bool {
        guard let target, !isMainLift, step.role == .accessory, step.fromCatalog, step.superset == nil,
              WorkoutSupersets.canGroup(step), step.holdSeconds == nil, step.guidance?.calibration == nil
        else { return false }
        return target.movementPattern == .isolation && target.measure == .reps && target.modality == .strength
    }

    /// `lifting` with its opposing isolation accessories paired: for each pairable lift in order, the first
    /// later pairable lift that opposes it and can be brought next to it takes the next free label with it.
    /// Comes back unchanged when its arrays are not parallel.
    public static func paired(_ lifting: Lifting) -> Lifting {
        let count = lifting.steps.count
        guard lifting.targets.count == count, lifting.mainLift.count == count,
              count <= WorkoutPlanFinisher.maximumLifts else { return lifting }
        var result = lifting
        for _ in 0..<WorkoutSupersets.labels.count {
            guard let label = WorkoutSupersets.unusedLabel(in: result.steps),
                  let (first, second) = nextPair(in: result) else { break }
            moveNext(second, after: first, in: &result)
            result.steps[first].superset = label
            result.steps[first + 1].superset = label
        }
        return result
    }

    /// The first pair still to make in `lifting`: indices of an earlier and a later pairable lift that
    /// oppose each other, with only accessory lifts between them; nil when there is none.
    static func nextPair(in lifting: Lifting) -> (Int, Int)? {
        let open = lifting.steps.indices.filter {
            canPair(lifting.steps[$0], target: lifting.targets[$0], isMainLift: lifting.mainLift[$0])
        }
        for first in open {
            guard let target = lifting.targets[first] else { continue }
            for second in open where second > first {
                guard let other = lifting.targets[second], opposes(target, other) else { continue }
                if mayMove(across: (first + 1)..<second, in: lifting) { return (first, second) }
            }
        }
        return nil
    }

    /// Whether a lift may move up across `range`: every step there is an accessory lift of the block's own,
    /// with no main lift, warm-up set or strength-check step among them.
    static func mayMove(across range: Range<Int>, in lifting: Lifting) -> Bool {
        range.allSatisfy { index in
            let step = lifting.steps[index]
            return !lifting.mainLift[index] && !WorkoutWarmUpSets.isWarmUpSet(step) && step.guidance?.calibration == nil
        }
    }

    /// Moves the step at `second` up to sit right after `first`, with its parallel values, and counts the
    /// compound lifts ahead of each moved step again (the fatigue context a result records).
    static func moveNext(_ second: Int, after first: Int, in lifting: inout Lifting) {
        guard second > first + 1 else { return }
        let step = lifting.steps.remove(at: second)
        let target = lifting.targets.remove(at: second)
        let main = lifting.mainLift.remove(at: second)
        lifting.steps.insert(step, at: first + 1)
        lifting.targets.insert(target, at: first + 1)
        lifting.mainLift.insert(main, at: first + 1)
        let counts = WorkoutProgram.compoundCounts(names: lifting.steps.map(\.name),
                                                   patterns: lifting.targets.map { $0?.movementPattern })
        for index in (first + 1)...second where index < counts.count {
            lifting.steps[index].guidance?.compoundsBefore = counts[index]
        }
    }

    /// A planner draft with its lifting block paired (``paired(_:)-swift.type.method``).
    static func paired(_ draft: WorkoutPlanFinisher.Draft) -> WorkoutPlanFinisher.Draft {
        let lifting = paired(Lifting(steps: draft.blocks.lifting, targets: draft.targets, mainLift: draft.blocks.mainLift))
        guard lifting.steps.count == draft.blocks.lifting.count else { return draft }
        var result = draft
        result.blocks.lifting = lifting.steps
        result.blocks.mainLift = lifting.mainLift
        result.targets = lifting.targets
        return result
    }
}
