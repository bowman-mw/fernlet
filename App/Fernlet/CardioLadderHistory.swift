//
//  CardioLadderHistory.swift
//  Fernlet
//
//  The app's half of cardio that builds up (watch plan step 5, section D, 2026-12-19): the logged workouts
//  `CardioLadder` works today's step out from, and the one line Move draws when the length changed.
//

import Foundation
import FernletDomainModel
import FernletFoundation

/// Reads the day history for `CardioLadder`, and says how today's cardio compares with last time.
///
/// Pure over its inputs and stores nothing: a workout deleted from the history is simply not read again.
enum CardioLadderHistory {

    /// Every guided cardio workout logged before today, oldest first. Today's own rows are left out, so
    /// logging today's session never moves today's plan.
    static func entries(days: [String: FernletDay], todayKey: String) -> [CardioLadder.Entry] {
        guard let today = FernletDate.date(fromDayKey: todayKey) else { return [] }
        let logged = days.compactMap { key, day -> (date: Date, workouts: [Workout])? in
            guard key < todayKey, day.workouts.contains(where: { $0.loggedFromGuidedSession == true && $0.type == .cardio }),
                  let date = FernletDate.date(fromDayKey: key) else { return nil }
            return (date, day.workouts)
        }
        return CardioLadder.entries(in: logged, today: today)
    }

    /// Whether `session`'s cardio is longer or shorter than the last one of its kind; nil for a session that
    /// isn't cardio, for the first of its kind, and when the length is the same.
    static func change(for session: WorkoutProgram.SessionSuggestion, entries: [CardioLadder.Entry]) -> CardioLadder.Change? {
        guard session.kind == .cardio, let line = session.exercises.first?.name else { return nil }
        return CardioLadder.change(to: line, entries: entries)
    }
}

extension CardioLadder.Change {
    /// The one line under today's workout. No numbers and no steps.
    var line: LocalizedStringResource {
        switch self {
        case .more: LocalizedStringResource("move.cardio.moreThanLastTime", defaultValue: "A little more than last time",
                                            comment: "Move tab, under today's workout: today's cardio is a little longer than the last one")
        case .less: LocalizedStringResource("move.cardio.lessThanLastTime", defaultValue: "A little less than last time",
                                            comment: "Move tab, under today's workout: today's cardio is a little shorter than the last one")
        }
    }
}

extension GuidedWorkoutRunState {
    /// Whether this workout is cardio and nothing else: timed cardio parts, and no counted lift. It decides
    /// which one question the finish screen asks.
    ///
    /// A held plank or carry in the lifting part is a lift. A warm-up, activation work, a cool-down, a stretch
    /// (wherever a coach's plan put it) and a line that is only marked done are not. Here rather than in the
    /// shared file because only the app can look an exercise up in the catalog.
    var isCardioOnly: Bool {
        exercises.contains { $0.segment != nil } && !exercises.contains { Self.isCountedLift($0) }
    }

    /// Whether a step is a lift with sets. An exercise the catalog doesn't know counts as one.
    private static func isCountedLift(_ step: Exercise) -> Bool {
        guard step.segment == nil, step.block == BlockToken.lifting, step.sets >= 1 else { return false }
        switch WorkoutExerciseCatalog.exercise(named: step.name)?.modality {
        case .mobility, .cardio: return false
        case .strength, .power, .balance, nil: return true
        }
    }
}
