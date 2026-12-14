// HouseholdGymBoard.swift
// Fernlet
//
// The home gym as the screens read it (household step 3d): plain values, made by `FernletStore+HouseholdGym.swift` after a refresh,
// an edit or an act, and held by `HouseholdState`. With no household, with the home gym switched off on this device and in a decoy
// it is the empty board, and every screen of the Move tab is as it was before households.

import FernletDomainModel
import FernletHousehold
import Foundation

/// Why the household's list can't be changed here, where it can't.
nonisolated enum HouseholdGymHold: Equatable {
    /// The household is paused, or this device may not write at the moment.
    case paused
    /// The list hasn't been read from iCloud here yet: whether it is empty isn't known.
    case gettingReady
}

/// What today's plan uses and the home gym no longer has, after somebody else's change. Asked about once.
nonisolated struct HouseholdGymPlanQuestion: Equatable {
    /// The day of the plan, as the plan's own file names it.
    var dayKey: String
    /// What is gone and used, at least one, in a fixed order.
    var gone: [HouseholdGymThing]
    /// All of it is still there, only not as it was: another bar, or fewer pairs of a plate.
    var isStillThere = false
}

/// The place that was the household's, after this device left.
nonisolated struct HouseholdGymLeftNote: Equatable, Codable {
    /// The household's name then, `nil` for one without a name that may be shown.
    var household: String?
    /// The place.
    var place: UUID
    /// The equipment on its own list now ("the 5 things you had before").
    var things: Int
    /// The place had no list of its own and keeps a copy.
    var isCopy: Bool
    /// The person left by themselves ("You left Maple Street"), rather than being taken out or the household ending.
    var leftByChoice: Bool
}

/// Everything the place, plan and adding screens show of the home gym.
nonisolated struct HouseholdGymBoard: Equatable {
    /// Whether this device is in a household and its home gym is on here. Off: no switch, no card, no word of it.
    var isOn = false
    /// The household's name as it stands in a sentence, "Maple Street" or the word for one without a name.
    var household = ""
    /// The place this device uses the household's list for; `nil` with none, or where that place is gone.
    var place: UUID?
    /// Whether ``place`` has a list of its own to go back to. A place added from the household's card has none.
    var placeHasOwnList = true
    /// The household's list.
    var list = HouseholdGymList()
    /// Why it can't be changed here now; `nil` when it can.
    var hold: HouseholdGymHold?
    /// What somebody else put in since this was last seen, in a fixed order ("New here").
    var news: [HouseholdGymThing] = []
    /// The one notice shown on the list (never `.syncOff`, never `.gettingReady`). `.changesWaiting` counts the home gym's own.
    var notice: HouseholdNotice?
    /// What today's plan uses that is gone.
    var question: HouseholdGymPlanQuestion?
    /// The note on Your spaces after leaving. Shown with ``isOn`` false.
    var left: HouseholdGymLeftNote?

    /// Whether the equipment page of `id` has the switch: only one place per device can be the household's.
    func offersSwitch(for id: UUID) -> Bool { isOn && (place == nil || place == id) }

    /// Whether `id` uses the household's list here.
    func isHouseholds(_ id: UUID) -> Bool { isOn && place == id }

    /// Whether Add a location offers the household's gym: once its list has something, and no place is the household's yet.
    var offersCard: Bool { isOn && place == nil && !list.isEmpty }
}

/// What turning the switch on does with the place's own list.
enum HouseholdGymStart: Equatable {
    /// Use the household's list as it is ("Use it", "Start empty").
    case asItIs
    /// Put these in as well ("Put in mine", "Add 1 thing you have that it doesn't").
    case adding(HouseholdGymList)
}

/// What the screens ask the store to do. Inert in previews, tests and scenes.
struct HouseholdGymActions {
    /// This place becomes the household's on this device. `hasOwnList` is false for a place made from the household's card. The
    /// place must be among the saved ones already. Nothing of its own list changes.
    var turnOn: (_ place: UUID, _ hasOwnList: Bool, _ start: HouseholdGymStart) -> Void
    /// The place uses its own list again; one without gets a copy of the household's first.
    var turnOff: () -> Void
    /// Writes what the person changed: only the things that differ between the two, so that nobody else's change is undone.
    var save: (_ from: HouseholdGymList, _ to: HouseholdGymList) -> Void
    /// "New here" was closed.
    var closeNews: () -> Void
    /// "Update today's plan".
    var updatePlan: () -> Void
    /// "Leave it as it is".
    var keepPlan: () -> Void
    /// The note after leaving was closed.
    var closeLeft: () -> Void

    /// Does nothing.
    static let inert = HouseholdGymActions(turnOn: { _, _, _ in }, turnOff: {}, save: { _, _ in }, closeNews: {}, updatePlan: {},
                                           keepPlan: {}, closeLeft: {})
}
