// HouseholdHouseCopy.swift
// Fernlet
//
// The words of the household's house (step 4a), approved by the owner on 2026-12-14 (`words_4a.txt`). A line marked NEW in its
// comment was not on the approved drawings. Words other screens already have ("Groceries", "The house", "Manage", "Undo", "Done")
// keep those screens' keys, so they read the same everywhere.

import FernletDomainModel
import FernletHousehold
import Foundation

/// The house's words.
nonisolated enum HouseholdHouseCopy {
    // MARK: - Inside

    /// "The house, with everyone who lives here": the room, to VoiceOver (the household page's picture says the same).
    static let picture = HouseholdPageCopy.housePicture
    /// "Everyone is always drawn here, wherever they are."
    static let note = LocalizedStringResource(
        "household.house.note", defaultValue: "Everyone is always drawn here, wherever they are.",
        comment: "The household's house, under the room's tiles: the room always shows everyone who lives here, never who is home")
    /// "Groceries"
    static let groceries = HouseholdPageCopy.partGroceries
    /// "6 to get"
    static func toGet(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.house.tile.groceries.toGet", defaultValue: "\(count) to get",
            comment: "The household's house, the Groceries tile: how many lines of the shopping list are still to get. Needs plural forms.")
    }
    /// "Gym"
    static let gym = LocalizedStringResource(
        "household.house.tile.gym", defaultValue: "Gym",
        comment: "The household's house: the tile of the home gym; opens its equipment")
    /// "9 things"
    static func things(_ count: Int) -> LocalizedStringResource { HouseholdGymCopy.amount(things: count) }
    /// "Plants"
    static let plants = LocalizedStringResource(
        "household.house.tile.plants", defaultValue: "Plants",
        comment: "The household's house: the tile of the plants (and, in Decorate, the chip of the plants)")
    /// "Pets"
    static let pets = LocalizedStringResource(
        "household.house.tile.pets", defaultValue: "Pets",
        comment: "The household's house: the tile of the household's pets")
    /// "Decorate"
    static let decorate = LocalizedStringResource(
        "household.house.decorate", defaultValue: "Decorate",
        comment: "The household's house: the tile, and the title of the page, where the room's furniture and plants are put and moved")

    // MARK: - Decorate

    /// "Tap a thing, then the room. Anyone can move it."
    static let decorateNote = LocalizedStringResource(
        "household.house.decorate.note", defaultValue: "Tap a thing, then the room. Anyone can move it.",
        comment: "Decorate, over the things to put in: how to put one in the room; anyone in the household can move it")
    /// "All"
    static let all = LocalizedStringResource("All")
    /// "Seats"
    static let seats = LocalizedStringResource(
        "household.house.chip.seats", defaultValue: "Seats", comment: "Decorate: the chip of the sofa and the bench")
    /// "Lights"
    static let lights = LocalizedStringResource(
        "household.house.chip.lights", defaultValue: "Lights", comment: "Decorate: the chip of the lamp")
    /// "Walls"
    static let walls = LocalizedStringResource(
        "household.house.chip.walls", defaultValue: "Walls", comment: "Decorate: the chip of what hangs on the wall (a picture, a shelf)")
    /// "Tap a spot in the room to move it."
    static let moveHint = LocalizedStringResource(
        "household.house.picked.hint", defaultValue: "Tap a spot in the room to move it.",
        comment: "Decorate, under the name of the thing picked in the room")
    /// "Take it out"
    static let takeOut = LocalizedStringResource(
        "household.house.picked.takeOut", defaultValue: "Take it out",
        comment: "Decorate: a button (and a VoiceOver action) that takes the picked thing out of the room")
    /// "The room is full"
    static let fullTitle = LocalizedStringResource(
        "household.house.full.title", defaultValue: "The room is full", comment: "Decorate: a notice when the room has 24 things")
    /// "Take something out to make space. 24 things fit."
    static let fullLine = LocalizedStringResource(
        "household.house.full.line", defaultValue: "Take something out to make space. 24 things fit.",
        comment: "Decorate, under 'The room is full'")
    /// "Undo"
    static let undo = LocalizedStringResource("Undo")
    /// "Done"
    static let done = LocalizedStringResource("Done")

    /// A thing's name.
    static func name(_ thing: HouseholdHouseThing) -> LocalizedStringResource {
        switch thing {
        case .sofa: LocalizedStringResource("household.house.thing.sofa", defaultValue: "Sofa", comment: "Decorate: a sofa")
        case .bench: LocalizedStringResource("household.house.thing.bench", defaultValue: "Bench", comment: "Decorate: a bench to sit on. NEW, not on the approved word list")
        case .lamp: LocalizedStringResource("household.house.thing.lamp", defaultValue: "Lamp", comment: "Decorate: a floor lamp")
        case .rug: LocalizedStringResource("household.house.thing.rug", defaultValue: "Rug", comment: "Decorate: a rug")
        case .picture: LocalizedStringResource("household.house.thing.picture", defaultValue: "Picture", comment: "Decorate: a framed picture on the wall")
        case .shelf: LocalizedStringResource("household.house.thing.shelf", defaultValue: "Shelf", comment: "Decorate: a shelf of books on the wall")
        case .basil: LocalizedStringResource("household.house.thing.basil", defaultValue: "Basil", comment: "Decorate: a pot of basil. NEW, not on the approved word list")
        case .monstera: LocalizedStringResource("household.house.thing.monstera", defaultValue: "Monstera", comment: "Decorate: a monstera, a house plant")
        case .cactus: LocalizedStringResource("household.house.thing.cactus", defaultValue: "Cactus", comment: "Decorate: a cactus in a pot")
        case .daisy: LocalizedStringResource("household.house.thing.daisy", defaultValue: "Daisy", comment: "Decorate: a daisy in a pot")
        case .sprig: LocalizedStringResource("household.house.thing.sprig", defaultValue: "Sprig", comment: "Decorate: a sprig, the smallest plant")
        }
    }

    // MARK: - Spots, to VoiceOver (NEW)

    /// Where a column is: "left", "middle", "right".
    static func side(of spot: HouseholdHouseSpot) -> LocalizedStringResource {
        // The wall has two spots, between the windows: the left one and the right one.
        let column = spot.isWall ? (spot.col == HouseholdHouseSpot.wallColumns.lowerBound ? 0 : HouseholdHouseSpot.columns - 1) : spot.col
        return switch column {
        case ..<3: LocalizedStringResource("household.house.spot.left", defaultValue: "left", comment: "VoiceOver, Decorate: a spot on the left of the room. NEW")
        case 3 ... 4: LocalizedStringResource("household.house.spot.centre", defaultValue: "middle", comment: "VoiceOver, Decorate: a spot in the middle of the room, from left to right. NEW")
        default: LocalizedStringResource("household.house.spot.right", defaultValue: "right", comment: "VoiceOver, Decorate: a spot on the right of the room. NEW")
        }
    }

    /// How deep a row is: "on the wall", "back", "middle", "front".
    static func depth(of spot: HouseholdHouseSpot) -> LocalizedStringResource {
        switch spot.row {
        case 0: LocalizedStringResource("household.house.spot.wall", defaultValue: "on the wall", comment: "VoiceOver, Decorate: a spot on the room's wall. NEW")
        case 1: LocalizedStringResource("household.house.spot.back", defaultValue: "back", comment: "VoiceOver, Decorate: a spot at the back of the room's floor. NEW")
        case 2: LocalizedStringResource("household.house.spot.middle", defaultValue: "middle", comment: "VoiceOver, Decorate: a spot in the middle of the room's floor, from back to front. NEW")
        default: LocalizedStringResource("household.house.spot.front", defaultValue: "front", comment: "VoiceOver, Decorate: a spot at the front of the room's floor. NEW")
        }
    }

    /// A free spot, to VoiceOver: "left, back".
    static func spot(_ spot: HouseholdHouseSpot) -> LocalizedStringResource {
        let side = AddressedCopy.plain(side(of: spot)), depth = AddressedCopy.plain(depth(of: spot))
        return LocalizedStringResource(
            "household.house.spot", defaultValue: "\(side), \(depth)",
            comment: "VoiceOver, Decorate: a free spot of the room; where it is from left to right, then from the wall to the front. NEW")
    }

    /// A thing in the room, to VoiceOver: "Sofa, left, front".
    static func piece(_ piece: HouseholdHousePiece) -> LocalizedStringResource {
        let name = AddressedCopy.plain(name(piece.thing)), side = AddressedCopy.plain(side(of: piece.spot)), depth = AddressedCopy.plain(depth(of: piece.spot))
        return LocalizedStringResource(
            "household.house.piece", defaultValue: "\(name), \(side), \(depth)",
            comment: "VoiceOver, Decorate: a thing in the room; its name, where it is from left to right, then from the wall to the front. NEW")
    }

    /// "Move left"
    static let moveLeft = LocalizedStringResource(
        "household.house.move.left", defaultValue: "Move left", comment: "VoiceOver action, Decorate: moves the thing one free spot to the left. NEW")
    /// "Move right"
    static let moveRight = LocalizedStringResource(
        "household.house.move.right", defaultValue: "Move right", comment: "VoiceOver action, Decorate: moves the thing one free spot to the right. NEW")
    /// "Move back"
    static let moveBack = LocalizedStringResource(
        "household.house.move.back", defaultValue: "Move back", comment: "VoiceOver action, Decorate: moves the thing one free spot towards the wall. NEW")
    /// "Move to the front"
    static let moveFront = LocalizedStringResource(
        "household.house.move.front", defaultValue: "Move to the front", comment: "VoiceOver action, Decorate: moves the thing one free spot towards the front. NEW")

    // MARK: - The way in (for the map, the blue button's card and the household page)

    /// "Home. Come in?"
    static let comeIn = LocalizedStringResource(
        "household.house.comeIn", defaultValue: "Home. Come in?",
        comment: "The blue button's card at the household's home, under the household's name")
    /// "Sprout's house is here" (the companion's own name): Homes and hotels' own words and key.
    static func houseIsHere(_ companion: String) -> LocalizedStringResource {
        LocalizedStringResource("homeMap.homes.houseHere", defaultValue: "\(companion)'s house is here",
                                comment: "Settings, Home map: under a home's row; the companion's name, e.g. 'Sprout's house is here'")
    }
    /// "Manage": the close-up's own word.
    static let manage = WorldCloseUpHomeCopy.manage
    /// "Go in"
    static let goIn = LocalizedStringResource(
        "household.house.goIn", defaultValue: "Go in",
        comment: "The blue button's card at the household's home: a button that opens the house")
    /// "The house"
    static let theHouse = HouseholdPageCopy.partHouse
    /// "Make a place home on the map, and Sprout's house there opens it too."
    static func noHome(_ companion: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.house.noHome", defaultValue: "Make a place home on the map, and \(companion)'s house there opens it too.",
            comment: "Household page, the row The house when no place is a home yet; opens Homes and hotels; the companion's name")
    }
    /// "Which home is Maple Street?"
    static func whichHome(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.house.which", defaultValue: "Which home is \(household)?",
            comment: "Asked once with two homes saved, on tapping either house: which one is the household's; the household's name")
    }
    /// "Sprout's house there opens the household. The other stays as it is."
    static func whichHomeLine(_ companion: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.house.which.line", defaultValue: "\(companion)'s house there opens the household. The other stays as it is.",
            comment: "Under 'Which home is Maple Street?'; then one button per home (its name) and Cancel; the companion's name")
    }
}
