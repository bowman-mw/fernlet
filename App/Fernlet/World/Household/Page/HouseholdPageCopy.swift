// HouseholdPageCopy.swift
// Fernlet
//
// The household page's words (household spec section 15, approved 2026-12-03), verbatim, keyed
// `household.page.*` as the road trip's are (`RoadTripCopy`). The page, its sub-pages and its notices are here;
// its prompts and sheets are in `HouseholdPageCopy+Prompts.swift`. The catalog entries (es, es-MX, es-419) are
// added with every household key at the end of step 2c; until then each line shows its English.
//
// The approved English names an iPhone and an iPad as samples ("No iCloud on this iPhone"): each sentence takes
// the device's word (``HouseholdPageCopy/deviceWord(_:)``), so on an iPad it reads "this iPad". Names are the
// household's and the people's own, never looked up.

import FernletDomainModel
import Foundation

/// The household page's words.
nonisolated enum HouseholdPageCopy {
    // MARK: - Devices

    /// The word for a device of `kind` inside a sentence: "iPhone", "iPad", or "device" while its kind is not
    /// known yet. Apple's names are not translated.
    static func deviceWord(_ kind: HouseholdDeviceKind) -> String {
        switch kind {
        case .iPhone: "iPhone"
        case .iPad: "iPad"
        case .unknown: AddressedCopy.plain(deviceUnknown)
        }
    }

    /// The name of another device's row: "iPhone", "iPad", or "Device".
    static func deviceName(_ kind: HouseholdDeviceKind) -> String {
        switch kind {
        case .iPhone: "iPhone"
        case .iPad: "iPad"
        case .unknown: AddressedCopy.plain(deviceUnknownName)
        }
    }

    static let deviceUnknown = LocalizedStringResource(
        "household.page.device.word", defaultValue: "device",
        comment: "Household: the word for one of your devices inside a sentence while Fernlet doesn't know yet whether it's an iPhone or an iPad, e.g. 'No iCloud on this device'. Lower case.")
    static let deviceUnknownName = LocalizedStringResource(
        "household.page.device.name", defaultValue: "Device",
        comment: "Household, Your devices: the row of one of your devices while Fernlet doesn't know yet whether it's an iPhone or an iPad")

    /// "This iPhone": this device's row.
    static func thisDevice(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.thisDevice", defaultValue: "This \(device)",
                                comment: "Household, Your devices: the row of the device you're holding; the device's word, e.g. 'This iPhone'")
    }

    /// "iPhone added 4 November": another device's row, when two of the same kind are in.
    static func deviceAdded(_ device: String, on date: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.device.added", defaultValue: "\(device) added \(date)",
                                comment: "Household, Your devices: another of your devices when two of the same kind are in; the device's name and the day it was added, e.g. 'iPhone added 4 November'")
    }

    // MARK: - No household yet (`nohh`, `nouwb`)

    static let frontOfHouse = LocalizedStringResource(
        "household.page.none.picture", defaultValue: "Your companion in front of the house",
        comment: "Household page with no household yet, VoiceOver: the picture at the top, your companion standing in front of a house")
    static let noneTitle = LocalizedStringResource(
        "household.page.none.title", defaultValue: "No household yet",
        comment: "Household page with no household yet: the heading")
    static let noneLine = LocalizedStringResource(
        "household.page.none.line",
        defaultValue: "People who live together share recipes, groceries and a house on the map. Everyone joins in person.",
        comment: "Household page with no household yet: what a household is")
    static let startOrJoin = LocalizedStringResource(
        "household.page.none.startOrJoin", defaultValue: "Start or join one",
        comment: "Household page with no household yet: a row (not a button) saying how to start or join a household")
    static let startOrJoinDetail = LocalizedStringResource(
        "household.page.none.startOrJoin.detail", defaultValue: "Meet up, then open the hangout's button on Home",
        comment: "Household page with no household yet: under 'Start or join one'; the hangout's button is the round button on the Home map")
    static let otherDevice = LocalizedStringResource(
        "household.page.none.otherDevice", defaultValue: "I'm in one on another device",
        comment: "Household page with no household yet: button; this person is in a household on their other iPhone or iPad")
    static let otherDeviceDetail = LocalizedStringResource(
        "household.page.none.otherDevice.detail", defaultValue: "Add this device with codes",
        comment: "Household page with no household yet: under 'I'm in one on another device'; the two devices show each other codes")

    /// "This iPhone can't meet someone new" (`nouwb`).
    static func cantMeetTitle(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.none.cantMeet.title", defaultValue: "This \(device) can't meet someone new",
                                comment: "Household page on a device without ultra-wideband: the notice's first line; the device's word, e.g. 'This iPhone can't meet someone new'")
    }

    /// "Meeting needs ultra-wideband, and this iPhone doesn't have it. …" (`nouwb`).
    static func cantMeetLine(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.none.cantMeet.line",
            defaultValue: "Meeting needs ultra-wideband, and this \(device) doesn't have it. So it can't start or join a household yet.",
            comment: "Household page on a device without ultra-wideband: the notice's second line; the device's word, e.g. 'this iPhone'")
    }

    static let secondDevice = LocalizedStringResource(
        "household.page.none.secondDevice", defaultValue: "It can still be your second device.",
        comment: "Household page on a device without ultra-wideband: under 'I'm in one on another device'; this device can join the household of the person's other device")

    // MARK: - The page (`page`)

    static let housePicture = LocalizedStringResource(
        "household.page.house.picture", defaultValue: "The house, with everyone who lives here",
        comment: "Household page, VoiceOver: the picture at the top, the house with every person's companion inside. It never shows who is home.")
    static let whoLivesHere = LocalizedStringResource(
        "household.page.who.title", defaultValue: "Who lives here",
        comment: "Household page: the heading of the list of people in the household")
    static let you = LocalizedStringResource(
        "household.page.who.you", defaultValue: "You",
        comment: "Household page, Who lives here: the row of the person holding this device")
    static let caughtUpToday = LocalizedStringResource(
        "household.page.who.caughtUpToday", defaultValue: "Last caught up today",
        comment: "Household page, under a person's name: your device last met one of theirs in person today. It says nothing about when they use Fernlet.")

    /// "Last caught up Sunday": a weekday this week, or a date.
    static func caughtUp(_ when: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.who.caughtUp", defaultValue: "Last caught up \(when)",
                                comment: "Household page, under a person's name: when your device last met one of theirs in person; a weekday this week or a date, e.g. 'Last caught up Sunday', 'Last caught up 4 November'")
    }

    static let blocked = LocalizedStringResource(
        "household.page.who.blocked", defaultValue: "Blocked",
        comment: "Household page, under a person's name: you blocked this person")

    /// "Unblock Sam in Friends & Blocks." (`bl2`).
    static func unblockIn(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.who.unblock", defaultValue: "Unblock \(name) in Friends & Blocks.",
                                comment: "Household page, under Who lives here when you blocked someone: where to unblock them; their name. 'Friends & Blocks' is the Settings page of that name.")
    }

    static let theHousehold = LocalizedStringResource(
        "household.page.household.title", defaultValue: "The household",
        comment: "Household page: the heading of the household's name and how it shares food")
    static let name = LocalizedStringResource(
        "household.page.household.name", defaultValue: "Name",
        comment: "Household page: the row that opens the household's name; the name is its value")
    static let sharesMostMeals = LocalizedStringResource(
        "household.page.household.mostMeals", defaultValue: "We share most meals",
        comment: "Household page: the household shares most meals (family, partners); opens How does it share food")
    static let sharesBasics = LocalizedStringResource(
        "household.page.household.basics", defaultValue: "We share the basics",
        comment: "Household page: the household shares the basics (roommates); opens How does it share food")

    static let sharedHere = LocalizedStringResource(
        "household.page.parts.title", defaultValue: "Shared on this device",
        comment: "Household page: the heading of one switch per shared part, for this device only")
    static let partsNote = LocalizedStringResource(
        "household.page.parts.note",
        defaultValue: "For this device only. Off hides that part here, and sends nothing of it from here.",
        comment: "Household page, under the switches of Shared on this device: what turning one off does")
    static let partRecipes = LocalizedStringResource(
        "household.page.parts.recipes", defaultValue: "Recipes",
        comment: "Household page, Shared on this device: the switch for recipes and their versions")
    static let partProducts = LocalizedStringResource(
        "household.page.parts.products", defaultValue: "Products and foods",
        comment: "Household page, Shared on this device: the switch for scanned products and foods made by hand")
    static let partGroceries = LocalizedStringResource(
        "household.page.parts.groceries", defaultValue: "Groceries",
        comment: "Household page, Shared on this device: the switch for the grocery list and the basics")
    static let partHomeGym = LocalizedStringResource(
        "household.page.parts.homeGym", defaultValue: "Home gym",
        comment: "Household page, Shared on this device: the switch for the home gym's equipment")
    static let partHouse = LocalizedStringResource(
        "household.page.parts.house", defaultValue: "The house",
        comment: "Household page, Shared on this device: the switch for the house, its plants and pets")

    static let whenClose = LocalizedStringResource(
        "household.page.close.title", defaultValue: "When you're close",
        comment: "Household page: the heading of the one switch for what this household's devices do when they are near each other; 'you' is everyone who lives there")
    static let catchUpInPerson = LocalizedStringResource(
        "household.page.close.catchUp", defaultValue: "Catch up in person",
        comment: "Household page, When you're close: the switch, for this device only; the household's devices swap what's new when they are near each other")
    static let catchUpInPersonDetail = LocalizedStringResource(
        "household.page.close.catchUp.detail", defaultValue: "Passes dishes and leftovers between your devices while Fernlet is open",
        comment: "Household page, under 'Catch up in person': what it does; 'your devices' are the devices of everyone who lives there")

    static let yourDevices = LocalizedStringResource(
        "household.page.devices.title", defaultValue: "Your devices",
        comment: "Household page: the heading of this person's own devices in the household, and the title of their page")
    static let addAnotherDevice = LocalizedStringResource(
        "household.page.devices.add", defaultValue: "Add another device",
        comment: "Household: button; adds this person's own iPad or second iPhone with codes")
    static let addSomeone = LocalizedStringResource(
        "household.page.addSomeone", defaultValue: "Add someone",
        comment: "Household page: button; adds a person who lives here, in person")
    static let leaveHousehold = LocalizedStringResource(
        "household.page.leave", defaultValue: "Leave household",
        comment: "Household: destructive button; opens Leave, which asks first")

    // MARK: - The lines at the top (`news`, `notes`)

    static let someone = LocalizedStringResource(
        "household.page.line.someone", defaultValue: "Someone",
        comment: "Household page, the new device line: stands for a person whose name this device never showed")

    /// "Rae added a new device for Sam".
    static func newDevice(adder: String, owner: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.line.newDevice", defaultValue: "\(adder) added a new device for \(owner)",
                                comment: "Household page, a line at the top until closed: who added a device, then whose it is, e.g. 'Rae added a new device for Sam'")
    }

    static let newDeviceAsk = LocalizedStringResource(
        "household.page.line.newDevice.ask", defaultValue: "If that surprises you, ask them.",
        comment: "Household page, under 'Rae added a new device for Sam': ask them in person")
    static let dateTitle = LocalizedStringResource(
        "household.page.line.date.title", defaultValue: "Check the date and time",
        comment: "Household page, a notice while things dated ahead of this device are waiting")
    static let dateLine = LocalizedStringResource(
        "household.page.line.date.line",
        defaultValue: "Some things here are dated ahead of this device and are waiting. If its date and time are wrong, set them in the Settings app. If they're right, there's nothing to do.",
        comment: "Household page, under 'Check the date and time'. 'the Settings app' is Apple's Settings app.")

    /// "Maple Street now shares the basics".
    static func nowSharesBasics(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.line.basics.title", defaultValue: "\(household) now shares the basics",
                                comment: "Household page, a line at the top until closed: someone changed how the household shares food to the basics; the household's name")
    }

    static let nowSharesBasicsLine = LocalizedStringResource(
        "household.page.line.basics.line", defaultValue: "New recipes, dishes and leftovers start just yours.",
        comment: "Household page, under 'Maple Street now shares the basics'")
}
