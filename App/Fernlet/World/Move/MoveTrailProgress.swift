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
        /// The name the stop's first step draws (`displayedName`).
        let name: String
    }

    /// The stops, in the run's order.
    let stops: [Stop]
    /// The index of the stop holding the run's current step; ``count`` once the run is done.
    let current: Int
    /// The current step's drawn name; empty once the run is done, or when it has no steps.
    let currentName: String
    /// The stops that were skipped: every working step of the stop is marked skipped. Only a lift the
    /// planner prescribed a load for carries that mark, so a skipped stretch, hold or cardio part is
    /// never in here.
    let skipped: Set<Int>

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
    /// sets fold into the lift while a left side and a right side stay two stops. Bounded by the
    /// run's steps.
    var trailProgress: MoveTrailProgress {
        var stops: [MoveTrailProgress.Stop] = []
        var start = 0
        for index in exercises.indices.dropFirst() where !sharesTrailStop(index - 1, index) {
            stops.append(trailStop(start..<index))
            start = index
        }
        if !exercises.isEmpty { stops.append(trailStop(start..<exercises.count)) }
        let skipped = Set(stops.indices.filter { isTrailStopSkipped(stops[$0].steps) })
        guard !isDone, !exercises.isEmpty else {
            return MoveTrailProgress(stops: stops, current: stops.count, currentName: "", skipped: skipped)
        }
        // A cursor outside the run (a damaged file) reads as its nearest step.
        let step = min(max(0, exerciseIndex), exercises.count - 1)
        let current = stops.firstIndex { $0.steps.contains(step) } ?? 0
        return MoveTrailProgress(stops: stops, current: current, currentName: exercises[step].displayedName,
                                 skipped: skipped)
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
        return MoveTrailProgress.Stop(steps: steps, block: first.block, name: first.displayedName)
    }

    /// Whether the stop made of `steps` was skipped: each of its working steps is marked skipped (its
    /// warm-up sets do not count, unless it has nothing else).
    private func isTrailStopSkipped(_ steps: Range<Int>) -> Bool {
        let all = exercises[steps]
        let working = all.filter { !$0.isRampSet }
        let judged = working.isEmpty ? Array(all) : working
        return !judged.isEmpty && judged.allSatisfy { $0.tracking?.skipped == true }
    }
}
