// CoachPlanActivities.swift
// FernletDomainModel
//
// Brings a pasted plan's cardio and activities in as activities (2026-12-18). A `CoachExercise` is a
// lift: sets, reps and muscles. An assistant asked for a run had only that to write it in, so "Easy run,
// 1 x 30 min" arrived as an unknown exercise, and the import wanted it DEFINED, muscles and all, before
// it would go on. Here it becomes what the plan sheet saves for a run: an activity, with its minutes and
// distance, and nothing to define.
//
// Runs in the paste flow only, before names are matched. A Messages packet never comes through it.

import Foundation

/// What a planned activity asks for, past its name. Every field is optional; a value outside what an
/// activity can have is dropped when read.
public nonisolated struct CoachActivityTarget: Equatable, Sendable {
    public var activity: WorkoutActivityType
    public var minutes: Int?
    public var miles: Double?
    /// 1 to 10, as the plan sheet's effort field.
    public var effort: Int?
}

extension CoachSession {

    /// The activity this session is, or nil for one made of exercises. Set only by the session's own
    /// `activity` field: the paste flow fills it in (``CoachPlan/readingActivities(matcher:)``) and a
    /// plan from Messages carries none, so that path is unchanged.
    public var activityTarget: CoachActivityTarget? {
        guard exercises.isEmpty || resolvedKind != .strength && resolvedKind != .fullBody,
              let named = activity.flatMap(CoachPlanActivityWords.activity(named:)) else { return nil }
        return CoachActivityTarget(activity: named,
                                   minutes: CoachPlanActivityWords.bounded(minutes: durationMinutes),
                                   miles: CoachPlanActivityWords.bounded(miles: distanceMiles),
                                   effort: CoachPlanActivityWords.bounded(effort: effort))
    }
}

extension CoachPlan {

    /// This plan with its cardio and activities read as activities, and the exercises that stay matched
    /// against `matcher`'s list. Definitions that only described an activity are dropped, so a run never
    /// joins the person's exercise list.
    public func readingActivities(matcher: CoachPlanExerciseMatcher) -> CoachPlan {
        let reader = CoachPlanActivityReader(plan: self, matcher: matcher)
        var plan = self
        plan.days = days.map { day in
            var copy = day
            copy.sessions = day.sessions.flatMap(reader.sessions(from:))
            return copy
        }
        plan.edits = edits.map(reader.edit(from:))
        let before = Set(prescribedExerciseNames.map(Self.normalizedName))
        let after = Set(plan.prescribedExerciseNames.map(Self.normalizedName))
        plan.newExercises = newExercises.filter { definition in
            let key = Self.normalizedName(definition.name)
            return after.contains(key) || (!before.contains(key) && CoachPlanActivityWords.activity(in: definition.name) == nil)
        }
        return plan
    }
}

/// Sorts one session's lines into exercises and activities.
private nonisolated struct CoachPlanActivityReader {
    private let matcher: CoachPlanExerciseMatcher
    private let definitions: [String: CoachExerciseDefinition]

    /// A warm-up this short stays a note on the workout it opens, not a workout of its own.
    private static let longestWarmUpMinutes = 10

    init(plan: CoachPlan, matcher: CoachPlanExerciseMatcher) {
        self.matcher = matcher
        var found: [String: CoachExerciseDefinition] = [:]
        for definition in plan.newExercises { found[CoachPlan.normalizedName(definition.name)] = definition }
        definitions = found
    }

    // MARK: - Sessions

    /// `session` as it is, as one activity, or as its lifting with each activity beside it.
    func sessions(from session: CoachSession) -> [CoachSession] {
        switch session.resolvedKind {
        case .cardio, .sport, .mobility:
            return [activitySession(from: session)]
        case .strength, .fullBody:
            return session.exercises.isEmpty ? [bareSession(from: session)] : split(session)
        }
    }

    /// A lifting session with no exercises: an activity if its words name one, else left for the review to
    /// report.
    private func bareSession(from session: CoachSession) -> CoachSession {
        let words = [session.activity, session.title, session.conditioning].compactMap { $0 }
        guard let activity = bestActivity(in: words) else { return session }
        var copy = session
        copy.kind = CoachPlanActivityWords.sessionKind(for: activity).rawValue
        return filled(copy, activity: activity, lines: [])
    }

    /// A cardio, sport or mobility session. Lines that are activities, or work by time or distance that
    /// isn't in the person's list, become its description; known stretches and drills stay as exercises.
    private func activitySession(from session: CoachSession) -> CoachSession {
        var copy = session
        var folded: [CoachExercise] = []
        copy.exercises = []
        // Beside drills the person has (a circuit of burpees), a timed one they don't is a drill too, to ask
        // about, not a line for the notes.
        let place: Place = session.exercises.contains(where: isKnownDrill) ? .circuit : .activity
        for exercise in session.exercises {
            if isActivityLine(exercise, in: place) { folded.append(exercise) } else { copy.exercises.append(exercise) }
        }
        // A cardio day of machines only ("Stationary bike, 1 x 30 min") is one activity too.
        if session.resolvedKind != .mobility, copy.exercises.allSatisfy(isCardioMachine) {
            folded = session.exercises
            copy.exercises = []
        }
        // A stretching session with its stretches listed is already what the guided flow runs.
        let names = folded.filter { !CoachPlanActivityWords.isWarmUpOrCoolDown($0.name) }.map(\.name)
        let words = [session.activity].compactMap { $0 } + names + [session.title, session.conditioning].compactMap { $0 }
        let isStretching = session.resolvedKind == .mobility && !copy.exercises.isEmpty && session.activity == nil
        guard !isStretching else { return withLines(folded, in: copy) }
        return filled(copy, activity: bestActivity(in: words) ?? Self.fallback(session.resolvedKind), lines: folded)
    }

    /// A lifting session, with a run or ride among its exercises made a workout of its own on the same
    /// day. A short warm-up stays as the session's note.
    private func split(_ session: CoachSession) -> [CoachSession] {
        var lifting = session
        lifting.exercises = []
        var notes: [CoachExercise] = []
        var apart: [CoachSession] = []
        for exercise in session.exercises {
            guard isActivityLine(exercise, in: .lifting) else { lifting.exercises.append(exercise); continue }
            let minutes = exercise.sets <= 1 ? CoachPlanActivityWords.minutes(in: exercise.reps) : nil
            if CoachPlanActivityWords.isWarmUpOrCoolDown(exercise.name) || (minutes ?? .max) <= Self.longestWarmUpMinutes {
                notes.append(exercise)
            } else if let activity = CoachPlanActivityWords.activity(in: exercise.name) {
                let own = CoachSession(title: exercise.name, kind: CoachPlanActivityWords.sessionKind(for: activity).rawValue)
                apart.append(filled(own, activity: activity, lines: [exercise]))
            }
        }
        guard !lifting.exercises.isEmpty || !notes.isEmpty || !(lifting.conditioning ?? "").isEmpty else { return apart }
        lifting = withLines(notes, in: lifting)
        return [lifting.exercises.isEmpty ? bareSession(from: lifting) : lifting] + apart
    }

    /// A change to a planned workout: one whose every line is an activity becomes that activity.
    func edit(from edit: CoachPlanEdit) -> CoachPlanEdit {
        guard let exercises = edit.exercises, !exercises.isEmpty,
              exercises.allSatisfy({ isActivityLine($0, in: .activity) || isCardioMachine($0) }) else { return edit }
        let names = exercises.filter { !CoachPlanActivityWords.isWarmUpOrCoolDown($0.name) }.map(\.name)
        guard let activity = bestActivity(in: [edit.activity].compactMap { $0 } + names) else { return edit }
        let read = filled(CoachSession(title: "", conditioning: edit.conditioning), activity: activity, lines: exercises)
        var copy = edit
        copy.exercises = nil
        copy.kind = edit.kind ?? CoachPlanActivityWords.sessionKind(for: activity).rawValue
        copy.conditioning = read.conditioning
        copy.activity = read.activity
        copy.durationMinutes = edit.durationMinutes ?? read.durationMinutes
        copy.distanceMiles = edit.distanceMiles ?? read.distanceMiles
        return copy
    }

    // MARK: - Lines

    /// The kind of session a line is in, which decides how readily it is taken for an activity.
    private enum Place { case lifting, circuit, activity }

    /// Whether the line is an exercise the person has that isn't a cardio machine.
    private func isKnownDrill(_ exercise: CoachExercise) -> Bool {
        switch matcher.match(exercise.name) {
        case .known, .same: !isCardioMachine(exercise)
        case .new, .unsure: false
        }
    }

    /// Whether a line is an activity rather than a lift. One the person already has is always an
    /// exercise. Otherwise it must be measured in time or distance: in a lifting session in minutes,
    /// miles or kilometres and named as an activity, so "Sled drag 4 x 20 m" stays a lift.
    private func isActivityLine(_ exercise: CoachExercise, in place: Place) -> Bool {
        let definition = definitions[CoachPlan.normalizedName(exercise.name)]
        switch matcher.match(exercise.name) {
        case .known, .same: return false
        case .new, .unsure: break
        }
        let long = exercise.reps.firstMatch(of: /\d\s*-?\s*(?:hours?|hrs?|minutes?|mins?|miles?|mi|kilomet(?:er|re)s?|km|k)\b/.ignoresCase()) != nil
        let isNamed = CoachPlanActivityWords.activity(in: exercise.name) != nil
        switch place {
        case .lifting: return long && isNamed
        case .circuit: return long || isNamed
        case .activity: break
        }
        let short = exercise.reps.firstMatch(of: /\d\s*-?\s*(?:s|secs?|seconds?|m|met(?:er|re)s?|yds?|yards?)\b/.ignoresCase()) != nil
        return long || isNamed || (short && definition == nil)
    }

    /// Whether the line is one of the person's own cardio exercises: a bike, a rower, an easy walk.
    private func isCardioMachine(_ exercise: CoachExercise) -> Bool {
        let name: String
        switch matcher.match(exercise.name) {
        case .known: name = exercise.name
        case .same(let target): name = target
        case .new, .unsure: return false
        }
        return matcher.target(named: name)?.modality == .cardio && CoachPlanActivityWords.activity(in: name) != nil
    }

    /// The first exact activity in `words`, else the first general one.
    private func bestActivity(in words: [String]) -> WorkoutActivityType? {
        if let first = words.first, let token = WorkoutActivityType(rawValue: first) { return token }
        let found = words.compactMap(CoachPlanActivityWords.activity(named:))
        return found.first { !CoachPlanActivityWords.isGeneral($0) } ?? found.first
    }

    // MARK: - Building

    /// `session` as `activity`: its lines written into the description, and any minutes or distance the
    /// author gave only in words filled in.
    private func filled(_ session: CoachSession, activity: WorkoutActivityType, lines: [CoachExercise]) -> CoachSession {
        var copy = withLines(lines, in: session)
        copy.activity = activity.rawValue
        let words = copy.conditioning ?? ""
        let main = lines.filter { !CoachPlanActivityWords.isWarmUpOrCoolDown($0.name) }
        let total = lines.allSatisfy { $0.sets <= 1 }
            ? lines.compactMap { CoachPlanActivityWords.minutes(in: $0.reps) } : []
        let summed = !lines.isEmpty && total.count == lines.count ? total.reduce(0, +) : nil
        copy.durationMinutes = CoachPlanActivityWords.bounded(minutes: session.durationMinutes) ?? summed
            ?? CoachPlanActivityWords.minutes(in: words) ?? CoachPlanActivityWords.minutes(in: session.title)
        copy.distanceMiles = CoachPlanActivityWords.bounded(miles: session.distanceMiles)
            ?? (main.count == 1 && main[0].sets <= 1 ? CoachPlanActivityWords.miles(in: main[0].reps) : nil)
            ?? CoachPlanActivityWords.miles(in: words) ?? CoachPlanActivityWords.miles(in: session.title)
        return copy
    }

    /// `session` with `lines` added to its description, one per line, within the plan's text limit.
    private func withLines(_ lines: [CoachExercise], in session: CoachSession) -> CoachSession {
        guard !lines.isEmpty else { return session }
        var copy = session
        let written = lines.map { line -> String in
            guard line.sets <= 1 else { return line.line }
            return [line.name, line.reps, line.guidance ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        }
        let all = [session.conditioning ?? ""].filter { !$0.isEmpty } + written
        copy.conditioning = String(all.joined(separator: "\n").prefix(CoachPlanLimits.maxTextCharacters))
        return copy
    }

    private static func fallback(_ kind: SessionKind) -> WorkoutActivityType {
        switch kind {
        case .mobility: .flexibility
        case .sport: .other
        case .cardio, .strength, .fullBody: .mixedCardio
        }
    }
}
