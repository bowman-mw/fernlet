// HouseholdCopy.swift
// Fernlet
//
// The household's words (household spec section 15, approved 2026-12-03), keyed in the app's catalog as the
// road trip's are (`RoadTripCopy`). This file holds the words the foundation itself draws: the Settings
// tile and the page's name. Each screen's own words go in an extension of this enum beside that screen. The
// Spanish for household is "hogar"; the catalog entries are added with every key at the end of step 2c.

import Foundation
import SwiftUI

/// The household's words.
nonisolated enum HouseholdCopy {
    /// The Settings tile, the page's name, the Back button of every page under it, and the household's name
    /// where none has arrived or this device reported it.
    static let title = LocalizedStringResource(
        "household.title", defaultValue: "Household",
        comment: "Household (people who live together share recipes, groceries and a house): the Settings tile, the page's title, and the Back button of its sub-pages. Spanish: Hogar.")
    /// The Settings tile's value while this device is in no household.
    static let notInOne = LocalizedStringResource(
        "household.tile.notInOne", defaultValue: "Not in one",
        comment: "Settings, the Household tile's value when this device is in no household (in one, the tile shows the household's name)")
}

extension HouseholdTitle {
    /// The household's name as a screen draws it: the chosen name as written, never looked up in the catalog.
    var label: Text {
        switch self {
        case .named(let name): Text(verbatim: name)
        case .household: Text(HouseholdCopy.title)
        }
    }
}
