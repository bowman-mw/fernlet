// HouseholdTableValues.swift
// FernletHousehold
//
// What a screen and the desk say to each other about the shared table (household step 3b): a dish on it, what this person said
// of one, a meal they logged from it, and the table as a whole. VALUES ONLY: what a dish's row holds is `HouseholdDishBody`,
// what the person said is kept by `HouseholdDishAnswers` in their own drawer, and what is done is `HouseholdTableDesk`.
//
// ONLY ABOUT ONESELF. Nothing here says who else had some, who took a dish off or who said it was all eaten.

import Foundation

/// Which dish: whose it is, and which of theirs. Two cooks of one recipe are two dishes.
public nonisolated struct HouseholdDishKey: Hashable, Comparable, Sendable {
    /// The cook.
    public let owner: HouseholdMemberID
    /// The dish: a digest of the cook and the meal it was cooked as (``init(cook:meal:)``).
    public let item: HouseholdItemID

    /// Makes a key of its parts.
    public init(owner: HouseholdMemberID, item: HouseholdItemID) {
        self.owner = owner
        self.item = item
    }

    /// By cook, then dish, so that every device lists alike.
    public static func < (lhs: HouseholdDishKey, rhs: HouseholdDishKey) -> Bool {
        lhs.owner == rhs.owner ? lhs.item < rhs.item : lhs.owner < rhs.owner
    }
}

/// What this person said about a dish, on any of their devices.
public nonisolated enum HouseholdTableSaid: Hashable, Sendable {
    /// Nothing yet.
    case nothing
    /// Not now: they aren't asked again, and the dish is still there for them.
    case later
    /// None: they had none of it, or took back the meal they had added.
    case none
    /// They had some, and at least one of the meals is still in their days: "You had some".
    case had
}

/// What answers "have some?" without a meal.
public nonisolated enum HouseholdTableAnswer: String, CaseIterable, Sendable {
    /// Not now, on the card.
    case later
    /// Done with the dish on None, in the sheet.
    case none
}

/// A meal this person added to their day from a dish. Kept in their own drawer, and never anywhere a housemate's device reads.
public nonisolated struct HouseholdTableMeal: Hashable, Sendable, Identifiable {
    /// The meal's id in the person's day.
    public let id: UUID
    /// The day it is in, as the app names its days.
    public let dayKey: String
    /// How many servings, where it was added by servings.
    public let servings: Double?
    /// The amount in words ("200 g"), where it was added another way.
    public let amount: String?

    /// Makes a meal.
    public init(id: UUID, dayKey: String, servings: Double? = nil, amount: String? = nil) {
        self.id = id
        self.dayKey = dayKey
        self.servings = servings
        self.amount = amount
    }
}

/// One dish that is in the person's days twice, because two of their devices asked before they had heard from each other.
public nonisolated struct HouseholdTableTwice: Hashable, Sendable {
    /// The two meals, this device's first. Taking one back is removing that meal (``HouseholdTableDesk/mealUndone(_:)``).
    public let meals: [HouseholdTableMeal]

    /// Makes one.
    public init(meals: [HouseholdTableMeal]) {
        self.meals = meals
    }
}

/// A dish, as this person may see it.
public nonisolated struct HouseholdTableDish: Equatable, Sendable, Identifiable {
    /// How long a dish is on the table after it was cooked: 2 days.
    public static let stays: TimeInterval = 48 * 60 * 60

    /// Which dish.
    public let key: HouseholdDishKey
    /// Whether this person cooked it.
    public let isMine: Bool
    /// The recipe as it was cooked, with the foods it uses and no private notes. A housemate's is cleaned and bounded, and its
    /// id is the dish's own, so it points at nothing in anybody's book.
    public let content: HouseholdRecipeContent
    /// When it was cooked, to the second.
    public let cookedAt: Date
    /// How many servings were cooked, where the cook said.
    public let yield: Int?
    /// What this person said about it.
    public let said: HouseholdTableSaid
    /// Set while the person has to say whether they had it twice.
    public let twice: HouseholdTableTwice?

    /// Which dish.
    public var id: HouseholdDishKey { key }
    /// The cook.
    public var cook: HouseholdMemberID { key.owner }
    /// Its name.
    public var name: String { content.recipe.name }
    /// When it leaves by itself.
    public var leavesAt: Date { cookedAt.addingTimeInterval(Self.stays) }

    /// Makes a dish. The desk makes real ones; this one is for tests and for the app's pictures of the page.
    public init(key: HouseholdDishKey, isMine: Bool, content: HouseholdRecipeContent, cookedAt: Date, yield: Int? = nil,
                said: HouseholdTableSaid = .nothing, twice: HouseholdTableTwice? = nil) {
        self.key = key
        self.isMine = isMine
        self.content = content
        self.cookedAt = cookedAt
        self.yield = yield
        self.said = said
        self.twice = twice
    }
}

/// Where a dish of one's own stands.
public nonisolated enum HouseholdTableStanding: Hashable, Sendable {
    /// It is not here: never put on, or its 2 days are up and it is no tub.
    case none
    /// On the table.
    case on
    /// Its cook took it off.
    case off
    /// Somebody said it's all eaten, or that its tub is gone.
    case gone
    /// Somebody put it away: it is a tub in the fridge (``HouseholdFridge``), and off the table. Somebody who hadn't said what they
    /// had of it is still asked, as after All eaten.
    case fridge
}

/// What came of putting a dish on the table.
public nonisolated enum HouseholdTablePut: Equatable, Sendable {
    /// It is here and written down. One that was here before stays as it is: taken off, it is still off
    /// (``HouseholdTableDesk/standing(of:)``), and ``HouseholdTableDesk/putBack(_:)`` brings it back.
    case on(HouseholdDishKey)
    /// It never goes on: the recipe is too large, or it was cooked 2 days ago or longer, or tomorrow by this device's clock.
    case refused
    /// Not at this moment: there is no household to put it on for, nobody else is in it, or it could not be written down.
    case notNow
}

/// The table, as this person may see it.
public nonisolated struct HouseholdTable: Equatable, Sendable {
    /// Whether this person is in a household.
    public var isIn: Bool
    /// Whether somebody else is too. Alone, nothing goes on the table.
    public var othersAreIn: Bool
    /// "Catch up in person" on this device. Off: dishes neither come nor go, and what is here stays until it is due to leave.
    public var isOn: Bool
    /// What is on the table: what was cooked today first, then the rest, each in the order it was cooked.
    public var dishes: [HouseholdTableDish]
    /// What is all eaten and this person can still say something about, until they do or its 2 days are up.
    public var cleared: [HouseholdTableDish]
    /// What this person has to be asked about, on the table or all eaten: somebody else's, and none of their devices has an answer.
    public var toAsk: [HouseholdTableDish]

    /// Makes a table; an empty one, of somebody who is in no household, unless told otherwise.
    public init(isIn: Bool = false, othersAreIn: Bool = false, isOn: Bool = false, dishes: [HouseholdTableDish] = [],
                cleared: [HouseholdTableDish] = [], toAsk: [HouseholdTableDish] = []) {
        self.isIn = isIn
        self.othersAreIn = othersAreIn
        self.isOn = isOn
        self.dishes = dishes
        self.cleared = cleared
        self.toAsk = toAsk
    }

    /// A dish that is on the table or waits under All eaten.
    public func dish(_ key: HouseholdDishKey) -> HouseholdTableDish? {
        dishes.first { $0.key == key } ?? cleared.first { $0.key == key } ?? toAsk.first { $0.key == key }
    }
}
