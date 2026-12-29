import FernletUI
import Foundation

/// The words of pairing, from the coach's yes to the safety code, and of what can end it.
extension CoachMeetCopy {
    // MARK: Waiting for the coach

    static func waitingFor(_ coach: String) -> String {
        String(localized: "coachMeet.wait.title", defaultValue: "Waiting for \(coach)", comment: "Heading while the coach has to say yes. Argument: the coach's first name.")
    }

    static func hasToSayYes(_ coach: String, number: String) -> String {
        String(localized: "coachMeet.wait.sentence", defaultValue: "\(coach) has to say yes on their screen. Coach number \(number).",
               comment: "Under 'Waiting for Sam'. Arguments: the coach's first name, then the four digits on their screen.")
    }

    static func onlyTheName(_ name: String) -> String {
        String(localized: "coachMeet.wait.shared", defaultValue: "Nothing about you has been shared, only the name \(name).",
               comment: "While the coach has to say yes. Argument: the person's own name as their phone gives it.")
    }

    static var keepOpen: String {
        String(localized: "coachMeet.wait.keepOpen", defaultValue: "Keep this page open.", comment: "While the coach has to say yes")
    }

    // MARK: The camera

    static func pointAt(_ coach: String) -> String {
        String(localized: "coachMeet.scan.sentence", defaultValue: "Point at the code on \(coach)’s screen.", comment: "Over the camera. Argument: the coach's first name.")
    }

    static func camera(_ coach: String) -> String {
        String(localized: "coachMeet.scan.camera", defaultValue: "The camera, pointed at the code on \(coach)’s screen",
               comment: "VoiceOver, for the camera's picture. Argument: the coach's first name.")
    }

    static var noPicture: String {
        String(localized: "coachMeet.scan.note", defaultValue: "The camera only reads this code. Fernlet doesn’t keep a picture.", comment: "Under the camera")
    }

    static var cameraOff: String {
        String(localized: "coachMeet.camera.title", defaultValue: "Fernlet can’t use the camera", comment: "Heading when iOS doesn't let Fernlet use the camera")
    }

    static func whyCamera(_ coach: String) -> String {
        String(localized: "coachMeet.camera.sentence", defaultValue: "Scanning the code on \(coach)’s screen is how Fernlet knows it’s really \(coach).",
               comment: "Under 'Fernlet can’t use the camera'. Both arguments: the coach's first name.")
    }

    static var turnOn: String {
        String(localized: "coachMeet.camera.how", defaultValue: "To turn it on", comment: "Heading over three numbered steps that let Fernlet use the camera")
    }

    static var cameraSteps: [String] {
        [String(localized: "coachMeet.camera.step1", defaultValue: "Open Settings with the button below.", comment: "Step 1 of letting Fernlet use the camera. Settings is the iPhone's own app."),
         String(localized: "coachMeet.camera.step2", defaultValue: "Switch on Camera.", comment: "Step 2 of letting Fernlet use the camera. Camera is the switch's name in the iPhone's Settings."),
         String(localized: "coachMeet.camera.step3", defaultValue: "Come back here and scan the code.", comment: "Step 3 of letting Fernlet use the camera")]
    }

    // MARK: The safety code

    static func isThis(_ coach: String) -> String {
        String(localized: "coachMeet.check.title", defaultValue: "Is this \(coach)’s safety code?", comment: "Heading over six digits to compare with the coach's screen. Argument: the coach's first name.")
    }

    /// The code for VoiceOver, digit by digit.
    static func spokenCode(_ digits: String) -> String {
        String(localized: "coachMeet.check.code", defaultValue: "Safety code \(spelled(digits))",
               comment: "VoiceOver, for the six digits. Argument: the digits with spaces between them, '4 8 1 2 7 9'.")
    }

    static func lookAt(_ coach: String) -> String {
        String(localized: "coachMeet.check.sentence", defaultValue: "Look at \(coach)’s screen. If the code is different, don’t pair.",
               comment: "Under the six digits. Argument: the coach's first name.")
    }

    static func canDo(_ coach: String) -> String {
        String(localized: "coachMeet.check.can", defaultValue: "What \(coach) can do", comment: "Heading over what a coach can and can't do once paired. Argument: the coach's first name.")
    }

    static var canSend: String {
        String(localized: "coachMeet.check.send", defaultValue: "Send you plans and recipes", comment: "What a coach can do once paired")
    }

    static var neverSees: String {
        String(localized: "coachMeet.check.never", defaultValue: "Never: see your journal, periods, intimacy, friends or places", comment: "What a coach can't do")
    }

    static func onceOnly(_ coach: String) -> String {
        String(localized: "coachMeet.check.once", defaultValue: "You only do this once. You can remove \(coach) any time in Settings. Your plans stay.",
               comment: "Over the buttons that end a pairing. Argument: the coach's first name.")
    }

    static var match: String {
        String(localized: "coachMeet.check.match", defaultValue: "They match, pair", comment: "Button: the six digits are the same on both screens")
    }

    static var different: String {
        String(localized: "coachMeet.check.different", defaultValue: "They’re different", comment: "Button: the six digits aren't the same on both screens")
    }

    static func paired(_ coach: String) -> String {
        String(localized: "coachMeet.paired.title", defaultValue: "You’re paired with \(coach)", comment: "Heading once the pairing is done. Argument: the coach's first name.")
    }

    static func pairedSentence(_ coach: String) -> String {
        String(localized: "coachMeet.paired.sentence", defaultValue: "You only do this once. Next time, just pick \(coach)’s coach number.",
               comment: "Under 'You’re paired with Sam'. Argument: the coach's first name.")
    }

    static func comesNow(_ coach: String) -> String {
        String(localized: "coachMeet.paired.now", defaultValue: "If \(coach) has something ready for you, it comes over now.",
               comment: "After a pairing. Argument: the coach's first name.")
    }

    static func whereThePageIs(_ coach: String) -> String {
        String(localized: "coachMeet.paired.page", defaultValue: "\(coach)’s page is in Settings, under Your coach.",
               comment: "After a pairing. Argument: the coach's first name. 'Your coach' is the row's name in Settings.")
    }
}
