// HouseholdFridgeBoard.swift
// Fernlet
//
// What the fridge's screens read (household step 4d), as one plain value kept in `HouseholdState.fridge`: the tubs, each as it
// is drawn (its dish, who cooked it, whether it is Mine, what this person said of it), and the words a sentence needs. Made again
// after every refresh, catch-up and act, never while a view draws. EMPTY with no household, in a decoy, while the household is
// paused, and wherever there is no table: the fridge exists exactly where the table does, and every screen is then today's.
//
// Plain values only: the store makes these of the household's own (`HouseholdFridge`, `HouseholdTub`), so the screens never
// read the core. A tub never says who else ate some of it.

import FernletDomainModel
import FernletHousehold
import Foundation

/// One tub in the fridge, as the screens draw it.
nonisolated struct HouseholdFridgeTub: Equatable, Sendable, Identifiable {
    /// Which dish it is.
    let key: HouseholdDishKey
    /// Who cooked it: their name and look as this device shows them, and whether it is this person.
    var cook: HouseholdTablePerson
    /// The recipe as it was cooked, with its foods: its name, its picture, what an amount of it is, its macros.
    var content: HouseholdRecipeContent
    /// When it was cooked, to the second. Its age counts from here, in calendar days of this device.
    var cookedAt: Date
    /// How many servings were cooked, where the cook said.
    var yield: Int?
    /// Mine: kept only in this person's own fridge, on their own devices. "Mine · Only in your fridge".
    var isPrivate = false
    /// Whether this person had some of it: "You had some".
    var hadSome = false
    /// Made from a logged meal with no recipe: no Open the recipe, no Add its ingredients.
    var fromMeal = false
    /// Whether it still has its recipe: false for a shared tub read from its own copy once its dish's row has gone (after 2 days).
    /// No Open the recipe, no Add its ingredients then.
    var hasRecipe = true
    /// Whether Make it anyone's is offered (on a Mine tub).
    var canShare = false
    /// Whether Make it mine is offered (on a tub of one's own that is anyone's).
    var canKeep = false

    /// Which dish it is.
    var id: HouseholdDishKey { key }
    /// Its name.
    var name: String { content.recipe.name }
    /// Whether this person cooked it.
    var isMine: Bool { cook.isMe }
    /// Whether the Eat sheet offers Open the recipe and Add its ingredients: a tub that came with a recipe and still has it.
    var showsRecipeLinks: Bool { !fromMeal && hasRecipe }

    /// The tub as a dish of the table's, for what the two share: its amounts, its macros, its recipe's lines.
    var asDish: HouseholdTableDish {
        HouseholdTableDish(key: key, isMine: isMine, content: content, cookedAt: cookedAt, yield: yield, said: hadSome ? .had : .nothing)
    }
}

/// The fridge as the screens read it.
nonisolated struct HouseholdFridgeBoard: Equatable, Sendable {
    /// How long a tub stays, in calendar days after the day it was cooked: on day 4 it is its last day.
    static let lastDay = 4
    /// The most tubs the picture at the top has room for: three shelves. The rows under it list them all.
    static let mostInThePicture = 6

    /// Whether there is a fridge: in a household, not paused, not in a decoy. Off, every screen is today's.
    var isOn = false
    /// The tubs, in any order: ``ordered`` lists them.
    var tubs: [HouseholdFridgeTub] = []
    /// This device's word in a sentence ("iPhone").
    var device = ""
    /// Whether Catch up in person is off on this device: leftovers neither come nor go, and the page says so.
    var catchUpIsOff = false

    /// The tubs newest first, by when they were cooked, then by dish: the same on every device.
    var ordered: [HouseholdFridgeTub] {
        tubs.sorted { $0.cookedAt == $1.cookedAt ? $0.key < $1.key : $0.cookedAt > $1.cookedAt }
    }

    /// The tubs still there at `now`: one past its last day has gone at the start of the day after, whatever the store has
    /// heard yet.
    func shown(at now: Date, calendar: Calendar = .current) -> [HouseholdFridgeTub] {
        isOn ? ordered.filter { HouseholdFridgeWording.age($0.cookedAt, now: now, calendar: calendar) <= Self.lastDay } : []
    }

    /// A tub that is there now; `nil` once it has gone.
    func tub(_ key: HouseholdDishKey) -> HouseholdFridgeTub? {
        isOn ? tubs.first { $0.key == key } : nil
    }

    /// Whether the Fridge helper shows in Log meal: while there is a tub.
    var hasTubs: Bool { isOn && !tubs.isEmpty }

    /// The lid of a tub: `nil` for its kind's own, or the colour of the next lid where more than one tub of its kind is in.
    /// Among tubs of one kind, in the order the rows list them (newest first, as the drawing `f3` has it), the first keeps its
    /// own lid.
    func lid(of tub: HouseholdFridgeTub) -> UInt32? {
        let kind = TubArt.kind(of: tub.content)
        let same = ordered.filter { TubArt.kind(of: $0.content) == kind }
        guard let place = same.firstIndex(where: { $0.key == tub.key }) else { return nil }
        return TubArt.lid(kind, place: place)
    }
}

/// What came of putting a dish away, or of Leftovers on a meal.
nonisolated enum HouseholdFridgePut: Equatable, Sendable {
    /// It is in the fridge now: this tub.
    case into(HouseholdDishKey)
    /// It was in already: one pot makes one tub. `by` is who put it away, by name; `nil` when it was this person, and nothing
    /// new opens then.
    case alreadyIn(by: String?)
    /// Not at this moment: no household, or it could not be written down.
    case notNow
}

/// What a strip's Undo takes back.
nonisolated enum HouseholdFridgeUndo: Equatable, Sendable {
    /// Put away, on the table: the dish goes back on it.
    case putAway(HouseholdDishKey)
    /// Leftovers, on a meal: the tub goes, and whatever it changed on the table comes back.
    case leftovers(HouseholdDishKey)
    /// Gone, on a tub: the tub is back.
    case gone(HouseholdDishKey)
}

/// Leftovers on one of today's meals in the Food tray, as the store answers for that meal; `nil` there means no button.
nonisolated struct HouseholdLeftoversOffer: Equatable, Sendable {
    /// The meal it is about.
    let mealID: UUID
    /// The dish's name, as the question says it.
    var dish: String
    /// When the dish was cooked: the tub's age counts from here.
    var cookedAt: Date
    /// Whether the question is asked. Alone in the household it isn't, and the dish goes in as the sharing says.
    var asks = true
    /// Whether Mine comes first, and is what goes in without the question: a household that shares the basics.
    var mineFirst = false
    /// The word of this device while iCloud sync is off and another device of the person's is in ("iPhone"): the line under
    /// the question then says where Mine stays. `nil` otherwise.
    var mineStaysOn: String?
}

/// One somebody else put away, for the notice that says one pot makes one tub.
nonisolated struct HouseholdFridgeAlreadyIn: Equatable, Sendable, Identifiable {
    /// Who put it away.
    let by: String
    /// The dish.
    let dish: String

    /// The pair.
    var id: String { by + "\u{1F}" + dish }
}
