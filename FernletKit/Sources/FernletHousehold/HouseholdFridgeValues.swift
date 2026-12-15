// HouseholdFridgeValues.swift
// FernletHousehold
//
// What a screen and the desk say to each other about the fridge (household step 4d): a tub, the fridge as a whole, and what came of
// putting something in. VALUES ONLY: a tub is a dish of the table whose newest word is "fridge" (`HouseholdTableReading`), or a
// Mine tub in the person's own drawer (`HouseholdMineTubBody`); what is done is `HouseholdTableDesk+Fridge.swift`.
//
// ONLY ABOUT ONESELF, as at the table. Nothing here says who else had some of a tub, nor who said it was gone.

import Foundation

/// One tub in the fridge: leftovers of one dish, shared or this person's alone.
public nonisolated struct HouseholdTub: Equatable, Sendable, Identifiable {
    /// The last day a tub is in the fridge: on day 4 after the day it was cooked it says "last day", and at the start of day 5 it
    /// leaves, by this device's calendar.
    public static let lastDay = 4

    /// Which dish it holds.
    public let key: HouseholdDishKey
    /// Whether this person cooked it.
    public let isMine: Bool
    /// Whether it is a Mine tub: in this person's own fridge only, and on nobody else's.
    public let isPrivate: Bool
    /// The recipe as it was cooked, read as a dish on the table is.
    public let content: HouseholdRecipeContent
    /// When it was cooked, to the second.
    public let cookedAt: Date
    /// How many servings were cooked, where the cook said: Whole dish, as at the table.
    public let yield: Int?
    /// Days since the day it was cooked, by this device's calendar: 0 ("Cooked today") to ``lastDay``.
    public let age: Int
    /// When it leaves: the start of day 5, local midnight.
    public let leavesAt: Date
    /// Whether it was made from a logged meal that has no recipe page: no Open the recipe, no Add its ingredients.
    public let fromMeal: Bool
    /// Whether the whole recipe is here: false for a shared tub whose dish's row has gone (2 days after it was cooked), which is read
    /// from its own small copy, with no steps. Then neither Open the recipe nor Add its ingredients is offered. A Mine tub keeps the
    /// dish as it was read, unless it was made from such a copy.
    public let hasRecipe: Bool
    /// What this person said about the dish: ``HouseholdTableSaid/had`` reads "You had some".
    public let said: HouseholdTableSaid
    /// Whether Make it anyone's may be offered: a Mine tub whose dish is on the board, or that this person cooked.
    public let canShare: Bool
    /// Whether Make it mine may be offered: a shared tub this person cooked.
    public let canKeep: Bool

    /// Which tub.
    public var id: HouseholdDishKey { key }
    /// The cook.
    public var cook: HouseholdMemberID { key.owner }
    /// Its name.
    public var name: String { content.recipe.name }
    /// Whether today is its last day.
    public var isLastDay: Bool { age >= Self.lastDay }

    /// Makes a tub. The desk makes real ones; this one is for tests and for the app's pictures of the page.
    public init(key: HouseholdDishKey, isMine: Bool, isPrivate: Bool, content: HouseholdRecipeContent, cookedAt: Date, yield: Int? = nil,
                age: Int, leavesAt: Date, fromMeal: Bool, hasRecipe: Bool = true, said: HouseholdTableSaid, canShare: Bool, canKeep: Bool) {
        self.key = key
        self.isMine = isMine
        self.isPrivate = isPrivate
        self.content = content
        self.cookedAt = cookedAt
        self.yield = yield
        self.age = age
        self.leavesAt = leavesAt
        self.fromMeal = fromMeal
        self.hasRecipe = hasRecipe
        self.said = said
        self.canShare = canShare
        self.canKeep = canKeep
    }
}

/// The fridge, as this person may see it.
public nonisolated struct HouseholdFridge: Equatable, Sendable {
    /// Whether this person is in a household.
    public var isIn: Bool
    /// Whether somebody else is too. Alone, leftovers still go in.
    public var othersAreIn: Bool
    /// "Catch up in person" on this device. Off: tubs neither come nor go between phones.
    public var isOn: Bool
    /// The tubs, newest first: by when they were cooked, then by dish.
    public var tubs: [HouseholdTub]

    /// Makes a fridge; an empty one, of somebody who is in no household, unless told otherwise.
    public init(isIn: Bool = false, othersAreIn: Bool = false, isOn: Bool = false, tubs: [HouseholdTub] = []) {
        self.isIn = isIn
        self.othersAreIn = othersAreIn
        self.isOn = isOn
        self.tubs = tubs
    }

    /// A tub that is in the fridge.
    public func tub(_ key: HouseholdDishKey) -> HouseholdTub? { tubs.first { $0.key == key } }
}

/// What came of Put away or Leftovers.
public nonisolated enum HouseholdFridgePut: Equatable, Sendable {
    /// It is in the fridge now, and written down.
    case inFridge(HouseholdDishKey)
    /// One pot makes one tub: it was in the fridge already and nothing was written. `by` is who put it there, `nil` where it was
    /// this person (on any of their devices).
    case alreadyIn(by: HouseholdMemberID?)
    /// Not at this moment: there is no household, the dish isn't here or can't go in from where it stands, it is past its last
    /// day, or it could not be written down.
    case notNow
}
