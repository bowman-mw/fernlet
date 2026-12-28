import FernletUI
import Foundation

/// The words of the pages with a coach's copies: what the coach gave the person of their sessions, to keep.
extension CoachMeetCopy {
    static var onlyHere: String {
        String(localized: "coachCopy.onlyHere", defaultValue: "Only on this phone.",
               comment: "Bold, before 'They aren’t in your workouts, …' over the copies a coach gave, and before 'It isn’t in your workouts, …' over one")
    }

    static var copiesAreNowhereElse: String {
        String(localized: "coachCopy.list.nowhereElse", defaultValue: "They aren’t in your workouts, your check-ins, iCloud or a backup.",
               comment: "After 'Only on this phone.', over the copies a coach gave")
    }

    static var copyIsNowhereElse: String {
        String(localized: "coachCopy.nowhereElse", defaultValue: "It isn’t in your workouts, your check-ins or iCloud.", comment: "After 'Only on this phone.', over one copy a coach gave")
    }

    static func thingsToWorkOn(_ count: Int) -> String {
        String(localized: "coachCopy.count.workOn", defaultValue: "\(count) things to work on", comment: "Under a copy's day, after '3 clips'. Needs a plural variation.")
    }

    static func gaveYouThese(_ coach: String) -> String {
        String(localized: "coachCopy.list.foot", defaultValue: "\(coach) chose to give you these. If you remove \(coach), they go too.",
               comment: "Under the copies a coach gave. Both arguments: the coach's first name. Remove is what the button on the coach's page does.")
    }

    // MARK: One copy

    static func with(_ coach: String, on day: Date) -> String {
        String(localized: "coachCopy.title", defaultValue: "With \(coach), \(CoachLinkCopy.day(day))",
               comment: "Title of one copy: the session it is of. Arguments: the coach's first name, then a day such as 'Fri 11 Dec'.")
    }

    static func onFilm(_ count: Int) -> String {
        String(localized: "coachCopy.film", defaultValue: "You, on film: \(count) clips", comment: "Heading over the short films of the person in a copy. Needs a plural variation.")
    }

    /// - Parameter film: ``onFilm(_:)``.
    static func onFilm(_ film: String, _ exercise: String, sides: Int) -> String {
        String(localized: "coachCopy.film.sides", defaultValue: "\(film), the \(exercise) from \(sides) sides",
               comment: "Heading over the short films of the person, when one exercise was filmed from 2 or 3 sides. Arguments: 'You, on film: 3 clips', the exercise's name in the middle of a sentence ('goblet squat'), then 2 or 3.")
    }

    static func clip(of exercise: String, _ number: Int, of count: Int) -> String {
        String(localized: "coachCopy.clip", defaultValue: "\(exercise), clip \(number) of \(count)",
               comment: "What VoiceOver calls a short film of the person. Arguments: the exercise's name, then which one it is and how many there are.")
    }

    static var workOnHeading: String {
        String(localized: "coachCopy.workOn", defaultValue: "What to work on", comment: "Heading over what the coach wrote for the person about each exercise")
    }

    static var measuredTogether: String {
        String(localized: "coachCopy.measured", defaultValue: "Measured together", comment: "Heading over the measurements in a copy, taken by the coach and the person")
    }

    static func keepsThisToo(_ coach: String) -> String {
        String(localized: "coachCopy.foot", defaultValue: "\(coach) keeps this too, with notes that aren’t in your copy.", comment: "Under a copy. Argument: the coach's first name.")
    }

    static func canAskForClips(_ coach: String) -> String {
        String(localized: "coachCopy.foot.clips", defaultValue: "You can ask \(coach) to delete the clips any time.",
               comment: "After 'Sam keeps this too, …', for a copy with films of the person. Argument: the coach's first name.")
    }

    // MARK: Deleting

    static var deleteCopy: String {
        String(localized: "coachCopy.delete", defaultValue: "Delete this copy", comment: "Button under a copy, and in the question after it")
    }

    static var deleteCopyQuestion: String {
        String(localized: "coachCopy.delete.title", defaultValue: "Delete this copy?", comment: "Title of the question before a copy is deleted")
    }

    /// The number isn't in "Delete both copies", so a plural variation can't choose it.
    static func deleteCopies(_ count: Int) -> String {
        count == 2
            ? String(localized: "coachCopy.deleteBoth", defaultValue: "Delete both copies", comment: "Button under two copies, and in the question after it")
            : String(localized: "coachCopy.deleteAll", defaultValue: "Delete all \(count) copies", comment: "Button under three or more copies, and in the question after it")
    }

    static func deleteCopiesQuestion(_ count: Int) -> String {
        count == 2
            ? String(localized: "coachCopy.deleteBoth.title", defaultValue: "Delete both copies?", comment: "Title of the question before two copies are deleted")
            : String(localized: "coachCopy.deleteAll.title", defaultValue: "Delete all \(count) copies?", comment: "Title of the question before three or more copies are deleted")
    }

    static func allOfItGoes(_ clips: Int) -> String {
        String(localized: "coachCopy.delete.all", defaultValue: "The \(clips) clips, what to work on and the measurements go from this phone.",
               comment: "What happens when a copy is deleted. Needs a plural variation.")
    }

    static var everythingInItGoes: String {
        String(localized: "coachCopy.delete.everything", defaultValue: "Everything in it goes from this phone.",
               comment: "What happens when a copy is deleted that has only some of clips, what to work on and measurements")
    }

    static var everythingInThemGoes: String {
        String(localized: "coachCopy.deleteAll.everything", defaultValue: "Everything in them goes from this phone.", comment: "What happens when all copies a coach gave are deleted")
    }

    static var noOtherCopy: String {
        String(localized: "coachCopy.delete.noOther", defaultValue: "There’s no other copy on your side, and you can’t undo it.", comment: "What happens when a copy is deleted")
    }

    static func coachHasTheirs(_ coach: String) -> String {
        String(localized: "coachCopy.delete.theirs", defaultValue: "\(coach) still has theirs.", comment: "In the question before a copy is deleted. Argument: the coach's first name.")
    }

    static func askForClips(_ coach: String) -> String {
        String(localized: "coachCopy.delete.ask", defaultValue: "To have the clips deleted there too, ask \(coach).", comment: "After 'Sam still has theirs.' Argument: the coach's first name.")
    }

    static var keepCopy: String { String(localized: "coachCopy.keep", defaultValue: "Keep it", comment: "Button: doesn't delete the copy") }

    static var keepCopies: String { String(localized: "coachCopy.keepAll", defaultValue: "Keep them", comment: "Button: doesn't delete the copies") }
}
