// HouseholdPageCopy+Safety.swift
// Fernlet
//
// Blocking and reporting someone you live with (`bl1`, `rp1`, `rp2`, `rp3`) and Delete everything in a household
// (`del1`), verbatim (household spec section 15). Today's prompts take these words when the person lives with
// you; everywhere else they stay as they are.

import Foundation

nonisolated extension HouseholdPageCopy {
    // MARK: - Block (`bl1`)

    /// "Block Sam?".
    static func blockTitle(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.block.title", defaultValue: "Block \(name)?",
                                comment: "Block someone you live with: the prompt's title; their name")
    }

    /// "Blocking Sam hides their content from you and yours from them."
    static func blockLine(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.block.line", defaultValue: "Blocking \(name) hides their content from you and yours from them.",
                                comment: "Block someone you live with: what blocking does; their name")
    }

    /// "In Maple Street, what Sam put in stops showing on your devices, …".
    static func blockHousehold(_ name: String, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.block.household",
            defaultValue: "In \(household), what \(name) put in stops showing on your devices, and nothing new from you reaches \(name). \(name) keeps what was already shared. Lists the rest of you share may look different to each of you.",
            comment: "Block someone you live with: what it does in the household; the household's name, then their name three times")
    }

    /// "Sam isn't told."
    static func blockNotTold(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.block.notTold", defaultValue: "\(name) isn't told.",
                                comment: "Block someone you live with: they get no word of it; their name")
    }

    /// "Block, and leave Maple Street".
    static func blockAndLeave(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.block.andLeave", defaultValue: "Block, and leave \(household)",
                                comment: "Block someone you live with: destructive button; blocks them and leaves the household at once; the household's name")
    }

    // MARK: - Report (`rp1`, `rp2`, `rp3`)

    /// "Report Sam?".
    static func reportTitle(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.report.title", defaultValue: "Report \(name)?",
                                comment: "Report someone you live with: the prompt's title; their name")
    }

    /// "Reporting Sam blocks them, in Maple Street too, and flags what they shared on your device. …".
    static func reportLine(_ name: String, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.report.line",
            defaultValue: "Reporting \(name) blocks them, in \(household) too, and flags what they shared on your device. The report stays on your device.",
            comment: "Report someone you live with: what reporting does; their name, then the household's name")
    }

    static let reportNameTitle = LocalizedStringResource(
        "household.page.report.name.title", defaultValue: "Report this name?",
        comment: "Report the household's name: the prompt's title")
    static let reportNameLine = LocalizedStringResource(
        "household.page.report.name.line",
        defaultValue: "It shows as “Household” on this device from now on. The others still see it, and the report stays on your device.",
        comment: "Report the household's name: what reporting does. 'Household' in quotes is the word household.title (Spanish: Hogar).")

    /// "Sam is blocked on your devices. If something needs more than a report, you can email the developer."
    static func reportedLine(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.report.done",
            defaultValue: "\(name) is blocked on your devices. If something needs more than a report, you can email the developer.",
            comment: "After reporting someone you live with: their name. 'Email the developer' is the button under it.")
    }

    // MARK: - Delete everything (`del1`)

    /// "Stays with Maple Street".
    static func staysWith(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.delete.stays", defaultValue: "Stays with \(household)",
                                comment: "Delete everything, in a household: the heading of what stays with the others; the household's name")
    }

    static let withYourName = LocalizedStringResource(
        "household.page.delete.withName", defaultValue: "With your name",
        comment: "Delete everything, in a household: under what this person put in; it stays tagged with their name")
    static let deleteOthers = LocalizedStringResource(
        "household.page.delete.others", defaultValue: "Deleting yours doesn't change anything for the others.",
        comment: "Delete everything, in a household: the note under what stays")

    /// "On your iPad, the household stops until you share again there.": only with another device in.
    static func deleteOtherDevice(_ other: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.delete.otherDevice", defaultValue: "On your \(other), the household stops until you share again there.",
                                comment: "Delete everything, in a household, with another of the person's devices in: that device's word, e.g. 'On your iPad, …'")
    }
}
