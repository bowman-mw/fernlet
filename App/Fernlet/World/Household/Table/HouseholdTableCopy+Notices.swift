// HouseholdTableCopy+Notices.swift
// Fernlet
//
// The words of the shared table (step 3b) that ask, that stand over the amounts, and that say why dishes don't pass.

import Foundation

nonisolated extension HouseholdTableCopy {
    // MARK: - Asking

    /// "Mike is here"
    static func isHere(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.ask.isHere", defaultValue: "\(name) is here",
                                comment: "Title of the card that shows when somebody you live with is close: the person's name")
    }
    /// "Mike and Sam are here"
    static func areHere(_ names: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.ask.areHere", defaultValue: "\(names) are here",
                                comment: "The same for two people; their names as a list, e.g. 'Mike and Sam'")
    }
    /// "Mike and 2 others are here"
    static func othersAreHere(_ name: String, others: Int) -> LocalizedStringResource {
        LocalizedStringResource("household.table.ask.othersAreHere", defaultValue: "\(name) and \(others) others are here",
                                comment: "The same for three people or more: one name, and how many others. Needs plural forms.")
    }
    /// "2 dishes are on the table"
    static func dishesAreOn(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("household.table.ask.dishesAreOn", defaultValue: "\(count) dishes are on the table",
                                comment: "On the card that asks: how many dishes you haven't said anything about. Needs plural forms.")
    }
    /// "Turkey chili is on the table"
    static func isOn(_ dish: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.ask.isOn", defaultValue: "\(dish) is on the table",
                                comment: "The same for one dish: its name")
    }
    /// "See the table"
    static let see = LocalizedStringResource(
        "household.table.ask.see", defaultValue: "See the table", comment: "Button on the card that asks: opens the sheet for how much you had")

    // MARK: - The amounts

    /// "None"
    static let none = LocalizedStringResource(
        "household.table.amounts.none", defaultValue: "None", comment: "An amount of a dish on the shared table: no servings of it (Spanish agrees with ración and porción)")
    /// "Only you see your amounts."
    static let onlyYou = LocalizedStringResource(
        "household.table.amounts.onlyYou", defaultValue: "Only you see your amounts.", comment: "Under the dishes in the sheet that asks how much you had, beside a lock")
    /// "None is fine."
    static let noneIsFine = LocalizedStringResource(
        "household.table.amounts.noneIsFine", defaultValue: "None is fine.", comment: "In the sheet that asks how much you had, over Done, while every dish is on None")
    /// "Add to my day"
    static let add = LocalizedStringResource(
        "household.table.amounts.add", defaultValue: "Add to my day", comment: "Button in the sheet that asks how much you had: logs it")
    /// "Goes in your day as dinner at 6:10 PM. Change it any time in Food."
    static func goesIn(as meal: String, at time: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.amounts.goesIn", defaultValue: "Goes in your day as \(meal) at \(time). Change it any time in Food.",
                                comment: "Over Add to my day: the meal in lower case and the time, e.g. 'dinner' and '6:10 PM'")
    }
    /// "They go in your day, each at its own time. Change them any time in Food."
    static let goInEach = LocalizedStringResource(
        "household.table.amounts.goInEach", defaultValue: "They go in your day, each at its own time. Change them any time in Food.",
        comment: "NEW. The same for two dishes or more that were cooked at different times")
    /// "When did you have it?"
    static let when = LocalizedStringResource(
        "household.table.amounts.when", defaultValue: "When did you have it?", comment: "In the sheet that asks how much you had, for a dish that was cooked yesterday")
    /// "Yesterday's dinner"
    static func yesterdays(_ meal: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.amounts.yesterdays", defaultValue: "Yesterday's \(meal)",
                                comment: "Answer to 'When did you have it?': the meal in lower case, e.g. 'Yesterday's dinner'. The first letter is made a capital.")
    }
    /// "Garlic bread is all eaten"
    static func isAllEaten(_ dish: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.amounts.isAllEaten", defaultValue: "\(dish) is all eaten",
                                comment: "Over a dish in the sheet that asks how much you had, when somebody says it's finished meanwhile: its name")
    }
    /// "You can still add what you had."
    static let canStillAdd = LocalizedStringResource(
        "household.table.amounts.canStillAdd", defaultValue: "You can still add what you had.", comment: "Under '… is all eaten'")
    /// "iCloud sync is off on this iPhone, so your iPad may ask too."
    static func alsoAsking(_ device: String, other: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.amounts.alsoAsking", defaultValue: "iCloud sync is off on this \(device), so your \(other) may ask too.",
                                comment: "Under the amounts: this device's word and the word of another device of yours, e.g. 'iPhone' and 'iPad'")
    }

    // MARK: - Why dishes don't pass

    /// "Catch up in person is off"
    static let switchOffTitle = LocalizedStringResource(
        "household.table.notice.switchOff.title", defaultValue: "Catch up in person is off",
        comment: "Notice on the table page. Names the switch Catch up in person.")
    /// What that means.
    static func switchOffLine(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.notice.switchOff.line",
                                defaultValue: "Dishes don't come or go on this \(device). What's here stays until it's due to leave.",
                                comment: "Under 'Catch up in person is off'; the device's word, e.g. 'iPhone'")
    }
    /// "Turn it on"
    static let turnItOn = LocalizedStringResource(
        "household.table.notice.turnItOn", defaultValue: "Turn it on", comment: "Button under 'Catch up in person is off'")
    /// "Fernlet can't find devices near you"
    static let localNetworkTitle = LocalizedStringResource(
        "household.table.notice.localNetwork.title", defaultValue: "Fernlet can't find devices near you",
        comment: "Notice on the table page while iOS doesn't let Fernlet use the local network")
    /// What to do about it.
    static let localNetworkLine = LocalizedStringResource(
        "household.table.notice.localNetwork.line",
        defaultValue: "Dishes pass over Local Network, and it's off for Fernlet. Turn it on in the Settings app.",
        comment: "Under 'Fernlet can't find devices near you'. Local Network is iOS's own setting.")
    /// "Wi-Fi is off"
    static let wifiTitle = LocalizedStringResource(
        "household.table.notice.wifi.title", defaultValue: "Wi-Fi is off", comment: "Notice on the table page")
    /// What it is for.
    static let wifiLine = LocalizedStringResource(
        "household.table.notice.wifi.line", defaultValue: "Dishes pass between devices over Wi-Fi. It has to be on, but you don't need a network.",
        comment: "Under 'Wi-Fi is off' on the table page")
    /// "Can't catch up with Sam"
    static func clocksTitle(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.table.notice.clocks.title", defaultValue: "Can't catch up with \(name)",
                                comment: "Notice on the table page: that person's device is close, but the two devices couldn't pass anything three times")
    }
    /// What to check.
    static func clocksLine(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.table.notice.clocks.line",
            defaultValue: "\(name)'s device is close, but the two can't finish. If it goes on, check that the date and time are right on both.",
            comment: "Under \"Can't catch up with Sam\": the person's name")
    }

    // MARK: - Leaving

    /// "Your dishes on the table"
    static let yourDishes = LocalizedStringResource(
        "household.table.leave.title", defaultValue: "Your dishes on the table", comment: "Leave household, under Stays with the household")
    /// "They leave by themselves within 2 days"
    static let yourDishesLine = LocalizedStringResource(
        "household.table.leave.line", defaultValue: "They leave by themselves within 2 days", comment: "Leave household, under 'Your dishes on the table'")
}
