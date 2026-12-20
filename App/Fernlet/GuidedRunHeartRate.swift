//
//  GuidedRunHeartRate.swift
//  Fernlet
//
//  What one guided workout's heart rate has shown so far, beside the cardio cue (watch plan step 5): which
//  lifts it stayed high in (`LiftHeartRateEasing`), and how much of a cardio workout sat above its target
//  (`CardioTargetTally`). `GuidedZoneDirector` owns one, tells it about every move of the run, and hands it
//  each reading. In memory only, and it keeps no reading past the next one.
//

import Foundation
import FernletDomainModel

/// One run's heart rate, followed through its sets, rests and cardio parts.
///
/// **Invariants**
/// - *Paused time counts for nothing.* A reading in a pause is dropped, and what came before it starts over.
/// - *A rest counts once, and only when its timer ran out.* A rest skipped early is the person's choice.
/// - *Easing only.* Nothing here can reach the maximum heart rate.
struct GuidedRunHeartRate {
    /// Where the run is, as far as a heart rate is concerned.
    private enum Place: Equatable {
        /// Working on a set of a lift.
        case set(step: UUID, number: Int, lift: String)
        /// Resting after a set of a lift.
        case rest(step: UUID, number: Int, lift: String)
        /// In a timed cardio part.
        case cardio(step: UUID, number: Int)
    }

    /// The run being followed; nil before the first.
    private(set) var runID: UUID?
    /// What lifting has shown.
    private(set) var easing = LiftHeartRateEasing()
    /// What cardio has shown.
    private(set) var tally = CardioTargetTally()
    private var place: Place?
    /// When the rest going on runs out; nil off a rest and while paused, when the timer stands still.
    private var restEndsAt: Date?
    /// Whether the rest going on has been judged already.
    private var restJudged = false

    /// The run moved on to `state`, or changed under it. A new run starts over; a run that went away keeps what
    /// it showed until then, so its log can still read it.
    mutating func runChanged(to state: GuidedWorkoutRunState?, maximum: Double?, at now: Date) {
        guard let state else {
            place = nil
            return
        }
        if state.sessionID != runID {
            self = GuidedRunHeartRate()
            runID = state.sessionID
        }
        let next = Self.place(of: state)
        if next != place { leave(for: next, maximum: maximum, at: now) }
        restEndsAt = state.isResting && !state.isPaused ? state.restEndsAt : nil
        if state.isPaused {
            easing.interrupted()
            tally.interrupted()
        }
    }

    /// A reading of `bpm` at `now` in the run as last told. `target` is the cardio part's range when there is one.
    mutating func reading(_ bpm: Int, at now: Date, maximum: Double, target: ClosedRange<Int>?) {
        switch place {
        case .set(_, _, let lift):
            easing.reading(bpm, at: now, maximum: maximum, inSetOf: lift)
        case .rest(_, _, let lift):
            judgeRest(of: lift, maximum: maximum, at: now)
            easing.restReading(bpm, at: now)
        case .cardio:
            if let target { tally.reading(bpm, at: now, target: target) }
        case nil:
            return
        }
    }

    /// Ends the set, rest or part the run was in, and begins the one it moved to.
    private mutating func leave(for next: Place?, maximum: Double?, at now: Date) {
        switch place {
        case .set: easing.setEnded()
        case .rest(_, _, let lift): judgeRest(of: lift, maximum: maximum ?? 0, at: now)
        case .cardio: tally.interrupted()
        case nil: break
        }
        place = next
        restJudged = false
        if case .cardio = next { tally.partBegan(at: now) }
    }

    /// Judges the rest going on, once, when its timer has run out by `now`.
    private mutating func judgeRest(of lift: String, maximum: Double, at now: Date) {
        guard !restJudged, let restEndsAt, now >= restEndsAt else { return }
        restJudged = true
        easing.restEnded(at: restEndsAt, maximum: maximum, afterSetOf: lift)
    }

    /// Where `state` is: nil for a run that is over, and in a warm-up, stretch or cool-down step.
    private static func place(of state: GuidedWorkoutRunState) -> Place? {
        guard let exercise = state.currentExercise else { return nil }
        if state.isOnLift {
            return state.isResting
                ? .rest(step: exercise.id, number: state.currentSet, lift: exercise.name)
                : .set(step: exercise.id, number: state.currentSet, lift: exercise.name)
        }
        guard state.isWorking || state.isResting, exercise.segment != nil else { return nil }
        return .cardio(step: exercise.id, number: state.currentSet)
    }
}

extension GuidedWorkoutRunState {
    /// Whether the run is on a lift, in a set or the rest after one: never a warm-up, a stretch, a cardio part,
    /// or a line with no sets that is only marked done.
    var isOnLift: Bool {
        guard isWorking || isResting, let exercise = currentExercise else { return false }
        return exercise.segment == nil && exercise.block == BlockToken.lifting && exercise.sets >= 1
    }

    /// Whether the current cardio part counts toward ``Workout/cardioAboveTarget``: every part but an interval's
    /// easy one, where the heart rate is still coming down from the hard part before it.
    var cardioPartCounts: Bool {
        guard let segment = currentExercise?.segment else { return false }
        return segment.rounds == nil || segment.paceRaw != PaceToken.easy
    }
}
