// GuidedWorkoutRunState+Supersets.swift
// FernletWidgets  —  compiled into the Fernlet app, the FernletWidgets extension and the Apple Watch app.
//
// Supersets and drop sets in a guided run (step 7 of the supersets work, owner's picks 2026-12-23). The run
// keeps each lift's sets together in `exercises`, as the plan lists them; only the cursor walks round by
// round: one set of each lift in turn with the switch between them, then the rest after the round. A drop is
// a step of its own straight after its set, with no rest before it.
//
// The rules are the domain's (`WorkoutSupersets`, `WorkoutDropSet`), spelled here because this shared file
// cannot import the domain. Tests pin the two equal: the groups, the time and the drop's weight.

import Foundation

// MARK: - What a run carries

extension GuidedWorkoutRunState {
    /// The drop a plan prescribes after each set of a lift (the domain `WorkoutDropSet`). Field names are FROZEN
    /// tokens: a run in progress stores them.
    struct DropSet: Codable, Hashable {
        /// The drop's weight, as a percentage of the set's.
        var weightPercent: Int
        /// The drop's reps; nil is "to failure".
        var reps: Int?
    }

    /// The drop being done now: what "Done drop" logs.
    struct DropStep: Codable, Hashable {
        /// Worked out from the set's weight until the person changes it; nil for a lift without a weight.
        var weight: Double?
        /// The prescribed reps, or the set's own number for a drop to failure, until the person changes it.
        var reps: Int
    }

    /// Seconds a drop adds to its set (the domain's `WorkoutDropSet.dropSeconds`).
    nonisolated static let dropSeconds = 30
    /// The switch between two lifts of a superset when the step names none (the domain's
    /// `WorkoutSupersets.defaultSwitchSeconds`).
    nonisolated static let defaultSwitchSeconds = 10
    /// How long after a drop or a switch begins a "done" tap still belongs to the set before. Longer than a double tap,
    /// since a saved run keeps whole seconds; far shorter than any set.
    nonisolated static let repeatTapSeconds: TimeInterval = 1.5
    /// The longest switch a plan can set (the domain's `WorkoutSupersets.switchRange`).
    nonisolated static let maxSwitchSeconds = 30
    /// The most lifts one superset holds (the domain's `WorkoutSupersets.maximumMembers`).
    nonisolated static let maxSupersetMembers = 6
    /// The most reps a drop can be logged with, as in the reps editor.
    nonisolated static let maxDropReps = 50

    /// One superset of the run: its lifts, and the steps it spans with their warm-up sets.
    struct SupersetGroup: Equatable {
        /// The lifts' indices, in order: two or more.
        var members: [Int]
        /// From the first lift's warm-up sets, or the first lift, to the last lift.
        var span: ClosedRange<Int>
    }

    /// What comes between a set in a superset and the next one.
    enum TurnGap: Equatable {
        /// Nothing: out of a warm-up set, or on coming to the superset.
        case none
        /// The switch to the round's next lift.
        case change
        /// The rest after the round.
        case round
    }

    /// The step a superset goes to next, and what comes before it.
    struct Turn: Equatable {
        var index: Int
        var gap: TurnGap
    }
}

// MARK: - Finding the groups

extension GuidedWorkoutRunState {
    /// The run's supersets, in order: the domain's `WorkoutSupersets.groups(in:)`. Lifts in a row with the same
    /// label, warm-up sets allowed between them, two at least and ``maxSupersetMembers`` at most.
    var supersetGroups: [SupersetGroup] {
        guard exercises.contains(where: { $0.superset != nil }) else { return [] }
        var groups: [SupersetGroup] = []
        var current: (label: String, group: SupersetGroup)?
        var warmUpStart: Int?
        for (index, step) in exercises.enumerated() {
            if step.isRampSet {
                warmUpStart = warmUpStart ?? index
                continue
            }
            let lead = warmUpStart ?? index
            warmUpStart = nil
            let label = step.canGroup ? step.superset : nil
            if let label, var open = current, open.label == label, open.group.members.count < Self.maxSupersetMembers {
                open.group.members.append(index)
                open.group.span = open.group.span.lowerBound...index
                current = open
                continue
            }
            if let done = current?.group, done.members.count >= 2 { groups.append(done) }
            current = label.map { ($0, SupersetGroup(members: [index], span: lead...index)) }
        }
        if let done = current?.group, done.members.count >= 2 { groups.append(done) }
        return groups
    }

    /// The superset the step at `index` belongs to, its warm-up sets included; nil outside one.
    func supersetGroup(at index: Int) -> SupersetGroup? {
        supersetGroups.first { $0.span.contains(index) }
    }

    /// The superset being done; nil outside one.
    var currentSuperset: SupersetGroup? { supersetGroup(at: exerciseIndex) }

    /// The steps that are one exercise to the person: a whole superset, else the exercise around `index`
    /// (``exerciseSteps(around:)``). One stop on the trail, and what "Do this now" moves together.
    func stopSteps(around index: Int) -> ClosedRange<Int>? {
        supersetGroup(at: index)?.span ?? exerciseSteps(around: index)
    }

    /// What the stop made of `steps` is called: its exercise, or a superset's lifts, "Leg press + Leg curl".
    func stopName(of steps: ClosedRange<Int>) -> String {
        guard let group = supersetGroups.first(where: { $0.span == steps }) else {
            return exercises.indices.contains(steps.lowerBound) ? exercises[steps.lowerBound].displayedName : ""
        }
        return group.members.map { exercises[$0].displayedName }.joined(separator: " + ")
    }

    /// The current step's place among the run's stops, with a superset as one, and how many there are. Every step
    /// outside a superset counts by itself.
    var stopPosition: (index: Int, count: Int) {
        let groups = supersetGroups
        let folded = groups.reduce(0) { $0 + $1.span.count - 1 }
        let before = groups.reduce(0) { total, group in
            guard group.span.lowerBound < exerciseIndex else { return total }
            return total + min(exerciseIndex, group.span.upperBound) - group.span.lowerBound
        }
        return (exerciseIndex - before, exercises.count - folded)
    }
}

// MARK: - The order of a superset

extension GuidedWorkoutRunState {
    /// How many sets of the step at `index` are finished. In a superset each step keeps its own count
    /// (``Exercise/turnSets``). Elsewhere: all of a step behind the run, the current step's finished sets, and for a
    /// step ahead the ones done before the run left it.
    func finishedSets(at index: Int) -> Int {
        guard exercises.indices.contains(index) else { return 0 }
        let step = exercises[index]
        let total = max(1, step.sets)
        let kept = min(max(0, step.leftAfterSets ?? step.turnSets ?? 0), total)
        if supersetGroup(at: index) != nil { return kept }
        if index < exerciseIndex || isDone { return total }
        return index == exerciseIndex ? setsCompletedForCurrent : kept
    }

    /// Sets of a superset's step still to do; none once it is skipped.
    func turnsLeft(at index: Int) -> Int {
        guard exercises.indices.contains(index) else { return 0 }
        let step = exercises[index]
        guard step.leftAfterSets == nil, step.tracking?.skipped != true else { return 0 }
        return max(0, max(1, step.sets) - (step.turnSets ?? 0))
    }

    /// Where `group` goes after a set of the step at `index` (nil on coming to it), or nil when it is over.
    ///
    /// The warm-up sets of every lift come first. Then the lift with the fewest sets done, and from there the
    /// round's next lift that has a set left, or the first one that has, after the round's rest.
    func nextTurn(in group: SupersetGroup, after index: Int?) -> Turn? {
        if let warmUp = group.span.first(where: { exercises[$0].isRampSet && turnsLeft(at: $0) > 0 }) {
            return Turn(index: warmUp, gap: .none)
        }
        let open = group.members.filter { turnsLeft(at: $0) > 0 }
        guard let first = open.first else { return nil }
        guard let index, group.members.contains(index) else {
            let fewest = open.min { finishedSets(at: $0) < finishedSets(at: $1) } ?? first
            return Turn(index: fewest, gap: .none)
        }
        if let later = open.first(where: { $0 > index }) { return Turn(index: later, gap: .change) }
        return Turn(index: first, gap: .round)
    }

    /// The lift that follows the current set with no rest: the round's next one. Nil outside a superset, on a
    /// warm-up set, and when the round's rest or the superset's end comes next.
    var switchesTo: Exercise? {
        guard isWorking, let group = currentSuperset else { return nil }
        return changeAfter(exerciseIndex, in: group)
    }

    /// The lift that follows the next set, while resting inside a superset or before one.
    var switchesToAfterNext: Exercise? {
        guard isResting, let group = currentSuperset else { return nil }
        return changeAfter(exerciseIndex, in: group)
    }

    /// The round's next lift after the one at `index`, when it has a set left.
    private func changeAfter(_ index: Int, in group: SupersetGroup) -> Exercise? {
        guard group.members.contains(index) else { return nil }
        return group.members.first { $0 > index && turnsLeft(at: $0) > 0 }.map { exercises[$0] }
    }

    /// The rest the current set is followed by: between its own sets, after the round, or before the next lift.
    /// Nil when none comes: a switch, a step that is no lift, the last set of the run.
    var restAfterCurrentSet: Int? {
        guard let exercise = currentExercise else { return nil }
        if let group = currentSuperset {
            guard group.members.contains(exerciseIndex) else { return nil }
            if switchesTo != nil || switchesToAfterNext != nil { return nil }
            return isBeforeLastSet ? roundRest(of: group) : restBeforeNextLift(after: group.span.upperBound)
        }
        if currentSet < totalSetsForCurrent { return exercise.restSeconds }
        return restBeforeNextLift(after: exerciseIndex)
    }

    /// The rest after each round: the first lift's.
    func roundRest(of group: SupersetGroup) -> Int {
        group.members.first.map { max(0, exercises[$0].restSeconds) } ?? 0
    }

    /// The switch after a set of `step`.
    static func switchSeconds(after step: Exercise) -> Int {
        max(0, step.switchSeconds ?? defaultSwitchSeconds)
    }

    /// Whether anything is left to do after the current lift, whatever is left of it: another lift of its
    /// superset, or a later step.
    var hasStepAfterCurrentLift: Bool {
        guard let group = currentSuperset else { return exerciseIndex < exercises.count - 1 }
        return group.span.contains { $0 != exerciseIndex && turnsLeft(at: $0) > 0 }
            || group.span.upperBound < exercises.count - 1
    }

    /// Whether the current set is followed by another set of the same lift, or by another round of its superset.
    var isBeforeLastSet: Bool {
        guard let group = currentSuperset else { return currentSet < totalSetsForCurrent }
        return group.span.contains { turnsLeft(at: $0) > ($0 == exerciseIndex && drop == nil ? 1 : 0) }
    }

    /// The steps after the current one, in the order they are reached: a superset's other lifts with sets left, the
    /// round's next first, then the steps after it.
    var stepsAhead: [Int] {
        guard let group = currentSuperset else {
            return exercises.indices.filter { $0 > exerciseIndex }
        }
        let open = group.span.filter { $0 != exerciseIndex && turnsLeft(at: $0) > 0 }
        return open.filter { $0 > exerciseIndex } + open.filter { $0 < exerciseIndex }
            + exercises.indices.filter { $0 > group.span.upperBound }
    }

    /// Whether finishing what is on screen finishes the workout: the last set of the last lift, and its drop when
    /// it has one.
    var isOnLastSet: Bool {
        guard currentSet >= totalSetsForCurrent, !hasStepAfterCurrentLift else { return false }
        return drop != nil || currentExercise?.dropSet == nil
    }

    /// Moves on after a set of a superset, its drop included: the round's next lift, the rest after the round, or
    /// out of the superset.
    mutating func takeNextTurn(in group: SupersetGroup, now: Date) {
        guard let exercise = currentExercise else { return }
        // Skipped: the person wants the next one now.
        let wasSkipped = exercise.leftAfterSets != nil
        guard let turn = nextTurn(in: group, after: exerciseIndex) else {
            leave(group, wasSkipped: wasSkipped, now: now)
            return
        }
        justDoneLift = nil
        enter(turn.index, atSet: finishedSets(at: turn.index) + 1, now: now)
        guard !wasSkipped else { return }
        switch turn.gap {
        case .none: return
        case .change:
            turnBeganAt = now
            beginSwitch(seconds: Self.switchSeconds(after: exercise), now: now)
        case .round: beginRest(seconds: roundRest(of: group), now: now)
        }
    }

    /// Leaves a finished superset for the step after it, with the rest between lifts, or finishes the run.
    private mutating func leave(_ group: SupersetGroup, wasSkipped: Bool, now: Date) {
        let last = currentExercise?.id
        justDoneLift = wasSkipped ? nil : last
        guard group.span.upperBound < exercises.count - 1 else {
            finish(at: now)
            return
        }
        let rest = wasSkipped ? nil : restBeforeNextLift(after: group.span.upperBound)
        arrive(at: group.span.upperBound + 1, now: now)
        guard let rest else { return }
        restAfterLift = last
        beginRest(seconds: rest, now: now)
    }

    /// Starts the switch to the lift now current. Its set, and its tempo or hold, begins when the switch is over.
    private mutating func beginSwitch(seconds: Int, now: Date) {
        guard seconds > 0 else { return }
        let end = now.addingTimeInterval(TimeInterval(seconds))
        switchEndsAt = end
        setStartedAt = end
    }

    /// Whether a "done" tap at `now` is the second of a double tap: a drop or the superset's next lift has only just
    /// come up under the same button. Every button asks this first; after any other set the rest catches the second tap.
    func isRepeatTap(at now: Date) -> Bool {
        guard isWorking, let turnBeganAt else { return false }
        let since = now.timeIntervalSince(turnBeganAt)
        return since >= 0 && since < Self.repeatTapSeconds
    }

    /// When the switch going on at `now` ends; nil when there is none.
    func switchEnd(at now: Date) -> Date? {
        guard isWorking, drop == nil, let switchEndsAt, (pausedAt ?? now) < switchEndsAt else { return nil }
        return switchEndsAt
    }

    /// Whole seconds left of the switch at `now`, or when the run was paused; nil when there is none.
    func switchSecondsLeft(at now: Date) -> Int? {
        switchEnd(at: now).map { Int(max(0, $0.timeIntervalSince(pausedAt ?? now)).rounded(.up)) }
    }

    /// The lifts of a superset that was just finished, or the one lift, to ask "How was the last rep?" about, in
    /// order. Empty when there is none to ask about (``justDoneLift``).
    var lastRepLifts: [Exercise] {
        guard let justDoneLift, let index = exercises.firstIndex(where: { $0.id == justDoneLift }) else { return [] }
        guard let group = supersetGroup(at: index) else { return [exercises[index]].filter(\.asksLastRep) }
        return group.members.filter { (exercises[$0].turnSets ?? 0) >= max(1, exercises[$0].sets) }
            .map { exercises[$0] }.filter(\.asksLastRep)
    }

    /// Takes the label off every lift that is in no superset any more, because its partner left.
    mutating func dropLoneSupersetLabels() {
        let members = Set(supersetGroups.flatMap(\.members))
        for index in exercises.indices where exercises[index].superset != nil && !members.contains(index) {
            exercises[index].superset = nil
            exercises[index].switchSeconds = nil
            if index == exerciseIndex { exercises[index].turnSets = nil }
        }
    }
}

// MARK: - Time

extension GuidedWorkoutRunState {
    /// Seconds one set of `step` takes: its hold and lead-in, else `work` and its drop.
    static func setSeconds(of step: Exercise, work: Int) -> Int {
        if let hold = step.holdSeconds { return hold + (step.segment == nil ? step.holdLeadIn : 0) }
        return work + (step.dropSet == nil ? 0 : dropSeconds)
    }

    /// Seconds left of `group`: its warm-up sets, then its sets in the order the run walks them, with the switches
    /// and round rests between. The domain's `WorkoutSupersets.seconds(of:in:rest:)` from where the run is.
    /// Bounded by the sets left.
    func secondsLeft(of group: SupersetGroup, workSecondsPerSet: Int) -> Int {
        var left = group.members.map { turnsLeft(at: $0) }
        let finished = { (place: Int, left: [Int]) in max(1, self.exercises[group.members[place]].sets) - left[place] }
        var total = 0
        for index in group.span where exercises[index].isRampSet {
            total += turnsLeft(at: index) * Self.setSeconds(of: exercises[index], work: workSecondsPerSet)
        }
        var place: Int?
        if group.span.contains(exerciseIndex) {
            if isResting { total += inFlightRestSeconds(fallback: roundRest(of: group)) }
            place = group.members.firstIndex(of: exerciseIndex)
            if drop != nil {
                total += Self.dropSeconds
            } else if let place, left[place] > 0 {
                total += Self.setSeconds(of: exercises[exerciseIndex], work: workSecondsPerSet)
                left[place] -= 1
            }
        }
        for _ in 0..<left.reduce(0, +) {
            let open = left.indices.filter { left[$0] > 0 }
            guard let first = open.first else { break }
            let next: Int
            if let here = place {
                let later = open.first { $0 > here }
                total += later == nil ? roundRest(of: group) : Self.switchSeconds(after: exercises[group.members[here]])
                next = later ?? first
            } else {
                next = open.min { finished($0, left) < finished($1, left) } ?? first
            }
            total += Self.setSeconds(of: exercises[group.members[next]], work: workSecondsPerSet)
            left[next] -= 1
            place = next
        }
        return total
    }
}

// MARK: - Drop sets

extension GuidedWorkoutRunState {
    /// Whether the drop after a set is on screen.
    var isOnDrop: Bool { isWorking && drop != nil }

    /// The current step's record with the weight on screen: the drop's while one is done.
    var currentTracking: Tracking? {
        guard var tracking = currentExercise?.tracking else { return nil }
        if let drop { tracking.selected = drop.weight }
        return tracking
    }

    /// Goes from the set just finished straight to its drop.
    mutating func beginDrop(now: Date) {
        guard let exercise = currentExercise, let planned = exercise.dropSet else { return }
        let weight = exercise.tracking.flatMap { $0.isLoadable ? $0.selected : nil }
        drop = DropStep(weight: weight.flatMap { exercise.dropWeight(after: $0) },
                        reps: planned.reps ?? exercise.reps(ofSet: currentSet) ?? 0)
        switchEndsAt = nil
        turnBeganAt = now
        setStartedAt = now
    }

    /// Leaves the drop out and moves on. Nothing of it is logged.
    mutating func skipDrop(now: Date) {
        guard isOnDrop else { return }
        resume(now: now)
        drop = nil
        moveOn(now: now)
    }

    /// Changes the drop's weight, placed as ``selectWeight(_:forExercise:asPicked:)`` places a set's.
    mutating func setDropWeight(_ weight: Double, asPicked: Bool = false) {
        guard isOnDrop, weight.isFinite, let tracking = currentExercise?.tracking, tracking.isLoadable,
              let placed = asPicked ? max(0.5, (weight * 2).rounded() / 2) : tracking.snapped(weight) else { return }
        drop?.weight = placed
    }

    /// Changes the drop's reps.
    mutating func setDropReps(_ reps: Int) {
        guard isOnDrop else { return }
        drop?.reps = min(max(0, reps), Self.maxDropReps)
    }

    /// Writes the drop as a row straight after its set, as the reps editor writes one: its reps, its weight, and the
    /// mark that says it is a drop. A row the editor already gave this set's drop is replaced. Nothing for a lift
    /// without a record, or past the most rows it keeps.
    mutating func recordDrop() {
        guard let drop, exercises.indices.contains(exerciseIndex), var tracking = exercises[exerciseIndex].tracking else { return }
        let exercise = exercises[exerciseIndex]
        var reps = tracking.actualReps ?? Array(repeating: tracking.targetReps, count: totalSetsForCurrent)
        var drops = Tracking.rows(count: reps.count, drops: tracking.actualDrops).map(\.isDrop)
        var weights = tracking.actualWeights ?? exercise.rowWeights(count: reps.count, drops: drops)
        guard let row = Tracking.row(ofSet: currentSet, drops: drops) else { return }
        let place = row + 1
        if drops.indices.contains(place), drops[place] {
            reps.remove(at: place)
            drops.remove(at: place)
            if weights?.indices.contains(place) == true { weights?.remove(at: place) }
        }
        guard reps.count < Tracking.maxSets, weights == nil || weights?.count == reps.count else { return }
        let setWeight = weights?[row] ?? 0
        reps.insert(drop.reps, at: place)
        drops.insert(true, at: place)
        weights?.insert(drop.weight ?? setWeight, at: place)
        tracking.actualReps = reps
        tracking.actualDrops = drops
        tracking.actualWeights = weights
        exercises[exerciseIndex].tracking = tracking
    }
}

extension GuidedWorkoutRunState.Exercise {
    /// Whether this step can be a superset's lift: the domain's `WorkoutSupersets.canGroup(_:)`.
    var canGroup: Bool {
        block == GuidedWorkoutRunState.BlockToken.lifting && sets >= 1 && segment == nil && !isRampSet
    }

    /// The weight of a drop after a set at `setWeight`: the planned part of it, on the heaviest load the location
    /// owns that is no heavier, else rounded down to the gear's step, never below one (the domain's
    /// `WorkoutDropSet.weight(after:step:)`). Nil without a drop or a step.
    func dropWeight(after setWeight: Double) -> Double? {
        guard let dropSet, let tracking, let step = tracking.step, step > 0 else { return nil }
        let raw = setWeight * Double(dropSet.weightPercent) / 100
        if let loads = tracking.loads, let lightest = loads.first {
            if let owned = loads.last(where: { $0 <= raw + 0.01 }) { return owned }
            if !tracking.windowMayBeCut(direction: -1) { return lightest }
        }
        return max(step, (raw / step).rounded(.down) * step)
    }

    /// The reps of set `number` (1-based), its drops not counted; nil for a step that keeps no record.
    func reps(ofSet number: Int) -> Int? {
        guard let tracking else { return nil }
        guard let edited = tracking.actualReps, let row = GuidedWorkoutRunState.Tracking.row(ofSet: number, drops: tracking.rowDrops),
              edited.indices.contains(row) else { return tracking.targetReps }
        return edited[row]
    }

    /// What `count` rows of the record weigh when no edit says otherwise: each set at the weight it was done at
    /// (``GuidedWorkoutRunState/Tracking/setWeights(count:)``), each drop at its planned part of that. Nil for a
    /// lift without a weight.
    func rowWeights(count: Int, drops: [Bool]?) -> [Double]? {
        guard let perSet = tracking?.setWeights(count: count), !perSet.isEmpty else { return nil }
        return GuidedWorkoutRunState.Tracking.rows(count: count, drops: drops).map { row in
            let weight = perSet[min(row.set, perSet.count) - 1]
            return row.isDrop ? dropWeight(after: weight) ?? weight : weight
        }
    }
}

extension GuidedWorkoutRunState.Tracking {
    /// The drop marks of the record's rows: one for each row, none marked when the record has no drops.
    var rowDrops: [Bool]? { actualDrops ?? actualReps.map { Array(repeating: false, count: $0.count) } }

    /// The set (1-based) each of `count` rows belongs to, and whether the row is that set's drop. A drop in the
    /// first row, which only a damaged file has, reads as part of the first set.
    static func rows(count: Int, drops: [Bool]?) -> [(set: Int, isDrop: Bool)] {
        var set = 0
        return (0..<min(max(0, count), maxSets)).map { row in
            let isDrop = drops?.indices.contains(row) == true && drops?[row] == true
            if !isDrop { set += 1 }
            return (max(1, set), isDrop)
        }
    }

    /// The row of set `number` (1-based) among rows with these drop marks; nil past the last one. With no marks the
    /// rows are the sets.
    static func row(ofSet number: Int, drops: [Bool]?) -> Int? {
        guard number >= 1 else { return nil }
        guard let drops else { return number - 1 }
        return drops.indices.filter { !drops[$0] }.dropFirst(number - 1).first
    }
}
