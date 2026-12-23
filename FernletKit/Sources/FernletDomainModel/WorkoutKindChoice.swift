// WorkoutKindChoice.swift
// FernletDomainModel
//
// The Suggest sheet's "What kind?" (owner's picks 2026-12-02). The sheet used to build only the plan's
// next day; now the person may ask for a kind of session instead — Full body, Upper, Cardio and so on —
// and get that, built from the same session templates the splits use (``WorkoutSessions``).
//
// The owner's four rules, each kept here or in `WorkoutProgram.dayPlan`:
// - "Everything": Next in my plan (the default), then Full body, Upper, Lower, Push, Pull, Legs, Cardio,
//   Mobility, Chest, Back, Shoulders, Arms — and, since 2026-12-11, Pool swim at the end.
// - "Rotation waits": an off-plan pick is a one-off. Its sessions are marked off-plan, its logged row
//   carries ``Workout/offPlan``, and the rotation leaves that row out (``WorkoutProgram/rotationNames(of:)``),
//   so tomorrow still offers today's planned day.
// - "Build it + gentle line": the 48-hour guard never swaps the pick for another day. It takes its usual
//   set off the lifts whose muscles are still tired, and the note says so in one soft line
//   (``WorkoutKindChoice/tiredLine(for:)``) instead of the guard's own "one set fewer on …".
// - "Always Next in my plan": the sheet starts on ``WorkoutKindChoice/plan`` every time it opens; the
//   pick is never remembered beyond today's plan.

import Foundation

/// What kind of session the Suggest sheet builds: the plan's next day, or a kind picked for today only.
///
/// The raw values are frozen tokens (today's plan file stores the pick); screens draw ``displayName``.
public nonisolated enum WorkoutKindChoice: String, CaseIterable, Identifiable, Sendable {
    case plan
    case fullBody
    case upper
    case lower
    case push
    case pull
    case legs
    case cardio
    case mobility
    case chest
    case back
    case shoulders
    case arms
    /// A pool swim (``PoolSwimPlanner``, owner's picks 2026-12-11), read as a card at the pool. Added
    /// after the owner's list of 2026-12-02, so the menu keeps that order.
    case poolSwim

    public var id: String { rawValue }

    /// The choice's name in the "What kind?" menu, localized.
    public var displayName: String {
        switch self {
        case .plan: String(localized: "workoutKind.plan", defaultValue: "Next in my plan", bundle: .module,
                           comment: "What kind of workout to suggest: the next day of the person's own plan (the default)")
        case .fullBody: String(localized: "workoutKind.fullBody", defaultValue: "Full body", bundle: .module,
                               comment: "What kind of workout to suggest: a full-body strength session")
        case .upper: String(localized: "workoutKind.upper", defaultValue: "Upper", bundle: .module,
                            comment: "What kind of workout to suggest: an upper-body strength session")
        case .lower: String(localized: "workoutKind.lower", defaultValue: "Lower", bundle: .module,
                            comment: "What kind of workout to suggest: a lower-body strength session")
        case .push: String(localized: "workoutKind.push", defaultValue: "Push", bundle: .module,
                           comment: "What kind of workout to suggest: a push session (chest, shoulders, triceps)")
        case .pull: String(localized: "workoutKind.pull", defaultValue: "Pull", bundle: .module,
                           comment: "What kind of workout to suggest: a pull session (back, biceps)")
        default: secondaryDisplayName
        }
    }

    /// The rest of ``displayName``, split off to keep each switch short.
    private var secondaryDisplayName: String {
        switch self {
        case .legs: String(localized: "workoutKind.legs", defaultValue: "Legs", bundle: .module,
                           comment: "What kind of workout to suggest: a legs session")
        case .cardio: String(localized: "workoutKind.cardio", defaultValue: "Cardio", bundle: .module,
                             comment: "What kind of workout to suggest: a cardio session")
        case .mobility: String(localized: "workoutKind.mobility", defaultValue: "Mobility", bundle: .module,
                               comment: "What kind of workout to suggest: a mobility (stretching) session")
        case .chest: String(localized: "workoutKind.chest", defaultValue: "Chest", bundle: .module,
                            comment: "What kind of workout to suggest: a chest session")
        case .back: String(localized: "workoutKind.back", defaultValue: "Back", bundle: .module,
                           comment: "What kind of workout to suggest: a back session")
        case .shoulders: String(localized: "workoutKind.shoulders", defaultValue: "Shoulders", bundle: .module,
                                comment: "What kind of workout to suggest: a shoulders session")
        case .poolSwim: String(localized: "workoutKind.poolSwim", defaultValue: "Pool swim", bundle: .module,
                               comment: "What kind of workout to suggest: a swim in a pool (warm-up, drills, main set, cool-down)")
        default: String(localized: "workoutKind.arms", defaultValue: "Arms", bundle: .module,
                        comment: "What kind of workout to suggest: an arms session")
        }
    }

    /// The session template a pick plans, or nil for ``plan``. Full body takes whichever of the
    /// three full-body sessions trains the fewest muscles still tired from `recent`; cardio follows
    /// today's energy (easy, steady, or intervals on a hard day).
    func session(rotationIndex: Int, intensity: WorkoutIntensity,
                 recent: WorkoutRecoveryGuard.RecentTraining?) -> WorkoutSessionTemplate? {
        switch self {
        case .plan: return nil
        case .fullBody: return Self.restedFullBody(rotationIndex: rotationIndex, tired: recent?.hardMuscles ?? [])
        case .cardio: return Self.cardio(for: intensity)
        case .upper: return WorkoutSessions.upper
        case .lower: return WorkoutSessions.lower
        case .push: return WorkoutSessions.push
        case .pull: return WorkoutSessions.pull
        case .legs: return WorkoutSessions.legs
        case .mobility: return WorkoutSessions.mobility
        case .chest: return WorkoutSessions.chest
        case .back: return WorkoutSessions.back
        case .shoulders: return WorkoutSessions.shoulders
        case .arms: return WorkoutSessions.arms
        case .poolSwim: return WorkoutSessions.poolSwim
        }
    }

    /// Today's plan as a one-day split holding the picked session, under `split`'s own id and name
    /// (the plan still reads as the person's split); nil for ``plan``, which plans `split` itself.
    public func offPlanSplit(
        from split: TrainingSplit, rotationIndex: Int, intensity: WorkoutIntensity,
        recent: WorkoutRecoveryGuard.RecentTraining?
    ) -> TrainingSplit? {
        guard let session = session(rotationIndex: rotationIndex, intensity: intensity, recent: recent) else { return nil }
        let day = WorkoutSplitDay(title: session.title, sessions: [session])
        return TrainingSplit(id: split.id, name: split.name, specificity: split.specificity,
                             goalFit: split.goalFit, days: [day])
    }

    /// The full-body session that trains the fewest of the `tired` muscles; ties go round the three
    /// from `rotationIndex`, so asking for full body on different days does not always give A.
    static func restedFullBody(rotationIndex: Int, tired: Set<MuscleGroup>) -> WorkoutSessionTemplate {
        let all = [WorkoutSessions.fullBodyA, WorkoutSessions.fullBodyB, WorkoutSessions.fullBodyC]
        let start = ((rotationIndex % all.count) + all.count) % all.count
        let ordered = (0..<all.count).map { all[(start + $0) % all.count] }
        let overlap: (WorkoutSessionTemplate) -> Int = { session in
            let day = WorkoutSplitDay(title: session.title, sessions: [session])
            return WorkoutRecoveryGuard.hardMuscles(of: day).intersection(tired).count
        }
        return ordered.min { overlap($0) < overlap($1) } ?? WorkoutSessions.fullBodyA
    }

    /// The cardio session for today's energy: easy on a light day, intervals on a hard one, steady
    /// otherwise. How long it is follows ``CardioLadder``, and the session length on the sheet still caps it.
    static func cardio(for intensity: WorkoutIntensity) -> WorkoutSessionTemplate {
        switch intensity {
        case .light: WorkoutSessions.easyCardio
        case .moderate: WorkoutSessions.longCardio
        case .hard: WorkoutSessions.intervals
        }
    }

    // MARK: - The gentle line

    /// The body areas the gentle line names. Muscles map to the area a person would call them by.
    enum BodyArea: Sendable {
        case legs, back, chest, shoulders, arms, core

        /// The area `muscle` belongs to; nil for ``MuscleGroup/fullBody``, which names no one area.
        init?(muscle: MuscleGroup) {
            switch muscle {
            case .quads, .hamstrings, .glutes, .calves, .adductors, .abductors: self = .legs
            case .upperBack, .lats, .lowerBack, .traps: self = .back
            case .chest: self = .chest
            case .frontDelts, .sideDelts, .rearDelts: self = .shoulders
            case .biceps, .triceps, .forearms: self = .arms
            case .abs, .obliques: self = .core
            case .fullBody: return nil
            }
        }
    }

    /// The one soft line an off-plan pick's note opens with when it trains muscles still tired from
    /// yesterday: "Your legs worked hard yesterday — keeping it lighter." One area is named; two or
    /// more share a line that names none. Nil when `overlap` is empty.
    public static func tiredLine(for overlap: Set<MuscleGroup>) -> String? {
        let areas = Set(overlap.compactMap(BodyArea.init(muscle:)))
        guard let area = areas.first else { return nil }
        return areas.count == 1 ? WorkoutPlannerCopy.offPlanTired(area) : WorkoutPlannerCopy.offPlanTiredSeveral
    }
}

extension WorkoutProgram {
    /// The names one past day's logged rows give the rotation (``nextDayIndex(in:recentSessionNames:)``)
    /// and the cardio alternation: every row but one picked off the plan (``Workout/offPlan``), so an
    /// off-plan session never moves the plan on ("Rotation waits", owner's pick 2026-12-02).
    ///
    /// A pool or open-water swim logged under any other name — the Log sheet's "Pool Swim", an Apple
    /// Health import — also gives the pool day's frozen name (``PoolSwimPlanner/sessionTitle``), so a
    /// swimmer's pool day moves on however the swim was logged. Every other name is matched exactly,
    /// as before.
    public static func rotationNames(of workouts: [Workout]) -> [String] {
        workouts.filter { $0.offPlan != true }.flatMap { workout in
            PoolSwimPlanner.countsAsPoolDay(workout) && workout.name != PoolSwimPlanner.sessionTitle
                ? [workout.name, PoolSwimPlanner.sessionTitle] : [workout.name]
        }
    }

    /// Marks every session of an off-plan `plan` (``WorkoutKindChoice``) and, when the 48-hour guard
    /// lightened it, swaps the guard's "one set fewer on …" line for the one gentle line.
    static func markOffPlan(_ plan: inout DayPlan) {
        for index in plan.sessions.indices { plan.sessions[index].offPlan = true }
        guard let line = WorkoutKindChoice.tiredLine(for: plan.recovery?.overlap ?? []) else { return }
        for index in plan.sessions.indices { quietRecoveryLine(in: &plan.sessions[index]) }
        prependNote(line, to: &plan.sessions)
    }

    /// `session` with the 48-hour guard's line emptied out of its note: the gentle line says it.
    /// A later finishing pass (an edit, an adjustment) writes the guard's line again.
    static func quietRecoveryLine(in session: inout SessionSuggestion) {
        guard var parts = session.noteParts,
              parts.contains(where: { $0.kind == .recovery && !$0.text.isEmpty }) else { return }
        for index in parts.indices where parts[index].kind == .recovery { parts[index].text = "" }
        session.noteParts = parts
        session.suggestion.notes = WorkoutNotePart.text(of: parts)
    }
}

extension WorkoutPlannerCopy {
    /// "Your legs worked hard yesterday — keeping it lighter." One key per area, so each language can
    /// make its own agreement ("Tu espalda trabajó…", "Tus piernas trabajaron…").
    static func offPlanTired(_ area: WorkoutKindChoice.BodyArea) -> String {
        switch area {
        case .legs: String(localized: "workoutNote.offPlan.tired.legs", defaultValue: "Your legs worked hard yesterday — keeping it lighter.",
                           bundle: .module, comment: "Workout session note, gentle: the person picked a session whose leg muscles trained hard yesterday, so it is built a little lighter")
        case .back: String(localized: "workoutNote.offPlan.tired.back", defaultValue: "Your back worked hard yesterday — keeping it lighter.",
                           bundle: .module, comment: "Workout session note, gentle: the person picked a session whose back muscles trained hard yesterday, so it is built a little lighter")
        case .chest: String(localized: "workoutNote.offPlan.tired.chest", defaultValue: "Your chest worked hard yesterday — keeping it lighter.",
                            bundle: .module, comment: "Workout session note, gentle: the person picked a session whose chest muscles trained hard yesterday, so it is built a little lighter")
        case .shoulders: String(localized: "workoutNote.offPlan.tired.shoulders", defaultValue: "Your shoulders worked hard yesterday — keeping it lighter.",
                                bundle: .module, comment: "Workout session note, gentle: the person picked a session whose shoulder muscles trained hard yesterday, so it is built a little lighter")
        case .arms: String(localized: "workoutNote.offPlan.tired.arms", defaultValue: "Your arms worked hard yesterday — keeping it lighter.",
                           bundle: .module, comment: "Workout session note, gentle: the person picked a session whose arm muscles trained hard yesterday, so it is built a little lighter")
        case .core: String(localized: "workoutNote.offPlan.tired.core", defaultValue: "Your core worked hard yesterday — keeping it lighter.",
                           bundle: .module, comment: "Workout session note, gentle: the person picked a session whose core (stomach) muscles trained hard yesterday, so it is built a little lighter")
        }
    }

    /// "Some of these muscles worked hard yesterday — keeping it lighter."
    static var offPlanTiredSeveral: String {
        String(localized: "workoutNote.offPlan.tired.several", defaultValue: "Some of these muscles worked hard yesterday — keeping it lighter.",
               bundle: .module, comment: "Workout session note, gentle: the person picked a session whose muscles in several body areas trained hard yesterday, so it is built a little lighter")
    }
}
