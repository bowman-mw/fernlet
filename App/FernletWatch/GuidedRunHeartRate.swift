//
//  GuidedRunHeartRate.swift
//  Fernlet and FernletWatch
//
//  What one guided workout's heart rate has shown so far, beside the cardio cue (watch plan step 5): which
//  lifts it stayed high in (`LiftHeartRateEasing`), and how much of a cardio workout sat above its target
//  (`CardioTargetTally`). On the iPhone `GuidedZoneDirector` owns one, tells it about every move of the run, and
//  hands it each reading; on the Apple Watch `WatchHeartRateFollower` does the same (watch plan step 9). In memory
//  only, and it keeps no reading past the next one.
//
//  Compiled into the iPhone app and the watch app, with the zone nudge's timing and the easing card's lighter
//  weight, so both devices judge a heart rate and offer the easier choice by one set of rules.
//

import Foundation
import FernletDomainCore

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
        /// Resting after a set of `lift`: between two lifts the one just finished, while `step` is the next.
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
        runChanged(to: state, lines: maximum.map(LiftHeartRateEasing.Lines.init(maximum:)), at: now)
    }

    /// The run moved on to `state`, judged against `lines` (the watch's, which never has the maximum).
    mutating func runChanged(to state: GuidedWorkoutRunState?, lines: LiftHeartRateEasing.Lines?, at now: Date) {
        guard let state else {
            place = nil
            return
        }
        if state.sessionID != runID {
            self = GuidedRunHeartRate()
            runID = state.sessionID
        }
        let next = Self.place(of: state)
        if next != place { leave(for: next, lines: lines, at: now) }
        restEndsAt = state.isResting && !state.isPaused ? state.restEndsAt : nil
        if state.isPaused {
            easing.interrupted()
            tally.interrupted()
        }
    }

    /// A reading of `bpm` at `now` in the run as last told. `target` is the cardio part's range when there is one.
    mutating func reading(_ bpm: Int, at now: Date, maximum: Double, target: ClosedRange<Int>?) {
        reading(bpm, at: now, lines: LiftHeartRateEasing.Lines(maximum: maximum), target: target)
    }

    /// A reading of `bpm` at `now`, judged against `lines` (the watch's, which never has the maximum).
    mutating func reading(_ bpm: Int, at now: Date, lines: LiftHeartRateEasing.Lines, target: ClosedRange<Int>?) {
        switch place {
        case .set(_, _, let lift):
            easing.reading(bpm, at: now, lines: lines, inSetOf: lift)
        case .rest(_, _, let lift):
            judgeRest(of: lift, lines: lines, at: now)
            easing.restReading(bpm, at: now)
        case .cardio:
            if let target { tally.reading(bpm, at: now, target: target) }
        case nil:
            return
        }
    }

    /// Ends the set, rest or part the run was in, and begins the one it moved to.
    private mutating func leave(for next: Place?, lines: LiftHeartRateEasing.Lines?, at now: Date) {
        switch place {
        case .set: easing.setEnded()
        case .rest(_, _, let lift): judgeRest(of: lift, lines: lines, at: now)
        case .cardio: tally.interrupted()
        case nil: break
        }
        place = next
        restJudged = false
        if case .cardio = next { tally.partBegan(at: now) }
    }

    /// Judges the rest going on, once, when its timer has run out by `now`.
    private mutating func judgeRest(of lift: String, lines: LiftHeartRateEasing.Lines?, at now: Date) {
        guard !restJudged, let restEndsAt, now >= restEndsAt else { return }
        restJudged = true
        guard let lines else { return }
        easing.restEnded(at: restEndsAt, lines: lines, afterSetOf: lift)
    }

    /// Where `state` is: nil for a run that is over, and in a warm-up, stretch or cool-down step.
    private static func place(of state: GuidedWorkoutRunState) -> Place? {
        guard let exercise = state.currentExercise else { return nil }
        if state.isOnLift {
            return state.isResting
                ? .rest(step: exercise.id, number: state.currentSet, lift: state.restedLift?.name ?? exercise.name)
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

/// When a zone nudge is due: the heart rate has sat outside the target for ``driftSeconds``, the part has
/// had ``settleSeconds`` to take effect, this drift has not been nudged already, and the last nudge was
/// at least ``minimumGapSeconds`` ago. A pure value; the director feeds it readings and asks.
struct GuidedZoneNudgeTracker: Equatable {
    /// How long a reading must stay outside the target before a nudge.
    static let driftSeconds: TimeInterval = 30
    /// The least time between two nudges.
    static let minimumGapSeconds: TimeInterval = 60
    /// How long after a new target (a new part, a new pace) drift starts to count: a heart takes about
    /// this long to follow a change of pace.
    static let settleSeconds: TimeInterval = 30

    /// When the current target began; nil before any.
    private(set) var targetSince: Date?
    /// When the current drift began counting; nil while in range.
    private(set) var driftSince: Date?
    /// Whether this drift has been nudged already.
    private(set) var driftNudged = false
    /// When the last nudge was due.
    private(set) var lastNudgeAt: Date?

    /// A new target began at `now`: the drift clock starts over after the settle time.
    mutating func retarget(at now: Date) {
        targetSince = now
        driftSince = nil
        driftNudged = false
    }

    /// The reading went away (stale, or the session ended): any drift stops counting.
    mutating func readingLost() {
        driftSince = nil
        driftNudged = false
    }

    /// Takes one reading's verdict at `now`; returns true when a nudge is due now.
    mutating func observe(inRange: Bool, at now: Date) -> Bool {
        guard !inRange else {
            driftSince = nil
            driftNudged = false
            return false
        }
        if let targetSince, now.timeIntervalSince(targetSince) < Self.settleSeconds { return false }
        guard let since = driftSince else {
            driftSince = now
            return false
        }
        guard !driftNudged, now.timeIntervalSince(since) >= Self.driftSeconds else { return false }
        if let lastNudgeAt, now.timeIntervalSince(lastNudgeAt) < Self.minimumGapSeconds { return false }
        driftNudged = true
        lastNudgeAt = now
        return true
    }
}

/// What the easing card offers, worked out from the run.
enum GuidedEasing {
    /// One step lighter than what is being lifted, by the same step the runner's − takes (`GuidedWeightStep`,
    /// else this location's weights, else the gear's step), as the run would keep it.
    ///
    /// Nil when there is nothing lighter, no weight at all, in a strength check, whose weights are the test, and on
    /// an assisted machine, where the number is help and a smaller one is harder.
    static func lighterWeight(in run: GuidedWorkoutRunState, fineStep: Double?) -> Double? {
        guard let exercise = run.currentExercise, let tracking = exercise.tracking, tracking.isLoadable,
              tracking.calibrationRaw == nil, !DeviceExerciseCatalog.isAssistedLift(exercise.name),
              let selected = tracking.selected else { return nil }
        let next = fineStep.map { tracking.finelyStepped(direction: -1, by: $0, start: nil) }
            ?? tracking.steppedWeight(direction: -1, start: nil)
        var eased = run
        eased.selectWeight(next, forExercise: exercise.id, asPicked: fineStep != nil)
        guard let placed = eased.currentExercise?.tracking?.selected, placed > 0, placed < selected - 0.01 else { return nil }
        return placed
    }
}
