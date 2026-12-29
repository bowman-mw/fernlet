// CoachPlanDraft.swift
// FernletDomainModel
//
// A pasted plan made ready for the review screen: activities read as activities, the names that can only
// mean one of the person's exercises put right, and the rest turned into questions the person answers.

import Foundation

/// What the person said about a name Fernlet couldn't place.
public nonisolated enum CoachPlanNameAnswer: Equatable, Hashable, Sendable {
    /// It is this one of their exercises, by its frozen catalog name.
    case same(as: String)
    /// Leave it out of the plan.
    case leftOut
}

/// A pasted plan between reading and review. Built once per paste over the person's exercise list; the
/// answers are the review screen's, so changing one never re-reads the plan.
public nonisolated struct CoachPlanDraft: Equatable, Sendable {
    /// The plan with everything settled that needs no asking.
    public let plan: CoachPlan
    /// What was renamed, and what has to be asked.
    public let matches: CoachPlanNameMatches
    /// Lines of a written plan that couldn't be used.
    public let unusedLines: [String]

    /// - Parameters:
    ///   - reading: the pasted plan as read.
    ///   - catalog: the person's whole exercise list, bundled and their own.
    public init(reading: CoachPlanReading, catalog: [ExerciseTarget]) {
        let matcher = CoachPlanExerciseMatcher(catalog: catalog)
        let sorted = reading.plan.resolvingCatalogIDs(in: catalog).readingActivities(matcher: matcher)
        let found = CoachPlanNameMatches(plan: sorted, matcher: matcher)
        var names: [String: String] = [:]
        for rename in found.renames { names[rename.id] = rename.to }
        // A definition Fernlet can't use, or doesn't need, must not stop the plan: the name itself is
        // known, or is asked about.
        let needless = Set(catalog.map(\.name) + found.questions.map(\.name))
        plan = sorted.renamingExercises(names).droppingDefinitions(knownNames: needless)
        matches = found
        unusedLines = reading.unusedLines
    }

    /// The plan with the person's answers applied. A question without one keeps its name, which
    /// ``CoachPlan/validate(knownExerciseNames:)`` reports as undefined, so the plan can't be added yet.
    public func settled(_ answers: [String: CoachPlanNameAnswer]) -> CoachPlan {
        var names: [String: String] = [:]
        for question in matches.questions {
            if case .same(let target) = answers[question.id] { names[question.id] = target }
        }
        return plan.leavingOutExercises(leftOutKeys(answers)).renamingExercises(names)
    }

    /// How many of the plan's lines the answers leave out.
    public func leftOutCount(_ answers: [String: CoachPlanNameAnswer]) -> Int {
        plan.exerciseCount(named: leftOutKeys(answers))
    }

    private func leftOutKeys(_ answers: [String: CoachPlanNameAnswer]) -> Set<String> {
        Set(matches.questions.map(\.id).filter { answers[$0] == .leftOut })
    }
}
