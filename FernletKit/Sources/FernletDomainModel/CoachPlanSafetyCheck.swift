// CoachPlanSafetyCheck.swift
// FernletDomainModel
//
// Why an exercise somebody else prescribed clashes with a person's own limits or with the place they
// train. Lifted out of the app's plan importer so every reader of a plan asks the same question and gives
// the same answer in the same words: a pasted plan, a workout a friend shared, and a plan being written.
//
// Pure: it reads the plan, the exercises its names resolve to, a location and a set of limits, and holds
// no state. It reports and decides nothing: a flagged exercise is the person's to keep or leave out.
//
// The reasons are DISPLAY, whole localized clauses under `coachPlan.safety.*` in this module's catalog.
// They are looked up with `bundle: .module`; without it they would render English on every device.

import Foundation

/// One prescribed exercise that conflicts with the person's own limits or equipment.
///
/// Carries the normalized exercise key so a review screen's strike list survives striking the same
/// exercise on a different day: striking "Back squat" strikes it everywhere, which is what someone
/// avoiding knee-dominant work means by it.
public nonisolated struct CoachPlanSafetyFlag: Identifiable, Equatable, Sendable {
    /// The flag's own identity, for a list. New for every check.
    public var id: UUID
    /// The exercise's comparison key (``CoachPlan/normalizedName(_:)``).
    public var exerciseKey: String
    /// The exercise as the plan names it.
    public var exerciseName: String
    /// The plan day it is on; 0 for a change to a workout already planned, which has no plan day.
    public var dayIndex: Int
    /// The session it is in, or the planned workout a change rewrites.
    public var sessionTitle: String
    /// Plain-language reason, e.g. "you avoid squat movements", drawn after the exercise's name.
    public var reason: String
    /// The exercise this one stands in for, when it is a coach's backup; nil for a prescribed exercise.
    public var backupFor: String?
    /// The coach's own name for the exercise, when they have one (``CoachExercise/coachName``), drawn in place
    /// of ``exerciseName``.
    public var coachName: String?

    /// Creates a flag.
    public init(id: UUID = UUID(), exerciseKey: String, exerciseName: String, dayIndex: Int, sessionTitle: String,
                reason: String, backupFor: String? = nil, coachName: String? = nil) {
        self.id = id
        self.exerciseKey = exerciseKey
        self.exerciseName = exerciseName
        self.dayIndex = dayIndex
        self.sessionTitle = sessionTitle
        self.reason = reason
        self.backupFor = backupFor
        self.coachName = coachName
    }
}

/// Checks prescribed exercises against one person's limits and the place they train.
///
/// The same limits ``WorkoutSafetyFilter`` applies to the app's own plans. The filter answers yes or no;
/// this gives one reason per conflict, because "you avoid squat movements" and "your gym has no barbell"
/// call for different decisions. A backup exercise (``CoachExercise/backup``) meets exactly the check the
/// exercise it replaces does.
public nonisolated struct CoachPlanSafetyCheck {
    /// The exercises the plan's names mean, by ``CoachPlan/normalizedName(_:)``: the person's list and the
    /// plan's own definitions. A name missing here is skipped, since ``CoachPlan/validate(knownExerciseNames:)``
    /// already reports it as undefined and flagging it too would report one problem twice.
    public let targets: [String: ExerciseTarget]
    /// Where the person trains.
    public let location: WorkoutLocation
    /// What they avoid, rest or train around.
    public let limits: InjuryLimits

    /// A check for someone with `profile`, training at `location`.
    public init(targets: [String: ExerciseTarget], location: WorkoutLocation, profile: WorkoutProfile) {
        self.targets = targets
        self.location = location
        self.limits = profile.injuryLimits
    }

    // MARK: - A plan

    /// Every conflict in the plan's own days, in plan order. Its changes to workouts already planned are
    /// checked with ``flags(inChange:to:)``, once each has been matched to the workout it changes.
    public func flags(in plan: CoachPlan) -> [CoachPlanSafetyFlag] {
        var flags: [CoachPlanSafetyFlag] = []
        for day in plan.days {
            for session in day.sessions {
                let title = session.title.isEmpty ? day.title : session.title
                for exercise in session.exercises {
                    flags += self.flags(for: exercise, dayIndex: day.dayIndex, sessionTitle: title)
                }
            }
        }
        return flags
    }

    /// Every conflict in the exercises a change would put into the planned workout called `workoutName`.
    public func flags(inChange exercises: [CoachExercise], to workoutName: String) -> [CoachPlanSafetyFlag] {
        exercises.flatMap { flags(for: $0, dayIndex: 0, sessionTitle: workoutName) }
    }

    /// The flags of one prescribed exercise: its own, then its backup's.
    private func flags(for exercise: CoachExercise, dayIndex: Int, sessionTitle: String) -> [CoachPlanSafetyFlag] {
        let names = [(exercise.name, nil)] + (exercise.backup.map { [($0.name, Optional(exercise.name))] } ?? [])
        return names.compactMap { name, replaced in
            let key = CoachPlan.normalizedName(name)
            guard let target = targets[key],
                  let reason = Self.reason(for: target, at: location, limits: limits) else { return nil }
            return CoachPlanSafetyFlag(exerciseKey: key, exerciseName: name, dayIndex: dayIndex,
                                       sessionTitle: sessionTitle, reason: reason, backupFor: replaced,
                                       coachName: replaced == nil ? exercise.coachName : nil)
        }
    }

    // MARK: - One exercise

    /// Why `target` clashes with `limits` or with what `location` has, every reason joined with "; "; nil
    /// when it doesn't.
    public static func reason(for target: ExerciseTarget, at location: WorkoutLocation, limits: InjuryLimits) -> String? {
        var reasons = injuryReasons(for: target, limits: limits)
        let missing = WorkoutSafetyFilter.missingEquipment(for: target, at: location)
        if !missing.isEmpty { reasons.append(missingEquipmentReason(missing, at: location)) }
        return reasons.isEmpty ? nil : reasons.joined(separator: "; ")
    }

    /// Why the profile's injury limits rule `target` out, one reason per conflict: an avoided
    /// movement, avoided muscles, a body area kept out of training (severe), or the heavy end of an
    /// area being trained around (mild). The same limits `WorkoutSafetyFilter` applies to the
    /// app's own plans — the picker, the note read by whole words, and the older avoided sets — and
    /// the same two layers: the muscle and pattern rules plus a bundled exercise's reviewed record of
    /// the areas it loads (`ExerciseAreaLoads`), so a pasted Push-up is flagged for a resting wrist.
    ///
    /// Each reason is one whole localized clause (2026-10-20): the avoided movement is a clause per
    /// pattern rather than its `rawValue` token spliced into English, and the name lists are drawn
    /// names joined with ", " (the house list separator, right in en/es/fr/de).
    public static func injuryReasons(for target: ExerciseTarget, limits: InjuryLimits) -> [String] {
        var reasons: [String] = []
        if limits.avoidedMovements.contains(target.movementPattern) {
            reasons.append(avoidedMovementReason(target.movementPattern))
        }
        let conflicting = target.primaryMuscles.union(target.secondaryMuscles).intersection(limits.avoidedMuscles)
        if !conflicting.isEmpty {
            let muscles = conflicting.map(\.displayName).sorted().joined(separator: ", ")
            reasons.append(String(localized: "coachPlan.safety.avoidedMuscles", defaultValue: "it works \(muscles), which you avoid", bundle: .module,
                                  comment: "Coach plan review, why an exercise is flagged, shown under its name. Argument: the muscles it works that the person avoids, e.g. 'Chest, Triceps'."))
        }
        let severe = limits.severeAreas(loadedBy: target)
        if !severe.isEmpty {
            let areas = severe.map(\.displayName).sorted().joined(separator: ", ")
            reasons.append(String(localized: "coachPlan.safety.restingArea", defaultValue: "it loads your \(areas), which you're resting", bundle: .module,
                                  comment: "Coach plan review, why an exercise is flagged. Argument: the body areas the person is keeping out of training, e.g. 'Knee'."))
        }
        let mild = limits.mildAreas(loadedHardBy: target)
        if !mild.isEmpty {
            let areas = mild.map(\.displayName).sorted().joined(separator: ", ")
            reasons.append(String(localized: "coachPlan.safety.easingArea", defaultValue: "it loads your \(areas) heavily, which you're easing", bundle: .module,
                                  comment: "Coach plan review, why a heavy exercise is flagged. Argument: the body areas the person is training around, e.g. 'Lower back'."))
        }
        return reasons
    }

    /// "you avoid squat movements": one whole clause per movement pattern, so no `rawValue` token is
    /// shown and a translator never inflects an English word.
    public static func avoidedMovementReason(_ pattern: MovementPattern) -> String {
        switch pattern {
        case .push: String(localized: "coachPlan.safety.avoidedMovement.push", defaultValue: "you avoid push movements", bundle: .module, comment: "Coach plan review, why an exercise is flagged: the person avoids pushing movements")
        case .pull: String(localized: "coachPlan.safety.avoidedMovement.pull", defaultValue: "you avoid pull movements", bundle: .module, comment: "Coach plan review, why an exercise is flagged: the person avoids pulling movements")
        case .hinge: String(localized: "coachPlan.safety.avoidedMovement.hinge", defaultValue: "you avoid hinge movements", bundle: .module, comment: "Coach plan review, why an exercise is flagged: the person avoids hip-hinge movements (deadlifts, swings)")
        case .squat: String(localized: "coachPlan.safety.avoidedMovement.squat", defaultValue: "you avoid squat movements", bundle: .module, comment: "Coach plan review, why an exercise is flagged: the person avoids squatting movements")
        case .lunge: String(localized: "coachPlan.safety.avoidedMovement.lunge", defaultValue: "you avoid lunge movements", bundle: .module, comment: "Coach plan review, why an exercise is flagged: the person avoids lunges")
        case .carry: String(localized: "coachPlan.safety.avoidedMovement.carry", defaultValue: "you avoid carry movements", bundle: .module, comment: "Coach plan review, why an exercise is flagged: the person avoids loaded carries")
        case .twist: String(localized: "coachPlan.safety.avoidedMovement.twist", defaultValue: "you avoid twist movements", bundle: .module, comment: "Coach plan review, why an exercise is flagged: the person avoids twisting movements")
        case .isolation: String(localized: "coachPlan.safety.avoidedMovement.isolation", defaultValue: "you avoid isolation movements", bundle: .module, comment: "Coach plan review, why an exercise is flagged: the person avoids single-joint isolation movements")
        case .locomotion: String(localized: "coachPlan.safety.avoidedMovement.locomotion", defaultValue: "you avoid locomotion movements", bundle: .module, comment: "Coach plan review, why an exercise is flagged: the person avoids locomotion (running, jumping, crawling)")
        }
    }

    /// "Home has no Barbell or Dumbbell": the location's drawn name and the missing equipment's drawn
    /// names as a localized "or" list. The names are NOT lowercased (they were, in English only):
    /// lowercasing a localized word breaks German nouns, so English now keeps the names' own case.
    public static func missingEquipmentReason(_ missing: [String], at location: WorkoutLocation) -> String {
        let list = missing.formatted(.list(type: .or))
        return String(localized: "coachPlan.safety.missingEquipment", defaultValue: "\(location.displayedName) has no \(list)", bundle: .module,
                      comment: "Coach plan review, why an exercise is flagged. Arguments: where the person trains (e.g. 'Home'), then the equipment it lacks, e.g. 'Barbell or Weight bench'.")
    }
}
