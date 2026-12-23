//
//  PlannedLiftNameQuestion.swift
//  Fernlet
//
//  A plan step typed by hand can name a lift loosely ("Squat 3x8"). The guided runner matches names
//  exactly, so such a lift has no how-to button and no suggested weight. The plan sheet asks which
//  exercise was meant instead of guessing: a wrong guess would file the person's history under a lift
//  they did not do (owner 2026-12-22). Leaving the question alone keeps the line as written.
//

import FernletDomainModel
import FernletUI
import SwiftUI

/// One plan step whose exercise name Fernlet doesn't know, with the exercises it could mean.
struct PlannedLiftNameQuestion: Identifiable, Equatable {
    /// The step's place among the text's lines.
    let id: Int
    /// The name as typed.
    let name: String
    /// The exercises it could mean, the shortest names first.
    let candidates: [ExerciseTarget]

    /// The most exercises offered for one name.
    static let maximumCandidates = 8
    /// The most questions shown at once.
    static let maximumShown = 3

    /// The questions `text` raises: its counted lines whose name is no exercise Fernlet knows, but whose
    /// words are all in the names of some. A name like none (a coach's own exercise) raises nothing.
    /// Bounded: the lines a plan can be guided with.
    static func questions(in text: String, catalog: [ExerciseTarget]? = nil) -> [PlannedLiftNameQuestion] {
        let rows = catalog ?? WorkoutExerciseCatalog.allExercises
        let known = Set(rows.map { WorkoutExerciseCatalog.normalizedName($0.name) })
        var questions: [PlannedLiftNameQuestion] = []
        for (index, line) in text.components(separatedBy: .newlines).prefix(WorkoutPlanRun.maximumLines).enumerated() {
            guard questions.count < maximumShown else { break }
            guard WorkoutTimedSessions.classify(line) == nil, let parsed = PlannedWorkoutRun.parsedLine(line),
                  !known.contains(WorkoutExerciseCatalog.normalizedName(parsed.name)) else { continue }
            let found = candidates(for: parsed.name, in: rows)
            guard !found.isEmpty else { continue }
            questions.append(PlannedLiftNameQuestion(id: index, name: parsed.name, candidates: found))
        }
        return questions
    }

    /// The lifts whose stored or drawn name, or gear, holds every word of `name` ("Barbell squat" finds Back
    /// squat). Gear alone is no name: at least one word has to be the exercise's own.
    private static func candidates(for name: String, in rows: [ExerciseTarget]) -> [ExerciseTarget] {
        let asked = words(of: name)
        guard !asked.isEmpty else { return [] }
        let found = rows.filter { row in
            let own = words(of: row.name).union(words(of: row.displayName))
            return row.inputKind == .strength && !asked.isDisjoint(with: own)
                && asked.isSubset(of: own.union([row.equipment.rawValue]))
        }
        let ordered = found.enumerated().sorted { first, second in
            let lengths = (words(of: first.element.name).count, words(of: second.element.name).count)
            return lengths.0 == lengths.1 ? first.offset < second.offset : lengths.0 < lengths.1
        }
        return ordered.prefix(maximumCandidates).map(\.element)
    }

    /// A name's words, folded, a plural's "s" dropped so "Squats" and "Squat" are one word.
    private static func words(of name: String) -> Set<String> {
        let parts = WorkoutExerciseCatalog.foldedName(name).split { !$0.isLetter && !$0.isNumber }
        return Set(parts.map { $0.count > 3 && $0.hasSuffix("s") ? String($0.dropLast()) : String($0) })
    }

    /// `text` with this step's name replaced by `exercise`'s stored one, its sets, reps and cue kept.
    /// Unchanged when the step has since been edited.
    func answered(with exercise: ExerciseTarget, in text: String) -> String {
        var lines = text.components(separatedBy: .newlines)
        guard lines.indices.contains(id), PlannedWorkoutRun.parsedLine(lines[id])?.name == name,
              let range = lines[id].range(of: name) else { return text }
        lines[id].replaceSubrange(range, with: exercise.name)
        return lines.joined(separator: "\n")
    }
}

/// Under the plan steps: a menu for each lift Fernlet doesn't know by the name typed. Nothing to show
/// when every name is known.
struct PlannedLiftNameQuestions: View {
    let text: String
    let onPick: (PlannedLiftNameQuestion, ExerciseTarget) -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let questions = PlannedLiftNameQuestion.questions(in: text)
        if !questions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(questions) { question in
                    Menu {
                        ForEach(question.candidates, id: \.name) { exercise in
                            Button { onPick(question, exercise) } label: { Text(verbatim: exercise.displayName) }
                        }
                    } label: {
                        Text("Which exercise is “\(question.name)”?",
                             comment: "Plan sheet: opens a menu of exercises, for a name typed in the plan steps that Fernlet doesn't know. %@ is the name as typed.")
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                    .menuStyle(.button)
                    .buttonStyle(ActionPillButtonStyle(.secondary))
                    .accessibilityIdentifier("plan.whichExercise.\(question.id)")
                }
                Text("Pick one to get its how-to and a suggested weight, or leave it as written.",
                     comment: "Plan sheet: under the menus that ask which exercise a typed name means.")
                    .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.body)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
            }
        }
    }
}
