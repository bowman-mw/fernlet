// HouseholdGroceryBoard.swift
// Fernlet
//
// What the Groceries page, its sheets, the recipe book's third button and the planner's bottom button read of a household's
// groceries (step 3c), as one plain value kept in `HouseholdState.groceries`: the two lists with their baskets, the basics,
// what was carried in since the page was opened, and the words a sentence needs (the household's name, "iPhone", "iPad").
// Made again after every refresh and every act, never while a view draws. EMPTY with no household, in a decoy and with
// groceries switched off here: the recipe book's List button and the planner are then exactly today's.
//
// Nothing here says who put a line on, who ticked it, or when: there is no such thing to say.

import FernletDomainModel
import FernletHousehold
import Foundation

/// The household's groceries as the screens read them.
nonisolated struct HouseholdGroceryBoard: Equatable, Sendable {
    /// Where a line the person has open stands now.
    enum Standing: Equatable, Sendable {
        /// On a list, as it is now.
        case open(HouseholdGroceryLine)
        /// Ticked: in the basket, as it is now.
        case inBasket(HouseholdGroceryLine)
        /// On neither list any more: taken off, carried in, or moved to somebody's own list.
        case gone
    }

    /// The lines on both lists and in both baskets, and the basics.
    var shelf = HouseholdGroceryShelf()
    /// What was carried in since the page was opened, by list: what "Put something back" offers. Emptied when the page closes.
    var carried: [HouseholdGroceryList: HouseholdGroceryCarried] = [:]
    /// The list whose basket was carried in last.
    var lastCarried: HouseholdGroceryList?
    /// How the household shares food: where a dinner's things and a typed line start.
    var sharing = HouseholdSharing.mostMeals
    /// The household's name as a sentence says it.
    var household = ""
    /// This device's word in a sentence ("iPhone").
    var device = ""
    /// The word for another of the person's devices that is in ("iPad"); `nil` with none.
    var otherDevice: String?
    /// Whether the person's own iCloud sync is off here: Just you is then on this device only.
    var syncIsOff = false
    /// Whether the note that the arrow shows with sync off was closed here: it shows once.
    var syncNoteWasRead = false
    /// The one notice the household page shows now, for the top of the list too; `nil` for none. Never the one about sync.
    var notice: HouseholdNotice?
    /// Whether the household is paused on this device: the list can be read and not changed.
    var isPaused = false

    /// Whether there is a page at all: in a household, with groceries on here, and not in a decoy.
    var isOn: Bool { shelf.isOn }
    /// Whether anything may be changed.
    var mayWrite: Bool { shelf.mayWrite && !isPaused }

    /// Whether nothing is on either list or in either basket.
    var isEmpty: Bool { HouseholdGroceryList.allCases.allSatisfy { shelf.open($0).isEmpty && shelf.basket($0).isEmpty } }

    /// The notice for the top of the list out of those the household page has. Never the one about sync, which Just you's sign says;
    /// and with none, that Fernlet has to be updated where a newer one wrote something on either list: a basket then stays though
    /// everything that can be seen is ticked.
    static func notice(of notices: [HouseholdNotice], shelf: HouseholdGroceryShelf) -> HouseholdNotice? {
        notices.first { $0 != .syncOff } ?? (shelf.hasNewerRows ? .updateFernlet : nil)
    }

    /// Where `line` stands now. By the rows behind it: what a line shows may have changed while it was open.
    func standing(of line: HouseholdGroceryLine) -> Standing {
        let items = Set(line.parts.map(\.item))
        func isIt(_ other: HouseholdGroceryLine) -> Bool { other.parts.contains { items.contains($0.item) } }
        if let open = shelf.open(line.list).first(where: isIt) { return .open(open) }
        if let ticked = shelf.basket(line.list).first(where: isIt) { return .inBasket(ticked) }
        return .gone
    }
}

// MARK: - Which dinners?

/// One dinner the sheet offers: planned by the person, or picked from the recipe book.
nonisolated struct HouseholdGroceryChoice: Equatable, Identifiable, Sendable {
    /// Its card: the same recipe planned on two days has two.
    let id: String
    /// The recipe, by the id the recipe book knows it by.
    let recipe: UUID
    /// Its name.
    let name: String
    /// The day it is planned for; `nil` for one picked from the recipe book.
    var day: Date?
    /// The meal it is planned for; `nil` where the plan doesn't say.
    var meal: MealType?
    /// How many things it needs.
    let things: Int
    /// How many it cooks for, to begin with; `nil` for a web recipe whose lines go on as the page wrote them.
    var cookFor: Int?
    /// Set when it is on the list already: it then starts without a tick, and ticking it asks.
    var alreadyOn: HouseholdGroceryDinner?

    /// Whether the button counts it as a dinner: "Add 2 dinners", or "Add 2" with a breakfast among them.
    var isDinner: Bool { meal == nil || meal == .dinner }
}

/// What Which dinners? opens with.
nonisolated struct HouseholdGroceryWeek: Equatable, Sendable {
    /// What is planned in that week, in order: this week's from today on. Every meal, not only dinners.
    var dinners: [HouseholdGroceryChoice] = []
    /// How many planned dinners are left out, because their recipe isn't on this device, or one that recipe uses isn't.
    var missing = 0

    /// The planner's week with `day` in it, `later` weeks on.
    static func interval(of day: Date, later: Int = 0, calendar: Calendar = .current) -> DateInterval? {
        calendar.date(byAdding: .weekOfYear, value: later, to: calendar.startOfDay(for: day)).flatMap { calendar.dateInterval(of: .weekOfYear, for: $0) }
    }
}

/// One dinner to add, as the person left its card.
nonisolated struct HouseholdGroceryPick: Equatable, Sendable {
    /// The recipe.
    let recipe: UUID
    /// How many to cook for; `nil` as the recipe has it, and for a web recipe.
    let cookFor: Int?
}
