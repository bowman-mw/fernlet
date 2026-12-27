import FernletUI
import Foundation

/// The words of a pairing that didn't come about.
extension CoachMeetCopy {
    static func declined(_ coach: String) -> String {
        String(localized: "coachMeet.declined.title", defaultValue: "\(coach) didn’t pair", comment: "Heading: the coach's device said no. Argument: the coach's first name.")
    }

    static var declinedSentence: String {
        String(localized: "coachMeet.declined.sentence", defaultValue: "Someone said no on that screen. Nothing was shared.", comment: "Under 'Sam didn’t pair'")
    }

    static func areYouWith(_ coach: String) -> String {
        String(localized: "coachMeet.declined.ask", defaultValue: "Are you with \(coach)? Ask them to try again.", comment: "What to do when the coach's device said no. Argument: the coach's first name.")
    }

    static func pickNumber(_ coach: String) -> String {
        String(localized: "coachMeet.declined.number", defaultValue: "Pick the coach number that’s on \(coach)’s screen.", comment: "What to do when the coach's device said no. Argument: the coach's first name.")
    }

    static var stopped: String {
        String(localized: "coachMeet.stopped.title", defaultValue: "Pairing stopped", comment: "Heading: a pairing ended before it was done")
    }

    static func stoppedSentence(_ coach: String) -> String {
        String(localized: "coachMeet.stopped.sentence", defaultValue: "\(coach) tapped Stop, or the two of you got too far apart. Nothing was shared.",
               comment: "Under 'Pairing stopped'. Argument: the coach's first name. Stop is a button in the coach's app.")
    }

    static var standClose: String {
        String(localized: "coachMeet.stopped.close", defaultValue: "Stand close together and keep both screens on.", comment: "What to do after a pairing stopped")
    }

    static func newNumber(_ coach: String) -> String {
        String(localized: "coachMeet.stopped.number", defaultValue: "\(coach)’s coach number is new when you start again.", comment: "After a pairing stopped. Argument: the coach's first name.")
    }

    static var ranOut: String {
        String(localized: "coachMeet.expired.title", defaultValue: "That code ran out", comment: "Heading: the code on the coach's screen was too old")
    }

    static var ranOutSentence: String {
        String(localized: "coachMeet.expired.sentence", defaultValue: "A code works for five minutes. Nothing was shared.", comment: "Under 'That code ran out'")
    }

    static func askNewCode(_ coach: String) -> String {
        String(localized: "coachMeet.expired.ask", defaultValue: "Ask \(coach) to tap Show a new code.",
               comment: "What to do when a code ran out. Argument: the coach's first name. 'Show a new code' is a button in the coach's app.")
    }

    static var scanThatOne: String {
        String(localized: "coachMeet.expired.scan", defaultValue: "Then scan that one.", comment: "After 'Ask Sam to tap Show a new code.'")
    }

    static var notPairedTitle: String {
        String(localized: "coachMeet.mismatch.title", defaultValue: "Not paired", comment: "Heading: the six digits weren't the same on both screens")
    }

    static func mismatchSentence(_ coach: String) -> String {
        String(localized: "coachMeet.mismatch.sentence", defaultValue: "The safety codes were different, so this may not be \(coach)’s device. Nothing was shared.",
               comment: "Under 'Not paired'. Argument: the coach's first name.")
    }

    static func startAgain(_ coach: String) -> String {
        String(localized: "coachMeet.mismatch.again", defaultValue: "Ask \(coach) to stop and start again.", comment: "What to do when the six digits were different. Argument: the coach's first name.")
    }

    static func pickNumberNow(_ coach: String) -> String {
        String(localized: "coachMeet.mismatch.number", defaultValue: "Pick the coach number that’s on \(coach)’s screen now.", comment: "What to do when the six digits were different. Argument: the coach's first name.")
    }

    static var somewhereElse: String {
        String(localized: "coachMeet.mismatch.elsewhere", defaultValue: "If it’s different again, don’t pair here. Try somewhere else.", comment: "What to do when the six digits were different")
    }
}
