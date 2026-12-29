import FernletDomainModel
import FernletFoundation
import Foundation

/// The planned workout an exercise's page was opened from.
nonisolated struct PlannedExerciseSource: Hashable, Sendable {
    /// ``PlannedWorkout/id``.
    let workoutID: UUID
    /// The day it is planned for.
    let dayKey: String
}

/// What an exercise's page shows of the coach's.
struct CoachExerciseContent: Equatable {
    /// The backup the coach picked, when it can take the exercise's place on that day.
    struct Backup: Equatable {
        /// Fernlet's stored name for it.
        let name: String
        /// It is done without a weight.
        let needsNoWeight: Bool
    }

    /// The coach's name as it stands in a sentence. Looked up for the page, never stored with a plan.
    let coach: String
    /// The stored name of the exercise.
    let name: String
    /// What the plan calls it: the coach's name for it, or Fernlet's.
    let title: String
    /// ``title`` as it stands inside a sentence, "goblet squat".
    let titleInSentence: String
    /// The coach has a video of it.
    let hasVideo: Bool
    /// That video, once it is on this phone.
    let video: CoachKeptFile?
    /// The coach's words.
    let words: CoachExerciseWords?
    /// "4 × 8 to 10, rest 120 s"; nil when the workout doesn't say it in figures.
    let plan: CoachPlannedSets?
    /// What "Swap for today" offers; nil when it can't be done now.
    let backup: Backup?
}

/// The sets of a planned exercise in figures.
nonisolated struct CoachPlannedSets: Equatable, Sendable {
    let sets: Int
    /// As the plan has them: "8-10", "30 s".
    let reps: String
    let rest: Int?

    /// Reads a plan's `line`; nil when it isn't sets and reps.
    @MainActor init?(line: String) {
        guard let parsed = PlannedWorkoutRun.parsedLine(line) else { return nil }
        (sets, reps, rest) = (parsed.sets, parsed.reps, WorkoutPacingCue.restSeconds(inLine: line))
    }
}

extension FernletStore {
    /// The planned workout `source` means, while it is still planned.
    private func plannedWorkout(_ source: PlannedExerciseSource) -> PlannedWorkout? {
        let day = source.dayKey == todayKey ? self.day : loadDay(for: source.dayKey)
        return day.plannedWorkouts.first { $0.id == source.workoutID }
    }

    /// The coach a planned workout came from, as written in a sentence. Nil for any other plan, also one that only claims to be from this
    /// coach, for a coach this phone doesn't know, and wherever nothing about a coach may be shown.
    func shownCoach(of row: PlannedWorkout) -> String? {
        guard let id = row.coach?.id, let coach = coachesInSettings.first(where: { $0.coachID == id }), coachBook.isPlan(row.id, from: id) else { return nil }
        return CoachMeetName.inSentence(coach.name)
    }

    /// Reads the coaches and their files again, for a screen that is about to show ``shownCoach(of:)`` or ``coachExercise(_:in:)``.
    func refreshShownCoaches() {
        guard mayShowCoaches else { return }
        coachBook.refresh()
        coachFiles.refresh()
    }

    /// What the coach has to say about the exercise stored as `name` in a planned workout; nil when that is nothing.
    func coachExercise(_ name: String, in source: PlannedExerciseSource) -> CoachExerciseContent? {
        guard mayShowCoaches, let row = plannedWorkout(source) else { return nil }
        return coachExercise(name, of: row, on: source.dayKey)
    }

    /// The same, of a planned workout at hand.
    func coachExercise(_ name: String, of row: PlannedWorkout, on dayKey: String) -> CoachExerciseContent? {
        guard let coach = shownCoach(of: row), let said = row.coach, let id = said.id else { return nil }
        let videoID = said.videoIDs[name], words = said.words[name].flatMap(CoachExerciseWords.init)
        let backup = coachBackup(for: name, of: row, on: dayKey)
        guard videoID != nil || words != nil || backup != nil else { return nil }
        return CoachExerciseContent(
            coach: coach, name: name, title: said.exerciseNames[name] ?? ExerciseHowToCatalog.displayName(for: name),
            titleInSentence: CoachExerciseCopy.inSentence(name, said),
            hasVideo: videoID != nil, video: videoID.flatMap { coachFiles.video($0, from: id) }, words: words,
            plan: row.exerciseLines.first { CoachDayChange.isLine($0, of: name) }.flatMap(CoachPlannedSets.init(line:)), backup: backup)
    }

    // MARK: Swap for today

    /// Whether a planned workout may be changed for its day: it really is this coach's, it is still to be done, on this day or a later one,
    /// and no guided workout is under way, here or on the watch.
    private func mayChangeForDay(_ row: PlannedWorkout, on dayKey: String) -> Bool {
        guard shownCoach(of: row) != nil, dayKey >= todayKey, guidedRunState?.isDone ?? true else { return false }
        let workouts = dayKey == todayKey ? day.workouts : loadDay(for: dayKey).workouts
        return !workouts.contains { $0.plannedWorkoutID == row.id }
    }

    /// The coach's backup for `name`, if it can take its place now: Fernlet knows it, it isn't in the workout already, and it passes the
    /// check a plan's own page makes, on what the person avoids and what their place has.
    private func coachBackup(for name: String, of row: PlannedWorkout, on dayKey: String) -> CoachExerciseContent.Backup? {
        guard let backup = row.coach?.backups[name], mayChangeForDay(row, on: dayKey), CoachDayChange.swapped(row, name, for: backup) != nil,
              let target = WorkoutExerciseCatalog.exercise(named: backup),
              CoachPlanSafetyCheck.reason(for: target, at: trainingSettings.activeWorkoutLocation, limits: settings.workoutProfile.injuryLimits) == nil
        else { return nil }
        return .init(name: backup, needsNoWeight: target.equipment == .bodyweight || target.equipment == .none)
    }

    /// Puts the coach's backup in the place of `name` on that day only. False, with nothing changed, when it can't be done any more.
    func swapForDay(_ name: String, in source: PlannedExerciseSource) -> Bool {
        guard mayShowCoaches, let row = plannedWorkout(source), let backup = coachBackup(for: name, of: row, on: source.dayKey),
              let changed = CoachDayChange.swapped(row, name, for: backup.name) else { return false }
        planWorkout(changed, date: source.dayKey)
        FernletAuditLog.log("coach.exercise.swapped")
        return true
    }

    /// Takes `name` out of that day's workout, and the workout with it when nothing else is in it. False, with nothing changed, when it
    /// can't be done any more.
    func skipForDay(_ name: String, in source: PlannedExerciseSource) -> Bool {
        guard mayShowCoaches, let row = plannedWorkout(source), mayChangeForDay(row, on: source.dayKey),
              let changed = CoachDayChange.skipped(row, name) else { return false }
        if changed.exerciseLines.isEmpty {
            deletePlannedWorkout(row, date: source.dayKey)
        } else {
            planWorkout(changed, date: source.dayKey)
        }
        FernletAuditLog.log("coach.exercise.skipped")
        return true
    }
}
