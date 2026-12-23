// WorkoutSupersetPairing.swift
// FernletDomainModel
//
// The planner pairs good matches (the owner's pick D, 2026-12-21): when a planner session holds two
// isolation accessories that work opposing muscles — Leg extension and Leg curl, a biceps curl and a
// triceps pushdown or extension, the Hip adduction and Hip abduction machines, the Pec deck and the Reverse
// pec deck — it plans them as a superset (``WorkoutSupersets``). Always on, whatever the session length: pairing opposing muscles is good
// training, not only a way to save time. The time budget then counts the paired, shorter time.
//
// Opposition is read from the catalog: each lift's primary muscles, against a small frozen table of
// opposing muscles. Only isolation accessories pair — never a main lift (a lift standing in a main slot,
// eased or not), a core move, a timed hold, a warm-up set, a strength check's steps, or a step of another
// block. Each lift is in one pair at most, and a lift already in a group keeps its label.
//
// The members end up next to each other: when they are not, the later one moves up to sit right after the
// earlier one, but only across other accessory lifts — never past a main lift or a warm-up set. Which
// lifts the session holds is unchanged; only their labels, the hip pair's drop sets and, at most, their order.
//
// The hip pair also gets the owner's drop set (2026-12-21): for an intermediate or advanced lifter, each of
// the two lifts drops to half its weight and goes to failure after every working set (``WorkoutDropSet``) —
// only where both are loaded on a machine or with weights, never with a band or bodyweight, and never where
// one of them loads an area being trained around (``InjuryLimits/eases(_:)``) or on a light day. The drop belongs
// to the pair: when the time budget leaves one of the two alone, that lift is a normal lift again.
//
// It runs on the planner's own sessions (`WorkoutProgram`'s session building), before the finishing pass's
// trims, and on a session "Adjust with AI" changed, where it pairs mostly the lifts that are new
// (WorkoutSupersetPairing+Adjustment.swift). A session edited by hand in the plan editor is never paired
// again, so a pair the person unlinked stays unlinked. Pure and deterministic.

import Foundation

/// Pairs a planner session's opposing isolation accessories as supersets (this file's header).
public nonisolated enum WorkoutSupersetPairing {

    /// The muscles that oppose each other, FROZEN: the front and back of the thigh, the front and back of
    /// the upper arm, the inside and outside of the hip, the chest and the rear shoulder (Pec deck and Reverse
    /// pec deck), the front and rear shoulder (Front raise and Rear delt fly).
    public static let opposingMuscles: [(MuscleGroup, MuscleGroup)] = [
        (.quads, .hamstrings),
        (.biceps, .triceps),
        (.adductors, .abductors),
        (.chest, .rearDelts),
        (.frontDelts, .rearDelts),
    ]

    /// The equipment a drop set can take weight off: a machine or weights, never a band or bodyweight.
    static let loadedEquipment: Set<Equipment> = [.machine, .cable, .barbell, .dumbbell, .kettlebell]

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

    /// The drop set lifts `first` and `second`, paired, both get after each working set: half the weight, to
    /// failure, for the inside and outside of the hip at the intermediate and advanced levels. Nil for any
    /// other pair, for a beginner, where either lift can be done with a band or bodyweight, and where
    /// `limits` ease either one: a lift eased for a sore area is never taken to failure. Nor is any on a
    /// light day.
    static func dropSet(
        for first: ExerciseTarget, _ second: ExerciseTarget, experience: ExperienceLevel, limits: InjuryLimits = .empty,
        intensity: WorkoutIntensity? = nil
    ) -> WorkoutDropSet? {
        guard experience != .beginner, intensity != .light, opposes(first, second),
              !limits.eases(first), !limits.eases(second) else { return nil }
        let hips = [first, second].allSatisfy { !$0.primaryMuscles.isDisjoint(with: [.adductors, .abductors]) }
        let loaded = [first, second].allSatisfy { lift in
            loadedEquipment.contains(lift.equipment) && lift.alternativeEquipment.allSatisfy(loadedEquipment.contains)
        }
        return hips && loaded ? WorkoutDropSet() : nil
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
    /// later pairable lift that opposes it and can be brought next to it takes the next free label with it,
    /// and the hip pair its drop sets where the level, the limits and the day allow them
    /// (``dropSet(for:_:experience:limits:intensity:)``);
    /// a lift that has a drop set keeps its own. `allowing` can refuse a pair that would match.
    /// Comes back unchanged when its arrays are not parallel.
    public static func paired(
        _ lifting: Lifting, experience: ExperienceLevel, limits: InjuryLimits = .empty,
        intensity: WorkoutIntensity? = nil,
        allowing: (ExerciseTarget, ExerciseTarget) -> Bool = { _, _ in true }
    ) -> Lifting {
        let count = lifting.steps.count
        guard lifting.targets.count == count, lifting.mainLift.count == count,
              count <= WorkoutPlanFinisher.maximumLifts else { return lifting }
        var result = lifting
        for _ in 0..<WorkoutSupersets.labels.count {
            guard let label = WorkoutSupersets.unusedLabel(in: result.steps),
                  let (first, second) = nextPair(in: result, allowing: allowing) else { break }
            moveNext(second, after: first, in: &result)
            result.steps[first].superset = label
            result.steps[first + 1].superset = label
            guard let lead = result.targets[first], let partner = result.targets[first + 1],
                  let drop = dropSet(for: lead, partner, experience: experience, limits: limits,
                                     intensity: intensity) else { continue }
            for index in [first, first + 1] where result.steps[index].dropSet == nil {
                result.steps[index].dropSet = drop
            }
        }
        return result
    }

    /// The first pair still to make in `lifting`: indices of an earlier and a later pairable lift that
    /// oppose each other, that `allowing` accepts, with only accessory lifts between them; nil when there is none.
    static func nextPair(
        in lifting: Lifting, allowing: (ExerciseTarget, ExerciseTarget) -> Bool
    ) -> (Int, Int)? {
        let open = lifting.steps.indices.filter {
            canPair(lifting.steps[$0], target: lifting.targets[$0], isMainLift: lifting.mainLift[$0])
        }
        for first in open {
            guard let target = lifting.targets[first] else { continue }
            for second in open where second > first {
                guard let other = lifting.targets[second], opposes(target, other), allowing(target, other) else { continue }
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

    /// `steps` of a planned or adjusted session after its trims, with the drop set taken off a lift no longer
    /// in a superset: the budget dropped its partner, so it is a normal lift again. `keeping` holds the
    /// comparison keys of lifts that had a drop set before an adjustment, which can be the person's own.
    static func withoutLoneDrops(_ steps: [PrescribedExercise], keeping: Set<String> = []) -> [PrescribedExercise] {
        steps.map { step in
            guard step.superset == nil, step.dropSet != nil,
                  !keeping.contains(WorkoutExerciseCatalog.normalizedName(step.name)) else { return step }
            var normal = step
            normal.dropSet = nil
            return normal
        }
    }

    /// A planner draft with its lifting block paired (``paired(_:experience:limits:intensity:allowing:)``).
    static func paired(
        _ draft: WorkoutPlanFinisher.Draft, experience: ExperienceLevel, limits: InjuryLimits,
        intensity: WorkoutIntensity?
    ) -> WorkoutPlanFinisher.Draft {
        let lifting = paired(Lifting(steps: draft.blocks.lifting, targets: draft.targets, mainLift: draft.blocks.mainLift),
                             experience: experience, limits: limits, intensity: intensity)
        return with(lifting, in: draft)
    }

    /// `draft` with `lifting` as its lifting block; as it was when a step went missing.
    static func with(_ lifting: Lifting, in draft: WorkoutPlanFinisher.Draft) -> WorkoutPlanFinisher.Draft {
        guard lifting.steps.count == draft.blocks.lifting.count else { return draft }
        var result = draft
        result.blocks.lifting = lifting.steps
        result.blocks.mainLift = lifting.mainLift
        result.targets = lifting.targets
        return result
    }
}
