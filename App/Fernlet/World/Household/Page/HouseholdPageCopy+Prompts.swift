// HouseholdPageCopy+Prompts.swift
// Fernlet
//
// The household page's prompts and sheets (household spec section 15: `leave`, `takeout`, `takeout2`, `o_out`,
// `o_left`, `o_dev`, `o_keys`, `gone`, `every`, `ipadadd`), verbatim. Block and report are in
// `HouseholdPageCopy+Safety.swift`.

import Foundation

nonisolated extension HouseholdPageCopy {
    // MARK: - Leave (`leave`)

    /// "Leave Maple Street?".
    static func leaveTitle(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.leave.title", defaultValue: "Leave \(household)?",
                                comment: "Household, Leave: the sheet's title; the household's name")
    }

    /// "On this iPhone and your iPad.": only while another device of the person's is in.
    static func leaveDevices(_ device: String, other: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.leave.devices", defaultValue: "On this \(device) and your \(other).",
                                comment: "Household, Leave: where leaving happens, when another of the person's devices is in; this device's word, then the other's, e.g. 'On this iPhone and your iPad.'")
    }

    static let leaveLine = LocalizedStringResource(
        "household.page.leave.line", defaultValue: "Nobody is told. You can come back any time you're together.",
        comment: "Household, Leave: under the title")
    static let staysWithHousehold = LocalizedStringResource(
        "household.page.leave.stays", defaultValue: "Stays with the household",
        comment: "Household, Leave: the heading of what stays in the household")

    /// Said first where this device holds none of the others' recipes, because recipes were off on it when they arrived: they
    /// can't be copied from here. NOT YET APPROVED (review finding 11).
    static func leaveRecipesOff(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.leave.recipesOff",
            defaultValue: "Recipes are off on this \(device), so the others' recipes aren't copied. To keep them, turn on Recipes first.",
            comment: "Household, Leave: shown first while this device has none of the others' recipes because recipes are switched off on it. 'iPhone' or 'iPad'. 'Recipes' is the switch on the household page")
    }

    /// "Recipes you put in · 9".
    static func recipesPutIn(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("household.page.leave.recipes", defaultValue: "Recipes you put in · \(count)",
                                comment: "Household, Leave and Delete everything: the recipes this person put in the household, with their number")
    }

    static let stillTagged = LocalizedStringResource(
        "household.page.leave.recipes.detail", defaultValue: "Still tagged with your name. Nobody can change them.",
        comment: "Household, Leave: under 'Recipes you put in'")

    /// "Versions and products · 17".
    static func productsPutIn(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("household.page.leave.products", defaultValue: "Versions and products · \(count)",
                                comment: "Household, Leave and Delete everything: the recipe versions, products and hand-made foods this person put in, with their number")
    }

    static let housePlantsPets = LocalizedStringResource(
        "household.page.leave.house", defaultValue: "The house, plants and pets",
        comment: "Household, Leave and Delete everything: the shared house, its plants and pets, which stay")
    static let goesWithYou = LocalizedStringResource(
        "household.page.leave.goes", defaultValue: "Goes with you",
        comment: "Household, Leave: the heading of what the person keeps")

    /// "A copy of every recipe here · 24".
    static func copyOfEvery(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("household.page.leave.copy", defaultValue: "A copy of every recipe here · \(count)",
                                comment: "Household, Leave: the person keeps a copy of every recipe in the household, with their number")
    }

    static let tagsStay = LocalizedStringResource(
        "household.page.leave.copy.detail", defaultValue: "Tags stay. Yours are yours to change.",
        comment: "Household, Leave: under 'A copy of every recipe here'; the name tags on the copies stay")
    static let stay = LocalizedStringResource(
        "household.page.leave.stay", defaultValue: "Stay",
        comment: "Household, Leave: closes the sheet; nothing changes")
    static let leave = LocalizedStringResource(
        "household.page.leave.button", defaultValue: "Leave",
        comment: "Household, Leave: destructive button; leaves the household on every one of the person's devices")

    // MARK: - Take someone out (`takeout`, `takeout2`)

    /// "Take Sam out?".
    static func takeOutTitle(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.takeOut.title", defaultValue: "Take \(name) out?",
                                comment: "Household, Take someone out: the prompt's title; their name")
    }

    /// "For someone who has moved away. It's the same as Sam leaving: …".
    static func takeOutLine(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.takeOut.line",
            defaultValue: "For someone who has moved away. It's the same as \(name) leaving: what \(name) put in stays, with \(name)'s name, and \(name) keeps a copy of every recipe.",
            comment: "Household, Take someone out: what it does; their name four times")
    }

    /// "Nobody else is told. Sam's devices say so the next time they open."
    static func takeOutTold(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.takeOut.told",
                                defaultValue: "Nobody else is told. \(name)'s devices say so the next time they open.",
                                comment: "Household, Take someone out: who learns of it; their name")
    }

    /// "It's the same as Sam leaving. What Sam put in stays, with Sam's name." (a home of two).
    static func takeOutTwoLine(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.takeOut.two.line",
                                defaultValue: "It's the same as \(name) leaving. What \(name) put in stays, with \(name)'s name.",
                                comment: "Household, Take someone out, in a household of two: what it does; their name three times")
    }

    /// "There are only two of you. Sam can answer by taking you out, …" (a home of two).
    static func takeOutTwoWarning(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.takeOut.two.warning",
            defaultValue: "There are only two of you. \(name) can answer by taking you out, and then neither of you is in. Your own recipes stay yours, and you can start again.",
            comment: "Household, Take someone out, in a household of two: the risk; their name")
    }

    // MARK: - Out (`o_out`, `o_left`, `o_dev`)

    /// "You were taken out of Maple Street".
    static func takenOutTitle(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.out.takenOut.title", defaultValue: "You were taken out of \(household)",
                                comment: "Household: someone took this person out; never says who; the household's name")
    }

    static let takenOutLine = LocalizedStringResource(
        "household.page.out.takenOut.line",
        defaultValue: "Your recipes are in your own book, with a copy of everyone's. Anyone there can add you again, in person.",
        comment: "Household, under 'You were taken out of Maple Street'")

    /// "You left Maple Street on your iPad".
    static func leftElsewhereTitle(_ household: String, other: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.out.left.title", defaultValue: "You left \(household) on your \(other)",
                                comment: "Household: the person left on another of their devices; the household's name, then that device's word, e.g. 'You left Maple Street on your iPad'")
    }

    static let leftElsewhereLine = LocalizedStringResource(
        "household.page.out.left.line", defaultValue: "Your recipes are in your own book, with a copy of everyone's.",
        comment: "Household, under 'You left Maple Street on your iPad'")

    /// "Maple Street is on your iPhone".
    static func removedTitle(_ household: String, other: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.out.removed.title", defaultValue: "\(household) is on your \(other)",
                                comment: "Household: this device was removed on another of the person's devices; the household's name, then that device's word, e.g. 'Maple Street is on your iPhone'")
    }

    /// "This iPad was removed there. You're still in the household."
    static func removedLine(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.out.removed.line", defaultValue: "This \(device) was removed there. You're still in the household.",
                                comment: "Household, under 'Maple Street is on your iPhone'; this device's word, e.g. 'This iPad'")
    }

    // MARK: - Keys (`o_keys`)

    static let needsKeysTitle = LocalizedStringResource(
        "household.page.keys.title", defaultValue: "This device needs the household's keys",
        comment: "Household: Fernlet was deleted and put back on this device, which is still in the household")

    /// "You're still in Maple Street. On your other device, open Your devices and show the code, …".
    static func needsKeysLine(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.keys.line",
            defaultValue: "You're still in \(household). On your other device, open Your devices and show the code, or meet anyone who lives here.",
            comment: "Household, under 'This device needs the household's keys'; the household's name. 'Your devices' is the household page of that name.")
    }

    static let scanTheCode = LocalizedStringResource(
        "household.page.keys.scan", defaultValue: "Scan the code",
        comment: "Household, needs the keys: button; scans the code the person's other device shows")

    /// "Leave Maple Street".
    static func leaveNamed(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.leaveNamed", defaultValue: "Leave \(household)",
                                comment: "Household: destructive button; leaves the household; its name")
    }

    // MARK: - Own things gone, nobody found (`gone`, `every`)

    static let goneTitle = LocalizedStringResource(
        "household.page.gone.title", defaultValue: "Your things are gone from iCloud",
        comment: "Household: this person's own shared things are gone from iCloud")

    /// "That happens after Delete everything on another device, … It's all still on this iPhone."
    static func goneLine(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.gone.line",
            defaultValue: "That happens after Delete everything on another device, or after deleting Fernlet's data in iCloud settings. It's all still on this \(device).",
            comment: "Household, under 'Your things are gone from iCloud'. 'Delete everything' is Fernlet's setting of that name; the device's word, e.g. 'this iPhone'")
    }

    static let goneNote = LocalizedStringResource(
        "household.page.gone.note", defaultValue: "If you share again, the others see your things once you've met one of them.",
        comment: "Household, your things are gone from iCloud: what Share again does")
    static let shareAgain = LocalizedStringResource(
        "household.page.gone.share", defaultValue: "Share again",
        comment: "Household, your things are gone from iCloud: button; puts this person's things back in iCloud")
    static let nobodyTitle = LocalizedStringResource(
        "household.page.every.title", defaultValue: "You can't see anyone else's things",
        comment: "Household: iCloud shows none of the others' things")

    /// "iCloud shows none of the others. … Everything is still on this iPhone, and your changes wait."
    static func nobodyLine(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.every.line",
            defaultValue: "iCloud shows none of the others. It may be a fault, or you may have been taken out. Everything is still on this \(device), and your changes wait.",
            comment: "Household, under 'You can't see anyone else's things'; the device's word, e.g. 'this iPhone'")
    }

    static let looksTomorrow = LocalizedStringResource(
        "household.page.every.tomorrow", defaultValue: "Fernlet looks again tomorrow.",
        comment: "Household, you can't see anyone else's things: when Fernlet checks iCloud again")
    static let keepWaiting = LocalizedStringResource(
        "household.page.every.wait", defaultValue: "Keep waiting",
        comment: "Household, you can't see anyone else's things: button; stays in the household and looks again tomorrow")
    static let carryOnAlone = LocalizedStringResource(
        "household.page.every.alone", defaultValue: "Carry on here on my own",
        comment: "Household, you can't see anyone else's things: a quiet link; keeps the household on this device with nobody else")

    // MARK: - Add someone on a device that can't meet people (`ipadadd`)

    /// "This iPad can't meet people".
    static func cantMeetPeopleTitle(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.cantAdd.title", defaultValue: "This \(device) can't meet people",
                                comment: "Household, Add someone on a device without ultra-wideband: the prompt's title; the device's word, e.g. 'This iPad'")
    }

    static let cantMeetPeopleLine = LocalizedStringResource(
        "household.page.cantAdd.line", defaultValue: "Use your iPhone to add someone. Anyone else here can add them too.",
        comment: "Household, Add someone on a device without ultra-wideband: what to do instead")
}
