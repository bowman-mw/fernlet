import FernletUI
import Foundation

/// The words of a coach who has a new key and pairs again.
extension CoachMeetCopy {
    /// A day such as "12 Sep".
    static func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated)) }

    static func pairedOn(_ day: Date) -> String {
        String(localized: "coachMeet.same.badge.paired", defaultValue: "Paired \(Self.day(day))",
               comment: "Over the name of the coach the person has, beside the device in front of them. Argument: the day of the pairing, such as '12 Sep'.")
    }

    static var thisDevice: String {
        String(localized: "coachMeet.same.badge.device", defaultValue: "This device",
               comment: "Over the name of the device in front of the person, beside the coach they have")
    }

    static func isThisYourCoach(_ coach: String) -> String {
        String(localized: "coachMeet.same.title", defaultValue: "Is this your coach \(coach)?",
               comment: "Heading: a device says it is a coach the person has, but has another key. Argument: the coach's first name.")
    }

    static var isThisYourCoachSentence: String {
        String(localized: "coachMeet.same.sentence", defaultValue: "This device says so, but Fernlet doesn’t recognize it. You can see who’s in front of you.",
               comment: "Under 'Is this your coach Sam?'. 'So' means that it is that coach.")
    }

    static func takesThePlace(_ day: Date) -> String {
        String(localized: "coachMeet.same.place", defaultValue: "If you say yes, this pairing takes the place of the one from \(Self.day(day)).",
               comment: "Under 'Is this your coach Sam?'. Argument: the day of the earlier pairing, such as '12 Sep'.")
    }

    static func staysEitherWay(_ coach: String) -> String {
        String(localized: "coachMeet.same.stay", defaultValue: "\(coach)’s plans and recipes stay on your phone either way.",
               comment: "Under 'Is this your coach Sam?'. Argument: the coach's first name.")
    }

    static var notSure: String {
        String(localized: "coachMeet.same.notSure", defaultValue: "Not sure? Say no. You can pair again any time.",
               comment: "Under 'Is this your coach Sam?'")
    }

    static func yesItIs(_ coach: String) -> String {
        String(localized: "coachMeet.same.yes", defaultValue: "Yes, it’s \(coach)",
               comment: "Button, answers 'Is this your coach Sam?'. Argument: the coach's first name.")
    }

    static var noItIsnt: String {
        String(localized: "coachMeet.same.no", defaultValue: "No, it isn’t",
               comment: "Button, answers 'Is this your coach Sam?'")
    }

    static func pairedAgain(_ coach: String) -> String {
        String(localized: "coachMeet.same.again.title", defaultValue: "You’re paired with \(coach) again",
               comment: "Heading once a coach with a new key is paired. Argument: the coach's first name.")
    }

    static func justPickNumber(_ coach: String) -> String {
        String(localized: "coachMeet.same.again.sentence", defaultValue: "Next time, just pick \(coach)’s coach number.",
               comment: "Under 'You’re paired with Sam again'. Argument: the coach's first name.")
    }

    static func stillOnPhone(_ coach: String) -> String {
        String(localized: "coachMeet.same.again.stay", defaultValue: "\(coach)’s plans and recipes are still on your phone.",
               comment: "Under 'You’re paired with Sam again'. Argument: the coach's first name.")
    }

    static var notSameSentence: String {
        String(localized: "coachMeet.same.not.sentence", defaultValue: "Nothing from this device was saved.",
               comment: "Under 'Not paired', after the person said that it isn't their coach")
    }

    static func stillThere(_ coach: String) -> String {
        String(localized: "coachMeet.same.not.still", defaultValue: "Your coach \(coach) is still in Fernlet, as before.",
               comment: "Under 'Not paired', after the person said that it isn't their coach. Argument: the coach's first name.")
    }

    static func sayYesNextTime(_ coach: String) -> String {
        String(localized: "coachMeet.same.not.again", defaultValue: "If it was \(coach) after all, pair again and say yes.",
               comment: "Under 'Not paired', after the person said that it isn't their coach. Argument: the coach's first name.")
    }
}
