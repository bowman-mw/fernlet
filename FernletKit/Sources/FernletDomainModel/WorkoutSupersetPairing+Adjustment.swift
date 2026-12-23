// WorkoutSupersetPairing+Adjustment.swift
// FernletDomainModel
//
// Pairing after "Adjust with AI" (the owner, 2026-12-22). The model only picks lifts; this code pairs them,
// by the planner's own rules (``WorkoutSupersetPairing/opposes(_:_:)``, `canPair`):
// 1. A good match is paired when at least one of the two lifts is new to the session.
// 2. Two lifts that were both already there and unpaired stay unpaired, so a pair the person unlinked stays
//    unlinked with nothing stored to remember it.
// 3. A request for a shorter workout or for supersets pairs any good match, over rule 2
//    (``WorkoutAdjustmentRequest/Pairing``); one for no supersets pairs nothing.
// Pairs already in the session stay as they are, also when the reply put another lift between the two.
//
// The finishing pass runs it on an adjustment only, before the time budget, which then counts the shorter
// paired time. A hand edit is never paired.

import Foundation

extension WorkoutSupersetPairing {

    /// `draft`, an adjusted session's, with its standing pairs kept together and its good matches paired as
    /// `pairing` allows. `known` holds the comparison keys of the lifts the session had before.
    static func adjusted(
        _ draft: WorkoutPlanFinisher.Draft, known: Set<String>, pairing: WorkoutAdjustmentRequest.Pairing,
        experience: ExperienceLevel, limits: InjuryLimits, intensity: WorkoutIntensity?
    ) -> WorkoutPlanFinisher.Draft {
        let count = draft.blocks.lifting.count
        guard draft.targets.count == count, draft.blocks.mainLift.count == count else { return draft }
        var lifting = gathered(Lifting(steps: draft.blocks.lifting, targets: draft.targets, mainLift: draft.blocks.mainLift))
        // A label whose partner the reply left out comes off first, so the lift left can pair again.
        lifting.steps = WorkoutSupersets.normalized(lifting.steps)
        switch pairing {
        case .none: break
        case .anyMatch: lifting = paired(lifting, experience: experience, limits: limits, intensity: intensity)
        case .newLifts:
            lifting = paired(lifting, experience: experience, limits: limits, intensity: intensity) { first, second in
                [first, second].contains { !known.contains(WorkoutExerciseCatalog.normalizedName($0.name)) }
            }
        }
        return with(lifting, in: draft)
    }

    /// `lifting` with each group's members next to each other again: a member the reply put further down moves
    /// back up behind its group, across accessory lifts only.
    static func gathered(_ lifting: Lifting) -> Lifting {
        guard lifting.steps.count <= WorkoutPlanFinisher.maximumLifts else { return lifting }
        var result = lifting
        for index in result.steps.indices.dropFirst() where !result.mainLift[index] {
            let step = result.steps[index]
            guard let label = step.superset, WorkoutSupersets.canGroup(step),
                  let lead = result.steps[..<index].lastIndex(where: { $0.superset == label && WorkoutSupersets.canGroup($0) }),
                  mayMove(across: (lead + 1)..<index, in: result) else { continue }
            moveNext(index, after: lead, in: &result)
        }
        return result
    }
}
