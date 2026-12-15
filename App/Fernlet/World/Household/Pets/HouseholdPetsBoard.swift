// HouseholdPetsBoard.swift
// Fernlet
//
// The household's plants and pets as their screens read them (household step 4b): plain values, made by the store when Plants or
// Pets opens and after a change made here, and what the screens ask the store to do. A snapshot: somebody else's change shows from
// the next opening, a change made here at once.
//
// Nothing here says who gave a plant a drink, added a pet or took one for a walk: the rows keep no author.

import FernletDomainModel
import FernletHousehold
import Foundation

/// How far a plant has grown, as its row says it. Display only: the sprite stays the same at every stage.
nonisolated enum HouseholdPlantStage: Equatable, Sendable, CaseIterable {
    /// No drink yet.
    case justPlanted
    /// One to four days with a drink (NEW words).
    case firstLeaf
    /// Five to nine (NEW words).
    case secondLeaf
    /// Ten to thirteen.
    case thirdLeaf
    /// Fourteen or more: about two weeks of drinks.
    case fullGrown
    /// A cactus, at any stage.
    case happyAsItIs

    /// The stage of `thing` after drinks on `drinks` days.
    static func of(_ thing: HouseholdHouseThing, drinks: Int) -> HouseholdPlantStage {
        if thing == .cactus { return .happyAsItIs }
        switch drinks {
        case ..<1: return .justPlanted
        case 1 ... 4: return .firstLeaf
        case 5 ... 9: return .secondLeaf
        case 10 ..< HouseholdBounds.plantGrownDrinks: return .thirdLeaf
        default: return .fullGrown
        }
    }
}

/// One plant on the windowsill: a plant standing in the house's room.
nonisolated struct HouseholdPlantEntry: Equatable, Sendable, Identifiable {
    /// The item of its house row.
    let id: HouseholdItemID
    /// What plant it is; its name is the thing's word ("Basil").
    var thing: HouseholdHouseThing
    /// How far it has grown.
    var stage: HouseholdPlantStage
    /// Whether it had a drink today, from anybody: then the drop shows instead of Water.
    var hadDrinkToday: Bool

    /// A plant.
    init(id: HouseholdItemID, thing: HouseholdHouseThing, stage: HouseholdPlantStage, hadDrinkToday: Bool) {
        self.id = id
        self.thing = thing
        self.stage = stage
        self.hadDrinkToday = hadDrinkToday
    }

    /// The plant as the desk reads it.
    init(_ plant: HouseholdPlant) {
        self.init(id: plant.id, thing: plant.thing, stage: .of(plant.thing, drinks: plant.drinks), hadDrinkToday: plant.hadDrinkToday)
    }
}

/// Everything Plants shows.
nonisolated struct HouseholdPlantsBoard: Equatable, Sendable {
    /// The household's name as it stands in a sentence, for Back.
    var household = ""
    /// This device's word, "iPhone" or "iPad", for the notices.
    var device = ""
    /// The plants standing in the room, in the room's order.
    var plants: [HouseholdPlantEntry] = []
    /// Whether a drink may be given here: false while paused, before the rows are read, or where this device may not write.
    var mayWrite = false
    /// The one notice over the plants, if any (`.syncOff` shows nothing here).
    var notice: HouseholdNotice?
    /// Everyone who lives here, as the house draws them: the first two stand under the windowsill.
    var people: [HouseholdHousePerson] = []

    /// Whether any plant had a drink today: the note under the rows says a drink a day counts, from anyone (`p2`).
    var someDrinkToday: Bool { plants.contains(where: \.hadDrinkToday) }
}

/// One pet, as its row and the room show it.
nonisolated struct HouseholdPetEntry: Equatable, Sendable, Identifiable {
    /// Its row's item.
    let id: HouseholdItemID
    /// How it looks, and its name.
    var look: HouseholdPetLook
    /// Whether somebody said it had a walk today ("Biscuit had a walk today"). Gone at midnight.
    var walkedToday: Bool
    /// Whether its name was reported on this device: then its kind's word shows instead of the name, everywhere.
    var isReported: Bool

    /// A pet.
    init(id: HouseholdItemID, look: HouseholdPetLook, walkedToday: Bool = false, isReported: Bool = false) {
        self.id = id
        self.look = look
        self.walkedToday = walkedToday
        self.isReported = isReported
    }

    /// The pet as the desk reads it.
    init(_ pet: HouseholdPet, isReported: Bool) {
        self.init(id: pet.id, look: pet.look, walkedToday: pet.walkedToday, isReported: isReported)
    }
}

/// The switch "Show when they've had a walk", on this device.
nonisolated enum HouseholdPetsWalkSwitch: Equatable, Sendable {
    /// Living alone in the household: nobody to tell, no switch (`z1`).
    case hidden
    /// No iCloud on this device: off, and it can't be turned on (`z2`).
    case needsICloud
    /// Off (at first, `l1`).
    case off
    /// On (`q1`).
    case on
}

/// Everything Pets shows.
nonisolated struct HouseholdPetsBoard: Equatable, Sendable {
    /// The household's name as it stands in a sentence, for Back and the remove prompt.
    var household = ""
    /// This device's word, "iPhone" or "iPad", for the notices.
    var device = ""
    /// The pets, at most ``HouseholdBounds/maxPets``, in their rows' order.
    var pets: [HouseholdPetEntry] = []
    /// The switch.
    var walkSwitch = HouseholdPetsWalkSwitch.hidden
    /// Whether no more pets fit: "Room for 6 pets" shows instead of Add a pet.
    var isFull = false
    /// Whether pets may be added or changed here: false while paused, before the rows are read, or where this device may not write.
    var mayWrite = false
    /// The one notice over the pets, if any (`.syncOff` shows nothing here).
    var notice: HouseholdNotice?
    /// The room the pets stand in (the house's).
    var room = HouseholdHouseRoom()
    /// Everyone drawn in the room, as the house draws them.
    var people: [HouseholdHousePerson] = []
    /// Whether to draw the room in the evening; `nil` follows the clock as the house does (leave nil in the store; scenes set it).
    var isEvening: Bool?
}

/// What Plants and Pets ask the store to do. Inert in previews, tests and scenes.
struct HouseholdPetsActions {
    /// Gives a plant its drink for today.
    var water: (HouseholdItemID) -> Void
    /// Adds a pet with this look.
    var add: (HouseholdPetLook) -> Void
    /// Changes a pet's look (and name).
    var change: (HouseholdItemID, HouseholdPetLook) -> Void
    /// Removes a pet, for everyone, after the prompt.
    var remove: (HouseholdItemID) -> Void
    /// Reports a pet's name on this device, for the reason given. Nothing is sent.
    var report: (HouseholdItemID, ReportReason) -> Void
    /// Turns this device's "Show when they've had a walk" on or off.
    var setWalkLine: (Bool) -> Void
    /// Plants' Decorate button, with no plants yet.
    var openDecorate: () -> Void

    /// Does nothing.
    static let inert = HouseholdPetsActions(water: { _ in }, add: { _ in }, change: { _, _ in }, remove: { _ in }, report: { _, _ in },
                                            setWalkLine: { _ in }, openDecorate: {})
}
