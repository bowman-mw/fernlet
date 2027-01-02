// CoachPlanStructure.swift
// FernletDomainModel
//
// Version 2 of the coach plan format: what a coach's own app can say about an exercise that version 1
// can't carry (its superset and the switch inside it, its drop set, a backup, a block, a video, a
// description, a weight), which coach wrote it, and which version a plan has to travel as.
//
// Reading and writing are separate questions. Fernlet READS every version up to
// ``CoachPlan/newestReadableSchemaVersion`` and refuses a newer one. It WRITES the lowest version that
// carries the plan (``CoachPlan/lowestSchemaVersion``), so a plan without the new keys is byte for byte
// what it always was and every Fernlet already out there still opens it.

import Foundation

// MARK: - Catalog ids

nonisolated extension CoachPlan {

    /// This plan with every exercise and backup whose `catalogID` is one of `catalog`'s under that
    /// exercise's own name; every other keeps the name it was written with, and is matched by it as before.
    ///
    /// The id is read FIRST because the name is the author's words: a coach may call the Bench press "Sam's
    /// bench". Renaming, rather than keeping the two side by side, is what makes the exercise the person is
    /// shown, the one that is safety-checked and the one that runs the same one. The author's own name for it is
    /// kept in ``CoachExercise/coachName``, which screens draw. An id nobody here knows is
    /// ignored. A definition left with nothing to define goes too, so it isn't added as a new exercise.
    public func resolvingCatalogIDs(in catalog: [ExerciseTarget]) -> CoachPlan {
        guard allExercises.contains(where: { $0.catalogID != nil || $0.backup?.catalogID != nil }) else { return self }
        let known = Dictionary(catalog.map { (Self.normalizedName($0.id), $0.name) }, uniquingKeysWith: { first, _ in first })
        func named(_ id: String?, _ name: String) -> String {
            guard let id else { return name }
            return known[Self.normalizedName(WorkoutExerciseCatalog.storedName(for: id))] ?? name
        }
        let before = Set(prescribedExerciseNames.map(Self.normalizedName))
        var plan = mappingExercises { exercise in
            var copy = exercise
            copy.name = named(exercise.catalogID, exercise.name)
            if WorkoutExerciseCatalog.normalizedName(copy.name) != WorkoutExerciseCatalog.normalizedName(exercise.name) {
                copy.coachName = Self.oneLine(exercise.name)
            }
            if let backup = exercise.backup { copy.backup?.name = named(backup.catalogID, backup.name) }
            return copy
        }
        let unused = before.subtracting(plan.prescribedExerciseNames.map(Self.normalizedName))
        plan.newExercises = newExercises.filter { !unused.contains(Self.normalizedName($0.name)) }
        return plan
    }

    /// `name` on one line and within ``CoachPlanLimits/maxNameCharacters`` (R3: it is kept with the planned
    /// workout); nil when nothing is left.
    private static func oneLine(_ name: String) -> String? {
        let kept = String(name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(CoachPlanLimits.maxNameCharacters))
        return kept.isEmpty ? nil : kept
    }

    /// This plan with `change` made to every prescribed exercise, in its days and its changes.
    func mappingExercises(_ change: (CoachExercise) -> CoachExercise) -> CoachPlan {
        var plan = self
        plan.days = days.map { day in
            var copy = day
            copy.sessions = day.sessions.map { session in
                var kept = session
                kept.exercises = session.exercises.map(change)
                return kept
            }
            return copy
        }
        plan.edits = edits.map { edit in
            var copy = edit
            copy.exercises = edit.exercises.map { $0.map(change) }
            return copy
        }
        return plan
    }
}
