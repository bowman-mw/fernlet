// HouseholdJoinCopy.swift
// Fernlet
//
// The joining screens' words (household spec section 15, approved 2026-12-03, "Asking in a hangout, and the
// yes", "When joining isn't possible" and "A new phone, or a lost one"), keyed `household.join.*` in the app's
// catalog as the road trip's are (`RoadTripCopy`). Every default value is the approved English verbatim, with the
// drawings' sample names (Maple Street, Mike, Rae, Sam, Mia, Cedar House) as interpolations. The few lines the
// drawings did not show (a basics household, an ask to one person, an ask into a household that already has
// people, nobody ticked) are marked NOT DRAWN and are built from the approved sentences. The Spanish for
// household is "hogar"; the catalog entries are added with every key at the end of step 2c.

import FernletDomainModel
import Foundation

/// The joining screens' words.
nonisolated enum HouseholdJoinCopy {
    /// Names joined for a sentence: "Rae and Sam", "Rae, Sam and Mia".
    static func names(_ names: [String]) -> String {
        names.formatted(.list(type: .and))
    }

    /// `resource` resolved to plain text, for a placeholder or a sentence built of parts.
    static func plain(_ resource: LocalizedStringResource) -> String {
        AddressedCopy.plain(resource)
    }

    // MARK: Shared answers

    static let ok = LocalizedStringResource(
        "household.join.ok", defaultValue: "OK",
        comment: "Household joining prompts: closes a prompt that only says something")
    static let cancel = LocalizedStringResource(
        "household.join.cancel", defaultValue: "Cancel",
        comment: "Household joining: closes the sheet or prompt; nothing is asked or changed")
    static let done = LocalizedStringResource(
        "household.join.done", defaultValue: "Done",
        comment: "Household joining: closes a sheet that has nothing left to decide")
    static let notNow = LocalizedStringResource(
        "household.join.notNow", defaultValue: "Not now",
        comment: "Household ask dialog: says no for now; the person asking sees only Not yet, never a no")
    static let join = LocalizedStringResource(
        "household.join.join", defaultValue: "Join",
        comment: "Household ask dialog: says yes; this device joins the household (Spanish: hogar)")
    static let later = LocalizedStringResource(
        "household.join.later", defaultValue: "Later",
        comment: "After joining a household: closes the dialog")
    static let next = LocalizedStringResource(
        "household.join.next", defaultValue: "Next",
        comment: "Adding someone to a household: goes on to the step for a new device of someone who lives there")
    /// "you", as one of the names in a list ("Rae, you and Sam").
    static let you = LocalizedStringResource(
        "household.join.you", defaultValue: "you",
        comment: "Household pictures: the person holding this device, as one name in a list such as 'Rae, you and Sam' (lower case; Spanish: tú)")

    // MARK: The hangout menu (`menu1`)

    static let startRow = LocalizedStringResource(
        "household.join.menu.start", defaultValue: "Start a household",
        comment: "The hangout's menu on Home: starts a household (people who live together) with people in this hangout")
    static let startRowDetail = LocalizedStringResource(
        "household.join.menu.start.detail", defaultValue: "For people who live together",
        comment: "The hangout's menu: the line under Start a household")

    /// "Add to Maple Street": the menu row once in a household, and the add sheet's title.
    static func addTo(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.addTo", defaultValue: "Add to \(household)",
                                comment: "The hangout's menu row and the sheet that adds someone to the household; the household's name, e.g. 'Add to Maple Street'")
    }

    // MARK: Start a household (`start`)

    static let startTitle = LocalizedStringResource(
        "household.join.start.title", defaultValue: "Start a household",
        comment: "Start a household sheet: its title")
    static let startLine = LocalizedStringResource(
        "household.join.start.line",
        defaultValue: "People you live with. Everyone joins in person and says yes on their own device.",
        comment: "Start a household sheet: who a household is for and how people join")
    static let nameLabel = LocalizedStringResource(
        "household.join.start.name", defaultValue: "Name",
        comment: "Start a household sheet: the label over the household's name field, and the field's placeholder")
    static let hereWithYouNow = LocalizedStringResource(
        "household.join.hereWithYouNow", defaultValue: "Here with you now",
        comment: "Starting or adding to a household: the label over the people in this hangout")
    static let howYouShareFood = LocalizedStringResource(
        "household.join.start.howYouShareFood", defaultValue: "How you share food",
        comment: "Start a household sheet: the label over the row that opens How does … share food?")
    static let whatItShares = LocalizedStringResource(
        "household.join.start.whatItShares", defaultValue: "What a household shares",
        comment: "Start a household sheet: the label over the three rows that say what is shared")
    static let keptInSync = LocalizedStringResource(
        "household.join.start.keptInSync", defaultValue: "Kept in sync",
        comment: "Start a household sheet: what a household keeps in sync through iCloud")
    static let keptInSyncDetail = LocalizedStringResource(
        "household.join.start.keptInSync.detail", defaultValue: "Recipes, products, groceries, home gym, the house",
        comment: "Start a household sheet: the line under Kept in sync")
    static let onlyTogether = LocalizedStringResource(
        "household.join.start.onlyTogether", defaultValue: "Only when you're together",
        comment: "Start a household sheet: what is shared only in person")
    static let onlyTogetherDetail = LocalizedStringResource(
        "household.join.start.onlyTogether.detail", defaultValue: "Today's meals, leftovers, walks",
        comment: "Start a household sheet: the line under Only when you're together")
    static let never = LocalizedStringResource(
        "household.join.start.never", defaultValue: "Never",
        comment: "Start a household sheet: what a household never shares")
    static let neverDetail = LocalizedStringResource(
        "household.join.start.never.detail", defaultValue: "What you ate, goals, workouts, Private",
        comment: "Start a household sheet: the line under Never; 'Private' is the name of the app's Private tab")
    static let syncedNote = LocalizedStringResource(
        "household.join.start.synced", defaultValue: "Synced through iCloud. Only the household can read it.",
        comment: "Start a household sheet: the note above the Ask button")
    /// NOT DRAWN: the Ask button while nobody is ticked (dimmed).
    static let askNobody = LocalizedStringResource(
        "household.join.askNobody", defaultValue: "Ask",
        comment: "Starting or adding to a household: the dimmed Ask button while nobody is ticked")

    /// "Ask Rae and Sam".
    static func ask(_ names: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.ask", defaultValue: "Ask \(names)",
                                comment: "Starting or adding to a household: asks the ticked people, each on their own device; their first names joined, e.g. 'Rae and Sam'")
    }

    // MARK: Relations

    static let friend = LocalizedStringResource(
        "household.join.relation.friend", defaultValue: "Friend",
        comment: "Starting or adding to a household: the line under a person in the hangout who is a friend")
    static let livesHere = LocalizedStringResource(
        "household.join.relation.livesHere", defaultValue: "Lives here",
        comment: "Adding to a household: the line under a person in the hangout who already lives in the household")
    static let newToThisDevice = LocalizedStringResource(
        "household.join.relation.newToThisDevice", defaultValue: "New to this device",
        comment: "Adding to a household: the line under a person in the hangout this device has not met before")

    // MARK: How you share food (`share`)

    static let mostMeals = LocalizedStringResource(
        "household.join.sharing.mostMeals", defaultValue: "We share most meals",
        comment: "How a household shares food: the first choice")
    static let mostMealsDetail = LocalizedStringResource(
        "household.join.sharing.mostMeals.detail", defaultValue: "Family, partners, anyone who cooks for each other",
        comment: "How a household shares food: who We share most meals is for")
    static let basics = LocalizedStringResource(
        "household.join.sharing.basics", defaultValue: "We share the basics",
        comment: "How a household shares food: the second choice")
    static let basicsDetail = LocalizedStringResource(
        "household.join.sharing.basics.detail", defaultValue: "Roommates: milk and oil for everyone, dinners your own",
        comment: "How a household shares food: who We share the basics is for")
    static let shareLine = LocalizedStringResource(
        "household.join.share.line", defaultValue: "It sets where new things start, for everyone here.",
        comment: "How does … share food? sheet: what the choice does")
    static let shareNote = LocalizedStringResource(
        "household.join.share.note", defaultValue: "Anyone can change it later, and everyone sees the change.",
        comment: "How does … share food? sheet: the note above Done")

    /// "How does Maple Street share food?".
    static func shareTitle(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.share.title", defaultValue: "How does \(household) share food?",
                                comment: "How a household shares food: the sheet's title, with the household's name")
    }

    // MARK: While they decide (`asked`)

    static let joined = LocalizedStringResource(
        "household.join.asked.joined", defaultValue: "Joined",
        comment: "While the people asked decide: this person said yes and is in")
    static let notYet = LocalizedStringResource(
        "household.join.asked.notYet", defaultValue: "Not yet",
        comment: "While the people asked decide: this person has not joined (a no is never shown)")
    /// NOT DRAWN: the note when adding to a household that already has people (no "starts with the first yes").
    static let askedNoteAdding = LocalizedStringResource(
        "household.join.asked.note.adding",
        defaultValue: "Each says yes on their own device. You can ask again any time you're together.",
        comment: "While the people asked decide, when adding to a household that already exists")

    /// "Asked Rae and Sam".
    static func askedTitle(_ names: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.asked.title", defaultValue: "Asked \(names)",
                                comment: "While the people asked decide: the title; their first names joined, e.g. 'Rae and Sam'")
    }

    /// "Each says yes on their own device. Maple Street starts with the first yes. You can ask again any time you're
    /// together."
    static func askedNoteStarting(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.join.asked.note",
            defaultValue: "Each says yes on their own device. \(household) starts with the first yes. You can ask again any time you're together.",
            comment: "While the people asked decide, when starting a household: the note; the household's name")
    }

    // MARK: Pictures

    /// "Rae, you and Sam in front of the house".
    static func inFrontOfTheHouse(_ names: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.picture.inFront", defaultValue: "\(names) in front of the house",
                                comment: "VoiceOver: a picture of the companions standing in front of the household's house; the names joined, 'you' among them, e.g. 'Rae, you and Sam'")
    }

    /// "Mike in the house".
    static func inTheHouse(_ names: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.picture.inside", defaultValue: "\(names) in the house",
                                comment: "VoiceOver: a picture of the companions inside the household's house; the names joined, e.g. 'Mike' or 'You and Mike'")
    }
}
