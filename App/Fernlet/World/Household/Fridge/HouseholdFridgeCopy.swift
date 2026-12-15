// HouseholdFridgeCopy.swift
// Fernlet
//
// The words of the fridge's screens (household step 4d), approved with the drawings on 2026-12-14 (`words_4d.txt`). A line
// that is already somewhere in the app to the letter in every language is read from there (Cooked by Mike, You had some, How
// much did you have?, Add to my day, Catch up in person is off, Turn it on, You can still add what you had.). One marked NEW in
// its comment was not on the approved drawings.

import Foundation

/// The fridge's words.
nonisolated enum HouseholdFridgeCopy {
    // MARK: - The page

    /// "Fridge"
    static let title = LocalizedStringResource(
        "household.fridge.title", defaultValue: "Fridge",
        comment: "The title of the household's fridge page, its row on Food, and the helper button in Log meal that lists the tubs")
    /// "The fridge"
    static let scene = LocalizedStringResource(
        "household.fridge.scene", defaultValue: "The fridge",
        comment: "VoiceOver: the picture at the top of the fridge page, the tubs on their shelves")
    /// "Newest first. Clears itself after 4 days."
    static let rule = LocalizedStringResource(
        "household.fridge.rule", defaultValue: "Newest first. Clears itself after 4 days.",
        comment: "Fridge page: the small line under the tubs")
    /// "Nothing in the fridge"
    static let nothing = LocalizedStringResource(
        "household.fridge.nothing", defaultValue: "Nothing in the fridge", comment: "Fridge page: heading while it is empty")
    /// What an empty fridge says.
    static let nothingLine = LocalizedStringResource(
        "household.fridge.nothing.line", defaultValue: "Put away a dish from the table, or tap Leftovers on a meal in the Food tray.",
        comment: "Fridge page while it is empty. Names the buttons Put away and Leftovers, and the Food tray.")
    /// What the switch notice says on the fridge page.
    static func switchOffLine(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource("household.fridge.switchOff.line",
                                defaultValue: "Leftovers don't come or go on this \(device). What's here stays until it's due to leave.",
                                comment: "Under 'Catch up in person is off' on the fridge page; the device's word, e.g. 'iPhone' or 'iPad'")
    }

    // MARK: - A tub

    /// "Cooked today"
    static let cookedToday = LocalizedStringResource(
        "household.fridge.age.today", defaultValue: "Cooked today", comment: "Under a tub in the fridge that was cooked today")
    /// "1 day old"
    static let oneDayOld = LocalizedStringResource(
        "household.fridge.age.one", defaultValue: "1 day old", comment: "Under a tub in the fridge that was cooked yesterday")
    /// "2 days old"
    static let twoDaysOld = LocalizedStringResource(
        "household.fridge.age.two", defaultValue: "2 days old", comment: "Under a tub in the fridge that was cooked 2 days ago")
    /// "3 days old"
    static let threeDaysOld = LocalizedStringResource(
        "household.fridge.age.three", defaultValue: "3 days old", comment: "Under a tub in the fridge that was cooked 3 days ago")
    /// "4 days old, last day"
    static let lastDay = LocalizedStringResource(
        "household.fridge.age.lastDay", defaultValue: "4 days old, last day",
        comment: "Under a tub in the fridge that was cooked 4 days ago, in red: it leaves at midnight")
    /// "Mine · Only in your fridge"
    static let mineTag = LocalizedStringResource(
        "household.fridge.tag.mine", defaultValue: "Mine · Only in your fridge", comment: "Tag on a tub that is kept only in your own fridge")
    /// "Eat"
    static let eat = LocalizedStringResource(
        "household.fridge.eat", defaultValue: "Eat", comment: "Button on a tub in the fridge: add what you had of it to your day")
    /// "Gone"
    static let gone = LocalizedStringResource(
        "household.fridge.gone", defaultValue: "Gone",
        comment: "Button on a tub in the fridge that says it's finished, and what the strip says afterwards, with Undo")
    /// "Make it anyone's"
    static let makeAnyones = LocalizedStringResource(
        "household.fridge.makeAnyones", defaultValue: "Make it anyone's", comment: "Button on a tub that is Mine: share it with the household")
    /// "Make it mine"
    static let makeMine = LocalizedStringResource(
        "household.fridge.makeMine", defaultValue: "Make it mine",
        comment: "NEW. Button on a tub you cooked that is anyone's: keep it only in your own fridge")
    /// "Pesto pasta is gone"
    static func isGone(_ dish: String) -> LocalizedStringResource {
        LocalizedStringResource("household.fridge.isGone", defaultValue: "\(dish) is gone",
                                comment: "Over the amount when somebody says the tub is finished while you have it open: the dish's name")
    }

    // MARK: - Eating

    /// "When"
    static let when = LocalizedStringResource(
        "household.fridge.eat.when", defaultValue: "When", comment: "Row of the sheet for what you had of a tub: when you had it")
    /// "Now, 12:40 PM"
    static func now(_ time: String) -> LocalizedStringResource {
        LocalizedStringResource("household.fridge.eat.now", defaultValue: "Now, \(time)",
                                comment: "Value of the row When: now, and the time, e.g. '12:40 PM'")
    }
    /// "Open the recipe"
    static let openRecipe = LocalizedStringResource(
        "household.fridge.eat.openRecipe", defaultValue: "Open the recipe", comment: "Link in the sheet for what you had of a tub")
    /// "Add its ingredients to the list"
    static let addIngredients = LocalizedStringResource(
        "household.fridge.eat.addIngredients", defaultValue: "Add its ingredients to the list",
        comment: "Link in the sheet for what you had of a tub: puts what is in it on the shopping list")
    /// "Only you see your amount. It stays in the fridge for anyone else."
    static let onlyYou = LocalizedStringResource(
        "household.fridge.eat.onlyYou", defaultValue: "Only you see your amount. It stays in the fridge for anyone else.",
        comment: "Beside a lock, over Add to my day in the sheet for what you had of a tub")

    // MARK: - Putting away

    /// "Put away"
    static let putAway = LocalizedStringResource(
        "household.fridge.putAway", defaultValue: "Put away", comment: "Button on a dish on the shared table: it becomes a tub in the fridge")
    /// "Put away makes it a tub in the fridge."
    static let putAwayNote = LocalizedStringResource(
        "household.fridge.putAway.note", defaultValue: "Put away makes it a tub in the fridge.",
        comment: "Table page: the small line under the dishes. Names the button Put away.")
    /// "In the fridge"
    static let inTheFridge = LocalizedStringResource(
        "household.fridge.strip.in", defaultValue: "In the fridge", comment: "What the strip says after Put away or Leftovers, over the dish's name, with Undo")
    /// "Already in the fridge"
    static let alreadyIn = LocalizedStringResource(
        "household.fridge.alreadyIn.title", defaultValue: "Already in the fridge", comment: "Notice after Put away on a dish somebody else put away first")
    /// "Rae put Turkey chili away. One pot makes one tub."
    static func alreadyInLine(_ name: String, dish: String) -> LocalizedStringResource {
        LocalizedStringResource("household.fridge.alreadyIn.line", defaultValue: "\(name) put \(dish) away. One pot makes one tub.",
                                comment: "Under 'Already in the fridge': who put it away, and the dish's name")
    }
    /// "Open the fridge"
    static let openFridge = LocalizedStringResource(
        "household.fridge.open", defaultValue: "Open the fridge", comment: "Button under 'Already in the fridge'")

    // MARK: - Leftovers

    /// "Leftovers"
    static let leftovers = LocalizedStringResource(
        "household.fridge.leftovers", defaultValue: "Leftovers", comment: "Button on one of today's meals in the Food tray: put the rest in the fridge")
    /// "Put the rest in the fridge?"
    static let askTitle = LocalizedStringResource(
        "household.fridge.leftovers.title", defaultValue: "Put the rest in the fridge?", comment: "Prompt after Leftovers on a meal")
    /// "Turkey chili goes in as a tub, cooked today at 6:10 PM."
    static func goesInToday(_ dish: String, at time: String) -> LocalizedStringResource {
        LocalizedStringResource("household.fridge.leftovers.today", defaultValue: "\(dish) goes in as a tub, cooked today at \(time).",
                                comment: "Under 'Put the rest in the fridge?': the dish's name and when it was cooked, e.g. '6:10 PM'")
    }
    /// "Turkey chili goes in as a tub, cooked yesterday at 6:10 PM."
    static func goesInYesterday(_ dish: String, at time: String) -> LocalizedStringResource {
        LocalizedStringResource("household.fridge.leftovers.yesterday", defaultValue: "\(dish) goes in as a tub, cooked yesterday at \(time).",
                                comment: "NEW. The same for a dish cooked yesterday")
    }
    /// "Turkey chili goes in as a tub, cooked Friday at 6:10 PM."
    static func goesIn(_ dish: String, on day: String, at time: String) -> LocalizedStringResource {
        LocalizedStringResource("household.fridge.leftovers.onDay", defaultValue: "\(dish) goes in as a tub, cooked \(day) at \(time).",
                                comment: "NEW. The same for a dish cooked earlier this week: its weekday, e.g. 'Friday'")
    }
    /// "Anyone's"
    static let anyones = LocalizedStringResource(
        "household.fridge.anyones", defaultValue: "Anyone's", comment: "Answer to 'Put the rest in the fridge?': a tub for the whole household")
    /// "Mine"
    static let mine = LocalizedStringResource(
        "household.fridge.mine", defaultValue: "Mine", comment: "Answer to 'Put the rest in the fridge?': a tub only in your own fridge")
    /// "Mine stays only in your fridge."
    static let mineNote = LocalizedStringResource(
        "household.fridge.leftovers.mineNote", defaultValue: "Mine stays only in your fridge.", comment: "Small line in the prompt 'Put the rest in the fridge?'")
    /// "iCloud sync is off, so Mine stays on this iPhone."
    static func mineStaysOn(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource("household.fridge.leftovers.syncOff", defaultValue: "iCloud sync is off, so Mine stays on this \(device).",
                                comment: "The same line while iCloud sync is off and you have another device: the device's word, e.g. 'iPhone' or 'iPad'")
    }

    // MARK: - On Food

    /// "Nothing on it"
    static let nothingOnIt = LocalizedStringResource(
        "household.fridge.food.tableEmpty", defaultValue: "Nothing on it", comment: "Food, the row The table: no dish is on it")
    /// "Empty"
    static let empty = LocalizedStringResource(
        "household.fridge.food.empty", defaultValue: "Empty", comment: "Food, the row Fridge: no tub is in it")
    /// "4 tubs"
    static func tubs(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("household.fridge.food.tubs", defaultValue: "\(count) tubs",
                                comment: "NEW plural forms. Food, the row Fridge: how many tubs are in it. Needs plural forms.")
    }
}
