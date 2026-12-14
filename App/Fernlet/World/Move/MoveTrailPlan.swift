import Foundation
import FernletDomainModel

// A plan that has not started yet, as a trail (the Move trail review, approved 2026-12-02): which of
// the plan sheet's session cards Sprout stands on, and how many stops the Move panel's "Today's
// workout" card promises. No SwiftUI here: ``MoveTrailStack`` and ``MoveTrailStrip`` draw what this says.

/// How one session card of the plan sheet draws its trail: which stop Sprout is on, whether every
/// stop is ticked, and whether Sprout is drawn at all. The three values are ``MoveTrailStack``'s own.
nonisolated struct MoveTrailStanding: Equatable, Sendable {
    /// The stop Sprout stands on; nil draws the plan untouched, with no Sprout.
    let current: Int?
    /// Every stop is ticked: the session is already logged.
    let allDone: Bool
    /// Whether Sprout is drawn. Off on a logged card that is not the one Sprout ends the day on.
    let showsCompanion: Bool

    /// The trail of the session at `index` in a plan whose sessions are, in order, `logged` or not.
    ///
    /// One Sprout for the whole sheet: it stands on the first stop of the first session not yet
    /// logged. A logged session is all ticks; a later one still to do is untouched. Once every
    /// session is logged, Sprout stands at the flag of the last card. An `index` outside `logged`
    /// draws the plan untouched.
    static func standing(at index: Int, logged: [Bool]) -> MoveTrailStanding {
        guard logged.indices.contains(index) else {
            return MoveTrailStanding(current: nil, allDone: false, showsCompanion: false)
        }
        let next = logged.firstIndex(of: false)
        guard logged[index] else {
            return MoveTrailStanding(current: index == next ? 0 : nil, allDone: false, showsCompanion: index == next)
        }
        return MoveTrailStanding(current: nil, allDone: true, showsCompanion: next == nil && index == logged.count - 1)
    }
}

/// One stop of a plan's standing trail: a movement's row, with its warm-up sets row above it when
/// the lift has one, so the plan lists the stops the runner's strip walks (a lift's warm-up sets and
/// the lift are one stop there, ``GuidedWorkoutRunState/trailProgress``).
struct MoveTrailPlanStop: Identifiable {
    /// The first row's id.
    let id: UUID
    /// The lift's warm-up sets row ("Back squat · 3 warm-up sets"); nil when the stop has none.
    let warmUps: GuidedPlanRow?
    /// The movement's row. A warm-up sets row with no lift after it stands here by itself.
    let row: GuidedPlanRow

    /// The picture in the stop's node.
    var kind: MoveTrailStopKind { row.warmUpCount > 0 ? .sets : MoveTrailStopKind.kind(for: row.step) }

    /// `rows` as stops, in order. With `folded`, a warm-up sets row joins the row after it when that
    /// is the same lift's; without, every row is its own stop (the plain look's list). Bounded by `rows`.
    static func stops(_ rows: [GuidedPlanRow], folded: Bool) -> [MoveTrailPlanStop] {
        var stops: [MoveTrailPlanStop] = []
        for row in rows {
            if folded, let last = stops.last, last.warmUps == nil, last.row.warmUpCount > 0,
               row.warmUpCount == 0, last.row.step.name == row.step.name {
                stops[stops.count - 1] = MoveTrailPlanStop(id: last.id, warmUps: last.row, row: row)
            } else {
                stops.append(MoveTrailPlanStop(id: row.id, warmUps: nil, row: row))
            }
        }
        return stops
    }
}

/// A session that has not started, counted as the trail its run will walk.
enum MoveTrailPlan {
    /// How many stops a run of `steps` has: the steps folded exactly as a run in progress folds them
    /// (``GuidedWorkoutRunState/trailProgress``), so the count a card shows before Start is the count
    /// the runner's strip shows after it. `steps` are the run's own steps, a timed line already
    /// expanded into its parts (`WorkoutTimedSessions.expand(_:feasible:)`). Bounded by `steps`.
    static func stopCount(runSteps steps: [PrescribedExercise]) -> Int {
        let exercises = steps.map { step in
            // Only what the fold reads: the block, the name, the side and the cardio segment.
            GuidedWorkoutRunState.Exercise(
                id: step.id, name: step.name, sets: step.sets, reps: step.reps, roleRaw: "",
                fromCatalog: step.fromCatalog, restSeconds: 0, holdSeconds: step.holdSeconds,
                blockRaw: step.block.rawValue, sideRaw: step.side?.rawValue,
                segment: GuidedRunTimedLog.runSegment(step.segment)
            )
        }
        // A throwaway run, never stored or mirrored: it exists to be folded.
        let run = GuidedWorkoutRunState(
            sessionID: UUID(), committedDayKey: "", intensityRaw: "", title: "", suggestionExercisesText: "",
            suggestionNotes: "", sessionKindRaw: "", exercises: exercises
        )
        return run.trailProgress.count
    }
}

extension FernletStore {
    /// How many stops the trail of `session`'s run will have, for the Move panel's "Today's workout"
    /// card; 0 for a session with nothing to walk.
    ///
    /// The steps are expanded as the run's are when it starts (`startGuidedRun`): a cardio line into
    /// its parts, a mobility flow or the gentle stretch into stretches from the planner's own pool for
    /// this space, these limits and the hidden list. The catalog is filtered only for a session that
    /// holds such a stretch line. Reads no history and writes nothing.
    func trailStopCount(for session: WorkoutProgram.SessionSuggestion) -> Int {
        guard !session.exercises.isEmpty else { return 0 }
        let stretches = WorkoutTimedSessions.needsStretches(session.exercises)
            ? WorkoutProgram.suggestablePool(in: WorkoutExerciseCatalog.allExercises,
                                             location: trainingSettings.activeWorkoutLocation, profile: settings.workoutProfile,
                                             preferences: settings.workoutExercisePreferences)
            : []
        return MoveTrailPlan.stopCount(runSteps: WorkoutTimedSessions.expand(session.exercises, feasible: stretches))
    }
}
