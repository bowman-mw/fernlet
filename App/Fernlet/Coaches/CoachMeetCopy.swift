import FernletUI
import Foundation

/// The words of the pages where Fernlet meets a coach. A coach's name goes in as ``CoachMeetName/inSentence(_:)`` writes it.
@MainActor enum CoachMeetCopy {
    // MARK: Titles

    static var connect: String {
        String(localized: "coachMeet.connect", defaultValue: "Connect to a coach",
               comment: "Title of the page that looks for a coach's device near by, and the button and the Settings row that open it")
    }

    static func pairWith(_ coach: String) -> String {
        String(localized: "coachMeet.pairWith", defaultValue: "Pair with \(coach)",
               comment: "Title of the pages of pairing with a coach. Argument: the coach's first name.")
    }

    // MARK: Buttons

    static var lookAgain: String {
        String(localized: "coachMeet.lookAgain", defaultValue: "Look again", comment: "Button: looks for coaches near by again")
    }

    static var scanAgain: String {
        String(localized: "coachMeet.scanAgain", defaultValue: "Scan again", comment: "Button: back to the camera, to scan the coach's code")
    }

    static var pairAgain: String {
        String(localized: "coachMeet.pairAgain", defaultValue: "Pair again", comment: "Button: pairs with a coach once more from the start")
    }

    static var connectAgain: String {
        String(localized: "coachMeet.connectAgain", defaultValue: "Connect again", comment: "Button: connects to the same coach once more after the connection was lost")
    }

    // MARK: Looking

    static var nobody: String {
        String(localized: "coachMeet.nobody.title", defaultValue: "Looking for your coach", comment: "Heading while no coach's device is found near by yet")
    }

    static var nobodySentence: String {
        String(localized: "coachMeet.nobody.sentence", defaultValue: "Ask them to show their coach number in Fernlet Coach.",
               comment: "Under 'Looking for your coach'. The coach number is four digits on the coach's screen. Fernlet Coach is the coach's app.")
    }

    static var notShowingUp: String {
        String(localized: "coachMeet.nobody.help", defaultValue: "Not showing up?", comment: "Heading over what to check when no coach is found near by")
    }

    static var helpRadios: String {
        String(localized: "coachMeet.nobody.radios", defaultValue: "Wi-Fi and Bluetooth are switched on.", comment: "One thing to check when no coach is found near by")
    }

    static var helpRoom: String {
        String(localized: "coachMeet.nobody.room", defaultValue: "You’re in the same room, close to each other.", comment: "One thing to check when no coach is found near by")
    }

    static var helpNumber: String {
        String(localized: "coachMeet.nobody.number", defaultValue: "Their coach number is still on their screen.", comment: "One thing to check when no coach is found near by")
    }

    static var onlyWhileOpen: String {
        String(localized: "coachMeet.onlyWhileOpen", defaultValue: "Fernlet only looks for coaches while this page is open.",
               comment: "At the foot of the page that looks for a coach near by")
    }

    // MARK: The list

    static var pick: String {
        String(localized: "coachMeet.list.pick", defaultValue: "Pick your coach. The coach number should match the one on their screen.",
               comment: "Over the coaches found near by")
    }

    static var noScan: String {
        String(localized: "coachMeet.list.noScan", defaultValue: "You don’t scan anything this time.",
               comment: "After 'Pick your coach. …', when a coach the person is paired with is near by")
    }

    static var nearby: String {
        String(localized: "coachMeet.list.nearby", defaultValue: "Nearby", comment: "Heading over the coaches found near by")
    }

    static var notPaired: String {
        String(localized: "coachMeet.list.notPaired", defaultValue: "Not paired yet", comment: "Under a coach's name in the list: the person isn't paired with this coach")
    }

    static var yourCoach: String {
        String(localized: "coachMeet.yourCoach", defaultValue: "Your coach",
               comment: "Under the name of a saved coach in the list, title of a coach's page, and the Settings row that opens it")
    }

    static var never: String {
        String(localized: "coachMeet.list.never",
               defaultValue: "A coach can send you plans and recipes. They never see your journal, periods, intimacy, friends or places.",
               comment: "Under the coaches found near by")
    }

    /// The coach number for VoiceOver, digit by digit, so that it never sounds like the safety code.
    static func spokenNumber(_ digits: String) -> String {
        String(localized: "coachMeet.list.number", defaultValue: "Coach number \(spelled(digits))",
               comment: "VoiceOver, for the four digits beside a coach's name. Argument: the digits with spaces between them, '4 8 2 1'.")
    }

    static func spelled(_ digits: String) -> String { digits.map(String.init).joined(separator: " ") }
}
