import FernletDomainModel
import Foundation

/// The words of a coach's exercise: on its page, on the day, and in "Swap for today". "From your coach, Sam" is ``CoachLinkCopy/from(_:)``.
nonisolated enum CoachExerciseCopy {
    static func videoComesNextTime(_ coach: String) -> String {
        String(localized: "coachExercise.video.notHere", defaultValue: "\(coach) has a video for this. It comes over next time you meet.",
               comment: "Under Fernlet's own drawing of an exercise, while the coach's video isn't on the phone. Argument: the coach's first name.")
    }

    static var thisPlan: String {
        String(localized: "coachExercise.plan", defaultValue: "This plan", comment: "Exercise page, the row with the sets and reps the coach planned: 'This plan, 4 × 8 to 10, rest 120 s'")
    }

    static func backup(of coach: String) -> String {
        String(localized: "coachExercise.backup", defaultValue: "\(coach)’s backup", comment: "Exercise page, the row with the exercise the coach picked to do instead. Argument: the coach's first name.")
    }

    static var swapForToday: String {
        String(localized: "coachExercise.swap.title", defaultValue: "Swap for today", comment: "Button, and the title of the page it opens: do the coach's other exercise on this day only")
    }

    static var fernletsVersion: String {
        String(localized: "coachExercise.fernlets", defaultValue: "See Fernlet’s version", comment: "Link at the end of a coach's exercise page: shows Fernlet's own drawing and steps for it")
    }

    // MARK: Sets and reps

    /// "4 × 8 to 10, rest 120 s", or without the rest.
    static func sets(_ planned: CoachPlannedSets, withRest: Bool = true) -> String {
        let sets = planned.sets, reps = range(planned.reps)
        guard withRest, let rest = planned.rest else {
            return String(localized: "coachExercise.sets", defaultValue: "\(sets) × \(reps)", comment: "Sets and reps. Arguments: how many sets, then the reps, '8 to 10'.")
        }
        return String(localized: "coachExercise.setsAndRest", defaultValue: "\(sets) × \(reps), rest \(rest) s",
                      comment: "Sets, reps and rest. Arguments: how many sets, then the reps, '8 to 10', then seconds; 's' is the seconds symbol.")
    }

    /// "8 to 10" for a plan's "8-10"; anything else as it is.
    private static func range(_ reps: String) -> String {
        guard let match = reps.wholeMatch(of: #/(\d+)\s*[-–]\s*(\d+)/#) else { return reps }
        let low = String(match.output.1), high = String(match.output.2)
        return String(localized: "coachExercise.range", defaultValue: "\(low) to \(high)", comment: "A range of reps. Arguments: the fewest, then the most.")
    }

    // MARK: Swap for today

    static func swapIntro(_ coach: String) -> String {
        String(localized: "coachExercise.swap.intro", defaultValue: "Equipment taken, or not feeling right? \(coach) picked this one for you.",
               comment: "At the top of 'Swap for today'. Argument: the coach's first name.")
    }

    static func insteadOf(_ exercise: String) -> String {
        String(localized: "coachExercise.swap.insteadOf", defaultValue: "Instead of \(exercise)", comment: "Heading over the coach's other exercise. Argument: the exercise it replaces, 'goblet squat'.")
    }

    static func sameSets(_ planned: CoachPlannedSets, needsNoWeight: Bool) -> String {
        let sets = sets(planned, withRest: false)
        guard needsNoWeight else {
            return String(localized: "coachExercise.swap.same", defaultValue: "Same sets and reps: \(sets).", comment: "Under the coach's other exercise. Argument: '3 × 8 to 10'.")
        }
        return String(localized: "coachExercise.swap.sameNoWeight", defaultValue: "Same sets and reps: \(sets). No weight needed.",
                      comment: "Under the coach's other exercise, when it is done without a weight. Argument: '3 × 8 to 10'.")
    }

    static func use(_ exercise: String) -> String {
        String(localized: "coachExercise.swap.use", defaultValue: "Use \(exercise) today", comment: "Button: does the coach's other exercise on this day. Argument: that exercise, 'box squat'.")
    }

    static var skip: String {
        String(localized: "coachExercise.swap.skip", defaultValue: "Skip it today", comment: "Button in 'Swap for today': leaves the exercise out on this day")
    }

    static func swapNote(_ coach: String) -> String {
        String(localized: "coachExercise.swap.note", defaultValue: "If something hurts, stop. Your plan stays the same next time, and \(coach) sees the swap if you send a check-in.",
               comment: "At the end of 'Swap for today'. Argument: the coach's first name.")
    }

    // MARK: On the day

    static func todayInsteadOf(_ exercise: String) -> String {
        String(localized: "coachExercise.day.insteadOf", defaultValue: "Today, instead of \(exercise).", comment: "Under an exercise in a day's plan that the person swapped in. Argument: the exercise it replaces, 'goblet squat'.")
    }

    // MARK: Names

    /// An exercise as it stands inside a sentence: the coach's name for it as they wrote it, Fernlet's with a small first letter.
    static func inSentence(_ name: String, _ coach: PlannedWorkoutCoach?) -> String {
        if let own = coach?.exerciseNames[name] { return own }
        let shown = ExerciseHowToCatalog.displayName(for: name)
        return properFirstWords.contains(where: shown.hasPrefix) ? shown : shown.lowercasedFirst
    }

    /// The first words of Fernlet's exercise names that are written with a capital anywhere.
    private static let properFirstWords = ["Arnold", "Bulgarian", "Nordic", "Pallof", "Romanian", "Russian", "Smith", "T-bar", "Turkish", "V-up"]
}
