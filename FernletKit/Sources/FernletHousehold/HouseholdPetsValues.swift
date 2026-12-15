// HouseholdPetsValues.swift
// FernletHousehold
//
// What the household's pets and plants are (household step 4b): plain values the screens and the rows share. A pet is a look and a
// name the household gave it; a plant is a thing standing in the house (step 4a) with the drinks it had. Nothing here says who
// added a pet, gave a plant a drink or took a pet for a walk: a joint row keeps no author.
//
// THE TOKENS NEVER LOCALIZE AND NEVER CHANGE: they are inside the rows on every device of the household.

import Foundation

/// What kind of animal a pet is, by its frozen token.
public nonisolated enum HouseholdPetKind: String, CaseIterable, Sendable {
    /// A dog.
    case dog
    /// A cat.
    case cat
    /// A rabbit.
    case rabbit
    /// A bird. It has no ears to pick.
    case bird
}

/// A pet's coat, by its frozen token. Each kind has its own (``coats(for:)``).
public nonisolated enum HouseholdPetCoat: String, CaseIterable, Sendable {
    /// One colour all over.
    case plain
    /// Patches of the second colour.
    case patches
    /// Spots of the second colour.
    case spots
    /// A saddle of the second colour on the back (dogs).
    case saddle
    /// Black and white (cats).
    case tuxedo
    /// Stripes (cats).
    case tabby
    /// Three colours (cats).
    case calico
    /// Ginger (cats).
    case ginger

    /// The coats a kind may have, the first being the one a coat not of the kind reads as.
    public static func coats(for kind: HouseholdPetKind) -> [HouseholdPetCoat] {
        switch kind {
        case .dog: [.plain, .patches, .spots, .saddle]
        case .cat: [.tuxedo, .tabby, .calico, .ginger]
        case .rabbit, .bird: [.plain, .patches, .spots]
        }
    }
}

/// A pet's ears, by their frozen token. A bird has none.
public nonisolated enum HouseholdPetEars: String, CaseIterable, Sendable {
    /// Ears that stand up.
    case pointy
    /// Ears that hang down.
    case floppy
}

/// How big a pet is drawn, by its frozen token.
public nonisolated enum HouseholdPetSize: String, CaseIterable, Sendable {
    /// Small.
    case small
    /// Medium.
    case medium
    /// Large.
    case large
}

/// How a pet looks, and its name: everything a pet's row says.
public nonisolated struct HouseholdPetLook: Equatable, Sendable {
    /// The highest colour number of the coat's two colours.
    public static let maxColour = 5
    /// The highest eye colour number.
    public static let maxEyes = 4
    /// The highest collar number: 0 is no collar.
    public static let maxCollar = 5

    /// The name the household gave it: 1 to ``HouseholdBounds/maxPetNameCharacters`` characters once normalized.
    public var name: String
    /// What kind of animal it is.
    public var kind: HouseholdPetKind
    /// Its coat, one of its kind's.
    public var coat: HouseholdPetCoat
    /// The coat's main colour, 0 to ``maxColour``.
    public var main: Int
    /// The coat's second colour, 0 to ``maxColour``.
    public var second: Int
    /// Its ears; `nil` for a bird.
    public var ears: HouseholdPetEars?
    /// Its eyes' colour, 0 to ``maxEyes``.
    public var eyes: Int
    /// Its collar, 0 (none) to ``maxCollar``.
    public var collar: Int
    /// How big it is drawn.
    public var size: HouseholdPetSize

    /// A look, as given: ``normalized`` makes it one a row may say.
    public init(name: String, kind: HouseholdPetKind, coat: HouseholdPetCoat, main: Int, second: Int, ears: HouseholdPetEars?,
                eyes: Int, collar: Int, size: HouseholdPetSize) {
        self.name = name
        self.kind = kind
        self.coat = coat
        self.main = main
        self.second = second
        self.ears = ears
        self.eyes = eyes
        self.collar = collar
        self.size = size
    }

    /// A new pet of `kind` as the add sheet starts it: its kind's first coat, two colours, no collar.
    public static func fresh(_ kind: HouseholdPetKind, name: String) -> HouseholdPetLook {
        let ears: HouseholdPetEars? = switch kind {
        case .dog: .floppy
        case .cat, .rabbit: .pointy
        case .bird: nil
        }
        let size: HouseholdPetSize = kind == .dog ? .medium : .small
        return HouseholdPetLook(name: name, kind: kind, coat: HouseholdPetCoat.coats(for: kind)[0], main: 0, second: 1, ears: ears,
                                eyes: 0, collar: 0, size: size).normalized
    }

    /// The look a row may say: the name trimmed, without control characters and cut to its length; every number within its range;
    /// a coat not of the kind as the kind's first; no ears on a bird and the kind's own on any other that has none.
    public var normalized: HouseholdPetLook {
        var look = self
        look.name = Self.normalizedName(name)
        let coats = HouseholdPetCoat.coats(for: kind)
        if !coats.contains(coat) { look.coat = coats[0] }
        look.main = min(max(main, 0), Self.maxColour)
        look.second = min(max(second, 0), Self.maxColour)
        look.eyes = min(max(eyes, 0), Self.maxEyes)
        look.collar = min(max(collar, 0), Self.maxCollar)
        if kind == .bird {
            look.ears = nil
        } else if ears == nil {
            look.ears = kind == .dog ? .floppy : .pointy
        }
        return look
    }

    /// Whether the name says anything once normalized: a pet without one is not added.
    public var isNamed: Bool { !Self.normalizedName(name).isEmpty }

    /// A name trimmed of white space at both ends, without control characters, at most ``HouseholdBounds/maxPetNameCharacters``.
    static func normalizedName(_ name: String) -> String {
        let kept = String(String.UnicodeScalarView(name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
        let trimmed = kept.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(HouseholdBounds.maxPetNameCharacters)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// One of the household's pets, as this device reads it.
public nonisolated struct HouseholdPet: Equatable, Identifiable, Sendable {
    /// Its row's item: 16 random bytes made when it was added.
    public let id: HouseholdItemID
    /// How it looks, and its name.
    public var look: HouseholdPetLook
    /// Whether somebody of the household said it had a walk today. Gone at midnight.
    public var walkedToday: Bool

    /// A pet.
    public init(id: HouseholdItemID, look: HouseholdPetLook, walkedToday: Bool) {
        self.id = id
        self.look = look
        self.walkedToday = walkedToday
    }
}

/// One of the house's plants, as this device reads it: a thing standing in the room that is a plant.
public nonisolated struct HouseholdPlant: Equatable, Identifiable, Sendable {
    /// The item of its house row (step 4a).
    public let id: HouseholdItemID
    /// What plant it is.
    public let thing: HouseholdHouseThing
    /// On how many days it had a drink, 0 to ``HouseholdBounds/plantGrownDrinks`` (full grown).
    public var drinks: Int
    /// Whether it had a drink today, from anybody.
    public var hadDrinkToday: Bool

    /// A plant.
    public init(id: HouseholdItemID, thing: HouseholdHouseThing, drinks: Int, hadDrinkToday: Bool) {
        self.id = id
        self.thing = thing
        self.drinks = drinks
        self.hadDrinkToday = hadDrinkToday
    }

    /// Whether it is full grown.
    public var isGrown: Bool { drinks >= HouseholdBounds.plantGrownDrinks }
}
