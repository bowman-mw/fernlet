import FernletUI
import Foundation

/// The words of the saved coaches' pages, in Settings.
extension CoachMeetCopy {
    static var yourCoaches: String {
        String(localized: "coachMeet.yourCoaches", defaultValue: "Your coaches", comment: "Title of the list of the person's coaches, and the Settings row that opens it")
    }

    static func pairedInPerson(_ date: Date) -> String {
        String(localized: "coachMeet.coach.paired", defaultValue: "Paired in person, \(date.formatted(.dateTime.day().month(.abbreviated)))",
               comment: "Under a coach's name on their page. Argument: a day such as '12 Sep'.")
    }

    static func from(_ coach: String) -> String {
        String(localized: "coachMeet.coach.from", defaultValue: "From \(coach)", comment: "Heading over how many plans and recipes came from a coach. Argument: the coach's first name.")
    }

    static var plans: String {
        String(localized: "coachMeet.coach.plans", defaultValue: "Plans", comment: "Row on a coach's page, with how many plans came from them")
    }

    static var videosRow: String {
        String(localized: "coachMeet.coach.videos", defaultValue: "Videos", comment: "Row on a coach's page, with how many of their own videos of exercises are on this phone")
    }

    static func neverSees(_ coach: String) -> String {
        String(localized: "coachMeet.coach.never", defaultValue: "\(coach) never sees your journal, periods, intimacy, friends or places.", comment: "On a coach's page. Argument: the coach's first name.")
    }

    // MARK: Two or more

    static func countPlans(_ count: Int) -> String {
        String(localized: "coachMeet.count.plans", defaultValue: "\(count) plans", comment: "Under a coach's name in the list. Needs a plural variation.")
    }

    static func countRecipes(_ count: Int) -> String {
        String(localized: "coachMeet.count.recipes", defaultValue: "\(count) recipes", comment: "Under a coach's name in the list. Needs a plural variation.")
    }

    /// "2 plans, 1 recipe", without what there is none of. Nil when there is nothing.
    static func counts(_ counts: CoachReceivedCounts) -> String? {
        let recipes = countRecipes(counts.recipes), plans = countPlans(counts.plans)
        if counts.plans == 0 { return counts.recipes == 0 ? nil : recipes }
        guard counts.recipes > 0 else { return plans }
        return String(localized: "coachMeet.count.both", defaultValue: "\(plans), \(recipes)", comment: "Under a coach's name in the list. Arguments: '2 plans', then '1 recipe'.")
    }

    static var neitherSees: String {
        String(localized: "coachMeet.coaches.neither", defaultValue: "Neither coach sees the other’s plans, or that you have another coach.", comment: "Under the list of the person's two or more coaches")
    }

    static var sameDay: String {
        String(localized: "coachMeet.coaches.sameDay", defaultValue: "If two plans land on the same day, Fernlet asks you which to do.", comment: "Under the list of the person's coaches")
    }

    static var connectAnother: String {
        String(localized: "coachMeet.coaches.another", defaultValue: "Connect to another coach", comment: "Button under the list of the person's coaches")
    }

    // MARK: Removing

    static func remove(_ coach: String) -> String {
        String(localized: "coachMeet.remove.button", defaultValue: "Remove \(coach)", comment: "Button that removes a coach, on their page and in the question after it. Argument: the coach's first name.")
    }

    static func removeQuestion(_ coach: String) -> String {
        String(localized: "coachMeet.remove.title", defaultValue: "Remove \(coach)?", comment: "Title of the question before a coach is removed. Argument: the coach's first name.")
    }

    static func filesGo(_ coach: String) -> String {
        String(localized: "coachMeet.remove.files", defaultValue: "\(coach)’s videos, and any copies \(coach) gave you, go from this phone.",
               comment: "What happens when a coach is removed: their videos of exercises, and what they gave the person of their sessions. Both arguments: the coach's first name.")
    }

    static var plansAreYours: String {
        String(localized: "coachMeet.remove.stay", defaultValue: "Plans and recipes stay. They’re yours.", comment: "What happens when a coach is removed")
    }

    static func doesNotTell(_ coach: String) -> String {
        String(localized: "coachMeet.remove.quiet", defaultValue: "Fernlet doesn’t tell \(coach). To connect again, you pair again.", comment: "What happens when a coach is removed. Argument: the coach's first name.")
    }

    static func keep(_ coach: String) -> String {
        String(localized: "coachMeet.remove.keep", defaultValue: "Keep \(coach)", comment: "Button: doesn't remove the coach. Argument: the coach's first name.")
    }

    // MARK: A new phone

    static func stillYourCoach(_ coach: String) -> String {
        String(localized: "coachMeet.newPhone.still", defaultValue: "\(coach) is still your coach.", comment: "On a coach's page on a new phone. Argument: the coach's first name. 'You don’t pair again on this phone.' follows.")
    }

    static var noPairing: String {
        String(localized: "coachMeet.newPhone.noPairing", defaultValue: "You don’t pair again on this phone.", comment: "After 'Sam is still your coach.'")
    }

    static func filesStayed(_ coach: String) -> String {
        String(localized: "coachMeet.newPhone.files", defaultValue: "\(coach)’s videos come over next time you meet. Your copies from sessions stayed on your old phone.",
               comment: "On a coach's page on a new phone. Argument: the coach's first name. 'Copies from sessions' is a row on the coach's page.")
    }

    static func pairWithAgain(_ coach: String) -> String {
        String(localized: "coachMeet.newPhone.title", defaultValue: "Pair with \(coach) again", comment: "Heading on a new phone the coach's key didn't come to. Argument: the coach's first name.")
    }

    static func newPhoneSentence(_ coach: String) -> String {
        String(localized: "coachMeet.newPhone.sentence", defaultValue: "This is a new phone, and iCloud Keychain was off on the old one, so Fernlet can’t show \(coach) it’s still you.",
               comment: "Under 'Pair with Sam again'. Argument: the coach's first name.")
    }

    static var stillWork: String {
        String(localized: "coachMeet.newPhone.works", defaultValue: "Plans and recipes you already have still work.", comment: "Under 'Pair with Sam again'")
    }

    static var later: String {
        String(localized: "coachMeet.newPhone.later", defaultValue: "Later", comment: "Button: doesn't pair again now")
    }
}
