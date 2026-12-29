import FernletUI
import Foundation

/// The words of the pages while a check-in is handed over.
extension CoachCheckInCopy {
    static func goingTo(_ coach: String) -> String {
        String(localized: "coachCheckIn.handing.header", defaultValue: "Going to \(coach)", comment: "Heading over a check-in on its way to the coach's device. Argument: the coach's first name.")
    }

    static var yourCheckIn: String { String(localized: "coachCheckIn.handing.row", defaultValue: "Your check-in", comment: "A check-in on its way to the coach's device") }

    static func ifYouStop(_ coach: String) -> String {
        String(localized: "coachCheckIn.handing.stop", defaultValue: "If you stop now, \(coach) gets none of it.", comment: "Under a check-in on its way. Argument: the coach's first name.")
    }

    // MARK: It is there

    static func hasIt(_ coach: String) -> String {
        String(localized: "coachCheckIn.handed.title", defaultValue: "\(coach) has your check-in", comment: "Heading once the coach's device has the check-in. Argument: the coach's first name.")
    }

    static func handedOver(_ date: Date) -> String {
        String(localized: "coachCheckIn.handed.when", defaultValue: "Handed over \(CoachLinkCopy.day(date)) at \(date.formatted(date: .omitted, time: .shortened)).",
               comment: "Under 'Sam has your check-in'. Arguments: a day such as 'Sun 13 Dec', then a time.")
    }

    static var keepsOnlyList: String {
        String(localized: "coachCheckIn.handed.list", defaultValue: "Fernlet keeps a list of what you sent and when, but not the check-in itself.", comment: "Once the coach has the check-in")
    }

    static func askToDelete(_ coach: String) -> String {
        String(localized: "coachCheckIn.handed.delete", defaultValue: "If you change your mind, ask \(coach) to delete it.", comment: "Once the coach has the check-in. Argument: the coach's first name.")
    }

    // MARK: It isn't

    static func noneReached(_ coach: String) -> String {
        String(localized: "coachCheckIn.dropped.sentence", defaultValue: "None of your check-in reached \(coach).", comment: "Under 'Lost the connection to Sam'. Argument: the coach's first name.")
    }

    static var stillReady: String {
        String(localized: "coachCheckIn.dropped.ready", defaultValue: "It’s still ready here. If you leave this page, you make it again.", comment: "The check-in that didn't reach the coach")
    }

    static func cannotTakeYet(_ coach: String) -> String {
        String(localized: "coachCheckIn.noKey.title", defaultValue: "\(coach)’s device can’t take it yet", comment: "Heading: the coach's device didn't take the check-in. Argument: the coach's first name.")
    }

    static var noKeySentence: String {
        String(localized: "coachCheckIn.noKey.sentence", defaultValue: "It doesn’t have the key that opens check-ins. Your check-in didn’t go over.", comment: "Under 'Sam’s device can’t take it yet'")
    }

    static var didNotGo: String {
        String(localized: "coachCheckIn.notTaken.sentence", defaultValue: "Your check-in didn’t go over.", comment: "Under 'Sam’s device can’t take it yet', when the reason isn't known")
    }

    static var fewMinutes: String {
        String(localized: "coachCheckIn.noKey.wait", defaultValue: "On a new device the key can take a few minutes. Then try again.", comment: "The coach's device doesn't have the key that opens check-ins yet")
    }

    static func anotherDevice(_ coach: String) -> String {
        String(localized: "coachCheckIn.noKey.other", defaultValue: "Or ask \(coach) to use another of their devices.", comment: "The coach's device can't take the check-in. Argument: the coach's first name.")
    }
}
