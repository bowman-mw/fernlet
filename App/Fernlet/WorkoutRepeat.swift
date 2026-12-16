import Foundation
import FernletDomainModel
import FernletFoundation

// MARK: - Repeat a past workout (owner's pick C, 2026-12-15; the planner too, 2026-12-16)
//
// The Plan workout sheet offers the same menu: there a pick fills the plan for the sheet's day instead,
// and the person saves it (``WorkoutPlanSheet``).
//
// The Suggest sheet's "Repeat a past workout": a recent strength workout, done again. It goes on today
// as the person's own planned workout and opens in the guided runner, the way a friend's shared workout
// does. The lines carry sets and reps only, never last time's weights, so the load engine suggests each
// lift's next weight from its history (`WorkoutPlanRun.engineGuidance`) instead of pinning the old one.

/// A past workout the Suggest sheet offers to do again, with the day it was done.
struct RepeatableWorkout: Identifiable, Equatable {
    /// The day-record key ("yyyy-MM-dd") it was logged on.
    let dayKey: String
    /// The logged row, as stored.
    let workout: Workout
    /// What it repeats as: its lifts' sets and reps, no weights.
    let lines: [String]

    var id: UUID { workout.id }
}

/// The pure rules behind "Repeat a past workout" (tested directly).
enum WorkoutRepeat {
    /// The most past workouts the menu offers.
    static let maxOffered = 5
    /// How far back the menu looks, in logged days.
    static let maxDaysRead = 120

    /// What `workout` repeats as, or nil when it can't be repeated: a Health import, an activity, or a
    /// workout with no lift in sets and reps (``FinishedWorkoutShare`` decides, as Share does). Each line
    /// is the share's weight-free line, with a lift logged as you go counting the sets actually done
    /// (``WorkoutSetEditing/isUnprescribed(_:in:)``), so "1 x 10 (did 10, 10, 10)" repeats as 3 sets.
    static func lines(of workout: Workout) -> [String]? {
        guard workout.mode == .strengthTraining, let share = FinishedWorkoutShare(workout) else { return nil }
        var results = (workout.exerciseResults ?? []).filter { $0.calibration != .ramp }
        // Bounded: the share's lines (at most `WorkoutPlanRun.maximumLines`).
        let lines = share.lines.filter(\.isReadable).map { line -> String in
            let key = WorkoutExerciseCatalog.normalizedName(line.name)
            guard line.setsAndReps != nil, !line.text.hasSuffix(" s"),
                  let index = results.firstIndex(where: { WorkoutExerciseCatalog.normalizedName($0.name) == key }) else {
                return line.text
            }
            let result = results.remove(at: index)
            guard WorkoutSetEditing.isUnprescribed(result, in: workout), !result.repsPerSet.isEmpty else { return line.text }
            return "\(line.name) - \(result.repsPerSet.count) x \(result.targetReps)"
        }
        return lines.contains { PlannedWorkoutRun.parsedLine($0) != nil } ? lines : nil
    }

    /// The newest workout of each name in `days` that can be repeated, newest first, at most
    /// ``maxOffered``. Bounded: the newest ``maxDaysRead`` days, each day's workouts.
    static func offers(in days: [String: FernletDay]) -> [RepeatableWorkout] {
        var offers: [RepeatableWorkout] = []
        var names = Set<String>()
        for key in days.keys.sorted(by: >).prefix(maxDaysRead) {
            guard let day = days[key] else { continue }
            for workout in day.workouts.sorted(by: { $0.loggedAt > $1.loggedAt }) {
                let name = WorkoutExerciseCatalog.normalizedName(workout.displayedName)
                guard !names.contains(name), let lines = lines(of: workout) else { continue }
                names.insert(name)
                offers.append(RepeatableWorkout(dayKey: key, workout: workout, lines: lines))
                if offers.count >= maxOffered { return offers }
            }
        }
        return offers
    }

    /// "Leg day · Mon, Dec 15": the workout's name and the day it was done (both menus' rows).
    static func menuTitle(_ offer: RepeatableWorkout) -> String {
        let date = FernletDate.date(fromDayKey: offer.dayKey) ?? .now
        return "\(offer.workout.displayedName) · \(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))"
    }

    /// The person's own planned workout `offer` repeats as.
    static func plannedWorkout(for offer: RepeatableWorkout) -> PlannedWorkout {
        var muscles = Set<MuscleGroup>()
        for line in offer.lines {
            guard let parsed = PlannedWorkoutRun.parsedLine(line),
                  let target = WorkoutExerciseCatalog.exercise(named: parsed.name) else { continue }
            muscles.formUnion(target.primaryMuscles)
        }
        if muscles.isEmpty { muscles = offer.workout.muscleGroups }
        return PlannedWorkout(name: offer.workout.name, split: FernletStore.importedSplit(kind: .strength, muscles: muscles),
                              source: .user, mode: .strengthTraining, exercises: offer.lines.joined(separator: "\n"),
                              muscleGroups: muscles, notes: "", duration: nil)
    }
}

extension FernletStore {
    /// The past workouts the Suggest sheet offers to repeat (``WorkoutRepeat/offers(in:)``).
    func repeatableWorkouts() -> [RepeatableWorkout] {
        WorkoutRepeat.offers(in: loadDays())
    }

    /// Puts `offer` on today as the person's own planned workout and returns it, or nil when the save
    /// didn't land (the row is taken back off, so trying again never makes two). The same repeat already
    /// planned today and not yet done is reused rather than added twice.
    func planRepeat(of offer: RepeatableWorkout) -> PlannedWorkout? {
        let planned = WorkoutRepeat.plannedWorkout(for: offer)
        if let existing = loadDay(for: todayKey).plannedWorkouts.first(where: {
            $0.source == .user && $0.name == planned.name && $0.exercises == planned.exercises
        }) {
            return existing
        }
        planWorkout(planned, date: todayKey)
        let isPlanned = loadDay(for: todayKey).plannedWorkouts.contains { $0.id == planned.id }
        guard isPlanned, flushPendingSnapshotSave() else {
            deletePlannedWorkout(planned, date: todayKey)
            return nil
        }
        return planned
    }
}
