import Foundation

/// The words of the pages for a coach's new check-in key.
extension CoachLinkCopy {
    static func newKey(_ coach: String) -> String {
        String(localized: "coachLink.key.plate", defaultValue: "\(coach)’s new key",
               comment: "Title of the page that a coach's link with a new key for check-ins opens. Argument: the coach's first name.")
    }

    // MARK: Asking for the number

    static func didChange(_ coach: String) -> String {
        String(localized: "coachLink.key.title", defaultValue: "Did \(coach) change devices?",
               comment: "Heading over the box for the number that confirms a coach's new key. Argument: the coach's first name.")
    }

    static func typeTheNumber(_ coach: String) -> String {
        String(localized: "coachLink.key.sentence",
               defaultValue: "This link asks Fernlet to lock your check-ins for a new key. Type the number \(coach) tells you, so it’s really \(coach).",
               comment: "Under 'Did Sam change devices?'. Both arguments: the coach's first name.")
    }

    static func numberField(_ coach: String) -> String {
        String(localized: "coachLink.key.field", defaultValue: "The number \(coach) tells you, six digits",
               comment: "VoiceOver, for the box where the person types six digits. Argument: the coach's first name.")
    }

    static func askInPerson(_ coach: String) -> String {
        String(localized: "coachLink.key.ask", defaultValue: "Ask \(coach) on a call or face to face. Not in the chat the link came from.",
               comment: "Where the number for a coach's new key has to come from. Argument: the coach's first name.")
    }

    static var staysLocked: String {
        String(localized: "coachLink.key.until", defaultValue: "Until then, your check-ins stay locked to the old key.",
               comment: "While the number for a coach's new key hasn't been typed")
    }

    static var checkNumber: String {
        String(localized: "coachLink.key.check", defaultValue: "Check the number", comment: "Button: compares the six digits the person typed with the coach's new key")
    }

    // MARK: Afterwards

    static var matches: String {
        String(localized: "coachLink.key.matches.title", defaultValue: "It matches", comment: "Heading once a coach's new key was confirmed with its number")
    }

    static func nowLocked(_ coach: String) -> String {
        String(localized: "coachLink.key.matches.sentence", defaultValue: "From now on your check-ins are locked for \(coach)’s new key.",
               comment: "Under 'It matches'. Argument: the coach's first name.")
    }

    static var restStays: String {
        String(localized: "coachLink.key.matches.rest", defaultValue: "Nothing else changes. Plans, recipes and videos stay.",
               comment: "Once a coach's new key was confirmed")
    }

    static var noMatch: String {
        String(localized: "coachLink.key.wrong.title", defaultValue: "That number doesn’t match",
               comment: "Heading when the six digits typed aren't the ones for the coach's new key")
    }

    static func maybeNotFrom(_ coach: String) -> String {
        String(localized: "coachLink.key.wrong.sentence", defaultValue: "Fernlet didn’t change anything. The link may not be from \(coach).",
               comment: "Under 'That number doesn’t match'. Argument: the coach's first name.")
    }

    static func checkWith(_ coach: String) -> String {
        String(localized: "coachLink.key.wrong.check", defaultValue: "Check the number with \(coach) and type it again.",
               comment: "What to do when the number for a coach's new key doesn't match. Argument: the coach's first name.")
    }

    static func stillDifferent(_ coach: String) -> String {
        String(localized: "coachLink.key.wrong.still", defaultValue: "Still different? Don’t open the link again, and tell \(coach).",
               comment: "What to do when the number for a coach's new key doesn't match a second time. Argument: the coach's first name.")
    }

    static var typeAgain: String {
        String(localized: "coachLink.key.wrong.again", defaultValue: "Type it again", comment: "Button: goes back to typing the number for a coach's new key")
    }
}
