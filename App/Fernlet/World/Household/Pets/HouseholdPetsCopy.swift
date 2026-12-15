// HouseholdPetsCopy.swift
// Fernlet
//
// The words of the household's plants and pets, and of who came along on a walk (step 4b), from the drawings' `words_4b.txt`
// (approved 3 December or with the step 4 screens). A line marked NEW in its comment was not on the drawings: the stages between
// "Just planted" and "Third leaf", the ears, and the colours' names VoiceOver reads. Words other screens already have ("Plants",
// "Pets", "Decorate", "Kind", "Eyes", "Pattern", "Name", "Undo", "Done", "Remove", "Report this name") keep those screens' keys.

import FernletDomainModel
import FernletHousehold
import Foundation

/// The plants' words.
nonisolated enum HouseholdPlantsCopy {
    /// "Plants": the page's plate.
    static let title = HouseholdHouseCopy.plants
    /// "The windowsill, with the plants": the picture, to VoiceOver.
    static let picture = LocalizedStringResource(
        "household.plants.picture", defaultValue: "The windowsill, with the plants",
        comment: "VoiceOver, Plants: the picture of the windowsill with the household's plants on it")
    /// "Water"
    static let water = LocalizedStringResource(
        "household.plants.water", defaultValue: "Water",
        comment: "Plants: a button that gives the plant its drink for today (the verb, to water a plant)")
    /// "Had a drink today"
    static let hadDrink = LocalizedStringResource(
        "household.plants.hadDrink", defaultValue: "Had a drink today",
        comment: "Plants: instead of Water, beside a drop, once anyone in the household watered the plant today")
    /// "They never wilt. A drink helps them grow; a week without one is fine."
    static let note = LocalizedStringResource(
        "household.plants.note", defaultValue: "They never wilt. A drink helps them grow; a week without one is fine.",
        comment: "Plants, under the plants: they never die; watering helps them grow")
    /// "One drink a day counts, from anyone here. No names."
    static let noteAfterDrink = LocalizedStringResource(
        "household.plants.note.drink", defaultValue: "One drink a day counts, from anyone here. No names.",
        comment: "Plants, under the plants once one had a drink today: one drink a day counts, whoever gave it; nobody's name is kept")
    /// "No plants yet"
    static let noneTitle = LocalizedStringResource(
        "household.plants.none.title", defaultValue: "No plants yet", comment: "Plants: the heading when the room has no plants")
    /// "Plants come from Decorate. Put one in the room and it shows here."
    static let noneLine = LocalizedStringResource(
        "household.plants.none.line", defaultValue: "Plants come from Decorate. Put one in the room and it shows here.",
        comment: "Plants, under 'No plants yet'. 'Decorate' is the button under it (household.house.decorate)")
    /// "Decorate"
    static let decorate = HouseholdHouseCopy.decorate

    /// "4 plants": the house's Plants tile.
    static func count(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.plants.count", defaultValue: "\(count) plants",
            comment: "The household's house, the Plants tile: how many plants stand in the room. Needs plural forms.")
    }

    /// The plant's name: the thing's word ("Basil").
    static func name(_ thing: HouseholdHouseThing) -> LocalizedStringResource { HouseholdHouseCopy.name(thing) }

    /// The stage's words.
    static func stage(_ stage: HouseholdPlantStage) -> LocalizedStringResource {
        switch stage {
        case .justPlanted:
            LocalizedStringResource("household.plants.stage.justPlanted", defaultValue: "Just planted",
                                    comment: "Plants: a plant that has had no drink yet (feminine in Spanish: la planta)")
        case .firstLeaf:
            LocalizedStringResource("household.plants.stage.firstLeaf", defaultValue: "First leaf",
                                    comment: "Plants: a plant after 1 to 4 days of drinks. NEW, not on the drawings")
        case .secondLeaf:
            LocalizedStringResource("household.plants.stage.secondLeaf", defaultValue: "Second leaf",
                                    comment: "Plants: a plant after 5 to 9 days of drinks. NEW, not on the drawings")
        case .thirdLeaf:
            LocalizedStringResource("household.plants.stage.thirdLeaf", defaultValue: "Third leaf",
                                    comment: "Plants: a plant after 10 to 13 days of drinks")
        case .fullGrown:
            LocalizedStringResource("household.plants.stage.fullGrown", defaultValue: "Full grown",
                                    comment: "Plants: a plant after about two weeks of drinks (feminine in Spanish: la planta)")
        case .happyAsItIs:
            LocalizedStringResource("household.plants.stage.happy", defaultValue: "Happy as it is",
                                    comment: "Plants: what a cactus always says instead of a stage (feminine in Spanish: la planta)")
        }
    }

    /// "Basil, Full grown": a plant's row, to VoiceOver; with "Had a drink today" after it when it had one.
    static func spoken(_ plant: HouseholdPlantEntry) -> String {
        let parts = [AddressedCopy.plain(name(plant.thing)), AddressedCopy.plain(stage(plant.stage))]
            + (plant.hadDrinkToday ? [AddressedCopy.plain(hadDrink)] : [])
        return parts.joined(separator: ", ")
    }
}

/// The pets' words.
nonisolated enum HouseholdPetsCopy {
    /// "Pets": the page's plate.
    static let title = HouseholdHouseCopy.pets
    /// "The house, with the pets": the room, to VoiceOver.
    static let picture = LocalizedStringResource(
        "household.pets.picture", defaultValue: "The house, with the pets",
        comment: "VoiceOver, Pets: the picture of the household's room with its pets in it")
    /// "Edit look"
    static let editLook = LocalizedStringResource(
        "household.pets.editLook", defaultValue: "Edit look", comment: "Pets: a button on a pet's row; opens the pet's look")
    /// "Add a pet"
    static let add = LocalizedStringResource(
        "household.pets.add", defaultValue: "Add a pet", comment: "Pets: the button, and the title of the sheet, that adds a pet")
    /// "Show when they've had a walk"
    static let switchTitle = LocalizedStringResource(
        "household.pets.walkSwitch", defaultValue: "Show when they've had a walk",
        comment: "Pets: a switch, this device only. On, a walk with a pet shows the line 'Biscuit had a walk today' to the household")
    /// "No name, but others may guess who went"
    static let switchLine = LocalizedStringResource(
        "household.pets.walkSwitch.line", defaultValue: "No name, but others may guess who went",
        comment: "Pets, under the switch: the line names nobody, but the household may guess who took the pet")
    /// "Needs iCloud. Your walks stay in your log."
    static let switchNeedsICloud = LocalizedStringResource(
        "household.pets.walkSwitch.needsICloud", defaultValue: "Needs iCloud. Your walks stay in your log.",
        comment: "Pets, under the switch when this device has no iCloud: it can't be turned on")
    /// "Pets and plants you change wait on this iPhone until you sign in."
    static func waitNote(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.pets.waitNote", defaultValue: "Pets and plants you change wait on this \(device) until you sign in.",
            comment: "Pets, under the switch with no iCloud: changes are kept on the device; the device's word, iPhone or iPad")
    }
    /// "Room for 6 pets"
    static func fullTitle(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.pets.full.title", defaultValue: "Room for \(count) pets",
            comment: "Pets: a notice instead of 'Add a pet' when the household has the most pets that fit. Needs plural forms.")
    }
    /// "Remove one to add another."
    static let fullLine = LocalizedStringResource(
        "household.pets.full.line", defaultValue: "Remove one to add another.", comment: "Pets, under 'Room for 6 pets'")

    /// "Biscuit had a walk today": a pet's line, and the house's Pets tile.
    static func hadAWalkToday(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.pets.walked", defaultValue: "\(name) had a walk today",
            comment: "Pets: under a pet's name, until midnight, when someone with the switch on took it for a walk; the pet's name")
    }

    /// "Dog": the kind's word; also the name shown for a pet whose name was reported here.
    static func kind(_ kind: HouseholdPetKind) -> LocalizedStringResource {
        switch kind {
        case .dog: LocalizedStringResource("household.pets.kind.dog", defaultValue: "Dog", comment: "Pets: a dog")
        case .cat: LocalizedStringResource("household.pets.kind.cat", defaultValue: "Cat", comment: "Pets: a cat")
        case .rabbit: LocalizedStringResource("household.pets.kind.rabbit", defaultValue: "Rabbit", comment: "Pets: a rabbit")
        case .bird: LocalizedStringResource("household.pets.kind.bird", defaultValue: "Bird", comment: "Pets: a bird")
        }
    }

    /// The line under a pet that had no walk today: "Dog", or for a cat "Cat · watches the window".
    static func kindLine(_ kind: HouseholdPetKind) -> LocalizedStringResource {
        guard kind == .cat else { return Self.kind(kind) }
        return LocalizedStringResource("household.pets.kindLine.cat", defaultValue: "Cat · watches the window",
                                       comment: "Pets: under a cat's name, its kind and what it does")
    }

    /// The name shown: the pet's own, or its kind's word where its name was reported here.
    static func shownName(_ pet: HouseholdPetEntry) -> String {
        pet.isReported ? AddressedCopy.plain(kind(pet.look.kind)) : pet.look.name
    }

    /// The line under a pet's name.
    static func line(_ pet: HouseholdPetEntry) -> LocalizedStringResource {
        pet.walkedToday ? hadAWalkToday(shownName(pet)) : kindLine(pet.look.kind)
    }
}

/// The words of a pet's look.
nonisolated enum HouseholdPetLookCopy {
    /// "Kind"
    static let kind = LocalizedStringResource("Kind")
    /// "Coat"
    static let coat = LocalizedStringResource("household.pets.tab.coat", defaultValue: "Coat", comment: "A pet's look: the tab of its coat")
    /// "Ears"
    static let ears = LocalizedStringResource("household.pets.tab.ears", defaultValue: "Ears", comment: "A pet's look: the tab of its ears")
    /// "Eyes"
    static let eyes = LocalizedStringResource("Eyes")
    /// "Collar"
    static let collar = LocalizedStringResource("household.pets.tab.collar", defaultValue: "Collar", comment: "A pet's look: the tab of its collar")
    /// "Size"
    static let size = LocalizedStringResource("household.pets.tab.size", defaultValue: "Size", comment: "A pet's look: the tab, and heading, of its size")
    /// "Pattern"
    static let pattern = LocalizedStringResource("Pattern")
    /// "Main color"
    static let mainColor = LocalizedStringResource(
        "household.pets.mainColor", defaultValue: "Main color", comment: "A pet's look: the heading of the coat's main colour")
    /// "Second color"
    static let secondColor = LocalizedStringResource(
        "household.pets.secondColor", defaultValue: "Second color", comment: "A pet's look: the heading of the coat's second colour")
    /// "Name"
    static let name = LocalizedStringResource("Name")
    /// "Undo"
    static let undo = HouseholdHouseCopy.undo
    /// "Done"
    static let done = HouseholdHouseCopy.done
    /// "Report this name"
    static let report = LocalizedStringResource(
        "household.page.name.report", defaultValue: "Report this name",
        comment: "Household name sheet: destructive button; reports the household's name, which then shows as 'Household' on this device")

    /// "Remove Biscuit"
    static func remove(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.pets.remove", defaultValue: "Remove \(name)",
                                comment: "A pet's look: a red button that removes the pet from the household; the pet's name")
    }
    /// "Remove Biscuit?"
    static func removeTitle(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.pets.remove.title", defaultValue: "Remove \(name)?",
                                comment: "The prompt before removing a pet: its title; the pet's name")
    }
    /// "Biscuit leaves the house for everyone at Maple Street. Walks Biscuit came on stay in your log."
    static func removeLine(_ name: String, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.pets.remove.line", defaultValue: "\(name) leaves the house for everyone at \(household). Walks \(name) came on stay in your log.",
            comment: "The prompt before removing a pet: the pet's name, the household's name, the pet's name again")
    }
    /// "Remove"
    static let removeButton = LocalizedStringResource("Remove")
    /// "Report this name?"
    static let reportTitle = HouseholdPageCopy.reportNameTitle
    /// "It shows as “Dog” on this device from now on. …"
    static func reportLine(_ kind: HouseholdPetKind) -> LocalizedStringResource {
        let word = AddressedCopy.plain(HouseholdPetsCopy.kind(kind))
        return LocalizedStringResource(
            "household.pets.report.line",
            defaultValue: "It shows as “\(word)” on this device from now on. The others still see it, and the report stays on your device.",
            comment: "Report a pet's name: what reporting does; the pet's kind (Dog, Cat …). NEW, the household name's line for a pet")
    }

    /// "Tuxedo"
    static func coat(_ coat: HouseholdPetCoat) -> LocalizedStringResource {
        switch coat {
        case .plain: LocalizedStringResource("household.pets.coat.plain", defaultValue: "Plain", comment: "A pet's coat: one colour")
        case .patches: LocalizedStringResource("household.pets.coat.patches", defaultValue: "Patches", comment: "A pet's coat: big patches")
        case .spots: LocalizedStringResource("household.pets.coat.spots", defaultValue: "Spots", comment: "A pet's coat: small spots")
        case .saddle: LocalizedStringResource("household.pets.coat.saddle", defaultValue: "Saddle", comment: "A dog's coat: a dark saddle on the back")
        case .tuxedo: LocalizedStringResource("household.pets.coat.tuxedo", defaultValue: "Tuxedo", comment: "A cat's coat: black and white")
        case .tabby: LocalizedStringResource("household.pets.coat.tabby", defaultValue: "Tabby", comment: "A cat's coat: striped")
        case .calico: LocalizedStringResource("household.pets.coat.calico", defaultValue: "Calico", comment: "A cat's coat: three colours")
        case .ginger: LocalizedStringResource("household.pets.coat.ginger", defaultValue: "Ginger", comment: "A cat's coat: orange")
        }
    }

    /// "Pointy"
    static func ears(_ ears: HouseholdPetEars) -> LocalizedStringResource {
        switch ears {
        case .pointy: LocalizedStringResource("household.pets.ears.pointy", defaultValue: "Pointy", comment: "A pet's ears: standing up (las orejas). NEW")
        case .floppy: LocalizedStringResource("household.pets.ears.floppy", defaultValue: "Floppy", comment: "A pet's ears: hanging down (las orejas). NEW")
        }
    }

    /// "Medium"
    static func size(_ size: HouseholdPetSize) -> LocalizedStringResource {
        switch size {
        case .small: LocalizedStringResource("household.pets.size.small", defaultValue: "Small", comment: "A pet's size (el tamaño)")
        case .medium: LocalizedStringResource("household.pets.size.medium", defaultValue: "Medium", comment: "A pet's size (el tamaño)")
        case .large: LocalizedStringResource("household.pets.size.large", defaultValue: "Large", comment: "A pet's size (el tamaño)")
        }
    }

    /// "No collar"
    static let noCollar = LocalizedStringResource(
        "household.pets.collar.none", defaultValue: "No collar", comment: "A pet's look: the choice of no collar. NEW")
}

/// The words of who came along on a walk or a run.
nonisolated enum HouseholdWalkCopy {
    /// "Coming along?": over the pets on the blue button's card.
    static let comingAlong = LocalizedStringResource(
        "household.walk.comingAlong", defaultValue: "Coming along?",
        comment: "The blue button's walk card: over the household's pets, to tick who comes on the walk or run")
    /// "Did someone come along?": in the note when a walk ends with nobody ticked.
    static let didSomeoneComeAlong = LocalizedStringResource(
        "household.walk.didSomeone", defaultValue: "Did someone come along?",
        comment: "The note after a walk is logged, when no pet was ticked: over the household's pets")
    /// "Came along": over the pets when a walk is edited in Move.
    static let cameAlong = LocalizedStringResource(
        "household.walk.cameAlong", defaultValue: "Came along",
        comment: "Edit workout in Move: the heading over the household's pets that came on the walk or run")
    /// "Who came along stays in your log, like the walk itself."
    static let cameAlongNote = LocalizedStringResource(
        "household.walk.note", defaultValue: "Who came along stays in your log, like the walk itself.",
        comment: "Edit workout in Move, under the pets: who came along is kept only in this person's log")

    /// "With Biscuit", "With Biscuit and Mochi": on the walk bar and in Move.
    static func with(_ names: [String]) -> LocalizedStringResource {
        let list = names.formatted(.list(type: .and))
        return LocalizedStringResource("household.walk.with", defaultValue: "With \(list)",
                                       comment: "The walk bar and Move: which pets came on the walk; the pets' names as a list")
    }
}

/// A colour of a pet's coat or collar, by the name VoiceOver reads (NEW words: the drawings show only swatches).
nonisolated enum HouseholdPetColourName: CaseIterable, Sendable {
    case sand, brown, black, white, caramel, gray, darkBrown, cream, orange, darkGray, rust
    case skyBlue, green, yellow, red, blue, darkGreen, teal

    /// Its word.
    var words: LocalizedStringResource {
        switch self {
        case .sand: LocalizedStringResource("household.pets.color.sand", defaultValue: "Sand", comment: "A pet's colour, read by VoiceOver. NEW")
        case .brown: LocalizedStringResource("household.pets.color.brown", defaultValue: "Brown", comment: "A pet's colour, read by VoiceOver. NEW")
        case .black: LocalizedStringResource("household.pets.color.black", defaultValue: "Black", comment: "A pet's colour, read by VoiceOver. NEW")
        case .white: LocalizedStringResource("household.pets.color.white", defaultValue: "White", comment: "A pet's colour, read by VoiceOver. NEW")
        case .caramel: LocalizedStringResource("household.pets.color.caramel", defaultValue: "Caramel", comment: "A pet's colour, read by VoiceOver. NEW")
        case .gray: LocalizedStringResource("household.pets.color.gray", defaultValue: "Gray", comment: "A pet's colour, read by VoiceOver. NEW")
        case .darkBrown: LocalizedStringResource("household.pets.color.darkBrown", defaultValue: "Dark brown", comment: "A pet's colour, read by VoiceOver. NEW")
        case .cream: LocalizedStringResource("household.pets.color.cream", defaultValue: "Cream", comment: "A pet's colour, read by VoiceOver. NEW")
        case .orange: LocalizedStringResource("household.pets.color.orange", defaultValue: "Orange", comment: "A pet's colour, read by VoiceOver. NEW")
        case .darkGray: LocalizedStringResource("household.pets.color.darkGray", defaultValue: "Dark gray", comment: "A pet's colour, read by VoiceOver. NEW")
        case .rust: LocalizedStringResource("household.pets.color.rust", defaultValue: "Rust", comment: "A pet's colour, read by VoiceOver. NEW")
        case .skyBlue: LocalizedStringResource("household.pets.color.skyBlue", defaultValue: "Sky blue", comment: "A pet's colour, read by VoiceOver. NEW")
        case .green: LocalizedStringResource("household.pets.color.green", defaultValue: "Green", comment: "A pet's colour, read by VoiceOver. NEW")
        case .yellow: LocalizedStringResource("household.pets.color.yellow", defaultValue: "Yellow", comment: "A pet's colour, read by VoiceOver. NEW")
        case .red: LocalizedStringResource("household.pets.color.red", defaultValue: "Red", comment: "A pet's colour, read by VoiceOver. NEW")
        case .blue: LocalizedStringResource("household.pets.color.blue", defaultValue: "Blue", comment: "A pet's colour, read by VoiceOver. NEW")
        case .darkGreen: LocalizedStringResource("household.pets.color.darkGreen", defaultValue: "Dark green", comment: "A pet's colour, read by VoiceOver. NEW")
        case .teal: LocalizedStringResource("household.pets.color.teal", defaultValue: "Teal", comment: "A pet's colour, read by VoiceOver. NEW")
        }
    }
}

/// A pet's eye colour, by the name VoiceOver reads (NEW words; plural in Spanish: los ojos).
nonisolated enum HouseholdPetEyeName: CaseIterable, Sendable {
    case dark, brown, green, blue, amber

    /// Its word.
    var words: LocalizedStringResource {
        switch self {
        case .dark: LocalizedStringResource("household.pets.eyes.dark", defaultValue: "Dark", comment: "A pet's eye colour (los ojos), read by VoiceOver. NEW")
        case .brown: LocalizedStringResource("household.pets.eyes.brown", defaultValue: "Brown", comment: "A pet's eye colour (los ojos), read by VoiceOver. NEW")
        case .green: LocalizedStringResource("household.pets.eyes.green", defaultValue: "Green", comment: "A pet's eye colour (los ojos), read by VoiceOver. NEW")
        case .blue: LocalizedStringResource("household.pets.eyes.blue", defaultValue: "Blue", comment: "A pet's eye colour (los ojos), read by VoiceOver. NEW")
        case .amber: LocalizedStringResource("household.pets.eyes.amber", defaultValue: "Amber", comment: "A pet's eye colour (los ojos), read by VoiceOver. NEW")
        }
    }
}
