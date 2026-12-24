import Foundation

// Where a guided run is on its trail (the Move trail review, approved 2026-12-02). The run walks many
// more steps than the plan lists rows (twenty-odd warm-up stretches, a lift's warm-up sets, an interval's
// hard and easy parts), so the trail folds them back into stops. No SwiftUI here: the strip
// (``MoveTrailStrip``) and the finished screen's trail draw what this says.

/// A guided run as a trail: its stops, the stop the run is at, and the stops that were skipped.
nonisolated struct MoveTrailProgress: Equatable, Sendable {
    /// One stop: the run steps in a row that the trail draws as one.
    nonisolated struct Stop: Equatable, Sendable {
        /// The stop's steps, as indices into the run's `exercises`.
        let steps: Range<Int>
        /// The steps' session block (a `GuidedWorkoutRunState.BlockToken` value).
        let block: String
        /// The name the stop's first step draws (`displayedName`), or a superset's lifts: "Leg press + Leg curl".
        let name: String
    }

    /// The stops, in the run's order.
    let stops: [Stop]
    /// The index of the stop holding the run's current step; ``count`` once the run is done.
    let current: Int
    /// The current step's drawn name; empty once the run is done, or when it has no steps.
    let currentName: String
    /// The stops the run did not do, as far as it recorded: a lift whose every working set is marked
    /// skipped (only a lift the planner prescribed a load for carries that mark); a timed cardio round
    /// or a stretch-session stretch left behind with no time held; and, once the run is done, every
    /// stop after the one it ended on ("Finish early"). A warm-up, a cool-down or an unloaded hold
    /// that was skipped past is not in here: the run keeps no mark for those.
    let skipped: Set<Int>
    /// The stops behind the run that it left unfinished and can still come back to
    /// (`GuidedWorkoutRunState/wasLeftBehind(_:)`): "Skip to next exercise" left them. The strip
    /// draws them as not walked. Empty unless the run sets it.
    var leftBehind: Set<Int> = []

    /// How many stops the trail has.
    var count: Int { stops.count }
    /// Each stop's name, in order.
    var names: [String] { stops.map(\.name) }
}

extension GuidedWorkoutRunState {
    /// This run as a trail (``MoveTrailProgress``).
    ///
    /// A stop is a run of steps in a row: the whole warm-up; the whole cool-down; in the cardio block,
    /// the parts of one interval round (a part with no round is its own stop); every step of a stretch
    /// session by itself; and anywhere else, steps with the same name and side, so a lift's warm-up
    /// sets fold into the lift while a left side and a right side stay two stops. A superset is one stop,
    /// its lifts and their warm-up sets together (owner, 2026-12-23). Bounded by the run's steps.
    var trailProgress: MoveTrailProgress {
        var stops: [MoveTrailProgress.Stop] = []
        var start = 0
        let supersets = supersetGroups.map(\.span)
        for index in exercises.indices.dropFirst()
        where !supersets.contains(where: { $0.contains(index - 1) && $0.contains(index) })
            && (supersets.contains { $0.contains(index - 1) || $0.contains(index) } || !sharesTrailStop(index - 1, index)) {
            stops.append(trailStop(start..<index))
            start = index
        }
        if !exercises.isEmpty { stops.append(trailStop(start..<exercises.count)) }
        let recordsHolds = exercises.contains { $0.heldSeconds != nil }
        let skipped = Set(stops.indices.filter { isTrailStopSkipped(stops[$0].steps, recordsHolds: recordsHolds) })
        guard !isDone, !exercises.isEmpty else {
            return MoveTrailProgress(stops: stops, current: stops.count, currentName: "", skipped: skipped)
        }
        // A cursor outside the run (a damaged file) reads as its nearest step.
        let step = min(max(0, exerciseIndex), exercises.count - 1)
        let current = stops.firstIndex { $0.steps.contains(step) } ?? 0
        // A lift skipped in the superset being done is part of the stop the run is at.
        let left = Set(stops.indices.filter { stop in stop != current && stops[stop].steps.contains { wasLeftBehind($0) } })
        return MoveTrailProgress(stops: stops, current: current, currentName: exercises[step].displayedName,
                                 skipped: skipped, leftBehind: left)
    }

    /// Whether the steps at `first` and `second` (neighbours, both inside the run) are one stop.
    private func sharesTrailStop(_ first: Int, _ second: Int) -> Bool {
        let earlier = exercises[first], later = exercises[second]
        guard earlier.block == later.block else { return false }
        switch earlier.block {
        case BlockToken.warmUp, BlockToken.coolDown:
            return true
        case BlockToken.mobility:
            return false
        case BlockToken.cardio:
            guard let round = earlier.segment?.round, round == later.segment?.round else { return false }
            return earlier.segment?.descriptor == later.segment?.descriptor
        default:
            return earlier.name == later.name && earlier.sideRaw == later.sideRaw
        }
    }

    /// The stop made of `steps` (never empty).
    private func trailStop(_ steps: Range<Int>) -> MoveTrailProgress.Stop {
        let first = exercises[steps.lowerBound]
        return MoveTrailProgress.Stop(steps: steps, block: first.block, name: stopName(of: steps.lowerBound...(steps.upperBound - 1)))
    }

    /// Whether the stop made of `steps` was not done (``MoveTrailProgress/skipped``): the run ended
    /// before it; or each of its working steps is marked skipped (its warm-up sets do not count,
    /// unless it has nothing else); or it is a timed cardio or stretch-session stop the run has left
    /// with no time held. The last is judged only in a run that `recordsHolds` (some step has held
    /// time), so an older run that never recorded any reads as walked.
    private func isTrailStopSkipped(_ steps: Range<Int>, recordsHolds: Bool) -> Bool {
        let cursor = min(max(0, exerciseIndex), exercises.count - 1)
        if isDone, steps.lowerBound > cursor { return true }
        let all = exercises[steps]
        let working = all.filter { !$0.isRampSet }
        let judged = working.isEmpty ? Array(all) : working
        if !judged.isEmpty, judged.allSatisfy({ $0.tracking?.skipped == true }) { return true }
        let block = all.first?.block
        guard recordsHolds, isDone || steps.upperBound <= cursor,
              block == BlockToken.cardio || block == BlockToken.mobility,
              all.allSatisfy({ $0.holdSeconds != nil }) else { return false }
        return all.allSatisfy { ($0.heldSeconds ?? 0) == 0 }
    }
}
