// HouseholdGroceryCopy+Sheets.swift
// Fernlet
//
// The words of the sheets over the Groceries page, of its notices, and of the doors to it elsewhere (step 3c).

import Foundation

nonisolated extension HouseholdGroceryCopy {
    // MARK: - Which dinners?

    /// "Which dinners?"
    static let whichDinners = LocalizedStringResource(
        "household.groceries.pick.title", defaultValue: "Which dinners?",
        comment: "Sheet that puts what dinners need on the list")
    /// "From the planner, this week."
    static let fromThePlanner = LocalizedStringResource(
        "household.groceries.pick.planner", defaultValue: "From the planner, this week.",
        comment: "Which dinners?: the line under the title")
    /// "From the planner, next week."
    static let fromThePlannerNextWeek = LocalizedStringResource(
        "household.groceries.pick.planner.next", defaultValue: "From the planner, next week.",
        comment: "NEW: not on the approved drawings. Which dinners?: the line under the title when the planner showed next week")
    /// "From the planner, days."
    static func fromThePlanner(_ days: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.pick.planner.days", defaultValue: "From the planner, \(days).",
            comment: "NEW: not on the approved drawings. Which dinners?: the line under the title when the planner showed any other week: its days, as in 'Dec 6 – 12'")
    }
    /// "Nothing planned this week."
    static let nothingPlanned = LocalizedStringResource(
        "household.groceries.pick.none", defaultValue: "Nothing planned this week.",
        comment: "Which dinners?: the line under the title when the planner is empty")
    /// "Nothing planned." The planner's own words on a day with no meal.
    static let nothingPlannedThen = LocalizedStringResource("Nothing planned.")
    /// "Pick another recipe"
    static let pickAnother = LocalizedStringResource(
        "household.groceries.pick.another", defaultValue: "Pick another recipe",
        comment: "Which dinners?: opens the list of every recipe")
    /// "Pick a recipe"
    static let pickARecipe = LocalizedStringResource(
        "household.groceries.pick.one", defaultValue: "Pick a recipe",
        comment: "Which dinners?, with nothing planned: opens the list of every recipe; also that list's title")
    /// "Only you see your planner. What you add from it goes on the list."
    static let onlyYouSeeYourPlanner = LocalizedStringResource(
        "household.groceries.pick.private", defaultValue: "Only you see your planner. What you add from it goes on the list.",
        comment: "Which dinners?, with nothing planned: the note at the bottom")
    /// "On the list"
    static let onTheList = LocalizedStringResource(
        "household.groceries.pick.onTheList", defaultValue: "On the list",
        comment: "Which dinners?: the tag on a dinner that was added before")
    /// "day · count things"
    static func dayAndThings(_ day: String, count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.pick.dayAndThings", defaultValue: "\(day) · \(count) things",
            comment: "Which dinners?: under a dinner's name, the day ('Monday', or 'Thursday, breakfast') and how many things it needs. Needs plural forms.")
    }
    /// "count things"
    static func things(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.pick.things", defaultValue: "\(count) things",
            comment: "NEW: not on the approved drawings. Which dinners?: under the name of a recipe that was picked from the recipe book, how many things it needs. Needs plural forms.")
    }
    /// "day, meal"
    static func dayAndMeal(_ day: String, meal: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.pick.dayAndMeal", defaultValue: "\(day), \(meal)",
            comment: "Which dinners?: the day and, for a meal that is not a dinner, which: 'Thursday, breakfast'")
    }
    /// "Goes on as the page wrote it."
    static let asThePageWroteIt = LocalizedStringResource(
        "household.groceries.pick.asWritten", defaultValue: "Goes on as the page wrote it.",
        comment: "Which dinners?: under a recipe saved from a web page, in place of Cook for")
    /// "What they need goes on everyone's list, under its recipe. Tick off what you have there."
    static let goesToEveryones = LocalizedStringResource(
        "household.groceries.pick.note.mostMeals", defaultValue: "What they need goes on everyone's list, under its recipe. Tick off what you have there.",
        comment: "Which dinners?, in a household that shares most meals: the note over the button")
    /// "Its basics go on everyone's list. The rest goes on yours."
    static let basicsGoToEveryones = LocalizedStringResource(
        "household.groceries.pick.note.basics", defaultValue: "Its basics go on everyone's list. The rest goes on yours.",
        comment: "Which dinners?, in a household that shares the basics: the note over the button")
    /// "Add count dinners"
    static func addDinners(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.pick.addDinners", defaultValue: "Add \(count) dinners",
            comment: "Which dinners?: the button, with how many dinners are ticked. Needs plural forms.")
    }
    /// "Add count"
    static func add(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.pick.add", defaultValue: "Add \(count)",
            comment: "Which dinners?: the button when a breakfast, a lunch or a snack is among what is ticked")
    }

    // MARK: - Already on the list

    /// "dinner is on the list"
    static func isOnTheList(_ dinner: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.again.title", defaultValue: "\(dinner) is on the list",
            comment: "Question when a dinner that was added before is ticked again: its name")
    }
    /// "It's there once, for count. Add it again only if you're making it twice."
    static func thereOnce(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.again.once", defaultValue: "It's there once, for \(count). Add it again only if you're making it twice.",
            comment: "Question when a dinner that was added before is ticked again: how many it was added for")
    }
    /// "Add it again only if you're making it again."
    static let thereAlready = LocalizedStringResource(
        "household.groceries.again.already", defaultValue: "Add it again only if you're making it again.",
        comment: "NEW: not on the approved drawings. The same question for a web recipe, which has no number of people, and for a dinner that is on the list more than once")
    /// "Add it again"
    static let addItAgain = LocalizedStringResource(
        "household.groceries.again.add", defaultValue: "Add it again",
        comment: "Answer: the dinner goes on the list a second time")
    /// "Leave it"
    static let leaveIt = LocalizedStringResource(
        "household.groceries.again.leave", defaultValue: "Leave it",
        comment: "Answer: the dinner is not added again")

    // MARK: - A line

    /// "How much"
    static let howMuch = LocalizedStringResource(
        "household.groceries.line.howMuch", defaultValue: "How much",
        comment: "A line's sheet: the label over one amount for each dinner")
    /// "Whose list"
    static let whoseList = LocalizedStringResource(
        "household.groceries.line.whose", defaultValue: "Whose list",
        comment: "A line's sheet: the label over Everyone's and Just you")
    /// "Everyone's"
    static let everyonesList = LocalizedStringResource(
        "household.groceries.line.everyones", defaultValue: "Everyone's",
        comment: "A line's sheet: the choice that puts it on everyone's list")
    /// "Just you"
    static let justYouList = LocalizedStringResource(
        "household.groceries.line.justYou", defaultValue: "Just you",
        comment: "A line's sheet: the choice that puts it on the person's own list")
    /// "Take it off the list"
    static let takeItOff = LocalizedStringResource(
        "household.groceries.line.takeOff", defaultValue: "Take it off the list",
        comment: "A line's sheet, and VoiceOver's action on a line")
    /// "This is in the basket now"
    static let inTheBasketNow = LocalizedStringResource(
        "household.groceries.line.ticked.title", defaultValue: "This is in the basket now",
        comment: "A line's sheet: somebody ticked the line while it was open here")
    /// "Someone ticked it while you had it open."
    static let tickedMeanwhile = LocalizedStringResource(
        "household.groceries.line.ticked.line", defaultValue: "Someone ticked it while you had it open.",
        comment: "A line's sheet: second line of 'This is in the basket now'")
    /// "Leave it in the basket"
    static let leaveInBasket = LocalizedStringResource(
        "household.groceries.line.ticked.leave", defaultValue: "Leave it in the basket",
        comment: "A line's sheet: closes it, and nothing changes")
    /// "This is off the list now"
    static let offTheListNow = LocalizedStringResource(
        "household.groceries.line.gone.title", defaultValue: "This is off the list now",
        comment: "A line's sheet: somebody took the line off while it was open here")
    /// "Someone took it off while you had it open."
    static let takenOffMeanwhile = LocalizedStringResource(
        "household.groceries.line.gone.line", defaultValue: "Someone took it off while you had it open.",
        comment: "A line's sheet: second line of 'This is off the list now'")
    /// "Leave it off"
    static let leaveItOff = LocalizedStringResource(
        "household.groceries.line.gone.leave", defaultValue: "Leave it off",
        comment: "A line's sheet: closes it, and nothing changes")
    /// "Put it back with my change"
    static let putBackWithChange = LocalizedStringResource(
        "household.groceries.line.putBack", defaultValue: "Put it back with my change",
        comment: "A line's sheet: puts the line back on the list as the sheet says")
    /// "This can't be changed on this device right now."
    static let cantSave = LocalizedStringResource(
        "household.groceries.line.cantSave", defaultValue: "This can't be changed on this device right now.",
        comment: "NEW: not on the approved drawings. A line's sheet: Save did nothing, because the list is paused or full here, or a newer Fernlet wrote the line")

    // MARK: - Share as text

    /// "Share as text"
    static let shareAsText = LocalizedStringResource(
        "household.groceries.share.title", defaultValue: "Share as text",
        comment: "Sheet that makes a text of the list")
    /// "It's a copy, to send or keep in Notes. Ticking there changes nothing here."
    static let shareLine = LocalizedStringResource(
        "household.groceries.share.line", defaultValue: "It's a copy, to send or keep in Notes. Ticking there changes nothing here.",
        comment: "Share as text: the line under the title. Notes is Apple's app")

    // MARK: - The basics

    /// "What are the basics?"
    static let whatAreTheBasics = LocalizedStringResource(
        "household.groceries.basics.title", defaultValue: "What are the basics?",
        comment: "Sheet with the household's basics")
    /// "These go on everyone's list. Anyone here can add one or take one off."
    static let basicsLine = LocalizedStringResource(
        "household.groceries.basics.line", defaultValue: "These go on everyone's list. Anyone here can add one or take one off.",
        comment: "What are the basics?: the line under the title")
    /// "household's basics · count"
    static func householdsBasics(_ household: String, count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.basics.ours", defaultValue: "\(household)'s basics · \(count)",
            comment: "What are the basics?: the label over the basics; the household's name, and how many there are")
    }
    /// "None yet."
    static let noneYet = LocalizedStringResource(
        "household.groceries.basics.none", defaultValue: "None yet.",
        comment: "What are the basics?: under the label when there are none")
    /// "Tap to add"
    static let tapToAdd = LocalizedStringResource(
        "household.groceries.basics.tapToAdd", defaultValue: "Tap to add",
        comment: "What are the basics?: the label over the suggestions")
    /// "Something else"
    static let somethingElse = LocalizedStringResource(
        "household.groceries.basics.else", defaultValue: "Something else",
        comment: "What are the basics?: placeholder and name of the field")
    /// "It's only names. There's no stock to keep up."
    static let onlyNames = LocalizedStringResource(
        "household.groceries.basics.note", defaultValue: "It's only names. There's no stock to keep up.",
        comment: "What are the basics?: the note over Done")
    /// "a basic"
    static let aBasic = LocalizedStringResource(
        "household.groceries.basics.spoken", defaultValue: "a basic",
        comment: "What are the basics?, VoiceOver: after the name of one that is in, e.g. 'Milk, a basic'")

    // MARK: - Sync off, paused, no iCloud

    /// "things are on this device's list only"
    static func areOnThisOnly(_ things: String, device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.sync.title.many", defaultValue: "\(things) are on this \(device)'s list only",
            comment: "Groceries page with the person's iCloud sync off, after the first thing was moved to Just you: its name, when it is a plural ('Onions'), then 'iPhone' or 'iPad'")
    }
    /// "thing is on this device's list only"
    static func isOnThisOnly(_ thing: String, device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.sync.title.one", defaultValue: "\(thing) is on this \(device)'s list only",
            comment: "NEW: not on the approved drawings. The same for a name that is not a plural: 'Milk is on this iPhone's list only'")
    }
    /// "iCloud sync is off here, so your other doesn't get your Just you list."
    static func syncIsOffLine(_ other: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.sync.line", defaultValue: "iCloud sync is off here, so your \(other) doesn't get your Just you list.",
            comment: "Second line of the same: the person's other device, 'iPad' or 'iPhone'")
    }
    /// "Your changes to the list wait here until you sign in to iCloud in the Settings app."
    static let noICloudLine = LocalizedStringResource(
        "household.groceries.notice.noICloud", defaultValue: "Your changes to the list wait here until you sign in to iCloud in the Settings app.",
        comment: "Groceries page: second line of 'No iCloud on this iPhone'")
    /// "You can read the list, but not change it."
    static let pausedLine = LocalizedStringResource(
        "household.groceries.notice.paused", defaultValue: "You can read the list, but not change it.",
        comment: "Groceries page: second line of 'Maple Street is paused'")

    // MARK: - Leaving and deleting

    /// "The grocery list and the home gym"
    static let listAndGym = LocalizedStringResource(
        "household.groceries.leave.listAndGym", defaultValue: "The grocery list and the home gym",
        comment: "Leave household, and Delete Everything: what stays with the household")
    /// "Your Just you list"
    static let yourJustYouList = LocalizedStringResource(
        "household.groceries.leave.justYou", defaultValue: "Your Just you list",
        comment: "Leave household: the row that copies the person's own list as text")
    /// "Copy it as text before you go"
    static let copyBeforeYouGo = LocalizedStringResource(
        "household.groceries.leave.copy", defaultValue: "Copy it as text before you go",
        comment: "Leave household: second line of 'Your Just you list'")
    /// "Copied. Paste it in Notes before you copy anything else."
    static let copied = LocalizedStringResource(
        "household.groceries.leave.copied", defaultValue: "Copied. Paste it in Notes before you copy anything else.",
        comment: "Leave household: second line of 'Your Just you list' after it was copied. Notes is Apple's app")
    /// "Your Just you groceries"
    static let yourJustYouGroceries = LocalizedStringResource(
        "household.groceries.delete.justYou", defaultValue: "Your Just you groceries",
        comment: "Delete Everything, while in a household: a line under This deletes")
}
