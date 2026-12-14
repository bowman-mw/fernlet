// HouseholdGroceryCopy.swift
// Fernlet
//
// The words of the groceries screens in a household (step 3c), approved by the owner on 2026-12-13. A line that is already
// somewhere in the app to the letter in every language is read from there (Cook for, the dinners that aren't counted, Share
// shopping list). One marked NEW in its comment was not on the approved drawings.

import Foundation

/// The groceries screens' words.
nonisolated enum HouseholdGroceryCopy {
    // MARK: - The page

    /// "Pick dinners"
    static let pickDinners = LocalizedStringResource(
        "household.groceries.page.pickDinners", defaultValue: "Pick dinners",
        comment: "Groceries page: button that opens Which dinners?")
    /// "Tick it if you have it or just got it."
    static let tip = LocalizedStringResource(
        "household.groceries.page.tip", defaultValue: "Tick it if you have it or just got it.",
        comment: "Groceries page: the line at the top")
    /// "Everyone's · count"
    static func everyones(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.page.everyones", defaultValue: "Everyone's · \(count)",
            comment: "Groceries page: the sign over everyone's list, with how many lines; also a choice on Share as text")
    }
    /// "Just you · count"
    static func justYou(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.page.justYou", defaultValue: "Just you · \(count)",
            comment: "Groceries page: the sign over the person's own list, with how many lines; also a choice on Share as text")
    }
    /// "No names"
    static let noNames = LocalizedStringResource(
        "household.groceries.page.noNames", defaultValue: "No names",
        comment: "Groceries page, beside Everyone's: nothing says who added or ticked something")
    /// "Only you see these"
    static let onlyYou = LocalizedStringResource(
        "household.groceries.page.onlyYou", defaultValue: "Only you see these",
        comment: "Groceries page, beside Just you")
    /// "Only on this device"
    static func onlyOnThis(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.page.onlyOnThis", defaultValue: "Only on this \(device)",
            comment: "Groceries page, beside Just you while the person's iCloud sync is off: 'iPhone' or 'iPad'")
    }
    /// "Nothing on the list. Pick dinners, and what they need lands here."
    static let empty = LocalizedStringResource(
        "household.groceries.page.empty", defaultValue: "Nothing on the list. Pick dinners, and what they need lands here.",
        comment: "Groceries page with nothing on either list")
    /// "Hold a line to change it or take it off."
    static let hold = LocalizedStringResource(
        "household.groceries.page.hold", defaultValue: "Hold a line to change it or take it off.",
        comment: "Groceries page: note under the list")
    /// "Dropping into the basket"
    static let dropping = LocalizedStringResource(
        "household.groceries.page.dropping", defaultValue: "Dropping into the basket",
        comment: "Groceries page: under the name of a line that was just ticked, while it drops; VoiceOver hears it too")
    /// "count in the basket"
    static func inBasket(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.page.inBasket", defaultValue: "\(count) in the basket",
            comment: "Groceries page: the row of everyone's basket, with how many lines are in it")
    }
    /// "count in your basket"
    static func inYourBasket(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.page.inYourBasket", defaultValue: "\(count) in your basket",
            comment: "Groceries page: the row of the person's own basket, with how many lines are in it")
    }
    /// "The basics · count"
    static func basics(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.page.basics", defaultValue: "The basics · \(count)",
            comment: "Groceries page and the household's setting: opens the household's basics, with how many there are")
    }
    /// "Move thing to Just you"
    static func moveToJustYou(_ thing: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.page.moveToJustYou", defaultValue: "Move \(thing) to Just you",
            comment: "NEW: not on the approved drawings. Groceries page, VoiceOver: the two arrows on a line of everyone's, which move it to the person's own list. The argument is the thing, e.g. 'Onions'")
    }
    /// "Move thing to Everyone's"
    static func moveToEveryones(_ thing: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.page.moveToEveryones", defaultValue: "Move \(thing) to Everyone's",
            comment: "NEW: not on the approved drawings. Groceries page, VoiceOver: the two arrows on a line of the person's own, which move it to everyone's list. The argument is the thing, e.g. 'Onions'")
    }
    /// "Move to the other list"
    static let moveSpoken = LocalizedStringResource(
        "household.groceries.page.moveSpoken", defaultValue: "Move to the other list",
        comment: "NEW: not on the approved drawings. Groceries page, Voice Control and VoiceOver's actions: what the two arrows on a line do")
    /// "tbsp"
    static let tablespoon = LocalizedStringResource(
        "household.groceries.unit.tablespoon.one", defaultValue: "tbsp",
        comment: "NEW: not on the approved drawings. A line's amount, after a number of one or less: the short word for a tablespoon, as in '1 tbsp'")
    /// "tbsp"
    static let tablespoons = LocalizedStringResource(
        "household.groceries.unit.tablespoon.many", defaultValue: "tbsp",
        comment: "A line's amount, after a number over one: the short word for tablespoons, as in '2 tbsp'")
    /// "tsp"
    static let teaspoon = LocalizedStringResource(
        "household.groceries.unit.teaspoon.one", defaultValue: "tsp",
        comment: "NEW: not on the approved drawings. A line's amount, after a number of one or less: the short word for a teaspoon, as in '1 tsp'")
    /// "tsp"
    static let teaspoons = LocalizedStringResource(
        "household.groceries.unit.teaspoon.many", defaultValue: "tsp",
        comment: "NEW: not on the approved drawings. A line's amount, after a number over one: the short word for teaspoons, as in '2 tsp'")

    // MARK: - Adding something

    /// "Add something"
    static let addSomething = LocalizedStringResource(
        "household.groceries.add.field", defaultValue: "Add something",
        comment: "Groceries page: placeholder and name of the field at the bottom")
    /// "All"
    static let all = LocalizedStringResource(
        "household.groceries.add.all", defaultValue: "All",
        comment: "Groceries page, beside the field: what is typed goes to everyone's list. Very short")
    /// "Me"
    static let me = LocalizedStringResource(
        "household.groceries.add.me", defaultValue: "Me",
        comment: "Groceries page, beside the field: what is typed goes to the person's own list. Very short")
    /// "Add to Everyone's"
    static let addToEveryones = LocalizedStringResource(
        "household.groceries.add.all.spoken", defaultValue: "Add to Everyone's",
        comment: "Groceries page, VoiceOver: the choice drawn as 'All'")
    /// "Add to Just you"
    static let addToJustYou = LocalizedStringResource(
        "household.groceries.add.me.spoken", defaultValue: "Add to Just you",
        comment: "Groceries page, VoiceOver: the choice drawn as 'Me'")
    /// "Add to Groceries"
    static let addToGroceries = LocalizedStringResource(
        "household.groceries.planner.add", defaultValue: "Add to Groceries",
        comment: "Meal planner in a household, in place of Create shopping list: opens Which dinners?")

    // MARK: - Finished, and carried in

    /// "That's everything."
    static let everything = LocalizedStringResource(
        "household.groceries.done.title", defaultValue: "That's everything.",
        comment: "Groceries page after the last thing was ticked")
    /// "Sprout's carrying it in. The list is clear."
    static let everythingLine = LocalizedStringResource(
        "household.groceries.done.line", defaultValue: "Sprout's carrying it in. The list is clear.",
        comment: "Groceries page after the last thing was ticked; Sprout is the companion's name")
    /// "Carried in"
    static let carriedIn = LocalizedStringResource(
        "household.groceries.carried.title", defaultValue: "Carried in",
        comment: "Groceries page after Carry it in now")
    /// "The basket is empty. count things are still on the list."
    static func carriedLine(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.carried.line", defaultValue: "The basket is empty. \(count) things are still on the list.",
            comment: "Groceries page after Carry it in now: how many lines are still on that list. Needs plural forms.")
    }
    /// "Put something back"
    static let putSomethingBack = LocalizedStringResource(
        "household.groceries.carried.putBack", defaultValue: "Put something back",
        comment: "Groceries page after the basket was carried in: opens what was in it, until the page is left")
    /// "Sprout carries the basket home"
    static let carryingScene = LocalizedStringResource(
        "household.groceries.carried.scene", defaultValue: "Sprout carries the basket home",
        comment: "Groceries page, VoiceOver: the picture after the basket was carried in; Sprout is the companion's name")

    // MARK: - The basket

    /// "In the basket"
    static let inTheBasket = LocalizedStringResource(
        "household.groceries.basket.title", defaultValue: "In the basket",
        comment: "Sheet over the Groceries page: what is ticked")
    /// "Tap one to put it back on the list."
    static let tapToPutBack = LocalizedStringResource(
        "household.groceries.basket.line", defaultValue: "Tap one to put it back on the list.",
        comment: "In the basket sheet: the line under the title")
    /// "Put back"
    static let putBack = LocalizedStringResource(
        "household.groceries.basket.putBack", defaultValue: "Put back",
        comment: "In the basket sheet: at the end of each row, puts the thing back on the list")
    /// "It empties for everyone when the whole list is ticked."
    static let emptiesForEveryone = LocalizedStringResource(
        "household.groceries.basket.empties", defaultValue: "It empties for everyone when the whole list is ticked.",
        comment: "In the basket sheet, everyone's: the note at the bottom while more than one thing is still on the list")
    /// "thing stays on the list."
    static func staysOnTheList(_ thing: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.groceries.basket.stays", defaultValue: "\(thing) stays on the list.",
            comment: "In the basket sheet, over Carry it in now: the one thing that is not ticked, e.g. 'Saffron'")
    }
    /// "Carry it in now"
    static let carryItIn = LocalizedStringResource(
        "household.groceries.basket.carry", defaultValue: "Carry it in now",
        comment: "In the basket sheet: empties the basket; what is not ticked stays on the list")
}
