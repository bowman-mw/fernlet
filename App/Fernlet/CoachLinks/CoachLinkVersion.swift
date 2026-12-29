import FernletDomainModel
import Foundation

/// One line of a workout both sides changed: an exercise and how much of it.
struct CoachLinkVersionLine: Identifiable, Equatable {
    /// Its place, from 0.
    let id: Int
    /// The exercise, as it is drawn.
    let name: String
    /// "3 × 10"; empty for a line that says no amount.
    let amount: String
    /// Whether the other version has no line like it. Drawn in bold, and said.
    var isDifferent: Bool
}

/// The two versions of one workout, line by line, with what is different marked on both.
@MainActor
enum CoachLinkVersions {
    /// The person's lines and the coach's. A side that took the workout out has none.
    static func lines(of question: CoachLinkChangeQuestion) -> (mine: [CoachLinkVersionLine], theirs: [CoachLinkVersionLine]) {
        let mine = question.mine.map(lines) ?? []
        let theirs = question.theirs.map(lines) ?? []
        return (marked(mine, against: theirs), marked(theirs, against: mine))
    }

    private static func lines(of workout: PlannedWorkout) -> [CoachLinkVersionLine] {
        guard workout.mode != .activity else { return [activity(workout.displayedName, workout.duration)] }
        return workout.exerciseLines.enumerated().map { place, written in
            guard let parsed = PlannedWorkoutRun.parsedLine(written) else {
                return CoachLinkVersionLine(id: place, name: written, amount: "", isDifferent: false)
            }
            let name = workout.coach?.exerciseNames[parsed.name] ?? ExerciseHowToCatalog.displayName(for: parsed.name)
            return CoachLinkVersionLine(id: place, name: name, amount: amount(parsed.sets, parsed.reps), isDifferent: false)
        }
    }

    private static func lines(of session: CoachSession) -> [CoachLinkVersionLine] {
        if let target = session.activityTarget { return [activity(CoachLinkCopy.name(of: session), target.minutes)] }
        return session.exercises.enumerated().map { place, exercise in
            CoachLinkVersionLine(id: place, name: CoachLinkCopy.name(of: exercise),
                                 amount: exercise.sets > 0 ? amount(exercise.sets, exercise.reps) : exercise.reps, isDifferent: false)
        }
    }

    private static func activity(_ name: String, _ minutes: Int?) -> CoachLinkVersionLine {
        CoachLinkVersionLine(id: 0, name: name, amount: minutes.map(CoachLinkCopy.minutes) ?? "", isDifferent: false)
    }

    private static func amount(_ sets: Int, _ reps: String) -> String {
        reps.isEmpty ? "" : "\(sets.formatted()) × \(reps)"
    }

    private static func marked(_ lines: [CoachLinkVersionLine], against others: [CoachLinkVersionLine]) -> [CoachLinkVersionLine] {
        let known = Set(others.map(key))
        return lines.map { line in
            var marked = line
            marked.isDifferent = !known.contains(key(line))
            return marked
        }
    }

    /// The same words whatever the case and spacing.
    private static func key(_ line: CoachLinkVersionLine) -> String {
        "\(line.name)|\(line.amount)".lowercased().filter { !$0.isWhitespace }
    }
}
