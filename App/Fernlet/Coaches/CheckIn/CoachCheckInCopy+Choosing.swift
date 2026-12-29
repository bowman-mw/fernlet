import FernletCoachPairing
import FernletDomainModel
import FernletUI
import Foundation

/// The words of the pages where the person chooses what goes in.
extension CoachCheckInCopy {
    static func checkInFor(_ coach: String) -> String {
        String(localized: "coachCheckIn.choose.page", defaultValue: "Check-in for \(coach)",
               comment: "Title of the page where the person chooses what goes in a check-in. Argument: the coach's first name.")
    }

    static func intro(_ facts: CoachCheckInFacts) -> String {
        let range = range(facts.since, facts.until)
        if facts.dayCount == 7 {
            return String(localized: "coachCheckIn.choose.week", defaultValue: "Your week, \(range). Switch off anything you want to keep to yourself.",
                          comment: "Over the switches of what goes in a check-in. Argument: the days, such as '7 to 13 Dec'.")
        }
        return String(localized: "coachCheckIn.choose.days", defaultValue: "The last \(facts.dayCount) days, \(range). Switch off anything you want to keep to yourself.",
                      comment: "Over the switches of what goes in a check-in. Arguments: how many days, then which, such as '30 Nov to 13 Dec'. One day is today. Needs a plural variation.")
    }

    // MARK: Headings

    static func daysHeading(_ count: Int) -> String {
        if count == 7 { return String(localized: "coachCheckIn.choose.thisWeek", defaultValue: "This week", comment: "Heading over the workouts, food, sleep and water of a check-in") }
        return String(localized: "coachCheckIn.choose.theseDays", defaultValue: "These \(count) days",
                      comment: "Heading over the workouts, food, sleep and water of a check-in. Argument: how many days. One day is today. Needs a plural variation.")
    }

    static var aboutYou: String {
        String(localized: "coachCheckIn.choose.aboutYou", defaultValue: "About you", comment: "Heading over the person's weight, measurements, age and goal")
    }

    static var fromYou: String {
        String(localized: "coachCheckIn.choose.fromYou", defaultValue: "From you", comment: "Heading over the note the person writes to their coach")
    }

    static var offUnless: String {
        String(localized: "coachCheckIn.choose.off", defaultValue: "Off unless you turn it on", comment: "Heading over the injury notes, which start switched off every time")
    }

    // MARK: The rows

    static var foodLogs: String { String(localized: "coachCheckIn.row.food", defaultValue: "Food logs", comment: "A part of a check-in: what the person logged they ate") }
    static var measurements: String { String(localized: "coachCheckIn.row.measurements", defaultValue: "Measurements", comment: "A part of a check-in: waist and upper arm") }
    static var movementsToAvoid: String { String(localized: "coachCheckIn.row.avoid", defaultValue: "Movements to avoid", comment: "A part of a check-in: kinds of exercise the person leaves out") }
    static var injuryNotes: String { String(localized: "coachCheckIn.row.injuries", defaultValue: "Injury notes", comment: "A part of a check-in, and the title of its page") }
    static var shortNote: String { String(localized: "coachCheckIn.row.note", defaultValue: "A short note", comment: "A part of a check-in: a text the person writes to their coach") }

    /// Says only what is there: some workouts have no weights, and a walk has no sets.
    static func workoutsDone(_ workouts: [CheckIn.Workout]) -> String {
        let count = workouts.count
        return switch CoachCheckInDetail(workouts) {
        case .weights: String(localized: "coachCheckIn.row.workouts.weights", defaultValue: "\(count) done, with sets, reps and weights", comment: "Under 'Workouts': how many the person did")
        case .sets: String(localized: "coachCheckIn.row.workouts.sets", defaultValue: "\(count) done, with sets and reps", comment: "Under 'Workouts': how many the person did, none of them with a weight")
        case .none: String(localized: "coachCheckIn.row.workouts.plain", defaultValue: "\(count) done", comment: "Under 'Workouts': how many the person did, such as walks")
        }
    }

    static func nights(_ count: Int, fromHealth: Bool) -> String {
        if fromHealth {
            return String(localized: "coachCheckIn.row.sleep.health", defaultValue: "\(count) nights, from Apple Health",
                          comment: "Under 'Sleep': how many nights are known. Needs a plural variation.")
        }
        return String(localized: "coachCheckIn.row.sleep.nights", defaultValue: "\(count) nights", comment: "Under 'Sleep': how many nights are known. Needs a plural variation.")
    }

    static func weight(_ weight: Measured, isDated: Bool) -> String {
        guard isDated else { return weight.amount.shownInCheckIn }
        return String(localized: "coachCheckIn.row.weight", defaultValue: "\(weight.amount.shownInCheckIn) on \(CoachLinkCopy.day(weight.day.date))",
                      comment: "Under 'Weight'. Arguments: a weight with its unit, then the day it was measured: '166.5 lb on Sun 13 Dec'.")
    }

    static func typeAny(dayCount: Int) -> String {
        if dayCount == 7 { return String(localized: "coachCheckIn.row.measurements.week", defaultValue: "Type any you took this week", comment: "Under 'Measurements', over boxes for waist and upper arm") }
        return String(localized: "coachCheckIn.row.measurements.lately", defaultValue: "Type any you took lately", comment: "Under 'Measurements', over boxes for waist and upper arm")
    }

    static var leaveEmpty: String {
        String(localized: "coachCheckIn.row.measurements.hint", defaultValue: "Leave one empty and it isn’t sent. Fernlet doesn’t keep these anywhere else.",
               comment: "Under the boxes for waist and upper arm")
    }

    static func avoided(_ movements: [MovementPattern], coach: String) -> String {
        String(localized: "coachCheckIn.row.avoid.detail", defaultValue: "\(sentence(of: movements.map(\.displayName))). From your areas to work around. \(coach) sees the movement, not why.",
               comment: "Under 'Movements to avoid'. Arguments: a list of kinds of movement, then the coach's first name.")
    }

    static var writeFresh: String {
        String(localized: "coachCheckIn.row.note.detail", defaultValue: "Write it fresh each time", comment: "Under 'A short note': it is never kept for the next check-in")
    }

    static func noteFor(_ coach: String) -> String {
        String(localized: "coachCheckIn.row.note.field", defaultValue: "A short note for \(coach)", comment: "The box for a note to the coach. Argument: the coach's first name.")
    }

    static func injuriesToPick(_ facts: CoachCheckInFacts) -> String {
        let own = String(localized: "coachCheckIn.row.injuries.own", defaultValue: "your own note", comment: "In a list after body areas: 'Knee, shoulder and your own note'")
        let names = facts.areas.map(\.area.displayName) + (facts.injuryNote == nil ? [] : [own])
        return String(localized: "coachCheckIn.row.injuries.detail", defaultValue: "\(sentence(of: names)). Pick which go in.",
                      comment: "Under 'Injury notes'. Argument: a list such as 'Knee, shoulder and your own note'.")
    }

    // MARK: Under the switches

    static func neverGoIn(_ coach: String) -> String {
        String(localized: "coachCheckIn.choose.never", defaultValue: "Your journal, periods, intimacy, friends and places never go in. \(coach) isn’t told what you leave out.",
               comment: "Under the switches of what goes in a check-in. Argument: the coach's first name.")
    }

    static var lookItOver: String {
        String(localized: "coachCheckIn.look.page", defaultValue: "Look it over", comment: "Button, and the title of the page it opens: everything that is about to go to the coach")
    }

    static var nothingYet: String {
        String(localized: "coachCheckIn.choose.nothing", defaultValue: "There’s nothing in this check-in yet.", comment: "Shown when the person wants to look over a check-in with everything switched off")
    }

    static var cannotBeMade: String {
        String(localized: "coachCheckIn.choose.failed", defaultValue: "Fernlet couldn’t put this check-in together. Switch something off, then try again.",
               comment: "Shown when a check-in can't be made")
    }

    // MARK: Injury notes

    static func pickSome(_ coach: String) -> String {
        String(localized: "coachCheckIn.injuries.intro", defaultValue: "Pick the ones \(coach) should read. None goes in unless you pick it.",
               comment: "Over the person's areas to work around and their own note. Argument: the coach's first name.")
    }

    static var areas: String {
        String(localized: "coachCheckIn.injuries.areas", defaultValue: "Areas to work around", comment: "Heading over body areas the person is careful with")
    }

    static var ownNote: String {
        String(localized: "coachCheckIn.injuries.own", defaultValue: "Your own note", comment: "Heading over what the person wrote about their injuries")
    }

    static var allOrNone: String {
        String(localized: "coachCheckIn.injuries.all", defaultValue: "All of it goes in, or none of it.", comment: "Under the person's own note about their injuries")
    }

    static func notToldAbout(_ coach: String) -> String {
        String(localized: "coachCheckIn.injuries.foot", defaultValue: "\(coach) isn’t told about the ones you leave out.",
               comment: "Under the injury notes to pick from. Argument: the coach's first name.")
    }

    static func donePicking(_ count: Int) -> String {
        guard count > 0 else { return String(localized: "Done") }
        return String(localized: "coachCheckIn.injuries.done", defaultValue: "Done, \(count) go in",
                      comment: "Button under the injury notes. Argument: how many were picked, which go in the check-in. Needs a plural variation.")
    }

    static func severity(isSevere: Bool) -> String { isSevere ? String(localized: "Severe") : String(localized: "Mild") }
}

/// How much is written down in some workouts.
nonisolated enum CoachCheckInDetail {
    case weights, sets, none

    init(_ workouts: [CheckIn.Workout]) {
        let sets = workouts.flatMap(\.exercises).flatMap(\.sets)
        self = sets.contains { $0.weight != nil } ? .weights : sets.isEmpty ? .none : .sets
    }
}

extension Amount {
    /// "166.5 lb", and "56 oz" as elsewhere in Fernlet, where fluid ounces are plain ounces.
    @MainActor var shownInCheckIn: String {
        guard unit == .fluidOunce else { return shown }
        return String(localized: "coachCheckIn.ounces", defaultValue: "\((Double(thousandths) / 1_000).formatted()) oz", comment: "An amount of water in fluid ounces")
    }
}
