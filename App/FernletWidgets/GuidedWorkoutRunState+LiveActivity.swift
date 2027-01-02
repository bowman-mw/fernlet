// GuidedWorkoutRunState+LiveActivity.swift
// FernletWidgets  —  compiled into BOTH the Fernlet app target AND the FernletWidgets extension.
//
// The Live Activity's side of a guided run: the snapshot the Lock Screen and the Dynamic Island draw,
// and how long one may stand before it counts as stale. It sits apart from `GuidedWorkoutRunState.swift`
// so that file needs no ActivityKit, which watchOS does not have.

import ActivityKit
import Foundation

extension GuidedWorkoutRunState {
    /// Snapshot into the Live Activity content. The three-case run phase collapses to the activity's
    /// two cases: only `.resting` shows the countdown; `.working`/`.done` render as `.working` (the
    /// activity is ended the instant a run finishes, so `.done`'s rendered phase is moot).
    /// A superset is one square of the progress row, as it is one stop on the trail.
    var contentState: WorkoutActivityAttributes.ContentState {
        let place = stopPosition
        return WorkoutActivityAttributes.ContentState(
            exerciseName: currentExercise?.displayedName ?? "",
            setNumber: currentSet,
            totalSets: totalSetsForCurrent,
            reps: drop.map { "\($0.reps)" } ?? currentExercise?.reps ?? "",
            phase: phase == .resting ? .resting : .working,
            restStartedAt: restStartedAt,
            restEndsAt: restEndsAt,
            exerciseIndex: place.index,
            totalExercises: place.count,
            holdStartsAt: holdWindow?.lowerBound,
            holdEndsAt: holdWindow?.upperBound,
            blockRaw: currentExercise?.blockRaw,
            sideRaw: currentExercise?.sideRaw,
            load: currentLoad,
            paceRaw: currentExercise?.segment?.paceRaw,
            round: currentExercise?.segment?.round,
            rounds: currentExercise?.segment?.rounds,
            zone: currentZone,
            warmUpSet: warmUpPosition?.index,
            warmUpSets: warmUpPosition?.count,
            isPaused: isPaused ? true : nil,
            pausedSecondsLeft: pausedSecondsLeft,
            isDrop: drop == nil ? nil : true,
            isDropToFailure: drop != nil && currentExercise?.dropSet?.reps == nil ? true : nil,
            nextName: switchesTo?.displayedName,
            isLastSet: isOnLastSet
        )
    }

    /// Whether the run is in a rest whose timer has run out at `now`. Never while paused (nothing counts
    /// then) and never for a rest with no window.
    func isRestOver(at now: Date) -> Bool {
        guard phase == .resting, !isPaused, let start = restStartedAt, let end = restEndsAt, end > start else {
            return false
        }
        return now >= end
    }

    /// Named stale-date budgets (mirrors the old ContentState.Staleness).
    ///
    /// Generous enough that a real long rest or set never trips them — they exist only to retire an
    /// orphaned activity. Owner, 2026-12-01 (state-map risk `guided-workout-run#1`): a step goes stale
    /// only this long after its own expected time — a "45 min" walk line 75 minutes in, not 30 — and a
    /// rest this long after its end (it was ten minutes, which a long over-rest reached).
    enum Staleness {
        static let restGrace: TimeInterval = 30 * 60
        static let workingCap: TimeInterval = 30 * 60
    }

    /// When this snapshot should be treated as stale (paused/orphaned), given when it is posted: a
    /// rest's end, a hold's end, or the working step's own expected time from the posting (a
    /// descriptor line the minutes it names, a set ``workSecondsPerSet``), plus the grace. A paused run's
    /// card stands for as long as the run itself would (``abandonedAfter``): nothing on it is counting.
    func staleDate(postedAt now: Date) -> Date {
        guard !isPaused else { return now.addingTimeInterval(Self.abandonedAfter) }
        if phase == .resting, let end = restEndsAt {
            return end.addingTimeInterval(Staleness.restGrace)
        }
        if let hold = holdWindow {
            return hold.upperBound.addingTimeInterval(Staleness.restGrace)
        }
        return now.addingTimeInterval(TimeInterval(expectedStepSeconds) + Staleness.workingCap)
    }

    /// A rep-counted set's working time, as the time-left estimate counts it (the domain's
    /// `WorkoutSessionTime.workSecondsPerSet`).
    nonisolated static let workSecondsPerSet = 45

    /// How long the current working step is expected to take: a descriptor line (`sets == 0`) the
    /// minutes it names (``descriptorSeconds(named:fallback:)``, five without), any other step one
    /// set's ``workSecondsPerSet``. Zero with no step.
    var expectedStepSeconds: Int {
        guard let exercise = currentExercise else { return 0 }
        guard exercise.sets < 1 else { return Self.workSecondsPerSet }
        return Self.descriptorSeconds(named: exercise.name, fallback: 300)
    }
}
