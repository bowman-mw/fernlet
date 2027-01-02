//
//  GuidedOutdoorChoice.swift
//  Fernlet
//
//  Whether a session can be done outdoors (watch plan step 6, 2026-12-19). Asked on the iPhone alone, where the plan and
//  its cardio machines are: it was in GuidedOutdoorMeasure.swift until the watch stopped reading the domain model
//  (2027-01-01), and the watch never asked it. The measuring half stays in that file, which both devices compile.
//

import FernletDomainModel
import Foundation

// MARK: - The Ready screen's question

/// The half of the choice that reads the plan: whether the Ready screen asks about outdoors, and what it offers first.
/// Whether one line can be done outdoors is in GuidedOutdoorMeasure.swift, which the watch compiles too.
nonisolated extension GuidedOutdoorChoice {
    /// The words that name each activity. Matching input, never drawn.
    private static let words: [GuidedOutdoorActivity: Set<String>] = [
        .run: ["run", "runs", "running", "jog", "jogs", "jogging"],
        .walk: ["walk", "walks", "walking", "hike", "hikes", "hiking"],
        .ride: ["ride", "rides", "riding", "bike", "biking", "cycle", "cycling"],
    ]

    /// Whether the Ready screen asks about outdoors for `session`: it has a timed cardio line that names no machine, or
    /// it has no timed cardio at all and `planActivity`, the activity its plan names, is a run, a walk, a hike or a ride.
    static func isOffered(for session: WorkoutProgram.SessionSuggestion, planActivity: WorkoutActivityType?) -> Bool {
        let lines = cardioLines(of: session)
        guard lines.isEmpty else { return lines.contains(where: isOutdoorLine) }
        return planActivity.flatMap(activity(for:)) != nil
    }

    /// The choice to offer first, by the plan's own activity, else by its lines' words, else by its title's: nil when
    /// they say nothing or name more than one.
    static func suggested(
        for session: WorkoutProgram.SessionSuggestion, planActivity: WorkoutActivityType?
    ) -> GuidedOutdoorActivity? {
        guard isOffered(for: session, planActivity: planActivity) else { return nil }
        if let planned = planActivity.flatMap(activity(for:)) { return planned }
        let lines = cardioLines(of: session).filter(isOutdoorLine)
        let named = Set(lines.flatMap(activities(in:)))
        return named.isEmpty ? only(activities(in: session.title)) : only(named)
    }

    /// The outdoor activity `type` is, or nil for one that isn't a run, a walk, a hike or a ride outdoors.
    static func activity(for type: WorkoutActivityType) -> GuidedOutdoorActivity? {
        switch type {
        case .running: .run
        case .walking, .hiking: .walk
        case .cycling: .ride
        default: nil
        }
    }

    /// The session's timed cardio lines: its segments' own, and those the run will expand into segments when it starts.
    private static func cardioLines(of session: WorkoutProgram.SessionSuggestion) -> [String] {
        session.exercises.compactMap { step in
            if let segment = step.segment { return segment.descriptor }
            guard WorkoutTimedSessions.isDescriptor(step) else { return nil }
            switch WorkoutTimedSessions.classify(step.name) {
            case .steady, .intervals: return step.name
            case .mobilityFlow, .gentleStretch, nil: return nil
            }
        }
    }

    /// The activities `text` names.
    private static func activities(in text: String) -> Set<GuidedOutdoorActivity> {
        let said = words(of: text)
        return Set(GuidedOutdoorActivity.allCases.filter { !(words[$0] ?? []).isDisjoint(with: said) })
    }

    /// The one activity in `named`, or nil for none or several.
    private static func only(_ named: Set<GuidedOutdoorActivity>) -> GuidedOutdoorActivity? {
        named.count == 1 ? named.first : nil
    }
}
