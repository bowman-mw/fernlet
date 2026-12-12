// HouseholdDeleteEverythingCard.swift
// Fernlet
//
// What Delete Everything's household card says (`del1`, "Stays with Maple Street"), read from the screens'
// model so the sheet never waits on the household: whether this device is in one, its name, the recipes and
// the versions and products this person put in (which stay with the household, with their name), and whether
// another device of theirs is in ("On your iPad, the household stops until you share again there").
//
// Recipe versions are counted from step 2d, which brings them; until then the second line counts products and
// hand-made foods.

import Foundation

/// Delete Everything's household card.
nonisolated struct HouseholdDeleteEverythingCard: Equatable, Sendable {
    /// The household's name, or "Household".
    let title: HouseholdTitle
    /// "Recipes you put in · 9".
    let recipesPutIn: Int
    /// "Versions and products · 17": recipe versions (from step 2d), products and hand-made foods.
    let versionsAndProductsPutIn: Int
    /// Whether another device of this person's is in.
    let hasAnotherOwnDeviceIn: Bool
    /// What that other device is, for "On your iPad"; `nil` with none.
    let anotherOwnDevice: HouseholdDeviceKind?
}

nonisolated extension HouseholdScreenModel {
    /// Whether this device is in a household: the card shows, and Delete Everything stops it first.
    var isInAHousehold: Bool { standing.isIn }

    /// Whether another device of this person's is in.
    var hasAnotherOwnDeviceIn: Bool { myDevices.contains { !$0.isThisDevice } }

    /// The card, or `nil` while this device is in no household.
    var deleteEverythingCard: HouseholdDeleteEverythingCard? {
        guard isInAHousehold else { return nil }
        return HouseholdDeleteEverythingCard(
            title: title, recipesPutIn: counts.recipesPutIn, versionsAndProductsPutIn: counts.productsPutIn,
            hasAnotherOwnDeviceIn: hasAnotherOwnDeviceIn,
            anotherOwnDevice: myDevices.first { !$0.isThisDevice }?.kind)
    }
}
