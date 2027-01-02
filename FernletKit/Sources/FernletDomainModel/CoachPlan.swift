// CoachPlan.swift
// The `CoachPlan` wire schema (Fernlet Coach spec §3.5; version 2's additions are in CoachPlanStructure.swift) — a 1-30 day workout plan authored
// outside Fernlet and ingested through a review gate.
//
// Transport-agnostic BY DESIGN. The first shipping producer is the manual clipboard loop (export a
// summary → paste into an AI assistant → paste the returned plan back), but the same bytes are what
// the `fernlet-coach` proximity mesh and the sealed iMessage link will carry once the Coach app
// exists. Nothing in this file knows or cares which pipe it came down.
//
// SECURITY POSTURE: a plan arriving here is UNTRUSTED and UNSIGNED. On the mesh it will be signed
// and sealed before it reaches this type; on the clipboard path it is literally whatever text the
// user pasted. So decoding is deliberately FAIL-CLOSED and bounded — every collection has a hard
// cap, every enum is matched explicitly (never `park`ed — a parked token is the compatibility story
// for a NEWER FERNLET BUILD's bytes, not for a language model's typo), and `validate()` reports
// every problem at once so the review screen can be honest about what is wrong instead of throwing
// one opaque `DecodingError`.

import Foundation

// MARK: - An exercise's line

nonisolated extension CoachExercise {
    /// The logged/planned free-text line this becomes, matching `PrescribedExercise.line`'s shape so
    /// coach-sourced and app-generated plans read identically in the UI: the guidance, then the FROZEN
    /// cues: the rest, the switch, the drop set and, last, the superset. A tempo in the guidance that can be read is written
    /// "tempo 3-1-1-0", the form the workout reads it back from.
    public var line: String {
        plainLine(naming: name) + (restToSay.map(WorkoutPacingCue.rest) ?? "")
            + (switchToSay.map(WorkoutPacingCue.change) ?? "") + (dropSet?.cue ?? "")
            + (superset.map(WorkoutSupersets.cue) ?? "")
    }

    /// The rest the line has to say in a cue: nil when there is none, or when the guidance already says the
    /// same one in words the run reads ("rest 2 min").
    var restToSay: Int? {
        guard let restSeconds else { return nil }
        let said = guidance.flatMap(WorkoutPacingCue.restSeconds(inWords:))
        return said == WorkoutPacingCue.bounded(rest: restSeconds) ? nil : restSeconds
    }

    /// The switch the line has to say: only a superset has one.
    var switchToSay: Int? { superset == nil ? nil : switchSeconds }

    /// The line without its cues, naming the exercise `name`. The weight goes between the reps and the
    /// guidance, " @ 60 kg", where the guided run reads its starting weight (`ExerciseLineParser`).
    func plainLine(naming name: String) -> String {
        var text = "\(name) - \(sets) x \(reps)"
        if let weight { text += " @ \(weight.text)" }
        if let guidance, !guidance.isEmpty { text += " (\(withTempoSettled(guidance)))" }
        return text
    }
}

nonisolated extension CoachExercise {
    /// The guidance with its tempo in the one form, on a lift counted in reps; as written on anything else.
    private func withTempoSettled(_ guidance: String) -> String {
        guard reps.firstMatch(of: /\d\s*(?:s|sec|secs|seconds?|m|min|mins|minutes?|km|mi|miles?|yds?|yards?)\b/.ignoresCase()) == nil,
              WorkoutExerciseCatalog.takesTempo(WorkoutExerciseCatalog.exercise(named: name)) else { return guidance }
        return LiftTempoReader.settled(guidance, style: WorkoutExerciseCatalog.tempoStyle(for: name))
    }
}

// MARK: - New-exercise definitions

nonisolated extension CoachExerciseDefinition {
    /// Resolves this definition into a catalog ``ExerciseTarget``, or reports precisely which token
    /// it couldn't understand.
    ///
    /// Deliberately strict: a definition missing its primary muscles, equipment, or movement
    /// pattern is REJECTED rather than defaulted, because each of those is a ``WorkoutSafetyFilter``
    /// input. Defaulting `movementPattern` to `.isolation` would quietly make a squat variation
    /// pass an "avoid squat patterns" profile.
    public func resolved() -> Result<ExerciseTarget, CoachPlanIssue> {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            return .failure(.init(kind: .invalidExerciseDefinition, subject: name,
                                  detail: CoachPlanIssueCopy.definitionHasNoName))
        }
        guard trimmedName.count <= CoachPlanLimits.maxNameCharacters else {
            return .failure(.init(kind: .invalidExerciseDefinition, subject: trimmedName,
                                  detail: CoachPlanIssueCopy.definitionNameTooLong))
        }
        guard !primaryMuscles.isEmpty else {
            return .failure(.init(kind: .invalidExerciseDefinition, subject: trimmedName,
                                  detail: CoachPlanIssueCopy.definitionHasNoPrimaryMuscles(trimmedName)))
        }

        var primary = Set<MuscleGroup>()
        for raw in primaryMuscles {
            guard let muscle = CoachPlanTokens.muscle(raw) else {
                return .failure(.init(kind: .unknownToken, subject: trimmedName,
                                      detail: CoachPlanIssueCopy.unknownMuscle(raw)))
            }
            primary.insert(muscle)
        }
        var secondary = Set<MuscleGroup>()
        for raw in secondaryMuscles {
            guard let muscle = CoachPlanTokens.muscle(raw) else {
                return .failure(.init(kind: .unknownToken, subject: trimmedName,
                                      detail: CoachPlanIssueCopy.unknownMuscle(raw)))
            }
            secondary.insert(muscle)
        }
        guard let gear = CoachPlanTokens.equipment(equipment) else {
            return .failure(.init(kind: .unknownToken, subject: trimmedName,
                                  detail: CoachPlanIssueCopy.unknownEquipment(equipment)))
        }
        guard let pattern = CoachPlanTokens.movementPattern(movementPattern) else {
            return .failure(.init(kind: .unknownToken, subject: trimmedName,
                                  detail: CoachPlanIssueCopy.unknownMovementPattern(movementPattern)))
        }
        let kind = inputKind.flatMap(CoachPlanTokens.inputKind) ?? .strength

        // The traits the planner's filters read beyond these tags — plane, modality, difficulty and
        // required gear — get defaults read from the name (``CoachExerciseTraits``, e8.5).
        return .success(CoachExerciseTraits.applied(to: ExerciseTarget(
            name: trimmedName,
            primaryMuscles: primary,
            secondaryMuscles: secondary.subtracting(primary),
            equipment: gear,
            movementPattern: pattern,
            inputKind: kind,
            howTo: howTo)))
    }
}

// MARK: - Token matching

/// Case- and separator-insensitive matching from an author's raw string onto Fernlet's enums, plus
/// the human-readable vocabulary lists the export prompt and the error messages both quote.
///
/// A plan author writes "upper back", "upperBack", and "Upper-Back" for the same muscle; matching
/// only the exact raw value would reject all but one. Matching is still an ALLOWLIST — an
/// unrecognised token fails rather than falling back to a default, because these feed the safety
/// filter.
public nonisolated enum CoachPlanTokens {

    /// Folds a raw token to its comparison form: lowercased, with spaces, hyphens, and underscores
    /// removed, so "upper back" / "upper-back" / "upperBack" all collapse together.
    public static func fold(_ raw: String) -> String {
        raw.lowercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
    }

    /// FROZEN English aliases for ``MuscleGroup`` — never translate, never generate.
    ///
    /// These used to be read live off `MuscleGroup.displayName`. That was a display string acting
    /// as a wire-format parser allowlist, and it breaks in two directions the moment display
    /// localizes: a plan written today against "Upper Back" stops parsing on a translated device,
    /// and a plan a coach authored while their phone was in German becomes un-reimportable the
    /// moment anyone switches back to English. A parser's accepted vocabulary is a contract with
    /// every file already in the world, so it is pinned here as literals rather than derived.
    ///
    /// The strings are the English display names as of the fork. Entries are folded on comparison
    /// (see ``fold(_:)``), so "upper back", "Upper-Back", and "upperBack" all reach the same case.
    /// ADD to this table when a case is added; never edit or remove an existing line.
    private static let frozenMuscleAliases: [String: MuscleGroup] = [
        "chest": .chest, "upperback": .upperBack, "lats": .lats, "lowerback": .lowerBack,
        "traps": .traps, "frontdelts": .frontDelts, "sidedelts": .sideDelts,
        "reardelts": .rearDelts, "biceps": .biceps, "triceps": .triceps, "forearms": .forearms,
        "abs": .abs, "obliques": .obliques, "quads": .quads, "hamstrings": .hamstrings,
        "glutes": .glutes, "calves": .calves, "adductors": .adductors,
        "abductors": .abductors, "fullbody": .fullBody,
    ]

    /// FROZEN English aliases for ``Equipment`` — same contract as ``frozenMuscleAliases``.
    ///
    /// Equipment gates the safety filter (an exercise is only prescribable where its gear exists),
    /// so a token that stops parsing is not a cosmetic miss: the whole plan is rejected with an
    /// "Unknown equipment" error rather than quietly mis-prescribed, which is the right failure but
    /// still a plan the coach cannot deliver.
    private static let frozenEquipmentAliases: [String: Equipment] = [
        "barbell": .barbell, "dumbbell": .dumbbell, "machine": .machine, "cable": .cable,
        "bodyweight": .bodyweight, "kettlebell": .kettlebell, "band": .band, "bench": .bench,
        "cardio": .cardio, "none": Equipment.none,
    ]

    public static func muscle(_ raw: String) -> MuscleGroup? {
        let key = fold(raw)
        if let exact = MuscleGroup.allCases.first(where: { fold($0.rawValue) == key }) { return exact }
        if let byAlias = frozenMuscleAliases[key] { return byAlias }
        return MuscleGroup.fromLegacyString(raw.lowercased())
    }

    public static func equipment(_ raw: String) -> Equipment? {
        let key = fold(raw)
        if let exact = Equipment.allCases.first(where: { fold($0.rawValue) == key }) { return exact }
        return frozenEquipmentAliases[key]
    }

    public static func movementPattern(_ raw: String) -> MovementPattern? {
        let key = fold(raw)
        return MovementPattern.allCases.first(where: { fold($0.rawValue) == key })
    }

    public static func inputKind(_ raw: String) -> ExerciseInputKind? {
        switch fold(raw) {
        case "strength": .strength
        case "treadmill": .treadmill
        // Spelled out: in an `ExerciseInputKind?` context a bare `.none` resolves to
        // `Optional.none`, which silently turned the vocabulary's own "none" token into a
        // miss (and so into the `.strength` fallback) instead of the no-input kind it names.
        case "none": ExerciseInputKind.none
        default: nil
        }
    }

    public static var muscleVocabulary: String {
        MuscleGroup.allCases.map(\.rawValue).joined(separator: ", ")
    }
    public static var equipmentVocabulary: String {
        Equipment.allCases.map(\.rawValue).joined(separator: ", ")
    }
    public static var movementVocabulary: String {
        MovementPattern.allCases.map(\.rawValue).joined(separator: ", ")
    }
    public static var sessionKindVocabulary: String {
        SessionKind.allCases.map(\.rawValue).joined(separator: ", ")
    }
    /// Every activity a cardio, sport or class session can be.
    public static var activityVocabulary: String {
        WorkoutActivityType.allCases.map(\.rawValue).joined(separator: ", ")
    }
}

// MARK: - Errors and issues

nonisolated extension CoachPlanDecodeError {
    /// Copy shown to the user; every case names the actual number so the message is checkable.
    /// Localized through `CoachPlanIssueCopy` (2026-10-20).
    public var message: String {
        switch self {
        case .tooManyDays(let n):
            CoachPlanIssueCopy.tooManyDays(n)
        case .tooManySessions(let dayIndex, let count):
            CoachPlanIssueCopy.tooManySessions(dayIndex: dayIndex, count: count)
        case .tooManyExercises(let title, let count):
            CoachPlanIssueCopy.tooManyExercises(sessionTitle: title, count: count)
        case .tooManyNewExercises(let n):
            CoachPlanIssueCopy.tooManyNewExercises(n)
        case .tooManyEdits(let n):
            CoachPlanIssueCopy.tooManyEdits(n)
        case .tooManyMuscles(let exerciseName, let count):
            CoachPlanIssueCopy.tooManyMuscles(exerciseName: exerciseName, count: count)
        }
    }
}

/// One problem found while validating a decoded plan.
///
/// Collected rather than thrown so the review screen can list everything wrong with a pasted plan
/// at once — a paste-and-fix loop where each attempt reveals one more problem is a bad experience
/// and encourages people to stop reading the errors.
public nonisolated struct CoachPlanIssue: Error, Equatable, Sendable, Identifiable {
    /// What sort of problem an issue describes, which also decides whether it blocks the import
    /// (see ``CoachPlanIssue/isBlocking``).
    public enum Kind: Equatable, Sendable {
        /// The plan can't be imported at all until this is fixed.
        case blocking
        /// An exercise name is used but never defined and isn't in the catalog.
        case undefinedExercise
        /// An edit targets a planned workout that can't be changed — gone, already done, or in the past.
        case unresolvableEdit
        /// A ``CoachExerciseDefinition`` is unusable.
        case invalidExerciseDefinition
        /// A muscle / equipment / movement token didn't match Fernlet's vocabulary.
        case unknownToken
        /// A value was out of range and was clamped; the plan is still importable.
        case clamped
    }

    public var id = UUID()
    public var kind: Kind
    /// What the issue is about — an exercise or session name — for grouping in the UI. Never drawn,
    /// so its fallbacks ("a planned workout", "Day 3") stay English.
    public var subject: String
    /// The sentence the review screen shows, localized (`CoachPlanIssueCopy`).
    public var detail: String

    public init(id: UUID = UUID(), kind: Kind, subject: String, detail: String) {
        self.id = id
        self.kind = kind
        self.subject = subject
        self.detail = detail
    }

    /// Whether this issue stops the import. Clamps are advisory; everything else is fatal, because
    /// each remaining kind means Fernlet would have to guess at a training instruction.
    public var isBlocking: Bool { kind != .clamped }
}

// MARK: - Validation

extension CoachPlan {

    /// Checks everything decode deliberately didn't: version, day numbering, set/rest sanity, and —
    /// the load-bearing one — that every prescribed exercise either exists in `knownExerciseNames`
    /// or is defined in ``newExercises``.
    ///
    /// - Parameter knownExerciseNames: the names the user's catalog already has (base + custom),
    ///   which the caller supplies so this type stays free of any catalog or bundle dependency.
    /// - Returns: every issue found, blocking ones included. An empty result means the plan is
    ///   importable as-is; `.clamped` issues alone still mean importable, with the noted adjustments.
    public func validate(knownExerciseNames: Set<String>) -> [CoachPlanIssue] {
        let envelope = envelopeIssues()
        guard !envelope.stop else { return envelope.issues }

        // Definitions must resolve before the undefined-name check, so a name that IS defined but
        // whose definition is broken reports the real problem rather than "undefined exercise".
        let (definedNames, definitionIssues) = resolvedDefinitionNames()
        return envelope.issues
            + textLengthIssues()
            + dayIssues()
            + definitionIssues
            + editIssues()
            + undefinedNameIssues(known: knownExerciseNames, defined: definedNames)
    }

    /// Envelope checks: schema version, format tag, emptiness, day count. `stop` is `true` when the
    /// plan is unreadable enough that every later pass would be guesswork.
    private func envelopeIssues() -> (issues: [CoachPlanIssue], stop: Bool) {
        if schemaVersion > CoachPlan.newestReadableSchemaVersion {
            // A newer schema means every other check is guesswork — stop here rather than
            // producing a misleading list of "problems" caused by fields this build can't read.
            return ([.init(kind: .blocking, subject: title,
                           detail: CoachPlanIssueCopy.newerFormat(schemaVersion))],
                    true)
        }
        if format != CoachPlan.formatTag {
            return ([.init(kind: .blocking, subject: title,
                           detail: CoachPlanIssueCopy.notAFernletPlan)], true)
        }
        // A plan may legitimately carry NO new days — "adjust what I already have" is a whole plan
        // on its own. Only a paste that proposes nothing at all is empty.
        if days.isEmpty && edits.isEmpty {
            return ([.init(kind: .blocking, subject: title,
                           detail: CoachPlanIssueCopy.planIsEmpty)], true)
        }
        if days.count > CoachPlanLimits.maxDays {
            return ([.init(kind: .blocking, subject: title,
                           detail: CoachPlanIssueCopy.tooManyDays(days.count))],
                    false)
        }
        return ([], false)
    }

    /// Enforces ``CoachPlanLimits/maxNameCharacters`` and ``CoachPlanLimits/maxTextCharacters`` on
    /// every free-text field the plan carries (R5: the plan is untrusted pasted text, and these
    /// strings are projected into `PlannedWorkout` rows in the synced blob, so an unbounded `notes`
    /// would be persisted and synced forever).
    private func textLengthIssues() -> [CoachPlanIssue] {
        var issues: [CoachPlanIssue] = []
        issues += Self.nameIssues(title, subject: title, field: .planTitle)
        issues += Self.nameIssues(coachDisplayName, subject: title, field: .coachName)
        issues += Self.textIssues(notes, subject: title, field: .planNotes)
        for day in days {
            let label = day.title.isEmpty ? "Day \(day.dayIndex)" : day.title
            issues += Self.nameIssues(day.title, subject: label, field: .dayTitle)
            for session in day.sessions {
                issues += Self.sessionTextIssues(session, label: label)
            }
        }
        for edit in edits {
            let label = edit.title ?? "a planned workout"
            issues += Self.nameIssues(edit.title, subject: label, field: .workoutTitle)
            issues += Self.textIssues(edit.notes, subject: label, field: .notes)
            issues += Self.textIssues(edit.conditioning, subject: label, field: .conditioning)
            for exercise in edit.exercises ?? [] {
                issues += Self.exerciseTextIssues(exercise)
            }
        }
        return issues
    }

    /// Free-text length checks for one session and its exercises.
    private static func sessionTextIssues(_ session: CoachSession, label: String) -> [CoachPlanIssue] {
        var issues = nameIssues(session.title, subject: label, field: .sessionTitle)
        issues += textIssues(session.notes, subject: label, field: .sessionNotes)
        issues += textIssues(session.conditioning, subject: label, field: .conditioning)
        for exercise in session.exercises {
            issues += exerciseTextIssues(exercise)
        }
        return issues
    }

    /// Free-text length checks for one prescribed exercise.
    private static func exerciseTextIssues(_ exercise: CoachExercise) -> [CoachPlanIssue] {
        let subject = exercise.name.isEmpty ? "an exercise" : exercise.name
        var issues = nameIssues(exercise.name, subject: subject, field: .exerciseName)
        issues += textIssues(exercise.reps, subject: subject, field: .reps)
        issues += textIssues(exercise.guidance, subject: subject, field: .guidance)
        return issues
    }

    /// A blocking issue when `value` exceeds ``CoachPlanLimits/maxNameCharacters``.
    private static func nameIssues(_ value: String?, subject: String, field: CoachPlanTextField) -> [CoachPlanIssue] {
        guard let value, value.count > CoachPlanLimits.maxNameCharacters else { return [] }
        return [.init(kind: .blocking, subject: subject,
                      detail: CoachPlanIssueCopy.tooLong(field, count: value.count, limit: CoachPlanLimits.maxNameCharacters))]
    }

    /// A blocking issue when `value` exceeds ``CoachPlanLimits/maxTextCharacters``.
    private static func textIssues(_ value: String?, subject: String, field: CoachPlanTextField) -> [CoachPlanIssue] {
        guard let value, value.count > CoachPlanLimits.maxTextCharacters else { return [] }
        return [.init(kind: .blocking, subject: subject,
                      detail: CoachPlanIssueCopy.tooLong(field, count: value.count, limit: CoachPlanLimits.maxTextCharacters))]
    }

    /// Day numbering, duplicate days, empty non-rest days, and the per-session checks.
    private func dayIssues() -> [CoachPlanIssue] {
        var issues: [CoachPlanIssue] = []
        var seenIndices = Set<Int>()
        for day in days {
            let label = day.title.isEmpty ? "Day \(day.dayIndex)" : day.title
            if day.dayIndex < 1 || day.dayIndex > CoachPlanLimits.maxDays {
                issues.append(.init(kind: .blocking, subject: label,
                                    detail: CoachPlanIssueCopy.dayOutOfRange(day.dayIndex)))
            } else if !seenIndices.insert(day.dayIndex).inserted {
                issues.append(.init(kind: .blocking, subject: "Day \(day.dayIndex)",
                                    detail: CoachPlanIssueCopy.dayRepeated(day.dayIndex)))
            }
            if !day.isRestDay && day.sessions.isEmpty {
                issues.append(.init(kind: .clamped, subject: label,
                                    detail: CoachPlanIssueCopy.dayTreatedAsRest(day.dayIndex)))
            }
            for session in day.sessions {
                issues.append(contentsOf: Self.validate(session: session, dayIndex: day.dayIndex))
            }
        }
        return issues
    }

    /// Resolves every ``newExercises`` definition, returning the normalized names that resolved and
    /// an issue for each that did not.
    private func resolvedDefinitionNames() -> (names: Set<String>, issues: [CoachPlanIssue]) {
        var definedNames = Set<String>()
        var issues: [CoachPlanIssue] = []
        for definition in newExercises {
            switch definition.resolved() {
            case .success(let target):
                definedNames.insert(CoachPlan.normalizedName(target.name))
            case .failure(let issue):
                issues.append(issue)
            }
        }
        return (definedNames, issues)
    }

    /// Edit shape. Whether a target actually EXISTS is checked store-side (this type has no view of
    /// the user's calendar); what's checkable here is that the instruction is coherent.
    private func editIssues() -> [CoachPlanIssue] {
        var issues: [CoachPlanIssue] = []
        var seenTargets = Set<UUID>()
        for edit in edits {
            let label = edit.title ?? "a planned workout"
            guard let action = edit.resolvedAction else {
                issues.append(.init(kind: .unknownToken, subject: label,
                                    detail: CoachPlanIssueCopy.unknownChangeType(edit.action)))
                continue
            }
            if !seenTargets.insert(edit.targetID).inserted {
                issues.append(.init(kind: .blocking, subject: label,
                                    detail: CoachPlanIssueCopy.duplicateChangeTarget))
            }
            issues.append(contentsOf: Self.editContentIssues(edit, action: action, label: label))
        }
        return issues
    }

    /// The per-edit content checks: a replacement must say what it becomes, a no-op change is
    /// skipped, and each replacement exercise needs a name and a sane set count.
    private static func editContentIssues(_ edit: CoachPlanEdit, action: CoachPlanEditAction,
                                          label: String) -> [CoachPlanIssue] {
        var issues: [CoachPlanIssue] = []
        if action == .replace, (edit.exercises ?? []).isEmpty, (edit.conditioning ?? "").isEmpty, edit.activity == nil {
            issues.append(.init(kind: .blocking, subject: label,
                                detail: CoachPlanIssueCopy.replacementListsNothing))
        }
        if action != .delete, edit.exercises == nil, edit.title == nil, edit.notes == nil,
           edit.kind == nil, edit.conditioning == nil, !edit.changesActivity {
            issues.append(.init(kind: .clamped, subject: label,
                                detail: CoachPlanIssueCopy.changeAltersNothing(title: edit.title)))
        }
        for exercise in edit.exercises ?? [] {
            if exercise.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                issues.append(.init(kind: .blocking, subject: label,
                                    detail: CoachPlanIssueCopy.changeHasUnnamedExercise(title: edit.title)))
            }
            if exercise.sets < 1 || exercise.sets > CoachPlanLimits.maxSets {
                issues.append(.init(kind: .clamped, subject: exercise.name,
                                    detail: CoachPlanIssueCopy.setsClamped(name: exercise.name, sets: exercise.sets)))
            }
        }
        return issues
    }

    /// Names the plan prescribes that neither the user's catalog nor the plan itself defines.
    private func undefinedNameIssues(known knownExerciseNames: Set<String>,
                                     defined definedNames: Set<String>) -> [CoachPlanIssue] {
        let known = Set(knownExerciseNames.map(CoachPlan.normalizedName))
        return prescribedExerciseNames.compactMap { name in
            let key = CoachPlan.normalizedName(name)
            guard !known.contains(key), !definedNames.contains(key) else { return nil }
            return .init(kind: .undefinedExercise, subject: name,
                         detail: CoachPlanIssueCopy.undefinedExercise(name))
        }
    }

    /// Per-session checks: a title, and set/rep/rest values that mean something.
    private static func validate(session: CoachSession, dayIndex: Int) -> [CoachPlanIssue] {
        var issues: [CoachPlanIssue] = []
        let label = session.title.isEmpty ? "Day \(dayIndex) session" : session.title

        if SessionKind(rawValue: session.kind) == nil {
            issues.append(.init(kind: .clamped, subject: label,
                                detail: CoachPlanIssueCopy.unknownSessionKind(session.kind)))
        }
        // A session with no exercises, no conditioning descriptor and no activity prescribes nothing at all.
        if session.exercises.isEmpty && (session.conditioning?.isEmpty ?? true) && session.activityTarget == nil {
            issues.append(.init(kind: .blocking, subject: label,
                                detail: CoachPlanIssueCopy.sessionPrescribesNothing(title: session.title, dayIndex: dayIndex)))
        }
        for exercise in session.exercises {
            let name = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty {
                issues.append(.init(kind: .blocking, subject: label, detail: CoachPlanIssueCopy.sessionHasUnnamedExercise(title: session.title, dayIndex: dayIndex)))
                continue
            }
            if exercise.sets < 1 || exercise.sets > CoachPlanLimits.maxSets {
                issues.append(.init(kind: .clamped, subject: name,
                                    detail: CoachPlanIssueCopy.setsClamped(name: name, sets: exercise.sets)))
            }
            if exercise.reps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                issues.append(.init(kind: .blocking, subject: name, detail: CoachPlanIssueCopy.exerciseHasNoReps(name)))
            }
            if let rest = exercise.restSeconds, !CoachPlanLimits.restRange.contains(rest) {
                issues.append(.init(kind: .clamped, subject: name,
                                    detail: CoachPlanIssueCopy.restClamped(name: name, seconds: rest)))
            }
        }
        return issues
    }
}
