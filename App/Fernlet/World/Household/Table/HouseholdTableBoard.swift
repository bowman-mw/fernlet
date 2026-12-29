// HouseholdTableBoard.swift
// Fernlet
//
// What the table's page, the card on Food, the card that asks, the sheet for amounts and the line on the logged strip read of
// a household's shared table (step 3b), as one plain value kept in `HouseholdState.table`: the dishes, the people to draw, and
// the words a sentence needs (the household's name, "iPhone", "iPad"). Made again after every refresh, catch-up and act, never
// while a view draws. EMPTY with no household, in a decoy, while the household is paused, and where Fernlet doesn't catch up in
// person: every screen is then exactly today's.
//
// Nothing here says who else had some, or who is home: the picture always has everybody in it.

import FernletDomainModel
import FernletHousehold
import FernletLook
import Foundation

/// Somebody at the table, or the cook of a dish.
nonisolated struct HouseholdTablePerson: Equatable, Sendable, Identifiable {
    /// Who.
    let member: HouseholdMemberID
    /// The name as this device shows it: `nil` until it has arrived, and for one that was reported.
    var name: String?
    /// The companion's look; `nil` draws Sprout's own.
    var look: CompanionAppearance?
    /// Whether it is the person holding this device.
    var isMe = false

    /// Who.
    var id: HouseholdMemberID { member }
}

/// Why dishes don't pass from this device, as the line on the strip says it.
nonisolated enum HouseholdTableLineNotice: Equatable, Sendable {
    /// Catch up in person is off here.
    case switchIsOff
    /// iOS doesn't let Fernlet use the local network.
    case localNetworkIsOff
}

/// The one notice on the table's page.
nonisolated enum HouseholdTableNotice: Equatable, Sendable {
    /// Catch up in person is off here.
    case switchIsOff
    /// iOS doesn't let Fernlet use the local network.
    case localNetworkIsOff
    /// Wi-Fi is switched off.
    case wifiIsOff
    /// A device of this person's was close three times, and it didn't work out.
    case cantCatchUp(String)
}

/// The line about the table on the logged strip, on All done and on the finished-cook card: where the dish stands, and what a
/// tap does about it. Its words are ``HouseholdTableWording``'s.
nonisolated struct HouseholdTableLine: Equatable, Sendable {
    /// The meal the dish was cooked or logged as: it says which dish it is.
    let mealID: UUID
    /// Whether the dish is on the table.
    var isOn: Bool
    /// The meal that was logged of it: "Just your dinner". `nil` where nothing was: "Just yours".
    var meal: MealType?
    /// Whether the table can't take it: the recipe is too long. There is nothing to tap then.
    var isTooLong = false
}

/// A dish that was cooked and not logged: what the strip after Not now is about.
nonisolated struct HouseholdTableNotNow: Equatable, Sendable {
    /// The meal it was cooked as.
    let mealID: UUID
    /// Its name.
    let dish: String
    /// Its picture, by the recipe book's rule (`RecipeTileModel.icon(for:foods:)`).
    let icon: DishArt.Icon
}

/// The household's table as the screens read it.
nonisolated struct HouseholdTableBoard: Equatable, Sendable {
    /// The dishes.
    var table = HouseholdTable()
    /// Whether there is a table at all: in a household, not paused, not in a decoy, and dishes can pass.
    var isOn = false
    /// The household's name as a sentence says it.
    var household = ""
    /// Everyone who lives here, to draw at the table, in the order they sit: the same on every device. Never anybody who is blocked.
    var people: [HouseholdTablePerson] = []
    /// Cooks of dishes that are still here who don't live here any more: for the name under their dish.
    var formerCooks: [HouseholdTablePerson] = []
    /// This device's word in a sentence ("iPhone").
    var device = ""
    /// How the household shares food: what an empty table says.
    var sharing = HouseholdSharing.mostMeals
    /// Why a dish stays on this device, for the line on the strip.
    var lineNotice: HouseholdTableLineNotice?
    /// The one notice on the page.
    var notice: HouseholdTableNotice?
    /// Whether the card that asks is up: there is something to ask, and what the person's other devices know was read.
    var isAsking = false
    /// Who the card says is here, in the order they came: an iPhone of theirs is close. Empty says only what is on the table.
    var hereNames: [String] = []
    /// The word for another device of the person's that may ask too, because iCloud sync is off here ("iPad"); `nil` otherwise.
    var alsoAsking: String?

    /// The person a dish is from.
    func cook(_ dish: HouseholdTableDish) -> HouseholdTablePerson? {
        people.first { $0.member == dish.cook } ?? formerCooks.first { $0.member == dish.cook }
    }

    /// Whether the card on Food shows: while there is a dish.
    var showsCard: Bool { isOn && !table.dishes.isEmpty }
    /// How many dishes the household page's row says, 0 being a row without a number; nil: no row. Somebody alone has none while
    /// there is nothing here: alone, nothing goes on the table (owner, 2026-12-14).
    var rowCount: Int? { isOn && (table.othersAreIn || !table.dishes.isEmpty || !table.cleared.isEmpty) ? table.dishes.count : nil }
    /// Whether the card that asks shows.
    var showsAsk: Bool { isOn && isAsking && !table.toAsk.isEmpty }
    /// Whether the person has a dish of their own on it.
    var hasOwnDish: Bool { isOn && table.dishes.contains(where: \.isMine) }
}

/// Some of one dish, as the sheet leaves it.
nonisolated struct HouseholdTableHelping: Equatable, Sendable {
    /// Which dish.
    let key: HouseholdDishKey
    /// How much.
    let amount: LoggedAmount
    /// The meal it goes in as.
    let meal: MealType
    /// When it was had: when it was cooked, or now.
    let time: Date
}
