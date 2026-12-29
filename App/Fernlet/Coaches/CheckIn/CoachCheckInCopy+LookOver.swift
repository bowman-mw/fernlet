import FernletCoachPairing
import FernletUI
import Foundation

/// The words of the pages where the person looks over what goes, and of their "See all" pages.
extension CoachCheckInCopy {
    static func toCoach(_ coach: String) -> String {
        String(localized: "coachCheckIn.look.to", defaultValue: "To \(coach), your coach", comment: "Over everything that is in a check-in. Argument: the coach's first name.")
    }

    static func days(_ facts: CoachCheckInFacts) -> String {
        let range = range(facts.since, facts.until)
        if facts.dayCount == 7 {
            return String(localized: "coachCheckIn.look.week", defaultValue: "Your week, \(range)", comment: "What a check-in is about. Argument: the days, such as '7 to 13 Dec'.")
        }
        return String(localized: "coachCheckIn.look.days", defaultValue: "The last \(facts.dayCount) days, \(range)",
                      comment: "What a check-in is about. Arguments: how many days, then which. One day is today. Needs a plural variation.")
    }

    static var change: String { String(localized: "coachCheckIn.look.change", defaultValue: "Change", comment: "Button: back to choosing what goes in a check-in") }
    static var seeAll: String { String(localized: "coachCheckIn.look.seeAll", defaultValue: "See all", comment: "Button beside the workouts or the food logs in a check-in: opens all of them") }
    static var avoid: String { String(localized: "coachCheckIn.look.avoid", defaultValue: "Avoid", comment: "A row of a check-in: kinds of movement the person leaves out") }
    static var yourNote: String { String(localized: "coachCheckIn.look.note", defaultValue: "Your note", comment: "A row of a check-in: what the person wrote to the coach") }
    static var alsoSays: String { String(localized: "coachCheckIn.look.also", defaultValue: "Also says", comment: "A row of a check-in: what goes with every one, such as that a plan is saved") }
    static var nothingLogged: String { String(localized: "coachCheckIn.look.none", defaultValue: "None", comment: "A row of a check-in: no workouts, or no food logs, in these days") }

    static func handIt(_ coach: String) -> String {
        String(localized: "coachCheckIn.look.hand", defaultValue: "Hand it to \(coach)", comment: "Button under a looked-over check-in. Argument: the coach's first name.")
    }

    static func workouts(_ workouts: [CheckIn.Workout]) -> String {
        guard !workouts.isEmpty else { return nothingLogged }
        return switch CoachCheckInDetail(workouts) {
        case .weights: String(localized: "coachCheckIn.look.workouts.weights", defaultValue: "\(workouts.count), sets and weights", comment: "Beside 'Workouts': how many, and what is in each")
        case .sets: String(localized: "coachCheckIn.look.workouts.sets", defaultValue: "\(workouts.count), every set", comment: "Beside 'Workouts': how many, none of them with a weight")
        case .none: workouts.count.formatted()
        }
    }

    static func food(_ days: [CheckIn.FoodDay]) -> String {
        guard !days.isEmpty else { return nothingLogged }
        return String(localized: "coachCheckIn.look.food", defaultValue: "\(days.count) days, every meal", comment: "Beside 'Food logs': how many days. Needs a plural variation.")
    }

    static func sleep(_ sleep: CheckIn.Sleep, fromHealth: Bool) -> String {
        let time = WorldAirportCopy.duration(minutes: sleep.minutes)
        if fromHealth {
            return String(localized: "coachCheckIn.look.sleep.health", defaultValue: "\(time) a night, from Apple Health", comment: "Beside 'Sleep'. Argument: a time such as '7 h 10 min'.")
        }
        return String(localized: "coachCheckIn.look.sleep", defaultValue: "\(time) a night", comment: "Beside 'Sleep'. Argument: a time such as '7 h 10 min'.")
    }

    static func water(_ amount: Amount) -> String {
        String(localized: "coachCheckIn.look.water", defaultValue: "\(amount.shownInCheckIn) a day", comment: "Beside 'Water'. Argument: an amount such as '56 oz'.")
    }

    /// "Waist 33.2 in, upper arm 12.6 in".
    static func measured(_ all: [Measured]) -> String {
        capitalized(all.map { "\($0.what.shownName.localizedLowercase) \($0.amount.shown)" }.formatted(.list(type: .and, width: .narrow)))
    }

    static func injury(_ name: String, isSevere: Bool) -> String {
        String(localized: "coachCheckIn.look.injury", defaultValue: "\(name), \(severity(isSevere: isSevere).localizedLowercase)",
               comment: "A body area in a check-in, and how careful the person is with it: 'Knee, severe'")
    }

    // MARK: What goes with every one

    /// "Your plan is saved, and the goblet squat video arrived". Nil when there is nothing to say.
    ///
    /// - Parameter video: The exercise the only video shows.
    static func alsoSaid(plans: Int, videos: Int, video: String?) -> String? {
        let saved = plans > 0 ? plansSaved(plans) : nil, arrived = videos > 0 ? videosArrived(videos, video) : nil
        guard let saved, let arrived else { return (saved ?? arrived).map(capitalized) }
        return capitalized(String(localized: "coachCheckIn.look.also.both", defaultValue: "\(saved), and \(arrived)",
                                  comment: "Joins two half sentences: 'your plan is saved', 'the goblet squat video arrived'"))
    }

    private static func plansSaved(_ count: Int) -> String {
        String(localized: "coachCheckIn.look.also.plans", defaultValue: "your \(count) plans are saved",
               comment: "Half a sentence about the coach's plans that are on this phone. The first letter is made large where it begins the line. Needs a plural variation.")
    }

    private static func videosArrived(_ count: Int, _ exercise: String?) -> String {
        if count == 1, let exercise {
            return String(localized: "coachCheckIn.look.also.video", defaultValue: "the \(exercise) video arrived", comment: "Half a sentence. Argument: the exercise a coach's video shows.")
        }
        return String(localized: "coachCheckIn.look.also.videos", defaultValue: "\(count) videos arrived", comment: "Half a sentence about a coach's videos. Needs a plural variation.")
    }

    // MARK: What stays out

    static func notGoingIn(_ parts: [CheckIn.Part]) -> String? {
        guard !parts.isEmpty else { return nil }
        return String(localized: "coachCheckIn.look.out", defaultValue: "Not going in: your \(parts.map(yours).formatted(.list(type: .and))).",
                      comment: "Under a check-in: what is switched off. Argument: a list such as 'age and injury notes'.")
    }

    private static func yours(_ part: CheckIn.Part) -> String {
        switch part {
        case .food: foodLogs.localizedLowercase
        case .avoid: movementsToAvoid.localizedLowercase
        case .note: String(localized: "coachCheckIn.out.note", defaultValue: "note", comment: "In a list of what does not go in a check-in, after 'your'")
        default: contents([part.rawValue]).localizedLowercase
        }
    }

    // MARK: See all

    static func whatTheyGet(_ checkIn: CheckIn, coach: String) -> String {
        String(localized: "coachCheckIn.all.workouts", defaultValue: "What \(coach) gets, \(range(checkIn.since, checkIn.until)).",
               comment: "Over all the workouts in a check-in. Arguments: the coach's first name, then the days, such as '7 to 13 Dec'.")
    }

    static var skipped: String { String(localized: "coachCheckIn.all.skipped", defaultValue: "Skipped", comment: "Beside an exercise the person left out of a workout") }
    static var fromHealth: String { String(localized: "coachCheckIn.all.fromHealth", defaultValue: "From Apple Health", comment: "Under a workout's name: another app saved it to Apple Health") }
    static var time: String { String(localized: "coachCheckIn.all.time", defaultValue: "Time", comment: "A row of a workout: how long it took") }

    static func exercise(_ name: String, insteadOf other: String) -> String {
        String(localized: "coachCheckIn.all.instead", defaultValue: "\(name), for \(other)", comment: "An exercise done in place of the planned one: 'Box squat, for goblet squat'")
    }

    static func sets(_ counts: String, with weight: String) -> String {
        String(localized: "coachCheckIn.all.sets", defaultValue: "\(weight) for \(counts)", comment: "Sets of an exercise: '30 lb for 10, 10, 10'. Arguments: the weight, then the reps of each set.")
    }

    static func seconds(_ count: Int) -> String {
        String(localized: "coachCheckIn.all.seconds", defaultValue: "\(count) s", comment: "How long a set was held, in seconds")
    }

    static var mealsWords: String {
        String(localized: "coachCheckIn.all.food", defaultValue: "Each meal goes in with its name, calories and protein, carbs and fat. Meal photos and where you ate stay out.",
               comment: "Over all the meals in a check-in")
    }

    static func tooLong(_ days: [CalendarDay]) -> String {
        String(localized: "coachCheckIn.all.food.tooLong",
               defaultValue: "The food logs are too long for one check-in. The \(days.count) oldest days, \(days.map(dayAndMonth).formatted(.list(type: .and))), stay out.",
               comment: "Over the meals in a check-in, when not all days fit. Arguments: how many days are left out, then which: '30 Nov and 1 Dec'. Needs a plural variation.")
    }

    static func foodDay(_ day: CheckIn.FoodDay) -> String {
        String(localized: "coachCheckIn.all.food.day", defaultValue: "\(CoachLinkCopy.day(day.day.date)), \(calories(day.meals.reduce(0) { $0 + $1.calories }))",
               comment: "Over the meals of one day: 'Wed 9 Dec, 2,010 cal'")
    }

    static func calories(_ count: Int) -> String {
        String(localized: "coachCheckIn.all.calories", defaultValue: "\(count.formatted()) cal", comment: "Calories of a meal or a day. Argument: a number.")
    }

    static func protein(_ grams: Int) -> String {
        String(localized: "coachCheckIn.all.protein", defaultValue: "\(grams.formatted()) g protein", comment: "Protein of a meal. Argument: a number of grams.")
    }
}
