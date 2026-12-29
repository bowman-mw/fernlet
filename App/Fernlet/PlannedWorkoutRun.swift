//
//  PlannedWorkoutRun.swift
//  Fernlet
//
//  Comparison report idea 17 (2026-10-20): run coach-imported and user-planned workouts in the guided
//  runner. Until now only the app's own generated sessions could be guided; a workout planned ahead in
//  the plan sheet, or put on the calendar by a coach's plan, could only be ticked off ("log it").
//
//  A planned row for today now offers "Start". Its lines become the runner's steps as written — sets ×
//  reps, timed holds, timed cardio and mobility lines, and a plain "mark done" step for anything else
//  (`WorkoutPlanRun` in FernletDomainModel decides; this file reads the lines with the app's own
//  `ExerciseLineParser`). Nothing is filtered or dropped and no warm-up or cool-down is added. A weight
//  the line names is preselected as written; a catalog lift whose line names none gets the load
//  engine's suggestion. Finishing logs what was done, with structured results, as any guided run does,
//  and completes the planned row exactly as "log it" does — the logged row carries the plan's id, so
//  removing it puts the plan back.
//

import Foundation
import DiaryStore
import FernletDomainModel
import FernletFoundation

/// The app's half of running a planned workout in the guided runner: reading its lines, the session
/// the runner walks, and the workout a finished run logs.
enum PlannedWorkoutRun {

    /// Whether `planned` can be run in the guided runner: it has at least one line, and no more than
    /// `WorkoutPlanRun/maximumLines` — a longer plan stays one tap to log, so no line is ever left out
    /// of a run.
    static func canGuide(_ planned: PlannedWorkout) -> Bool {
        let count = planned.exerciseLines.count
        return count > 0 && count <= WorkoutPlanRun.maximumLines
    }

    // MARK: Reading a line

    /// A sets × reps line whose "reps" carry a distance, time or energy unit ("Row - 3 x 500 m"): the line
    /// parser would read the 500 as reps, so such a line is left as written, a step marked done.
    private static let measuredReps =
        #/\d\s*[xX×]\s*\d{1,3}(?:\s*-\s*\d{1,3})?\s*(?:m|km|mi|miles?|yds?|yards?|ft|feet|meters?|metres?|cal|kcal|calories|min|mins|minutes?|hrs?|hours?)\b/#
            .ignoresCase()

    /// A single timed hold with no sets: "Plank - 45 s", "Side plank: 30 sec".
    private static let singleHold = #/^(.+?)\s*(?:[-–—:]\s*|\s)(\d{1,3})\s*(?:s|sec|secs|seconds)\s*$/#.ignoresCase()

    /// Sets and reps in words: "Back squat 1 set of 6", "Bench press: 3 sets, 8-12 reps". A bare number after
    /// the sets has to be "of" or "x" that many, or say "reps", so "3 sets 90 s rest" is not read as a hold,
    /// and a number with a weight's unit is never reps.
    private static let wordedSets =
        #/^(.+?)[\s,:–—-]+(\d{1,2})\s*sets?\s*(?:(?:of|[xX×])\s*(\d{1,3}(?:\s*[-–]\s*\d{1,3})?)(?!\d|[.,]\d|\s*[-–]\s*\d|\s*(?:lbs?|kgs?|kilos?|%))|,?\s*(\d{1,3}(?:\s*[-–]\s*\d{1,3})?)(?=\s*reps?\b))(.*)$/#
            .ignoresCase()

    /// Reps alone, which is one set of them: "Back squat 6 reps", as the plan sheet writes a lift whose Sets
    /// field was left blank.
    private static let wordedReps = #/^([^\d]+?)[\s,:–—-]+(\d{1,3}(?:\s*[-–]\s*\d{1,3})?)\s*reps?\b(.*)$/#.ignoresCase()

    /// Words that make a line with reps alone more than one plain set of one lift ("AMRAP 10 min: 5 reps").
    private static let severalSetsWords =
        #/\b(?:sets?|rounds?|emom|amrap|circuit|ladder|tabata|every|total|times)\b/#.ignoresCase()

    /// A weight after the reps, and a cue in parentheses: the only digits a line with reps alone may still hold.
    private static let weightOrCue =
        #/\([^)]*\)|@\s*\d{1,4}(?:[.,]\d{1,2})?|\b\d{1,4}(?:[.,]\d{1,2})?\s*(?:lbs?|kgs?|kilos?)\b/#.ignoresCase()

    /// A line that says its sets and reps in words, as the "Back squat - 1 x 6" the line parser reads, with
    /// what follows them kept; nil when it does not say them.
    private static func inFigures(_ text: String) -> String? {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = line.firstMatch(of: wordedSets), let reps = match.output.3 ?? match.output.4 {
            return "\(match.output.1) - \(match.output.2) x \(reps.replacing("–", with: "-"))\(match.output.5)"
        }
        guard line.firstMatch(of: severalSetsWords) == nil, let match = line.firstMatch(of: wordedReps),
              !match.output.3.replacing(weightOrCue, with: " ").contains(where: \.isNumber) else { return nil }
        return "\(match.output.1) - 1 x \(match.output.2.replacing("–", with: "-"))\(match.output.3)"
    }

    /// ``inFigures(_:)`` for a logged line that only words make sets and reps ("Back squat 6 reps"), so the Edit
    /// sheet can correct it; nil for a line the shared parser reads, and for one that is no lift's reps.
    static func wordedLine(_ line: String) -> String? {
        guard ExerciseLineParser.parse(line) == nil, let figures = inFigures(line),
              figures.firstMatch(of: measuredReps) == nil else { return nil }
        return figures
    }

    /// One line read into the pieces `WorkoutPlanRun` builds a step from, or nil for a line that is
    /// not sets × reps or a timed hold (it becomes a step marked done, showing the line).
    ///
    /// The app's ``ExerciseLineParser`` reads sets × reps and the weight ("Bench press - 3 x 8 @ 135 lb");
    /// a hold reads as "30 s" there and keeps its seconds here ("Plank - 3 x 30 s"; a range such as
    /// "30-45 s" holds its lower end, the line itself still shown). Sets and reps in words read the same way
    /// ("Back squat 1 set of 6", "Back squat 6 reps"; owner's report 2026-12-22). Only here, not in the
    /// shared parser, so what the log's history reads from old lines does not change.
    ///
    /// A tempo ("tempo 3-1-1-0") is read out first, so its numbers are never taken for sets or reps.
    static func parsedLine(_ written: String) -> WorkoutPlanRun.ParsedLine? {
        let untimed = LiftTempo.split(written)?.line ?? written
        let text = ExerciseLineParser.parse(untimed) == nil ? inFigures(untimed) ?? untimed : untimed
        guard text.firstMatch(of: measuredReps) == nil else { return nil }
        if let parsed = ExerciseLineParser.parse(text), let sets = parsed.sets, sets >= 1, let reps = parsed.reps {
            let hold = reps.hasSuffix(" s") ? Int(reps.prefix(while: \.isNumber)) : nil
            return WorkoutPlanRun.ParsedLine(
                name: parsed.name, sets: sets, reps: reps, holdSeconds: hold,
                weight: parsed.weight, unit: parsed.weightUnit.flatMap(LoadUnit.init(rawValue:))
            )
        }
        guard let match = text.firstMatch(of: singleHold), let seconds = Int(match.output.2), seconds > 0 else {
            return nil
        }
        let name = String(match.output.1).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        return WorkoutPlanRun.ParsedLine(
            name: name, sets: 1, reps: PrescribedExercise.holdText(seconds: seconds), holdSeconds: seconds
        )
    }

    /// A plan's line cut into what it says without its tempo, and the tempo. Nil unless it is a lift counted in reps
    /// with a tempo that can be read: any other line stays in the plan's own words.
    static func tempoSplit(_ line: String) -> (line: String, tempo: LiftTempo, style: LiftTempoStyle)? {
        guard let split = LiftTempo.split(line), let parsed = parsedLine(line), parsed.holdSeconds == nil,
              WorkoutExerciseCatalog.takesTempo(WorkoutExerciseCatalog.exercise(named: parsed.name)) else { return nil }
        return (split.line, split.tempo, WorkoutExerciseCatalog.tempoStyle(for: parsed.name))
    }

    // MARK: The session

    /// The run's steps for `planned`, one per line in the plan's own order — empty when it cannot be
    /// guided (``canGuide(_:)``).
    static func steps(for planned: PlannedWorkout, location: WorkoutLocation, load: WorkoutLoadContext) -> [WorkoutPlanRun.Step] {
        guard canGuide(planned) else { return [] }
        return planned.exerciseLines.map { line in
            WorkoutPlanRun.step(for: line, parsed: parsedLine(line), location: location, load: load)
        }
    }

    /// SEAM — a warm-up and cool-down around a planned workout.
    ///
    /// A coach's plan runs as written, and so does the person's own: nothing is added before or after its
    /// lines unless the person's Warm-up setting asks for it. That setting (the planner lane's idea 5:
    /// warm-up Full / Short / Off, and its Cool-down switch) is not on this branch, so today this adds
    /// nothing. When it merges, return its blocks here — the warm-up (`WorkoutSessionBlocks.warmUp`) when
    /// the setting is Full or Short, the cool-down (`WorkoutSessionBlocks.coolDown`, for `planned`'s
    /// muscles) when its switch is on, both from the equipment- and injury-filtered catalog — and the
    /// session below wraps the plan's own steps in them.
    static func addedBlocks(
        for planned: PlannedWorkout, settings: FernletSettings
    ) -> (warmUp: [PrescribedExercise], coolDown: [PrescribedExercise]) {
        ([], [])
    }

    /// The session the runner walks for `planned`: its steps (wrapped in any ``addedBlocks(for:settings:)``)
    /// under the plan's displayed name, with the plan's text and notes as the session's own.
    /// `id` is the session's: the one this plan's run keeps (``FernletStore/plannedRunSessionID(for:)``), a new one
    /// when nothing names the run yet.
    static func session(
        for planned: PlannedWorkout, steps: [WorkoutPlanRun.Step],
        blocks: (warmUp: [PrescribedExercise], coolDown: [PrescribedExercise]) = ([], []), id: UUID = UUID()
    ) -> WorkoutProgram.SessionSuggestion {
        let name = planned.displayedName
        return WorkoutProgram.SessionSuggestion(
            id: id, title: name, timeLabel: "", kind: sessionKind(for: planned),
            exercises: blocks.warmUp + steps.map(\.exercise) + blocks.coolDown,
            suggestion: WorkoutSuggestion(name: name, exercises: planned.exercises, notes: planned.notes)
        )
    }

    /// The kind of session a plan is, for the runner's timed logging: a recovery plan is a stretch
    /// session, a cardio plan (or any activity) a cardio one, everything else lifting.
    static func sessionKind(for planned: PlannedWorkout) -> SessionKind {
        switch planned.split {
        case .recovery: return .mobility
        case .cardio: return .cardio
        case .fullBody: return .fullBody
        default: return planned.mode == .activity ? .cardio : .strength
        }
    }

    // MARK: The log

    /// The workout a finished run of `planned` logs: the row "log it" would write
    /// (`PlannedWorkout/completedWorkout` — the plan's name, split, muscles, targets and id, and the
    /// "Completed from coach plan." note that lets a removal put the plan back as a coach's), with what
    /// the run actually did in place of the plan: each tracked lift's line and its structured result,
    /// timed cardio and stretching's minutes actually held, tagged as a guided log. The plan's own lines
    /// ride along in `Workout/plannedExercises`, so removing the row puts back the plan as written,
    /// not the run's record. A run that crossed local midnight files under the plan's day at noon, as
    /// every guided log does.
    ///
    /// The length: timed cardio and stretching's held minutes first, then the minutes written on the
    /// plan, and for a plan with none the run's own wall clock from its start to its finish
    /// (`GuidedRunDuration`, as `finishGuidedRunLogging` logs every other guided run; owner's pick
    /// 2026-12-01: the clock only fills in). A run left open past the three-hour cap logs no length:
    /// the notes must stay the plan's completion note, word for word (a removal reads it to put the
    /// plan back as a coach's), so there is nowhere to say that three hours would be a ceiling.
    static func loggedWorkout(for planned: PlannedWorkout, run state: GuidedWorkoutRunState, todayKey: String) -> Workout {
        var workout = planned.completedWorkout
        workout.loggedFromGuidedSession = true
        workout.plannedExercises = planned.exercises
        if let log = GuidedRunLoadLog.log(for: state) {
            workout.exercises = log.text
            workout.exerciseResults = log.results.isEmpty ? nil : log.results
        } else if state.plannedExercisesText != nil {
            // Nothing tracked, but the person swapped, added or removed an exercise: log the changed list.
            workout.exercises = state.suggestionExercisesText
        }
        workout.cardioPartResults = GuidedRunTimedLog.cardioParts(of: state)
        if let held = GuidedRunTimedLog.heldMinutes(for: state) {
            workout.duration = held
        } else if workout.duration == nil,
                  let timing = GuidedRunDuration.minutes(of: state),
                  !timing.capped {
            workout.duration = timing.minutes
        }
        if workout.mode == .activity, workout.activityType == nil {
            workout.activityType = GuidedRunTimedLog.activityType(for: state)
        }
        let dayKey = state.committedDayKey
        if dayKey != todayKey, let date = FernletDate.date(fromDayKey: dayKey),
           let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: date) {
            workout.completedAt = noon
            workout.loggedAt = noon
        } else {
            workout.pauses = GuidedRunDuration.pauses(of: state)
        }
        return workout
    }
}

/// A planned workout's run as the store holds it between the row's Start and the runner's own Start:
/// the row it completes, the day it files under, and what the runner shows that the session's steps
/// cannot carry — every line as written, and which weights came written in them.
///
/// One at a time (``FernletStore/pendingPlannedRun``), matched by the session it was minted with. From
/// the runner's Start on, the run state itself carries the row's id and the lines, so a finish after a
/// relaunch still completes the row.
struct PlannedRunLink: Equatable {
    /// The session the runner was opened with.
    let sessionID: UUID
    /// The planned row a natural finish completes.
    let plannedWorkoutID: UUID
    /// The plan's day — the run files under it, as a guided run files under its committed day.
    let dayKey: String
    /// Every step's line exactly as written, by step id — what the Ready screen lists.
    let lines: [UUID: String]
    /// The lines that say more than their step shows (a cue, another spelling), by step id — shown
    /// under the exercise's name during the run.
    let writtenLines: [UUID: String]
    /// The tempo a line gives its lift, by step id.
    let tempos: [UUID: LiftTempo]
    /// Steps whose weight the line named: preselected as written, with no range around it.
    let writtenWeightIDs: Set<UUID>
    /// The coach's own names for the plan's exercises, by step id, drawn in place of Fernlet's.
    let coachNames: [UUID: String]
    /// The activity the plan names (a planned run, ride or swim), which says whether it can be done outdoors
    /// (`GuidedOutdoorChoice`); nil for a lifting plan.
    let activity: WorkoutActivityType?

    /// The link for a session built from `steps`.
    init(sessionID: UUID, plannedWorkoutID: UUID, dayKey: String, steps: [WorkoutPlanRun.Step],
         activity: WorkoutActivityType? = nil, coach: PlannedWorkoutCoach? = nil) {
        assert(!dayKey.isEmpty, "a planned run files under its plan's day")
        self.sessionID = sessionID
        self.plannedWorkoutID = plannedWorkoutID
        self.dayKey = dayKey
        self.activity = activity
        var lines: [UUID: String] = [:]
        var written: [UUID: String] = [:]
        var tempos: [UUID: LiftTempo] = [:]
        var weights: Set<UUID> = []
        var coachNames: [UUID: String] = [:]
        for step in steps {
            lines[step.exercise.id] = step.line
            if let line = step.writtenLine { written[step.exercise.id] = line }
            tempos[step.exercise.id] = step.tempo
            coachNames[step.exercise.id] = coach?.exerciseNames[step.exercise.name]
            if step.weightAsWritten { weights.insert(step.exercise.id) }
        }
        self.lines = lines
        self.writtenLines = written
        self.tempos = tempos
        self.writtenWeightIDs = weights
        self.coachNames = coachNames
    }

    /// The intensity the run logs at — moderate, as "log it" logs a planned row.
    var intensity: WorkoutIntensity { .moderate }

    /// Hangs each step's written line and tempo on the run's steps, and turns a written weight into a weight as
    /// written: preselected (the guidance already suggests it), with no range — so leaving it is never
    /// read as an override of Fernlet's range, and the picker says it is the plan's.
    func annotate(_ exercises: inout [GuidedWorkoutRunState.Exercise]) {
        for index in exercises.indices {
            let id = exercises[index].id
            exercises[index].writtenLine = writtenLines[id]
            // Drawn only: the step's own name stays the one its log and history go by.
            if let name = coachNames[id] { exercises[index].displayName = name }
            exercises[index].tempo = tempos[id].map { tempo in
                GuidedWorkoutRunState.Tempo(tempo, style: WorkoutExerciseCatalog.tempoStyle(for: exercises[index].name))
            }
            guard writtenWeightIDs.contains(id), var tracking = exercises[index].tracking else { continue }
            tracking.rangeLow = nil
            tracking.rangeHigh = nil
            tracking.asWritten = true
            exercises[index].tracking = tracking
        }
    }
}

// MARK: - Store seam

extension FernletStore {

    /// The session the runner opens for `planned`'s Start, or nil when it cannot be guided — a row not
    /// on today, or one with no lines or too many.
    ///
    /// When this plan's run is already under way, the session that resumes it; otherwise a fresh
    /// session built from the plan's lines (with the load engine reading the lifts' history), and the
    /// ``PlannedRunLink`` the runner's Start picks up.
    func guidedSession(forPlanned planned: PlannedWorkout, date: String) -> WorkoutProgram.SessionSuggestion? {
        guard date == todayKey, PlannedWorkoutRun.canGuide(planned) else { return nil }
        if let run = guidedRunState, !run.isDone, run.plannedWorkoutID == planned.id {
            return guidedSessionForResume()
        }
        guard let built = plannedSession(for: planned, date: date) else { return nil }
        pendingPlannedRun = built.link
        return built.session
    }

    /// `planned`'s session and its ``PlannedRunLink``, built from its lines under the session id its run keeps.
    /// Keeps nothing: the Apple Watch's offer is made from it too, and must not replace what the runner's Ready
    /// screen holds. Nil when the plan is not today's or cannot be guided.
    func plannedSession(
        for planned: PlannedWorkout, date: String
    ) -> (session: WorkoutProgram.SessionSuggestion, link: PlannedRunLink)? {
        guard date == todayKey, PlannedWorkoutRun.canGuide(planned) else { return nil }
        let load = WorkoutLoadContextBuilder.build(days: loadDays(), today: day, todayKey: todayKey, settings: settings,
                                                   body: effectiveUserProfile, travelDays: workoutTravelDayKeys)
        let steps = PlannedWorkoutRun.steps(for: planned, location: trainingSettings.activeWorkoutLocation, load: load)
        guard !steps.isEmpty else { return nil }
        let session = PlannedWorkoutRun.session(
            for: planned, steps: steps, blocks: PlannedWorkoutRun.addedBlocks(for: planned, settings: settings),
            id: plannedRunSessionID(for: planned)
        )
        let link = PlannedRunLink(sessionID: session.id, plannedWorkoutID: planned.id, dayKey: date, steps: steps,
                                  activity: planned.mode == .activity ? planned.activityType : nil, coach: planned.coach)
        return (session, link)
    }

    /// The session id a run of `planned` goes under (watch plan step 8): the one the runner's Ready screen or the
    /// Apple Watch already has for it, else a new one. Opening the plan again must not make another, or the iPhone
    /// and the watch would lose track of which run is which, and a Start here would not take the watch's copy back.
    /// An id whose run was logged is never used again: a plan put back by removing its logged row is a new run.
    func plannedRunSessionID(for planned: PlannedWorkout) -> UUID {
        let ready = pendingPlannedRun.flatMap { $0.plannedWorkoutID == planned.id ? $0.sessionID : nil }
        let offered = watchLink.desk?.offered.flatMap { $0.plannedWorkoutID == planned.id ? $0.sessionID : nil }
        let saved = watchLink.desk?.saved ?? []
        return [ready, offered].compactMap(\.self).first {
            !guidedCompletedSessionIDs.contains($0) && !saved.contains($0)
        } ?? UUID()
    }

    /// The planned workout `session` was built for, until its run starts; nil for every other session.
    func plannedRunLink(for session: WorkoutProgram.SessionSuggestion) -> PlannedRunLink? {
        guard let link = pendingPlannedRun, link.sessionID == session.id else { return nil }
        return link
    }

    /// Whether `session` runs a planned workout — about to start, or already under way.
    func isPlannedRun(_ session: WorkoutProgram.SessionSuggestion) -> Bool {
        if plannedRunLink(for: session) != nil { return true }
        guard let run = guidedRunState, run.sessionID == session.id else { return false }
        return run.plannedWorkoutID != nil
    }

    /// Logs a finished planned run and completes its planned row, as "log it" does: the logged workout
    /// (``PlannedWorkoutRun/loggedWorkout(for:run:todayKey:)``) goes on the plan's day and the planned
    /// row comes off it. Returns false — leaving the run to log as an ordinary guided run — when the run
    /// is not a plan's, or the planned row is gone (removed during the run) and the run is not logged
    /// yet. A row already completed (ticked off during the run, or a finish seen twice) logs nothing more.
    ///
    /// A run whose planned row was removed logs under the run's own session id
    /// (`finishGuidedRunLogging`), the one mark that outlives the in-memory completed set: a rework or a
    /// relaunch empties that set, and a run-state file that failed to clear brings the finish back. That
    /// row is found here, so the finish seen again logs nothing more.
    ///
    /// Outdoors, the distance measured takes the place of the target the plan carried
    /// (`FernletStore+GuidedOutdoor.swift`).
    ///
    /// The lifts are not counted toward the generated plan's rep ladder (`recordCompletedExercises`),
    /// just as "log it" does not count them, so removing the row undoes everything it did; the load
    /// engine still reads their structured results.
    func logPlannedRun(_ state: GuidedWorkoutRunState, watchSummary: GuidedOutdoorSummary? = nil) -> Bool {
        guard let plannedID = state.plannedWorkoutID else { return false }
        let dayKey = state.committedDayKey
        let record = loadDay(for: dayKey)
        if record.workouts.contains(where: { $0.plannedWorkoutID == plannedID }) {
            markGuidedSessionCompleted(state.sessionID)
            return true
        }
        guard let planned = record.plannedWorkouts.first(where: { $0.id == plannedID }) else {
            if record.workouts.contains(where: { $0.id == state.sessionID }) {
                markGuidedSessionCompleted(state.sessionID)
                return true
            }
            FernletAuditLog.log("workout.plannedRun.planGone", context: ["date": dayKey])
            return false
        }
        let logged = PlannedWorkoutRun.loggedWorkout(for: planned, run: state, todayKey: todayKey)
        let outdoors = takeGuidedOutdoor(for: state, watchSummary: watchSummary)
        let workout = markingHeartRate(measuringOutdoors(logged, from: state, outdoors: outdoors), from: state)
        addWorkout(workout, date: dayKey)
        keepHeartRateMarks(of: workout, date: dayKey)
        keepGuidedOutdoor(outdoors, of: workout, from: state)
        coachBook.noteDone(planned)
        diary.removePlannedWorkout(planned, date: dayKey)
        markGuidedSessionCompleted(state.sessionID)
        if pendingPlannedRun?.sessionID == state.sessionID { pendingPlannedRun = nil }
        return true
    }
}
