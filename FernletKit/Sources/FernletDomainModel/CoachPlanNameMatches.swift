// CoachPlanNameMatches.swift
// FernletDomainModel
//
// A pasted plan's exercise names, sorted by what the review has to do about each, and the plan rewritten
// once that is settled.

import Foundation

/// Every name in a pasted plan that isn't already one of the person's exercises, by what it needs.
public nonisolated struct CoachPlanNameMatches: Equatable, Sendable {

    /// A name read, without asking, as one the person already has.
    public struct Rename: Equatable, Sendable, Identifiable {
        public var id: String { CoachPlan.normalizedName(from) }
        /// The name as the plan wrote it.
        public var from: String
        /// The frozen catalog name it means.
        public var to: String
    }

    /// A name the person has to decide about before the plan can be added.
    public struct Question: Equatable, Sendable, Identifiable {
        /// The name's comparison key (``CoachPlan/normalizedName(_:)``).
        public var id: String
        /// The name as the plan wrote it.
        public var name: String
        /// The closest of the person's exercises, best first; may be empty.
        public var candidates: [String]
        /// What is wrong with the plan's own definition of it, when it has one that can't be used.
        public var problem: String?
    }

    public var renames: [Rename] = []
    public var questions: [Question] = []

    public init(renames: [Rename] = [], questions: [Question] = []) {
        self.renames = renames
        self.questions = questions
    }

    /// Sorts every name `plan` prescribes. A name it defines badly is asked about like any other, with
    /// what is wrong with the definition.
    public init(plan: CoachPlan, matcher: CoachPlanExerciseMatcher) {
        var definitions: [String: CoachExerciseDefinition] = [:]
        for definition in plan.newExercises { definitions[CoachPlan.normalizedName(definition.name)] = definition }
        for name in plan.prescribedExerciseNames {
            let definition = definitions[CoachPlan.normalizedName(name)]
            switch matcher.match(name, definition: definition) {
            case .known, .new:
                continue
            case .same(let target):
                renames.append(Rename(from: name, to: target))
            case .unsure(let candidates):
                var problem: String?
                if case .failure(let issue) = definition?.resolved() { problem = issue.detail }
                questions.append(Question(id: CoachPlan.normalizedName(name), name: name, candidates: candidates,
                                          problem: problem))
            }
        }
    }
}

extension CoachPlan {

    /// This plan with exercises renamed, keyed by ``normalizedName(_:)`` of the name it wrote. A
    /// definition of a renamed exercise goes with the old name: the person's own exercise is used as it is.
    public func renamingExercises(_ names: [String: String]) -> CoachPlan {
        guard !names.isEmpty else { return self }
        func renamed(_ exercises: [CoachExercise]) -> [CoachExercise] {
            exercises.map { exercise in
                var copy = exercise
                copy.name = names[Self.normalizedName(exercise.name)] ?? exercise.name
                return copy
            }
        }
        var plan = self
        plan.days = days.map { day in
            var copy = day
            copy.sessions = day.sessions.map { session in
                var kept = session
                kept.exercises = renamed(session.exercises)
                return kept
            }
            return copy
        }
        plan.edits = edits.map { edit in
            var copy = edit
            copy.exercises = edit.exercises.map(renamed)
            return copy
        }
        plan.newExercises = newExercises.filter { names[Self.normalizedName($0.name)] == nil }
        return plan
    }

    /// This plan with every bundled exercise under its stored name, where it had one a screen drew. The paste
    /// review renames through its matcher; a plan that skips it (a friend's file, a card) comes through here.
    public func namingStoredExercises() -> CoachPlan {
        var names: [String: String] = [:]
        for name in prescribedExerciseNames + newExercises.map(\.name) {
            let stored = WorkoutExerciseCatalog.storedName(for: name)
            if stored != name { names[Self.normalizedName(name)] = stored }
        }
        return renamingExercises(names)
    }

    /// This plan without the exercises in `keys` (``normalizedName(_:)``). A session left with nothing to
    /// do is dropped, and so is a change whose every exercise went: an empty one would either block the
    /// plan or rewrite a workout to nothing.
    public func leavingOutExercises(_ keys: Set<String>) -> CoachPlan {
        guard !keys.isEmpty else { return self }
        func kept(_ exercises: [CoachExercise]) -> [CoachExercise] {
            exercises.filter { !keys.contains(Self.normalizedName($0.name)) }
        }
        var plan = self
        plan.days = days.map { day in
            var copy = day
            copy.sessions = day.sessions.compactMap { session in
                var trimmed = session
                trimmed.exercises = kept(session.exercises)
                let emptied = trimmed.exercises.isEmpty && !session.exercises.isEmpty
                let isActivity = session.activityTarget != nil
                return emptied && !isActivity && (session.conditioning ?? "").isEmpty ? nil : trimmed
            }
            return copy
        }
        plan.edits = edits.compactMap { edit in
            guard let exercises = edit.exercises, !exercises.isEmpty else { return edit }
            var trimmed = edit
            trimmed.exercises = kept(exercises)
            return trimmed.exercises?.isEmpty == true ? nil : trimmed
        }
        plan.newExercises = newExercises.filter { !keys.contains(Self.normalizedName($0.name)) }
        return plan
    }

    /// This plan without its definitions of exercises in `names`. An assistant often defines every exercise
    /// it uses; one the person already has needs no definition, and a mistake in it must not stop the plan.
    public func droppingDefinitions(knownNames names: Set<String>) -> CoachPlan {
        let known = Set(names.map(Self.normalizedName))
        var plan = self
        plan.newExercises = newExercises.filter { !known.contains(Self.normalizedName($0.name)) }
        return plan
    }

    /// How many of this plan's exercise lines name one of `keys`, across its days and its changes.
    public func exerciseCount(named keys: Set<String>) -> Int {
        let lines = days.flatMap(\.sessions).flatMap(\.exercises) + edits.flatMap { $0.exercises ?? [] }
        return lines.filter { keys.contains(Self.normalizedName($0.name)) }.count
    }
}
