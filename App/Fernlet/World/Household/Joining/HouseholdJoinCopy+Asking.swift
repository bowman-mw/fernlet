// HouseholdJoinCopy+Asking.swift
// Fernlet
//
// The words of the ask on the other device (`ask`, `joined`, `new3`), of adding one more (`add1`, `new1`,
// `new2`) and of the serious prompts (`e_in`, `e_full`, `e_acct`, `e_has`, `f_many`, `ipadadd`): household spec
// section 15, approved 2026-12-03, verbatim. Lines marked NOT DRAWN are built from the approved sentences for a
// case the drawings did not show.

import Foundation

nonisolated extension HouseholdJoinCopy {
    // MARK: The ask (`ask`)

    /// "Join Maple Street?".
    static func askTitle(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.ask.title", defaultValue: "Join \(household)?",
                                comment: "The ask on the asked person's device: the title, with the household's name")
    }

    /// "Mike asked you and Sam, here in person.".
    static func askedYouAnd(_ host: String, others: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.ask.askedYouAnd", defaultValue: "\(host) asked you and \(others), here in person.",
                                comment: "The ask: who asked (first name), then the others asked at the same time, names joined")
    }

    /// NOT DRAWN: "Mike asked you, here in person." when nobody else was asked.
    static func askedYou(_ host: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.ask.askedYou", defaultValue: "\(host) asked you, here in person.",
                                comment: "The ask, when this person is the only one asked: who asked (first name)")
    }

    /// "So far, Mike lives there.".
    static func soFarLives(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.ask.soFarLives", defaultValue: "So far, \(name) lives there.",
                                comment: "The ask: the one person who lives in the household so far (first name)")
    }

    /// NOT DRAWN: "So far, Mike and Rae live there." for two or more.
    static func soFarLive(_ names: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.ask.soFarLive", defaultValue: "So far, \(names) live there.",
                                comment: "The ask: the two or more people who live in the household so far, names joined")
    }

    static let theyShareMostMeals = LocalizedStringResource(
        "household.join.ask.mostMeals", defaultValue: "They share most meals.",
        comment: "The ask: how the household shares food (We share most meals)")
    /// NOT DRAWN: a basics household's line.
    static let theyShareTheBasics = LocalizedStringResource(
        "household.join.ask.basics", defaultValue: "They share the basics.",
        comment: "The ask: how the household shares food (We share the basics)")
    static let everyoneSeesYou = LocalizedStringResource(
        "household.join.ask.seen", defaultValue: "Everyone there sees your name and companion.",
        comment: "The ask: what the household sees of the person who joins")
    static let recipesStayYours = LocalizedStringResource(
        "household.join.ask.recipes", defaultValue: "Your recipes stay yours. You choose which ones to put in.",
        comment: "The ask: joining shares nothing; 'put in' = share into the household (Spanish: compartir)")
    static let nobodySeesWhatYouEat = LocalizedStringResource(
        "household.join.ask.private", defaultValue: "Nobody sees what you eat or how much.",
        comment: "The ask: what is never shared")
    static let leaveAnyTime = LocalizedStringResource(
        "household.join.ask.leave", defaultValue: "You can leave any time, and nobody is told.",
        comment: "The ask: leaving is quiet")

    // MARK: After the yes (`joined`)

    static let nothingSharedYet = LocalizedStringResource(
        "household.join.joined.line", defaultValue: "Nothing of yours has been shared yet.",
        comment: "After joining a household: joining shared nothing")

    /// "You're in Maple Street".
    static func joinedTitle(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.joined.title", defaultValue: "You're in \(household)",
                                comment: "After joining a household: the title, with the household's name")
    }

    /// "Open Maple Street".
    static func open(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.open", defaultValue: "Open \(household)",
                                comment: "After joining a household: opens the household's page; the household's name")
    }

    // MARK: Adding one more (`add1`, `new1`)

    static let addLine = LocalizedStringResource(
        "household.join.add.line", defaultValue: "Anyone who lives here can add someone, in person. Up to 8 people.",
        comment: "Add to … sheet: who can add and how many a household holds (8 is the fixed limit)")
    static let whoIsThis = LocalizedStringResource(
        "household.join.add.whoIsThis", defaultValue: "Who is this?",
        comment: "Add to … sheet: the label over the two choices, for a person this device has not met before")
    static let someoneNew = LocalizedStringResource(
        "household.join.add.someoneNew", defaultValue: "Someone new here",
        comment: "Add to … sheet: the person is new to the household")
    static let theyGetAPlace = LocalizedStringResource(
        "household.join.add.someoneNew.they", defaultValue: "They get a place in the household",
        comment: "Add to … sheet: the line under Someone new here, for a person this device has not met before")
    static let aNewDevice = LocalizedStringResource(
        "household.join.add.newDevice", defaultValue: "A person who lives here, on a new device",
        comment: "Add to … sheet: the person already lives in the household and this is a new device of theirs")
    static let keepsTheirName = LocalizedStringResource(
        "household.join.add.newDevice.detail", defaultValue: "Keeps their name, tag and recipes",
        comment: "Add to … sheet: the line under A person who lives here, on a new device")

    /// "Who is Mia?".
    static func whoIs(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.add.whoIs", defaultValue: "Who is \(name)?",
                                comment: "Add to … sheet: the label over the two choices; the person's first name")
    }

    /// "Mia gets a place in the household".
    static func getsAPlace(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.add.someoneNew.named", defaultValue: "\(name) gets a place in the household",
                                comment: "Add to … sheet: the line under Someone new here; the person's first name")
    }

    /// "Mia is asked first, and sees who lives here.".
    static func askedFirst(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.add.note", defaultValue: "\(name) is asked first, and sees who lives here.",
                                comment: "Add to … sheet: the note above the Ask button; the person's first name")
    }

    /// NOT DRAWN: "Mia and Lee are asked first, and see who lives here." for two or more ticked.
    static func askedFirstPlural(_ names: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.add.note.plural", defaultValue: "\(names) are asked first, and see who lives here.",
                                comment: "Add to … sheet: the note above the Ask button when two or more are ticked; their first names joined")
    }

    // MARK: A new device for someone who lives here (`new2`)

    /// "A new device for Sam".
    static func newDeviceTitle(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.newDevice.title", defaultValue: "A new device for \(name)",
                                comment: "A new device for someone who lives in the household: the sheet's title; their first name")
    }

    /// "Sam keeps the same name, tag and recipes.".
    static func keepsTheSame(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.newDevice.keeps", defaultValue: "\(name) keeps the same name, tag and recipes.",
                                comment: "A new device for someone who lives here: what stays the same; their first name")
    }

    /// "Sam's other devices leave Maple Street, lost ones too.".
    static func otherDevicesLeave(_ name: String, household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.newDevice.othersLeave",
                                defaultValue: "\(name)'s other devices leave \(household), lost ones too.",
                                comment: "A new device for someone who lives here: their first name, then the household's name")
    }

    /// "Everyone sees: “Rae added a new device for Sam”.".
    static func everyoneSeesAdded(_ adder: String, for name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.newDevice.everyoneSees",
                                defaultValue: "Everyone sees: “\(adder) added a new device for \(name)”.",
                                comment: "A new device for someone who lives here: the line everyone sees; who adds it (first name), then whose device it is")
    }

    /// "Does Sam still have one that's in?".
    static func stillHasOne(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.newDevice.stillHas", defaultValue: "Does \(name) still have one that's in?",
                                comment: "A new device for someone who lives here: the notice's question; their first name")
    }

    /// "Then Sam can add this one from it, and both stay in. On it: Settings, Household, Add another device.".
    static func addFromIt(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.join.newDevice.stillHas.detail",
            defaultValue: "Then \(name) can add this one from it, and both stay in. On it: Settings, Household, Add another device.",
            comment: "A new device for someone who lives here: the notice's answer; their first name. Settings, Household, Add another device name the app's screens")
    }

    /// "Only do this with Sam here.".
    static func onlyWithThemHere(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.newDevice.onlyHere", defaultValue: "Only do this with \(name) here.",
                                comment: "A new device for someone who lives here: the note above Cancel and Ask; their first name")
    }

    // MARK: On the new device (`new3`)

    static let yoursToChangeAgain = LocalizedStringResource(
        "household.join.rejoin.recipes", defaultValue: "Your recipes there are yours to change again.",
        comment: "Back to … ? dialog on a person's new device: their recipes in the household")
    static let otherDeviceLeaves = LocalizedStringResource(
        "household.join.rejoin.othersLeave", defaultValue: "Any other device of yours leaves.",
        comment: "Back to … ? dialog: the person's other devices leave the household")

    /// "Back to Maple Street?".
    static func backTo(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.rejoin.title", defaultValue: "Back to \(household)?",
                                comment: "The ask on a person's new device: the title, with the household's name")
    }

    /// "Rae is adding this device as Sam's.".
    static func addingAs(_ host: String, person: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.rejoin.line", defaultValue: "\(host) is adding this device as \(person)'s.",
                                comment: "Back to … ? dialog: who adds this device (first name), then whose it becomes (first name)")
    }

    /// "Everyone sees that Rae added it.".
    static func everyoneSeesThat(_ host: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.rejoin.everyoneSees", defaultValue: "Everyone sees that \(host) added it.",
                                comment: "Back to … ? dialog: who added the device (first name)")
    }

    /// "Join as Sam".
    static func joinAs(_ person: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.rejoin.join", defaultValue: "Join as \(person)",
                                comment: "Back to … ? dialog: joins as the person who lives there; their first name")
    }
}
