// HouseholdPageCopy+People.swift
// Fernlet
//
// The words of one person's page (`person`), the household's name (`name`) and Your devices (`devices`,
// `rmdev`), verbatim (household spec section 15).

import Foundation

nonisolated extension HouseholdPageCopy {
    // MARK: - One person (`person`)

    static let ifSomethingChanges = LocalizedStringResource(
        "household.page.person.changes", defaultValue: "If something changes",
        comment: "Household, one person's page: the heading of adding their new device and taking them out")

    /// "Add Sam's new device".
    static func addNewDevice(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.person.newDevice", defaultValue: "Add \(name)'s new device",
                                comment: "Household, one person's page: button; adds their new or replaced phone, in person; their name")
    }

    static let addNewDeviceDetail = LocalizedStringResource(
        "household.page.person.newDevice.detail", defaultValue: "A new phone, or one that was lost",
        comment: "Household, one person's page: under 'Add Sam's new device'")

    /// "Take Sam out".
    static func takeOut(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.person.takeOut", defaultValue: "Take \(name) out",
                                comment: "Household: destructive button; takes this person out of the household (for someone who has moved away); their name")
    }

    /// "Last caught up is when your device last met one of Sam's. It says nothing about when Sam uses Fernlet."
    static func caughtUpNote(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.person.caughtUpNote",
            defaultValue: "Last caught up is when your device last met one of \(name)'s. It says nothing about when \(name) uses Fernlet.",
            comment: "Household, one person's page: what 'Last caught up' means; their name twice")
    }

    static let safety = LocalizedStringResource(
        "household.page.person.safety", defaultValue: "Safety",
        comment: "Household, one person's page: the heading of Report and Block")

    /// "Report Sam".
    static func report(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.person.report", defaultValue: "Report \(name)",
                                comment: "Household, one person's page: destructive button; reports this person; their name")
    }

    /// "Block Sam".
    static func block(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.person.block", defaultValue: "Block \(name)",
                                comment: "Household, one person's page: destructive button; blocks this person; their name")
    }

    // MARK: - The household's name (`name`)

    static let nameTitle = LocalizedStringResource(
        "household.page.name.title", defaultValue: "Household name",
        comment: "Household: the title of the sheet that changes the household's name")
    static let nameNote = LocalizedStringResource(
        "household.page.name.note", defaultValue: "Anyone here can change it, and everyone sees the new name.",
        comment: "Household name sheet: under the name field")
    static let reportName = LocalizedStringResource(
        "household.page.name.report", defaultValue: "Report this name",
        comment: "Household name sheet: destructive button; reports the household's name, which then shows as Household on this device")

    // MARK: - Your devices (`devices`)

    static let notOpenedYet = LocalizedStringResource(
        "household.page.devices.notOpened", defaultValue: "Not opened yet",
        comment: "Household, Your devices: under a device that hasn't opened the household")

    /// "The iPad hasn't opened the household".
    static func notOpenedTitle(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.devices.notOpened.title", defaultValue: "The \(device) hasn't opened the household",
                                comment: "Household, Your devices: notice about one of your devices that hasn't opened the household; the device's word, e.g. 'The iPad'")
    }

    static let notOpenedLine = LocalizedStringResource(
        "household.page.devices.notOpened.line", defaultValue: "If it missed the last code, show it again.",
        comment: "Household, Your devices: under 'The iPad hasn't opened the household'; the codes the two devices show each other")
    static let showTheCode = LocalizedStringResource(
        "household.page.devices.showCode", defaultValue: "Show the code",
        comment: "Household, Your devices: button; shows the last code again for a device that hasn't opened the household")
    static let devicesNote = LocalizedStringResource(
        "household.page.devices.note", defaultValue: "Up to three devices. They share one place in the household.",
        comment: "Household, Your devices: under the list; a person's devices take one of the household's 8 places")
    static let removeThisDevice = LocalizedStringResource(
        "household.page.devices.removeThis", defaultValue: "Remove this device",
        comment: "Household, Your devices: destructive button; this device leaves the household and the person stays in on their other device")

    /// "You can remove this iPhone once the iPad has opened the household."
    static func removeLater(_ device: String, other: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.devices.removeLater", defaultValue: "You can remove this \(device) once the \(other) has opened the household.",
            comment: "Household, Your devices: why Remove this device is off; this device's word, then the other device's, e.g. 'You can remove this iPhone once the iPad has opened the household.'")
    }

    // MARK: - Remove this device (`rmdev`)

    /// "Remove this iPad?".
    static func removeTitle(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.remove.title", defaultValue: "Remove this \(device)?",
                                comment: "Household, Remove this device: the prompt's title; this device's word, e.g. 'Remove this iPad?'")
    }

    /// "Maple Street stays on your iPhone. This iPad forgets it, and nothing of yours leaves the household."
    static func removeLine(_ device: String, other: String, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.remove.line",
            defaultValue: "\(household) stays on your \(other). This \(device) forgets it, and nothing of yours leaves the household.",
            comment: "Household, Remove this device: the household's name, the person's other device, then this device's word, e.g. 'Maple Street stays on your iPhone. This iPad forgets it, …'")
    }

    /// "First open Maple Street on your iPhone and check it's there."
    static func removeFirst(_ household: String, other: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.remove.first", defaultValue: "First open \(household) on your \(other) and check it's there.",
                                comment: "Household, Remove this device: the household's name, then the person's other device, e.g. 'First open Maple Street on your iPhone and check it's there.'")
    }

    /// "Remove this iPad".
    static func removeButton(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.remove.button", defaultValue: "Remove this \(device)",
                                comment: "Household, Remove this device: destructive button; this device's word, e.g. 'Remove this iPad'")
    }

    static let keepIt = LocalizedStringResource(
        "household.page.remove.keep", defaultValue: "Keep it",
        comment: "Household, Remove this device: closes the prompt; nothing changes")
}
