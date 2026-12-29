import FernletCoachPairing
import FernletUI
import Foundation

/// The words of a check-in for a coach. A coach's name goes in as ``CoachMeetName/inSentence(_:)`` writes it.
///
/// Here are the coach's page, the page before the first one, the list of what was sent, and the days. The other pages have files of their own.
@MainActor enum CoachCheckInCopy {
    // MARK: On the coach's page

    static var checkIns: String {
        String(localized: "coachCheckIn.card.title", defaultValue: "Check-ins",
               comment: "On a coach's page. A check-in is a summary of the person's days (workouts, food, sleep) that they hand to their coach.")
    }

    static func lastSent(_ date: Date) -> String {
        String(localized: "coachCheckIn.card.last", defaultValue: "Last one sent \(CoachLinkCopy.day(date))",
               comment: "Under 'Check-ins'. Argument: a day such as 'Sun 6 Dec'.")
    }

    static var make: String {
        String(localized: "coachCheckIn.card.make", defaultValue: "Make a check-in", comment: "Button on a coach's page: starts a check-in for that coach")
    }

    static var whatYouSent: String {
        String(localized: "coachCheckIn.sent.title", defaultValue: "What you’ve sent",
               comment: "The row on a coach's page and the title of the page behind it: the list of check-ins the person has sent")
    }

    static func stillHas(_ count: Int, _ coach: String) -> String {
        String(localized: "coachCheckIn.remove.stillHas", defaultValue: "\(coach) still has the \(count) check-ins you sent. To have them deleted, ask \(coach).",
               comment: "On the sheet that asks whether to remove a coach. Arguments: the coach's first name, then how many check-ins, then the name again. Needs a plural variation.")
    }

    // MARK: Before the first one

    static func checkInWith(_ coach: String) -> String {
        String(localized: "coachCheckIn.first.page", defaultValue: "Check in with \(coach)",
               comment: "Title of the page before somebody's first check-in. Argument: the coach's first name.")
    }

    static var beforeFirst: String {
        String(localized: "coachCheckIn.first.title", defaultValue: "Before your first one", comment: "Heading of the page before somebody's first check-in")
    }

    static func whatItIs(_ coach: String) -> String {
        String(localized: "coachCheckIn.first.what", defaultValue: "A check-in shows \(coach) how your week went, when you’re not training together.",
               comment: "Under 'Before your first one'. Argument: the coach's first name.")
    }

    static var youChoose: String {
        String(localized: "coachCheckIn.first.choose", defaultValue: "You choose what goes in, and look it over every time before you send it.",
               comment: "Page before somebody's first check-in")
    }

    static func onlyTheirs(_ coach: String) -> String {
        String(localized: "coachCheckIn.first.lock", defaultValue: "Only \(coach)’s Fernlet Coach can open it. You hand it over when you’re together.",
               comment: "Page before somebody's first check-in. Fernlet Coach is the coach's app. Argument: the coach's first name.")
    }

    static var neverIn: String {
        String(localized: "coachCheckIn.first.never", defaultValue: "Your journal, periods, intimacy, friends and places can never go in a check-in.",
               comment: "Page before somebody's first check-in: the parts of Fernlet that no check-in can have")
    }

    static func couldKeep(_ coach: String) -> String {
        String(localized: "coachCheckIn.first.copy.title", defaultValue: "\(coach) could keep a copy",
               comment: "Heading of a card on the page before somebody's first check-in. Argument: the coach's first name.")
    }

    static func cannotTakeBack(_ coach: String) -> String {
        String(localized: "coachCheckIn.first.copy.text",
               defaultValue: "Once you’ve sent a check-in, Fernlet can’t take it back or delete it for you. If you change your mind, ask \(coach) to delete it.",
               comment: "Under 'Sam could keep a copy'. Argument: the coach's first name.")
    }

    static var understood: String {
        String(localized: "coachCheckIn.first.goOn", defaultValue: "I understand, go on", comment: "Button on the page before somebody's first check-in")
    }

    // MARK: What was sent

    static func keepsList(_ coach: String) -> String {
        String(localized: "coachCheckIn.sent.foot", defaultValue: "Fernlet keeps this list, not the check-ins. To have one deleted, ask \(coach).",
               comment: "Under the list of check-ins the person has sent. Argument: the coach's first name.")
    }

    /// "Workouts, food, sleep and weight".
    static func contents(_ parts: [String]) -> String {
        let known = parts.compactMap(CheckIn.Part.init(rawValue:)), order = CheckIn.Part.asNamed
        return capitalized(order.filter(known.contains).map(inList).formatted(.list(type: .and)))
    }

    private static func inList(_ part: CheckIn.Part) -> String {
        switch part {
        case .workouts: String(localized: "coachCheckIn.list.workouts", defaultValue: "workouts", comment: "In a list of what is in a check-in: 'Workouts, food and sleep'")
        case .food: String(localized: "coachCheckIn.list.food", defaultValue: "food", comment: "In a list of what is in a check-in: the food logs")
        case .sleep: String(localized: "coachCheckIn.list.sleep", defaultValue: "sleep", comment: "In a list of what is in a check-in")
        case .water: String(localized: "coachCheckIn.list.water", defaultValue: "water", comment: "In a list of what is in a check-in")
        case .weight: String(localized: "coachCheckIn.list.weight", defaultValue: "weight", comment: "In a list of what is in a check-in: body weight")
        case .measurements: String(localized: "coachCheckIn.list.measurements", defaultValue: "measurements", comment: "In a list of what is in a check-in: waist and upper arm")
        case .age: String(localized: "coachCheckIn.list.age", defaultValue: "age", comment: "In a list of what is in a check-in")
        case .goal: String(localized: "coachCheckIn.list.goal", defaultValue: "goal", comment: "In a list of what is in a check-in: what the person trains for")
        case .avoid: String(localized: "coachCheckIn.list.avoid", defaultValue: "what to avoid", comment: "In a list of what is in a check-in: movements to avoid")
        case .injuryNotes: String(localized: "coachCheckIn.list.injuries", defaultValue: "injury notes", comment: "In a list of what is in a check-in")
        case .note: String(localized: "coachCheckIn.list.note", defaultValue: "a note", comment: "In a list of what is in a check-in: a short text to the coach")
        case .photos: ""
        }
    }

    // MARK: Days

    /// "7 to 13 Dec", "30 Nov to 13 Dec", or "13 Dec" for one day. In "Dec 7 to 13" the month stands first, as the phone's language has it.
    static func range(_ since: CalendarDay?, _ until: CalendarDay?) -> String {
        guard let until else { return "" }
        guard let since, since < until else { return dayAndMonth(until) }
        var from = dayAndMonth(since), to = dayAndMonth(until)
        if (since.year, since.month) == (until.year, until.month) {
            if monthStandsFirst { to = dayAlone(until) } else { from = dayAlone(since) }
        }
        return String(localized: "coachCheckIn.days.range", defaultValue: "\(from) to \(to)",
                      comment: "The first and the last day a check-in is about: '7 to 13 Dec'. Arguments: two days, one of which may leave out the month.")
    }

    /// "30 Nov".
    static func dayAndMonth(_ day: CalendarDay) -> String { day.date.formatted(.dateTime.month(.abbreviated).day()) }

    private static func dayAlone(_ day: CalendarDay) -> String { day.date.formatted(.dateTime.day()) }

    private static var monthStandsFirst: Bool {
        let order = DateFormatter.dateFormat(fromTemplate: "dMMM", options: 0, locale: .autoupdatingCurrent) ?? ""
        guard let month = order.firstIndex(of: "M"), let day = order.firstIndex(of: "d") else { return false }
        return month < day
    }

    // MARK: Small letters

    /// The first letter large, the rest as it is.
    static func capitalized(_ text: String) -> String { text.prefix(1).localizedUppercase + text.dropFirst() }

    /// "Knee, upper back and lower back": names that stand alone elsewhere, as one sentence.
    static func sentence(of names: [String]) -> String { capitalized(names.map(\.localizedLowercase).formatted(.list(type: .and))) }
}

extension CheckIn.Part {
    /// The parts in the order the pages name them, without the photos, which nothing here sends.
    nonisolated static let asNamed: [CheckIn.Part] = [.workouts, .food, .sleep, .water, .weight, .measurements, .age, .goal, .avoid, .injuryNotes, .note]
}
