//
//  FriendWorkoutReview.swift
//  Fernlet
//
//  The friend's side of a shared workout (owner's picks, 2026-12-12): the exercises that arrived, each
//  editable, with weights from the friend's own training. A weight the friend doesn't type is never
//  written into the plan, so the guided run works it out again on the day and it keeps up with their
//  later training. A typed one is written and stays.
//

import Foundation
import FernletDomainModel
import FernletExchange
import FernletFoundation

/// A shared workout being reviewed, before it becomes a planned one. Pure; the store fills it.
struct FriendWorkoutReview: Equatable {

    /// A weight and its unit.
    struct Weight: Equatable {
        /// The number.
        var value: Double
        /// The unit it is in.
        var unit: LoadUnit

        /// "135 lb".
        var text: String { "\(WorkoutLoadEngine.weightText(value)) \(unit.rawValue)" }
    }

    /// One exercise, or a line Fernlet can't split.
    struct Row: Identifiable, Equatable {
        /// Its place in the shared workout.
        let id: Int
        /// The line as it arrived, without a weight.
        let line: String
        /// The exercise's name; the whole line for one Fernlet can't split.
        let name: String
        /// Whether it has sets and reps to change.
        let isEditable: Bool
        /// The sets, editable.
        var sets: Int
        /// The reps, editable: "8", "8-12", or a hold's "30 s".
        var reps: String
        /// Whether a weight makes sense: a counted lift that isn't done with body weight alone.
        let takesWeight: Bool
        /// Fernlet's weight from the friend's own training; nil when there is none.
        let fromTraining: Weight?
        /// What the sender lifted, when they included it. Shown, never used as the friend's weight.
        let theirs: Weight?
        /// Why it clashes with the friend's limits or equipment, or nil.
        let warning: String?
        /// The weight the friend typed; nil leaves it to Fernlet.
        var typed: Weight?
        /// Whether it goes into the plan. A clash starts included.
        var isIncluded = true
        /// "3 x 8" as it arrived, while ``line`` can go into the plan as it is; nil when it can't.
        let arrivedPrescription: String?

        /// The weight the row shows: the typed one, else Fernlet's.
        var shownWeight: Weight? { typed ?? fromTraining }

        /// Whether a weight belongs on it. A lift body weight loads (a pull-up) takes one too, when the
        /// friend's history or the sender has one.
        var offersWeight: Bool { takesWeight || fromTraining != nil || theirs != nil }

        /// The plan's line. Only a typed weight is written, and a row nobody changed keeps its line, so
        /// a cue in it ("each side") isn't lost.
        var plannedLine: String {
            guard isEditable else { return line }
            if typed == nil, arrivedPrescription == "\(sets) x \(reps)" { return line }
            let base = "\(name) - \(sets) x \(reps)"
            return typed.map { "\(base) @ \($0.text)" } ?? base
        }

        /// The whole line, when it says more than the name, sets and reps the row draws and would go into
        /// the plan with them ("3 x 8 each side"): nothing is added that the review didn't show.
        var moreInLine: String? {
            guard isEditable, plannedLine == line else { return nil }
            let letters = { (text: String) in text.lowercased().filter { $0.isLetter || $0.isNumber } }
            return letters(line).replacingOccurrences(of: "×", with: "x") == letters("\(name) \(sets) x \(reps)") ? nil : line
        }
    }

    /// The workout's name, as the sender named it.
    var name: String
    /// Whether it is an activity rather than strength training.
    let isActivity: Bool
    /// The sender's notes on a planned workout; empty for a finished one.
    let notes: String
    /// Its exercises.
    var rows: [Row]

    /// The rows the plan gets.
    var includedRows: [Row] { rows.filter(\.isIncluded) }
    /// Whether the sender included their weights.
    var showsTheirWeights: Bool { rows.contains { $0.theirs != nil } }
    /// Whether some lift takes a weight and none has one from the friend's training.
    var hasNoTrainingWeights: Bool {
        let lifts = rows.filter(\.takesWeight)
        return !lifts.isEmpty && lifts.allSatisfy { $0.fromTraining == nil }
    }

    /// Reads `shared` for someone training at `location` with the history in `load` and `limits`.
    init(
        _ shared: WorkoutPlanExchangePacket.SharedWorkout, weights: [ExchangeWorkoutWeight]?,
        location: WorkoutLocation, load: WorkoutLoadContext, limits: InjuryLimits
    ) {
        name = shared.name
        isActivity = shared.kind == .cardio
        let body = shared.lines.joined(separator: "\n")
        // A planned workout with no exercises sends its notes as its lines: not said twice.
        notes = ExchangeWorkoutLine.withoutWeights(inText: shared.notes) == body ? "" : shared.notes
        let theirs = Dictionary((weights ?? []).map { ($0.line, Weight(value: $0.weight, unit: $0.unit)) },
                                uniquingKeysWith: { first, _ in first })
        rows = shared.lines.enumerated().compactMap { index, line in
            line.isEmpty ? nil : Self.row(line, at: index, theirs: theirs[index], location: location, load: load, limits: limits)
        }
    }

    /// One line as a row.
    private static func row(
        _ line: String, at index: Int, theirs: Weight?, location: WorkoutLocation, load: WorkoutLoadContext,
        limits: InjuryLimits
    ) -> Row {
        let read = WorkoutTimedSessions.classify(line) == nil ? PlannedWorkoutRun.parsedLine(line) : nil
        let target = WorkoutExerciseCatalog.exercise(named: read?.name ?? line)
        let warning = target.flatMap { Self.warning(for: $0, location: location, limits: limits) }
        guard var parsed = read else {
            return Row(id: index, line: line, name: line, isEditable: false, sets: 0, reps: "", takesWeight: false,
                       fromTraining: nil, theirs: nil, warning: warning, arrivedPrescription: nil)
        }
        // A number the parser still reads as a weight ("@ 75%") is neither the friend's nor kept in the line.
        let hasStrayWeight = parsed.weight != nil
        parsed.weight = nil
        parsed.unit = nil
        let step = WorkoutPlanRun.step(for: line, parsed: parsed, location: location, load: load)
        let guidance = step.exercise.guidance
        let counted = parsed.holdSeconds == nil
        // The exercise's own gear, not what this place has: a bench press without a bar here still takes a weight.
        let isLoadable = target.map { target in
            ([target.equipment] + target.alternativeEquipment).contains { WorkoutLoadEngine.step(for: $0, unit: .lb) != nil }
        } ?? true
        return Row(
            id: index, line: line, name: step.exercise.name, isEditable: true, sets: step.exercise.sets,
            reps: step.exercise.reps, takesWeight: counted && isLoadable,
            fromTraining: guidance?.prescription.flatMap { $0.suggested > 0 ? Weight(value: $0.suggested, unit: $0.unit) : nil },
            theirs: theirs, warning: warning,
            arrivedPrescription: hasStrayWeight ? nil : "\(step.exercise.sets) x \(step.exercise.reps)"
        )
    }

    /// Why `target` clashes with the person's limits or the place they train, in the words a trainer's
    /// plan uses; nil when it doesn't.
    private static func warning(for target: ExerciseTarget, location: WorkoutLocation, limits: InjuryLimits) -> String? {
        var reasons = FernletStore.injuryReasons(for: target, limits: limits)
        let missing = WorkoutSafetyFilter.missingEquipment(for: target, at: location)
        if !missing.isEmpty { reasons.append(FernletStore.missingEquipmentReason(missing, at: location)) }
        return reasons.isEmpty ? nil : reasons.joined(separator: "; ")
    }

    /// The planned workout this review makes, or nil when every row is off.
    func plannedWorkout() -> PlannedWorkout? {
        let kept = includedRows
        guard !kept.isEmpty else { return nil }
        var muscles = Set<MuscleGroup>()
        for row in kept {
            guard let target = WorkoutExerciseCatalog.exercise(named: row.name) else { continue }
            muscles.formUnion(target.primaryMuscles)
        }
        return PlannedWorkout(
            name: name, split: FernletStore.importedSplit(kind: isActivity ? .cardio : .strength, muscles: muscles), source: .friend,
            mode: isActivity ? .activity : .strengthTraining,
            exercises: kept.map(\.plannedLine).joined(separator: "\n"),
            muscleGroups: muscles, notes: notes, duration: nil
        )
    }
}

extension FernletStore {

    /// The review for a workout a friend shared, or nil when `packet` is a trainer's plan.
    func friendWorkoutReview(for packet: WorkoutPlanExchangePacket) -> FriendWorkoutReview? {
        guard let shared = packet.sharedWorkout else { return nil }
        let review = FriendWorkoutReview(shared, weights: packet.weights, location: trainingSettings.activeWorkoutLocation,
                                         load: friendWorkoutLoad(), limits: settings.workoutProfile.injuryLimits)
        return review.rows.isEmpty ? nil : review
    }

    /// Puts a reviewed workout on `dayKey`, beside whatever is planned there. False when every row is
    /// off or the save didn't land; the row is taken back off then, so trying again never makes two.
    func addFriendWorkout(_ review: FriendWorkoutReview, on dayKey: String) -> Bool {
        guard let planned = review.plannedWorkout() else { return false }
        planWorkout(planned, date: dayKey)
        let isPlanned = loadDay(for: dayKey).plannedWorkouts.contains { $0.id == planned.id }
        guard isPlanned, flushPendingSnapshotSave() else {
            deletePlannedWorkout(planned, date: dayKey)
            return false
        }
        return true
    }

    /// The weights a friend's planned workout shows today beside its lines, by line index ("~135 lb"):
    /// Fernlet's own for each line without a written one. They are worked out again every time, as the
    /// guided run does, so they keep up with training.
    func friendWorkoutWeights(for planned: PlannedWorkout) -> [Int: String] {
        guard planned.source == .friend else { return [:] }
        let steps = PlannedWorkoutRun.steps(for: planned, location: trainingSettings.activeWorkoutLocation, load: friendWorkoutLoad())
        var shown: [Int: String] = [:]
        for (index, step) in steps.enumerated() where !step.weightAsWritten {
            guard let prescription = step.exercise.guidance?.prescription, prescription.suggested > 0 else { continue }
            shown[index] = "~\(FriendWorkoutReview.Weight(value: prescription.suggested, unit: prescription.unit).text)"
        }
        return shown
    }

    /// ``friendWorkoutWeights(for:)`` for each friend's workout in `plans`, by plan id. Nothing is read
    /// when there is none.
    func friendWorkoutWeights(in plans: [PlannedWorkout]) -> [UUID: [Int: String]] {
        var shown: [UUID: [Int: String]] = [:]
        for planned in plans where planned.source == .friend { shown[planned.id] = friendWorkoutWeights(for: planned) }
        return shown
    }

    /// The training history both readings use: the one a planned run starts with.
    private func friendWorkoutLoad() -> WorkoutLoadContext {
        WorkoutLoadContextBuilder.build(days: loadDays(), today: day, todayKey: todayKey, settings: settings,
                                        body: effectiveUserProfile, travelDays: workoutTravelDayKeys)
    }
}
