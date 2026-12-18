// HouseholdRowKind.swift
// FernletHousehold
//
// What a row is: a frozen token on the wire, and for the kinds this build knows, whether one person
// owns it, which part of the household page switches it, and how copies of it merge.
//
// TOKENS NEVER LOCALIZE AND NEVER CHANGE. A kind's token is inside signed rows and inside the HMAC
// that names a record; a changed byte orphans every row of that kind on every shelf. A build that
// meets a token it does not know keeps the row, passes it on and shows nothing (plan section 7,
// "Older builds and formats"), which is what lets later steps add kinds.

import Foundation

/// A row's kind as written on the wire. May be one this build does not know.
public nonisolated struct HouseholdRowKind: Hashable, Sendable {
    /// The frozen ASCII token.
    public let token: String

    /// Wraps a token, or returns `nil` when it is empty, too long, or not lower-case ASCII letters,
    /// digits and hyphens.
    public init?(token: String) {
        let bytes = Array(token.utf8)
        guard !bytes.isEmpty, bytes.count <= HouseholdBounds.maxKindBytes else { return nil }
        guard bytes.allSatisfy(HouseholdRowKind.isTokenByte) else { return nil }
        self.token = token
    }

    /// The kind of a known case.
    public init(_ known: HouseholdKnownKind) {
        token = known.rawValue
    }

    /// The known kind this token names, or `nil` for one a later build added.
    public var known: HouseholdKnownKind? { HouseholdKnownKind(rawValue: token) }

    private static func isTokenByte(_ byte: UInt8) -> Bool {
        (byte >= 0x61 && byte <= 0x7a) || (byte >= 0x30 && byte <= 0x39) || byte == 0x2d
    }
}

/// Whether a row has an owner.
public nonisolated enum HouseholdRowClass: UInt8, Sendable {
    /// One person's: signed by their phone, and only they may change it.
    case authored = 1
    /// Everybody's: no author, no device, no signature. The household key is proof enough.
    case joint = 2
}

/// The part of a household a kind belongs to, which a person can switch off for one phone.
public nonisolated enum HouseholdPart: String, CaseIterable, Sendable {
    /// Recipes and their versions.
    case recipes
    /// Scanned products and foods made by hand.
    case products
    /// The grocery list and the basics.
    case groceries
    /// The home gym's equipment.
    case homeGym = "home-gym"
    /// The house with its plants and pets.
    case house
}

/// How copies of one item merge.
public nonisolated enum HouseholdMergeRule: Sendable {
    /// The newest stamp wins. Removing is a row like any other.
    case newestStamp
    /// A day and a flag and nothing finer: a later day wins, and within a day `true` does.
    case dayFlag
}

/// The kinds this build knows. The raw values are the wire tokens.
public nonisolated enum HouseholdKnownKind: String, CaseIterable, Sendable {
    /// A signed roster statement: founded, added, left, taken out, or a new way to reach a shelf.
    case roster
    /// A household key sealed to one phone.
    case keyWrap = "key-wrap"
    /// A member's name, written by that member.
    case member
    /// A recipe or a version of one, with the foods it uses and, sometimes, a photo.
    case recipe
    /// A scanned product.
    case product
    /// A food made by hand.
    case food
    /// The household's name.
    case householdName = "household-name"
    /// Whether the household shares most meals or the basics.
    case sharingSetting = "sharing-setting"
    /// One line of the grocery list.
    case grocery
    /// One of the basics the household agrees on.
    case basic
    /// One piece of home gym equipment.
    case gymItem = "gym-item"
    /// One thing in the house: a room or a piece of furniture.
    case houseItem = "house-item"
    /// A plant.
    case plant
    /// One drink given to a plant. A set: each drink is its own item and carries no name.
    case plantDrink = "plant-drink"
    /// A pet.
    case pet
    /// A pet's "had a walk today" line.
    case walkLine = "walk-line"
    /// Removes one row of a member who is no longer in: anyone may, for everyone.
    case departedRemoval = "departed-removal"
    /// A device's own row: what the device is (an iPhone, an iPad, or unknown), never a name. Only that
    /// device writes it, at its first whole reading of its person's shelf, so it is also the sign that
    /// the device has opened the shelf (household step 2c, plan section 18). Its item is a digest of the
    /// device's signing key, and a row whose item is not its signer's is not a row at all
    /// (``HouseholdDeviceRow``). Older builds keep it and pass it on.
    case device
    /// How a member's companion looks, written by that member (owner, 2026-12-17). A kind of its own, not part of
    /// ``member``: a build from before it reads that row's whole body as the name. Older builds keep it and pass it on.
    case memberLook = "member-look"

    /// Whether one person owns rows of this kind.
    public var rowClass: HouseholdRowClass {
        switch self {
        case .roster, .keyWrap, .member, .recipe, .product, .food, .device, .memberLook:
            return .authored
        case .householdName, .sharingSetting, .grocery, .basic, .gymItem, .houseItem, .plant,
             .plantDrink, .pet, .walkLine, .departedRemoval:
            return .joint
        }
    }

    /// The part a person can switch off, or `nil` for what a household cannot work without.
    public var part: HouseholdPart? {
        switch self {
        case .roster, .keyWrap, .member, .householdName, .sharingSetting, .departedRemoval, .device, .memberLook:
            return nil
        case .recipe:
            return .recipes
        case .product, .food:
            return .products
        case .grocery, .basic:
            return .groceries
        case .gymItem:
            return .homeGym
        case .houseItem, .plant, .plantDrink, .pet, .walkLine:
            return .house
        }
    }

    /// How copies of one item of this kind merge.
    public var mergeRule: HouseholdMergeRule {
        self == .walkLine ? .dayFlag : .newestStamp
    }
}

/// The row formats this build writes and reads.
public nonisolated enum HouseholdFormat {
    /// The row header's layout. Frozen: every later build writes the same header, so an older one can
    /// always tell whose a row is, how new it is and whether its signature holds.
    static let layout: UInt8 = 1
    /// The newest reader version this build is. A row whose `minReader` is above it is kept, merged
    /// and passed on, and its body is not shown ("Update Fernlet to see this").
    public static let reader: UInt16 = 1
    /// The body format this build writes.
    public static let body: UInt16 = 1
}
