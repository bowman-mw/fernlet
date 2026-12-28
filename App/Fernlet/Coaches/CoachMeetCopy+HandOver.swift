import FernletUI
import Foundation

/// The words of a hand-over: what comes over, what arrived, and what can end it.
extension CoachMeetCopy {
    static func connected(_ coach: String) -> String {
        String(localized: "coachMeet.handOver.connected", defaultValue: "Connected to \(coach)", comment: "Card at the top of a hand-over. Argument: the coach's first name.")
    }

    static var keepClose: String {
        String(localized: "coachMeet.handOver.close", defaultValue: "Keep the two close together.", comment: "Under 'Connected to Sam', while things come over. The two devices.")
    }

    static func everythingIsHere(_ coach: String) -> String {
        String(localized: "coachMeet.handOver.all", defaultValue: "Everything from \(coach) is here.", comment: "Under 'Connected to Sam', once all came over. Argument: the coach's first name.")
    }

    static var comingOver: String {
        String(localized: "coachMeet.handOver.coming", defaultValue: "Coming over", comment: "Heading over the plans, recipes and videos that are arriving from a coach's device")
    }

    static var whatYouHave: String {
        String(localized: "coachMeet.handOver.have", defaultValue: "What you have", comment: "Heading over the plans, recipes and videos that arrived from a coach's device")
    }

    // MARK: One thing

    static var savedRecipe: String {
        String(localized: "coachMeet.item.recipe", defaultValue: "Saved to your recipe book", comment: "Under a recipe that arrived from a coach")
    }

    static func startsWith(_ day: String, workouts: Int) -> String {
        String(localized: "coachMeet.item.plan", defaultValue: "\(CoachLinkCopy.starts(day)), \(CoachLinkCopy.workouts(workouts))",
               comment: "Under a plan that arrived from a coach. Arguments: 'Starts Mon 21 Dec', then '4 workouts'.")
    }

    static var needsUpdate: String {
        String(localized: "coachMeet.item.update", defaultValue: "Needs the update first", comment: "Under a plan, a recipe or a copy this version of Fernlet can't read")
    }

    static func change(_ day: Int) -> String {
        String(localized: "coachMeet.item.change", defaultValue: "A change to day \(day)", comment: "A changed day in a coach's plan. Argument: the day's number in the plan.")
    }

    static var youChanged: String {
        String(localized: "coachMeet.item.changed", defaultValue: "You changed that day yourself, so you choose", comment: "Under 'A change to day 8'")
    }

    static func chooseAbout(_ day: Int) -> String {
        String(localized: "coachMeet.item.choose", defaultValue: "Choose about day \(day)", comment: "Button: opens the two versions of a changed day. Argument: the day's number in the plan.")
    }

    // MARK: Cut off

    static func lost(_ coach: String) -> String {
        String(localized: "coachMeet.cutOff.title", defaultValue: "Lost the connection to \(coach)", comment: "Heading: the connection to the coach's device was lost. Argument: the coach's first name.")
    }

    static var standCloser: String {
        String(localized: "coachMeet.cutOff.sentence", defaultValue: "Stand closer together and keep both screens on.", comment: "Under 'Lost the connection to Sam'")
    }

    static var fineForNow: String {
        String(localized: "coachMeet.cutOff.fine", defaultValue: "That’s fine for now", comment: "Button: closes the page after the connection was lost")
    }

    // MARK: Too old

    static var updateForPlan: String {
        String(localized: "coachMeet.oldSelf.title", defaultValue: "Update Fernlet to get this plan", comment: "Heading: a coach's plan needs a newer version of Fernlet")
    }

    static var updateNow: String {
        String(localized: "coachMeet.oldSelf.note", defaultValue: "Update now and connect again, or get it next time you meet.", comment: "Under what came over, when something needs a newer version of Fernlet")
    }

    static var nextTime: String {
        String(localized: "coachMeet.oldSelf.nextTime", defaultValue: "Next time", comment: "Button: closes the page that asks for an update, or for more room on the iPhone")
    }

    static func coachIsOld(_ coach: String) -> String {
        String(localized: "coachMeet.oldCoach.title", defaultValue: "\(coach) needs to update Coach", comment: "Heading: the coach's app is too old. Argument: the coach's first name. Coach is the coach's app.")
    }

    static func coachIsOldSentence(_ coach: String) -> String {
        String(localized: "coachMeet.oldCoach.sentence", defaultValue: "Your Fernlet is newer than the Coach on \(coach)’s device. Nothing was sent.",
               comment: "Under 'Sam needs to update Coach'. Argument: the coach's first name. Coach is the coach's app.")
    }

    static func stillWorks(_ coach: String) -> String {
        String(localized: "coachMeet.oldCoach.works", defaultValue: "Everything you already have from \(coach) still works.", comment: "When the coach's app is too old. Argument: the coach's first name.")
    }

    static func onceUpdated(_ coach: String) -> String {
        String(localized: "coachMeet.oldCoach.once", defaultValue: "Connect again once \(coach) has the update.", comment: "When the coach's app is too old. Argument: the coach's first name.")
    }
}
