import FernletUI
import Foundation

/// The words of a saved coach's device that didn't connect.
extension CoachMeetCopy {
    static func noAnswer(_ coach: String) -> String {
        String(localized: "coachMeet.unreached.title", defaultValue: "\(coach)’s device didn’t answer", comment: "Heading: a saved coach's device didn't connect. Argument: the coach's first name.")
    }

    static func noAnswerSentence(_ coach: String) -> String {
        String(localized: "coachMeet.unreached.sentence", defaultValue: "It’s nearby, but it didn’t connect. If you’re with \(coach) and this keeps happening, pair again.",
               comment: "Under 'Sam’s device didn’t answer'. Argument: the coach's first name.")
    }

    static func plansStay(_ coach: String) -> String {
        String(localized: "coachMeet.unreached.stay", defaultValue: "\(coach)’s plans and recipes stay on your phone.", comment: "When a saved coach's device didn't connect. Argument: the coach's first name.")
    }

    static var aMinute: String {
        String(localized: "coachMeet.unreached.minute", defaultValue: "Pairing again takes a minute.", comment: "When a saved coach's device didn't connect")
    }

    static func removedDevice(_ coach: String) -> String {
        String(localized: "coachMeet.removedDevice.title", defaultValue: "\(coach) removed this device", comment: "Heading: the coach took the device in front of the person off their list. Argument: the coach's first name.")
    }

    static func removedDeviceSentence(_ coach: String) -> String {
        String(localized: "coachMeet.removedDevice.sentence", defaultValue: "It’s no longer one of \(coach)’s Coach devices, so Fernlet didn’t connect. Nothing came over.",
               comment: "Under 'Sam removed this device'. Argument: the coach's first name. Coach is the coach's app.")
    }

    static func anotherDevice(_ coach: String) -> String {
        String(localized: "coachMeet.removedDevice.ask", defaultValue: "Ask \(coach) to use another of their devices.", comment: "What to do about a coach's removed device. Argument: the coach's first name.")
    }

    static func notConnected(_ coach: String) -> String {
        String(localized: "coachMeet.notExpected.title", defaultValue: "Not connected to \(coach)", comment: "Heading: the coach's device doesn't know this phone. Argument: the coach's first name.")
    }

    static func notExpectedSentence(_ coach: String) -> String {
        String(localized: "coachMeet.notExpected.sentence", defaultValue: "\(coach)’s device answered, but it wasn’t expecting this phone. Nothing came over.",
               comment: "Under 'Not connected to Sam'. Argument: the coach's first name.")
    }

    static func startFromPage(_ coach: String) -> String {
        String(localized: "coachMeet.notExpected.ask", defaultValue: "Ask \(coach) to start the hand-over from your page in Coach.",
               comment: "What to do when the coach's device doesn't know this phone. Argument: the coach's first name. Coach is the coach's app.")
    }

    static func ifAlready(_ coach: String) -> String {
        String(localized: "coachMeet.notExpected.again", defaultValue: "If \(coach) did that already, pair again.", comment: "After 'Ask Sam to start the hand-over from your page in Coach.' Argument: the coach's first name.")
    }
}
