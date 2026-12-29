import FernletDomainModel
import FernletFoundation
import Foundation

/// The words on the coach link pages that carry a name, a count or a day.
///
/// `coach` is nil for somebody nothing vouches for. The pages then say "the new one" and never the name the
/// link gives itself: a name typed into a link is shown once, in quotes, and nowhere as fact.
@MainActor enum CoachLinkCopy {
    // MARK: Days

    /// "Mon 21 Dec", in the reader's own order.
    static func day(_ dayKey: String) -> String {
        guard let date = FernletDate.date(fromDayKey: dayKey) else { return dayKey }
        return day(date)
    }

    /// The same for a moment.
    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// "Mon 21", for a column of days.
    static func shortDay(_ dayKey: String) -> String {
        guard let date = FernletDate.date(fromDayKey: dayKey) else { return dayKey }
        return "\(date.formatted(.dateTime.weekday(.abbreviated))) \(date.formatted(.dateTime.day()))"
    }

    /// The day of the month, for a hexagon.
    static func dayNumber(_ dayKey: String) -> String {
        FernletDate.date(fromDayKey: dayKey)?.formatted(.dateTime.day()) ?? ""
    }

    static func starts(_ dayKey: String) -> String {
        String(localized: "coachLink.plan.starts", defaultValue: "Starts \(day(dayKey))",
               comment: "Under a coach plan's name: the day it starts. Argument: a day such as 'Mon 21 Dec'.")
    }

    static func fromCoachStarts(_ coach: String, _ dayKey: String) -> String {
        String(localized: "coachLink.plan.fromCoachStarts", defaultValue: "From your coach, \(coach). Starts \(day(dayKey)).",
               comment: "Under a saved plan's name. Arguments: the coach's first name, then a day such as 'Mon 21 Dec'.")
    }

    // MARK: Counts

    static func days(_ count: Int) -> String {
        String(localized: "coachPlan.count.days", defaultValue: "\(count) days",
               comment: "Coach plan review subtitle item: how many days the plan covers, e.g. '7 days'. Needs a plural variation.")
    }

    static func workouts(_ count: Int) -> String {
        String(localized: "coachPlan.count.workouts", defaultValue: "\(count) workouts",
               comment: "A number of workouts, e.g. '3 workouts', placed inside 'Added … across …'. Needs a plural variation.")
    }

    static func minutes(_ count: Int) -> String {
        String(localized: "worldAirport.duration.minutes", defaultValue: "\(count) min",
               comment: "World Home, the layover counter's time under an hour; minutes")
    }

    static func saved(_ count: Int) -> String {
        String(localized: "coachLink.saved.title", defaultValue: "Saved, \(workouts(count))",
               comment: "Top of a coach plan that was just saved. Argument: a count such as '4 workouts'.")
    }

    static func leftToChoose(_ count: Int) -> String {
        String(localized: "coachLink.decide.left", defaultValue: "\(count) left to choose",
               comment: "The button under a coach's plan while questions are open: how many are left. Needs a plural variation.")
    }

    static func chooseThings(_ count: Int) -> String {
        String(localized: "coachLink.waiting.choose", defaultValue: "Choose \(count) things",
               comment: "Button on the Move page's card for a coach's plan that waits: how many questions are open. Needs a plural variation.")
    }

    static func chooseThese(_ count: Int) -> String {
        String(localized: "coachLink.decide.chooseThese", defaultValue: "Choose what to do with these \(count)",
               comment: "Heading over the exercises and days of a plan the person has to decide about. Needs a plural variation.")
    }

    static func sameForAll(_ count: Int) -> String {
        String(localized: "coachLink.decide.sameForAll", defaultValue: "Do the same for all \(count)",
               comment: "Heading over one choice that answers every day at once. Argument: how many days, two or more.")
    }

    static func nothingPlanned(_ count: Int) -> String {
        String(localized: "coachLink.decide.nothingPlanned", defaultValue: "\(days(count)), with nothing planned yet",
               comment: "Under the day a coach's plan would start. Argument: a count such as '7 days'.")
    }

    // MARK: A plan in one line

    /// "7 days, 3 a week and a walk": only where the plan really is that regular, else "10 days, 4 workouts".
    static func summary(of plan: CoachPlan) -> String {
        let length = max(plan.days.map(\.dayIndex).max() ?? 0, 1)
        let sessions = plan.days.flatMap(\.sessions)
        let walks = sessions.filter { $0.activityTarget?.activity == .walking }.count
        let lifts = sessions.filter { $0.activityTarget == nil }.count
        let weeks = length / 7
        guard length.isMultiple(of: 7), lifts > 0, lifts.isMultiple(of: weeks), lifts + walks == sessions.count,
              walks == 0 || walks == weeks else {
            return "\(days(length)), \(workouts(sessions.count))"
        }
        let each = lifts / weeks
        guard walks > 0 else {
            return String(localized: "coachLink.plan.aWeek", defaultValue: "\(days(length)), \(each) a week",
                          comment: "A plan's size. Arguments: a count such as '14 days', then how many workouts each week.")
        }
        return String(localized: "coachLink.plan.aWeekAndWalk", defaultValue: "\(days(length)), \(each) a week and a walk",
                      comment: "A plan's size. Arguments: a count such as '7 days', then how many workouts each week; it has one walk a week too.")
    }

    // MARK: Workouts

    /// "Lower, 5 exercises" or "Walk, 30 min".
    static func line(_ workout: PlannedWorkout) -> String {
        [workout.displayedName, size(of: workout)].compactMap(\.self).joined(separator: ", ")
    }

    /// The same for a session of the plan, not saved yet.
    static func line(_ session: CoachSession) -> String {
        var size: String?
        if let target = session.activityTarget {
            size = target.minutes.map(minutes)
        } else if !session.exercises.isEmpty {
            size = FernletStore.exerciseCount(session.exercises.count)
        }
        return [name(of: session), size].compactMap(\.self).joined(separator: ", ")
    }

    /// A session's title, or its activity's name.
    static func name(of session: CoachSession) -> String {
        guard session.title.isEmpty else { return session.title }
        return session.activityTarget?.activity.displayName ?? String(localized: "Workout")
    }

    /// "5 exercises" or "30 min"; nil for a workout that says neither.
    static func size(of workout: PlannedWorkout) -> String? {
        if workout.mode == .activity { return workout.duration.map(minutes) }
        let count = workout.exerciseLines.count
        return count > 0 ? FernletStore.exerciseCount(count) : workout.duration.map(minutes)
    }

    /// An exercise as its coach calls it, else as Fernlet does in the app's language.
    static func name(of exercise: CoachExercise) -> String {
        exercise.coachName ?? ExerciseHowToCatalog.displayName(for: exercise.name)
    }

    /// The safety check's clause as a sentence: "You avoid lunge movements."
    static func sentence(_ clause: String) -> String {
        let text = clause.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = text.first else { return text }
        let full = first.uppercased() + text.dropFirst()
        return full.hasSuffix(".") ? full : full + "."
    }

    // MARK: Whose

    static func yours(_ line: String) -> String {
        String(localized: "coachLink.decide.yours", defaultValue: "Yours: \(line)",
               comment: "The person's own workout on a day a coach's plan also wants. Argument: 'Swim, 30 min'.")
    }

    static func theirs(_ line: String, coach: String?) -> String {
        guard let coach else {
            return String(localized: "coachLink.decide.new", defaultValue: "New: \(line)",
                          comment: "The workout a plan brings to a day that has one, when nobody vouches for who made it. Argument: 'Upper, 6 exercises'.")
        }
        return String(localized: "coachLink.decide.theirs", defaultValue: "\(coach)’s: \(line)",
                      comment: "The coach's workout on a day that already has one. Arguments: the coach's first name, then 'Upper, 6 exercises'.")
    }

    static func swap(coach: String?) -> String {
        guard let coach else {
            return String(localized: "coachLink.decide.swapNew", defaultValue: "Swap for the new one",
                          comment: "Choice: the plan's workout takes the place of the person's own. Nobody vouches for who made the plan.")
        }
        return String(localized: "coachLink.decide.swap", defaultValue: "Swap for \(coach)’s",
                      comment: "Choice: the coach's workout takes the place of the person's own. Argument: the coach's first name.")
    }

    static func useTheirs(coach: String?) -> String {
        guard let coach else {
            return String(localized: "coachLink.decide.useNew", defaultValue: "Use the new one",
                          comment: "Choice between two versions of a workout: the one the plan brings. Nobody vouches for who made it.")
        }
        return String(localized: "coachLink.decide.useTheirs", defaultValue: "Use \(coach)’s",
                      comment: "Choice between two versions of a workout: the coach's. Argument: the coach's first name.")
    }

    static func useBackup(_ backup: String, coach: String?) -> String {
        guard let coach else {
            return String(localized: "coachLink.decide.backup", defaultValue: "Use the backup, \(backup)",
                          comment: "Choice: do the plan's backup exercise instead. Argument: the exercise's name.")
        }
        return String(localized: "coachLink.decide.coachBackup", defaultValue: "Use \(coach)’s backup, \(backup)",
                      comment: "Choice: do the coach's backup exercise instead. Arguments: the coach's first name, then the exercise's name.")
    }

    static func intro(_ count: Int, coach: String) -> String {
        String(localized: "coachLink.decide.intro", defaultValue: "The rest of \(coach)’s plan is fine. Choose these \(count) and Fernlet saves it.",
               comment: "Over the questions about a coach's plan. Arguments: the coach's first name, then how many questions. Needs a plural variation.")
    }

    static func daysIntro(_ count: Int, coach: String) -> String {
        String(localized: "coachLink.decide.daysIntro", defaultValue: "\(count) of the days in \(coach)’s plan already have a workout of yours.",
               comment: "Over the questions about a coach's plan when they are all about days. Arguments: how many days, then the coach's first name. Needs a plural variation.")
    }

    static func dayTaken(_ dayKey: String) -> String {
        String(localized: "coachLink.decide.dayTaken", defaultValue: "\(day(dayKey)) already has a workout",
               comment: "Title of the question about a day that is taken. Argument: a day such as 'Wed 23 Dec'.")
    }

    static func whichOne(_ dayKey: String, _ workout: String) -> String {
        String(localized: "coachLink.change.which", defaultValue: "\(day(dayKey)), \(workout). Which one do you want?",
               comment: "The person and their coach both changed one workout. Arguments: a day such as 'Mon 14 Dec', then the workout's name.")
    }

    static func changedByCoach(_ coach: String, made: Date, now: Date = Date()) -> String {
        if Calendar.current.isDate(made, inSameDayAs: now) {
            return String(localized: "coachLink.change.byCoachToday", defaultValue: "Changed by \(coach) today",
                          comment: "Under the coach's version of a workout. Argument: the coach's first name.")
        }
        return String(localized: "coachLink.change.byCoach", defaultValue: "Changed by \(coach) on \(day(made))",
                      comment: "Under the coach's version of a workout. Arguments: the coach's first name, then a day such as 'Wed 9 Dec'.")
    }
}
