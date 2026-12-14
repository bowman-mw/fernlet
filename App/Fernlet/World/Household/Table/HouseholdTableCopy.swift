// HouseholdTableCopy.swift
// Fernlet
//
// The words of the shared table's screens (step 3b), approved by the owner on 2026-12-13. A line that is already somewhere in
// the app to the letter in every language is read from there (How much did you have?, 1 of the 4 servings it makes, Today, Undo).
// One marked NEW in its comment was not on the approved drawings. The notices are in `HouseholdTableCopy+Notices.swift`.

import Foundation

/// The table's words.
nonisolated enum HouseholdTableCopy {
    // MARK: - The page

    /// "The table"
    static let title = LocalizedStringResource(
        "household.table.page.title", defaultValue: "The table",
        comment: "The title of the household's shared table page, and the row that opens it on the household page")
    /// "The table, with everyone who lives here"
    static let scene = LocalizedStringResource(
        "household.table.page.scene", defaultValue: "The table, with everyone who lives here",
        comment: "VoiceOver: the picture on the table page, everyone's companion at a table with the dishes on it")
    /// "Nothing on the table"
    static let nothing = LocalizedStringResource(
        "household.table.page.nothing", defaultValue: "Nothing on the table",
        comment: "Table page: heading while no dish is on the table")
    /// What an empty table says where dinners are shared.
    static let nothingMostMeals = LocalizedStringResource(
        "household.table.page.nothing.mostMeals", defaultValue: "What anyone here cooks in cooking mode lands here by itself, for 2 days.",
        comment: "Table page with nothing on it, in a household that shares most meals")
    /// What an empty table says where only the basics are shared.
    static let nothingBasics = LocalizedStringResource(
        "household.table.page.nothing.basics", defaultValue: "After you cook something, tap Put on the table to share it.",
        comment: "Table page with nothing on it, in a household that shares the basics. Names the button Put on the table.")
    /// "Open the recipe book"
    static let openRecipeBook = LocalizedStringResource(
        "household.table.page.openRecipeBook", defaultValue: "Open the recipe book",
        comment: "Table page with nothing on it: button that opens the recipe book")
    /// The rule under the dishes.
    static let rule = LocalizedStringResource(
        "household.table.page.rule", defaultValue: "A dish stays for 2 days. Meals you've added stay in your day.",
        comment: "Table page: the small line under the dishes")
    /// "All eaten"
    static let allEaten = LocalizedStringResource(
        "household.table.allEaten", defaultValue: "All eaten",
        comment: "Table: button that says a dish is finished, the sign over the finished dishes you haven't said anything about, and what the strip says after the button")
    /// "Here until you say, or for 2 days."
    static let untilYouSay = LocalizedStringResource(
        "household.table.page.untilYouSay", defaultValue: "Here until you say, or for 2 days.",
        comment: "Table page: the small line under the dishes that are all eaten and that you haven't said anything about")
    /// "On the table"
    static let onTheTable = LocalizedStringResource(
        "household.table.onTheTable", defaultValue: "On the table",
        comment: "Title of the card on Food that opens the household's shared table, and of the sheet that asks how much you had of each dish")
    /// "2 dishes"
    static func dishes(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.table.dishes", defaultValue: "\(count) dishes",
            comment: "Household page, on the row The table: how many dishes are on it. Needs plural forms.")
    }

    // MARK: - A dish

    /// "Dish"
    static let dish = LocalizedStringResource(
        "household.table.dish.title", defaultValue: "Dish", comment: "The title of the page of one dish on the shared table")
    /// "Cooked today, 6:10 PM"
    static func cookedToday(_ time: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.dish.cookedToday", defaultValue: "Cooked today, \(time)",
                                comment: "Under a dish on the shared table; the time it was cooked, e.g. '6:10 PM'")
    }
    /// "Cooked yesterday, 6:10 PM"
    static func cookedYesterday(_ time: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.dish.cookedYesterday", defaultValue: "Cooked yesterday, \(time)",
                                comment: "Under a dish on the shared table; the time it was cooked, e.g. '6:10 PM'")
    }
    /// "Cooked Friday, 6:30 PM"
    static func cooked(on day: String, at time: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.dish.cookedOn", defaultValue: "Cooked \(day), \(time)",
                                comment: "Under a dish on the shared table: the weekday and the time it was cooked, e.g. 'Cooked Friday, 6:30 PM'")
    }
    /// "Cooked by you"
    static let cookedByYou = LocalizedStringResource(
        "household.table.dish.cookedByYou", defaultValue: "Cooked by you", comment: "A dish on the shared table that you cooked; also what VoiceOver says of it")
    /// "Cooked by Sam"
    static func cooked(by name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.dish.cookedBy", defaultValue: "Cooked by \(name)",
                                comment: "A dish on the shared table and who cooked it; also what VoiceOver says of it")
    }
    /// "You had some"
    static let youHadSome = LocalizedStringResource(
        "household.table.dish.youHadSome", defaultValue: "You had some", comment: "Tag on a dish on the shared table that is in your day")
    /// "Leaves tomorrow"
    static let leavesTomorrow = LocalizedStringResource(
        "household.table.dish.leavesTomorrow", defaultValue: "Leaves tomorrow", comment: "Tag on a dish that leaves the shared table by itself tomorrow")
    /// "Leaves today"
    static let leavesToday = LocalizedStringResource(
        "household.table.dish.leavesToday", defaultValue: "Leaves today", comment: "Tag on a dish that leaves the shared table by itself today")
    /// "Take off"
    static let takeOff = LocalizedStringResource(
        "household.table.takeOff", defaultValue: "Take off", comment: "Button that takes a dish you cooked off the household's shared table")
    /// "Have some"
    static let haveSome = LocalizedStringResource(
        "household.table.haveSome", defaultValue: "Have some", comment: "Button on a dish on the shared table: add what you had of it to your day")
    /// "Have some more"
    static let haveSomeMore = LocalizedStringResource(
        "household.table.haveSomeMore", defaultValue: "Have some more", comment: "Button on a dish on the shared table that you already had some of")
    /// "Add what you had"
    static let addWhatYouHad = LocalizedStringResource(
        "household.table.addWhatYouHad", defaultValue: "Add what you had", comment: "Button on a dish that is all eaten and that you haven't said anything about")
    /// "The recipe is here while the dish is."
    static let recipeIsHere = LocalizedStringResource(
        "household.table.dish.recipeIsHere", defaultValue: "The recipe is here while the dish is.",
        comment: "Page of one dish: the small line under its recipe and buttons")
    /// "This is in your day twice. Did you have it twice?"
    static let twice = LocalizedStringResource(
        "household.table.twice.question", defaultValue: "This is in your day twice. Did you have it twice?",
        comment: "On a dish that two of your own devices both added to your day")
    /// "Yes, keep both"
    static let keepBoth = LocalizedStringResource(
        "household.table.twice.keepBoth", defaultValue: "Yes, keep both", comment: "Answer to 'This is in your day twice. Did you have it twice?'")
    /// "Remove 1 serving"
    static func remove(_ amount: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.twice.remove", defaultValue: "Remove \(amount)",
                                comment: "Answer to 'This is in your day twice. Did you have it twice?': takes one of the two out; its amount, e.g. '1 serving' or '200 g'")
    }

    // MARK: - Reporting

    /// "Report this dish"
    static let report = LocalizedStringResource(
        "household.table.report.link", defaultValue: "Report this dish", comment: "Page of a dish somebody else cooked: the last line, opens the question")
    /// "Report this dish?"
    static let reportTitle = LocalizedStringResource(
        "household.table.report.title", defaultValue: "Report this dish?", comment: "Prompt title before a dish on the shared table is reported")
    /// What reporting does.
    static func reportLine(_ cook: String, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.table.report.line",
            defaultValue: "It stops showing on your devices, and \(cook) is blocked, in \(household) too. The report stays on your device.",
            comment: "Prompt before a dish is reported: the cook's name and the household's name")
    }

    // MARK: - The line on the strip

    /// "On the table for Maple Street"
    static func on(for household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.line.on", defaultValue: "On the table for \(household)",
                                comment: "On the strip after a meal is logged, and on cooking mode's last page: the dish is on the household's shared table; the household's name")
    }
    /// "On the table, on this iPhone only"
    static func onOnThisOnly(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.line.onThisOnly", defaultValue: "On the table, on this \(device) only",
                                comment: "The same while dishes don't pass from this device; the device's word, e.g. 'On the table, on this iPhone only'")
    }
    /// "Just your dinner"
    static func justYour(_ meal: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.line.justYour", defaultValue: "Just your \(meal)",
                                comment: "On the strip after a meal is logged: it isn't on the household's shared table; the meal in lower case, e.g. 'Just your dinner'")
    }
    /// "Just yours"
    static let justYours = LocalizedStringResource(
        "household.table.line.justYours", defaultValue: "Just yours",
        comment: "On the strip after cooking without logging a meal: the dish isn't on the household's shared table")
    /// "Put on the table"
    static let putOn = LocalizedStringResource(
        "household.table.putOn", defaultValue: "Put on the table", comment: "Button that puts what you cooked on the household's shared table")
    /// "Catch up in person is off."
    static let switchIsOff = LocalizedStringResource(
        "household.table.line.switchIsOff", defaultValue: "Catch up in person is off.",
        comment: "Under 'On the table, on this iPhone only' on the strip: why. Names the switch Catch up in person.")
    /// "Local Network is off for Fernlet."
    static let localNetworkIsOff = LocalizedStringResource(
        "household.table.line.localNetworkIsOff", defaultValue: "Local Network is off for Fernlet.",
        comment: "Under 'On the table, on this iPhone only' on the strip: why. Local Network is iOS's own setting.")
    /// "This recipe is too long for the table."
    static let tooLong = LocalizedStringResource(
        "household.table.line.tooLong", defaultValue: "This recipe is too long for the table.",
        comment: "NEW. Under 'Just your dinner' on the strip: the recipe is larger than a dish on the shared table can be")
    /// "Off the table"
    static let takenOff = LocalizedStringResource(
        "household.table.strip.takenOff", defaultValue: "Off the table",
        comment: "NEW. What the strip says after Take off on the table's page, over the dish's name, with Undo")
}
