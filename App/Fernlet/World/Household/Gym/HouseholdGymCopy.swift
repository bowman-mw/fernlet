// HouseholdGymCopy.swift
// Fernlet
//
// The words of the home gym in a household (step 3d), approved by the owner on 2026-12-13 (`words_3d.txt`). A line marked NEW in
// its comment was not on the approved drawings. Lines the household page already has ("Maple Street is paused", "Update
// Fernlet") are that page's own (`HouseholdPageCopy`).

import Foundation

/// The home gym's words.
nonisolated enum HouseholdGymCopy {
    // MARK: - The switch on a place
    /// "This place is the household's"
    static let switchTitle = LocalizedStringResource(
        "household.gym.switch", defaultValue: "This place is the household's",
        comment: "Equipment page of a workout place, in a household: a switch. On, the place uses the household's shared equipment list")
    /// "Use household's list here. Yours is kept."
    static func switchOff(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.switch.off", defaultValue: "Use \(household)'s list here. Yours is kept.",
            comment: "Under the switch 'This place is the household's', when it is off; the household's name")
    }
    /// "household's list. Yours is kept for later."
    static func switchOn(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.switch.on", defaultValue: "\(household)'s list. Yours is kept for later.",
            comment: "Under the switch 'This place is the household's', when it is on; the household's name")
    }
    /// "household's list."
    static func switchOnAlone(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.switch.on.alone", defaultValue: "\(household)'s list.",
            comment: "Under the switch 'This place is the household's', when it is on and the place never had a list of its own. NEW, not on the approved drawings")
    }
    /// "Anyone here can change this list, and it changes for everyone."
    static let forEveryone = LocalizedStringResource(
        "household.gym.list.everyone", defaultValue: "Anyone here can change this list, and it changes for everyone.",
        comment: "Equipment page, under the switch, while the place uses the household's list")
    /// "Weights we have"
    static let weights = LocalizedStringResource(
        "household.gym.list.weights", defaultValue: "Weights we have",
        comment: "Equipment page: the title over the household's dumbbells, kettlebells, bar and plates (the person's own says 'Weights I have')")
    /// "Your plan, workouts and weights lifted stay yours. Only what's in the room is shared."
    static let onlyTheRoom = LocalizedStringResource(
        "household.gym.list.private", defaultValue: "Your plan, workouts and weights lifted stay yours. Only what's in the room is shared.",
        comment: "Equipment page, at the end of the household's list")

    // MARK: - Turning it on
    /// "Put your list in?"
    static let putInTitle = LocalizedStringResource(
        "household.gym.putIn", defaultValue: "Put your list in?",
        comment: "Title of the question when a place becomes the household's and the household's list is still empty")
    /// "household's home gym is empty. Put in what you ticked here: 5 things and 4 weights. Anyone here can change it after that."
    static func putInLine(_ household: String, amount: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.putIn.line",
            defaultValue: "\(household)'s home gym is empty. Put in what you ticked here: \(amount). Anyone here can change it after that.",
            comment: "Under 'Put your list in?': the household's name, then how much, e.g. '5 things and 4 weights'")
    }
    /// "Put in mine"
    static let putInMine = LocalizedStringResource(
        "household.gym.putIn.mine", defaultValue: "Put in mine",
        comment: "Button under 'Put your list in?': the person's own list goes into the household's")
    /// "Start empty"
    static let startEmpty = LocalizedStringResource(
        "household.gym.putIn.empty", defaultValue: "Start empty",
        comment: "Button under 'Put your list in?': the household's list stays empty for now")
    /// "Use household's list here?"
    static func useTitle(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.use", defaultValue: "Use \(household)'s list here?",
            comment: "Title of the question when a place becomes the household's and the household has a list; the household's name")
    }
    /// "It has 9 things and 7 weights."
    static func useHas(_ amount: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.use.has", defaultValue: "It has \(amount).",
            comment: "Under 'Use Maple Street's list here?', first sentence: how much is on the list, e.g. '9 things and 7 weights'")
    }
    /// "Your own list for this place stays saved on your devices, and nothing on it changes."
    static let useYoursStays = LocalizedStringResource(
        "household.gym.use.yours", defaultValue: "Your own list for this place stays saved on your devices, and nothing on it changes.",
        comment: "Under 'Use Maple Street's list here?', second sentence")
    /// "Use it"
    static let useIt = LocalizedStringResource(
        "household.gym.use.yes", defaultValue: "Use it",
        comment: "Button under 'Use Maple Street's list here?' (the list: feminine in Spanish)")
    /// "Add 1 thing you have that it doesn't"
    static func addMissing(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.use.add", defaultValue: "Add \(count) things you have that it doesn't",
            comment: "Tick box under 'Use Maple Street's list here?': puts what only the person's own list has into the household's. Needs plural forms.")
    }

    // MARK: - How much is on a list
    /// "5 things and 4 weights"
    static func amount(things: Int, weights: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.amount.both", defaultValue: "\(things) things and \(weights) weights",
            comment: "How much a list has: pieces of equipment, and dumbbells, kettlebells, bar and plate sizes. Inside other sentences. Needs plural forms.")
    }
    /// "5 things"
    static func amount(things: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.amount.things", defaultValue: "\(things) things",
            comment: "How much a list has, with no weights on it. Inside other sentences. Needs plural forms.")
    }
    /// "4 weights"
    static func amount(weights: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.amount.weights", defaultValue: "\(weights) weights",
            comment: "How much a list has, with weights alone on it. Inside other sentences. Needs plural forms.")
    }

    // MARK: - The card of Add a location
    /// "household's home gym"
    static func card(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.card", defaultValue: "\(household)'s home gym",
            comment: "Add a location: the first card, the household's shared home gym; the household's name")
    }
    /// "9 items, shared here"
    static func cardLine(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.card.line", defaultValue: "\(count) items, shared here",
            comment: "Add a location: under 'Maple Street's home gym', how many pieces of equipment it has. Needs plural forms.")
    }

    // MARK: - Turning it off
    /// "Use your own list here again?"
    static let ownTitle = LocalizedStringResource(
        "household.gym.own", defaultValue: "Use your own list here again?",
        comment: "Title of the question when a place stops being the household's")
    /// "place goes back to the 5 things and 4 weights you had. household's list stays as it is for the others."
    static func ownLine(_ place: String, things: Int, weights: Int, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.own.line.both",
            defaultValue: "\(place) goes back to the \(things) things and \(weights) weights you had. \(household)'s list stays as it is for the others.",
            comment: "Under 'Use your own list here again?': the place, the equipment and the weights on the person's own list, the household's name. Needs plural forms.")
    }
    /// The same without weights.
    static func ownLine(_ place: String, things: Int, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.own.line.things",
            defaultValue: "\(place) goes back to the \(things) things you had. \(household)'s list stays as it is for the others.",
            comment: "Under 'Use your own list here again?', with no weights on the person's own list. Needs plural forms.")
    }
    /// The same with weights alone.
    static func ownLine(_ place: String, weights: Int, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.own.line.weights",
            defaultValue: "\(place) goes back to the \(weights) weights you had. \(household)'s list stays as it is for the others.",
            comment: "Under 'Use your own list here again?', with weights alone on the person's own list. Needs plural forms.")
    }
    /// "Use mine"
    static let useMine = LocalizedStringResource(
        "household.gym.own.yes", defaultValue: "Use mine",
        comment: "Button under 'Use your own list here again?' (the list: feminine in Spanish)")
    /// "Keep household's"
    static func keepTheirs(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.own.no", defaultValue: "Keep \(household)'s",
            comment: "Button under 'Use your own list here again?': the place goes on with the household's list; the household's name")
    }
    /// "Stop using household's list here?"
    static func stopTitle(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.stop", defaultValue: "Stop using \(household)'s list here?",
            comment: "Title of the question when a place that never had a list of its own stops being the household's; the household's name")
    }
    /// "place never had a list of its own, so it keeps a copy of household's, yours to change."
    static func stopLine(_ place: String, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.stop.line",
            defaultValue: "\(place) never had a list of its own, so it keeps a copy of \(household)'s, yours to change.",
            comment: "Under 'Stop using Maple Street's list here?': the place, then the household's name")
    }
    /// "Keep a copy"
    static let keepCopy = LocalizedStringResource(
        "household.gym.stop.yes", defaultValue: "Keep a copy",
        comment: "Button under 'Stop using Maple Street's list here?'")
}
