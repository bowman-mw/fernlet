// HouseholdGroceryValues.swift
// FernletHousehold
//
// What a screen and the desk say to each other about the shared grocery list (household step 3c): the two lists, an amount, a
// line and the rows it stands for, one of the basics, a dinner that is on the list, and a thing to add. VALUES ONLY: the bytes
// of a row are `HouseholdGroceryBody`, how rows become lines is `HouseholdGroceryShelf`, and what is done is `HouseholdGroceryDesk`.
//
// NOTHING HERE SAYS WHO OR WHEN. A joint row has no author, and the order things were added in is kept to the minute and only
// used to sort: no screen words it.

import FernletDomainModel
import Foundation

/// The two lists of the Groceries page.
public nonisolated enum HouseholdGroceryList: String, CaseIterable, Sendable, Codable {
    /// Everyone's: joint rows on the household's shelves.
    case everyones
    /// Just you: rows in the person's own drawer, never sent to the household.
    case mine

    /// The other one: where the two arrows take a line.
    public var other: HouseholdGroceryList { self == .everyones ? .mine : .everyones }
}

/// How much of something.
public nonisolated enum HouseholdGroceryAmount: Hashable, Sendable {
    /// Nothing was said.
    case none
    /// A number and a unit. `unit` is a frozen token (`RecipeUnit`'s raw value), or the size or portion word a recipe's line
    /// was chosen by ("medium", "clove"), as the recipe page shows it; each device words it. `grams` is what it all weighs, for
    /// a portion the recipe page shows with its grams ("1 medium (118 g)").
    case measure(Double, unit: String, grams: Double? = nil)
    /// As somebody typed it: "1 box".
    case text(String)
}

/// One row a line stands for: one thing for one dinner, or one typed thing.
public nonisolated struct HouseholdGroceryPart: Hashable, Sendable, Identifiable {
    /// The row's item.
    public let item: HouseholdItemID
    /// The dinner it is for, where this device may show it: never on Everyone's for a recipe that is not shared.
    public let dinnerName: String?
    /// Which recipe that is, where it may be shown: its item in the household, or its own id for one that is not in it.
    public let recipe: HouseholdItemID?
    /// How many servings the dinner was added for; `nil` for a recipe that goes on as a page wrote it.
    public let cookFor: Int?
    /// Its share of the amount.
    public let amount: HouseholdGroceryAmount
    /// The lines of one "add this dinner" share this, with a name or without.
    let batch: HouseholdItemID?
    /// The digest of the row as it was read: what a change, a tick or a clearing was made from.
    let row: Data

    /// The row's item.
    public var id: HouseholdItemID { item }
    /// Whether it came with a dinner, whatever may be said of which.
    public var isForADinner: Bool { batch != nil }

    /// Makes a part. The desk makes real ones; this one is for tests and for the app's pictures of the page.
    public init(item: HouseholdItemID, dinnerName: String? = nil, recipe: HouseholdItemID? = nil, cookFor: Int? = nil,
                amount: HouseholdGroceryAmount = .none, batch: HouseholdItemID? = nil, row: Data = Data()) {
        self.item = item
        self.dinnerName = dinnerName
        self.recipe = recipe
        self.cookFor = cookFor
        self.amount = amount
        self.batch = batch
        self.row = row
    }
}

/// Where something stands on the list: the minute it was added, its place among what was added with it, then its id, so that
/// every device lists alike. For sorting only.
public nonisolated struct HouseholdGroceryPlace: Hashable, Comparable, Sendable {
    /// Minutes since 1970.
    public let minute: Int64
    /// Its place among the things of one adding.
    public let position: Int
    /// Breaks ties.
    public let item: HouseholdItemID

    /// Makes a place.
    public init(minute: Int64, position: Int, item: HouseholdItemID) {
        self.minute = minute
        self.position = position
        self.item = item
    }

    /// The minute, then the position, then the item.
    public static func < (lhs: HouseholdGroceryPlace, rhs: HouseholdGroceryPlace) -> Bool {
        (lhs.minute, lhs.position, lhs.item) < (rhs.minute, rhs.position, rhs.item)
    }
}

/// The rows a screen saw behind a line, as they were then. What a screen holds on to while a line is open: it is not the same
/// any more once anything of the line changed.
public nonisolated struct HouseholdGrocerySeen: Hashable, Sendable {
    /// The digest of each row, by its item.
    let rows: [HouseholdItemID: Data]
}

/// One line of a list, as it is drawn: the same thing for two dinners is one line.
public nonisolated struct HouseholdGroceryLine: Hashable, Sendable, Identifiable {
    /// The same for as long as the line is there: the list, and the row of it that was added first. Ticking keeps it.
    public let id: String
    /// Which list it is on.
    public let list: HouseholdGroceryList
    /// Its name as it was saved: a catalog food's frozen name (draw it with the food-name lookup), or what somebody typed.
    public let name: String
    /// How much in all.
    public let amount: HouseholdGroceryAmount
    /// Whether it is in the basket.
    public let isTicked: Bool
    /// The rows it stands for, in the order they were added. Never empty.
    public let parts: [HouseholdGroceryPart]
    /// Where it stands. A line keeps its place whatever is done to it.
    public let addedKey: HouseholdGroceryPlace

    /// The rows behind it, as they were read.
    public var seen: HouseholdGrocerySeen {
        HouseholdGrocerySeen(rows: Dictionary(parts.map { ($0.item, $0.row) }, uniquingKeysWith: { first, _ in first }))
    }

    /// The dinners it is for, as far as they may be named, each once, in the order they were added.
    public var dinnerNames: [String] {
        var seen: Set<String> = []
        return parts.compactMap(\.dinnerName).filter { seen.insert($0).inserted }
    }

    /// Makes a line. The shelf makes real ones; this one is for tests and for the app's pictures of the page.
    public init(list: HouseholdGroceryList, name: String, amount: HouseholdGroceryAmount = .none, isTicked: Bool = false,
                parts: [HouseholdGroceryPart], addedKey: HouseholdGroceryPlace) {
        id = "\(list.rawValue)/\(addedKey.item.hex)"
        self.list = list
        self.name = name
        self.amount = amount
        self.isTicked = isTicked
        self.parts = parts
        self.addedKey = addedKey
    }
}

/// One of the household's basics.
public nonisolated struct HouseholdGroceryBasic: Hashable, Sendable, Identifiable {
    /// The row's item: a digest of the folded name (`HouseholdGroceryNames.basicID(_:)`).
    public let id: HouseholdItemID
    /// Its name, as it was typed or as Fernlet suggests it.
    public let name: String

    /// Makes one.
    public init(id: HouseholdItemID, name: String) {
        self.id = id
        self.name = name
    }
}

/// A dinner that is on a list, as far as this device knows which it is: what the dinner sheet says "On the list" of.
public nonisolated struct HouseholdGroceryDinner: Hashable, Sendable {
    /// The recipe's item in the household, or its own id for one that is not shared.
    public let recipe: HouseholdItemID
    /// How many times it is on the list.
    public let times: Int
    /// What it was added for the last time; `nil` for a recipe that goes on as a page wrote it.
    public let cookFor: Int?

    /// Makes one.
    public init(recipe: HouseholdItemID, times: Int, cookFor: Int?) {
        self.recipe = recipe
        self.times = times
        self.cookFor = cookFor
    }
}

/// Something to put on a list.
public nonisolated struct HouseholdGroceryNew: Hashable, Sendable {
    /// The dinner it is for.
    public struct Dinner: Hashable, Sendable {
        /// The recipe's id in the person's own book, or the id a household's recipe is shown under.
        public let recipeBookID: UUID
        /// Its item in the household, or ``HouseholdItemID/init(uuid:)`` of its own id for one that is not in it.
        public let recipeItem: HouseholdItemID
        /// Its name, for Just you and for this device's notes: a row of Everyone's says the household's own name for it.
        public let name: String
        /// How many servings it is added for; `nil` for a recipe that goes on as a page wrote it.
        public let cookFor: Int?
        /// Whether the recipe is in the household now, as the app knows it. When it is not, or the household's row says it isn't,
        /// nothing on Everyone's says which dinner it was.
        public let isShared: Bool

        /// Makes a dinner.
        public init(recipeBookID: UUID, recipeItem: HouseholdItemID, name: String, cookFor: Int?, isShared: Bool) {
            self.recipeBookID = recipeBookID
            self.recipeItem = recipeItem
            self.name = name
            self.cookFor = cookFor
            self.isShared = isShared
        }
    }

    /// The name to save: a catalog food's frozen one, or the words of the line.
    public let name: String
    /// How much.
    public let amount: HouseholdGroceryAmount
    /// The names to look for among the basics: the frozen one and the one this device shows.
    public let matchNames: [String]
    /// What it is for, when it comes with a dinner.
    public let dinner: Dinner?

    /// Makes one. Without `matchNames` its own name is looked for.
    public init(name: String, amount: HouseholdGroceryAmount = .none, matchNames: [String]? = nil, dinner: Dinner? = nil) {
        self.name = name
        self.amount = amount
        self.matchNames = matchNames ?? [name]
        self.dinner = dinner
    }
}

/// What a person made of a line they held open.
public nonisolated struct HouseholdGroceryEdit: Hashable, Sendable {
    /// Its name.
    public var name: String
    /// The amount of each row, by its item. A row that is not in it keeps its own.
    public var amounts: [HouseholdItemID: HouseholdGroceryAmount]
    /// The list it is to be on.
    public var list: HouseholdGroceryList

    /// Makes an edit.
    public init(name: String, amounts: [HouseholdItemID: HouseholdGroceryAmount], list: HouseholdGroceryList) {
        self.name = name
        self.amounts = amounts
        self.list = list
    }

    /// The line as it stands: what its sheet opens with.
    public init(_ line: HouseholdGroceryLine) {
        self.init(name: line.name, amounts: Dictionary(line.parts.map { ($0.item, $0.amount) }, uniquingKeysWith: { first, _ in first }), list: line.list)
    }
}

/// What became of a change to a line somebody had open.
public nonisolated enum HouseholdGroceryChange: Equatable, Sendable {
    /// It is written.
    case done
    /// Somebody ticked it meanwhile: ask "Put it back with my change" (`HouseholdGroceryDesk.putBack(_:with:)`).
    case tickedMeanwhile
    /// Somebody took it off meanwhile: ask the same.
    case goneMeanwhile
    /// It can't be written on this device: paused, a newer Fernlet wrote it, or Just you takes nothing more here (full, or it
    /// could not be read). Nothing changed, and whoever asked keeps what the person typed.
    case refused
}

/// What was last carried in from one list, kept until the page is left: for "Put something back".
public nonisolated struct HouseholdGroceryCarried: Equatable, Sendable {
    /// The lines that were in the basket and were not put back since.
    public let lines: [HouseholdGroceryLine]
    /// Whether the whole list was ticked ("That's everything."), or something stayed on it ("Carried in").
    public let wasEverything: Bool

    /// Makes one.
    public init(lines: [HouseholdGroceryLine], wasEverything: Bool) {
        self.lines = lines
        self.wasEverything = wasEverything
    }
}
