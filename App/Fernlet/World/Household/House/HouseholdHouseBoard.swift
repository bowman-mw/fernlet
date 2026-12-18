// HouseholdHouseBoard.swift
// Fernlet
//
// The household's house as its screens read it (household step 4a): plain values, made by the store when the house opens and after
// a change made here, and what the screens ask the store to do. A snapshot: somebody else's change shows from the next opening, a
// change made here at once.
//
// Nothing here knows where anybody's home is: the house is the same room wherever each person's own home stands.

import FernletDomainModel
import FernletHousehold
import Foundation

/// Somebody drawn in the house: everyone who lives here, the person holding the device among them, nobody who is blocked.
nonisolated struct HouseholdHousePerson: Equatable, Sendable, Identifiable {
    /// Who.
    let member: HouseholdMemberID
    /// The companion's look; `nil` draws Sprout's own.
    var look: CompanionAppearance?
    /// Whether it is the person holding this device, drawn as on their own map.
    var isMe = false

    /// Who.
    var id: HouseholdMemberID { member }
}

/// A room's tile that step 4b fills in (Plants, Pets): what is in it, as the tile says it ("4 plants", "Biscuit and Mochi").
nonisolated struct HouseholdHouseTileEntry: Equatable, Sendable {
    /// The line under the tile's name, already in the person's words.
    var detail: String
}

/// Everything the house and Decorate show.
nonisolated struct HouseholdHouseBoard: Equatable, Sendable {
    /// The household's name as it stands in a sentence, "Maple Street" or the word for one without a name.
    var household = ""
    /// Everyone drawn, in the order they joined, blocked people already left out. At most ``HouseholdBounds/maxMembers`` are drawn.
    var people: [HouseholdHousePerson] = []
    /// The things in the room, laid out the same on every device.
    var room = HouseholdHouseRoom()
    /// Whether to draw the evening (lit windows, stars, the lamp's glow); `nil` follows the clock, lit at dusk and at night
    /// (`CompanionDayPhase`). Test scenes set it.
    var isEvening: Bool?
    /// The lines of the shopping list still to get; `nil` when Groceries is off on this device (no tile).
    var groceriesToGet: Int?
    /// The home gym's things; `nil` when the home gym is off on this device (no tile).
    var gymThings: Int?
    /// Step 4b's Plants tile; `nil` in 4a (no tile).
    var plants: HouseholdHouseTileEntry?
    /// Step 4b's Pets tile; `nil` in 4a (no tile).
    var pets: HouseholdHouseTileEntry?
    /// The household's pets as the room draws them (step 4b), in their rows' order; names play no part in the picture.
    var petLooks: [HouseholdPetLook] = []
    /// Whether the room may be changed here: false while the household is paused, before its rows have been read, or where this
    /// device may not write. Then Decorate shows no tile.
    var mayWrite = false
    /// The one notice shown over the tiles, if any (`.syncOff` shows nothing here).
    var notice: HouseholdNotice?
    /// This device's word, "iPhone" or "iPad", for the notices.
    var device = ""
}

/// What the house's screens ask the store to do. Inert in previews, tests and scenes.
struct HouseholdHouseActions {
    /// Writes what Decorate changed: only the difference between the room as it opened and as it was left, so that nobody else's
    /// change is undone. Called on Done, and on leaving Decorate any other way.
    var apply: (_ from: HouseholdHouseRoom, _ to: HouseholdHouseRoom) -> Void
    /// The Groceries tile: the shopping list.
    var openGroceries: () -> Void
    /// The Gym tile: the marked place's equipment, or the places when none is marked.
    var openGym: () -> Void
    /// The Plants tile (step 4b).
    var openPlants: () -> Void
    /// The Pets tile (step 4b).
    var openPets: () -> Void
    /// Manage: the household's page; `nil` where the house was opened from it.
    var openManage: (() -> Void)?

    /// Does nothing.
    static let inert = HouseholdHouseActions(apply: { _, _ in }, openGroceries: {}, openGym: {}, openPlants: {}, openPets: {})
}
