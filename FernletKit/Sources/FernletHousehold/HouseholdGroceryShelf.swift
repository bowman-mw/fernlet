// HouseholdGroceryShelf.swift
// FernletHousehold
//
// The two grocery lists and the basics as one device reads them (household step 3c): worked out of the replica and the person's
// drawer, and kept as a value until the next refresh or edit. READ ONLY: whatever changes goes through `HouseholdGroceryDesk`.

import FernletDomainModel
import Foundation

/// The household's groceries, as this device reads them.
public nonisolated struct HouseholdGroceryShelf: Equatable, Sendable {
    /// Whether the rows were read: a list that is empty before that is not known to be empty.
    public internal(set) var isRead = false
    /// Whether this device takes part in the household now. Everything else is empty when it does not.
    public internal(set) var isIn = false
    /// Whether groceries are on for this device. Off: no list, no basics, and nothing of either is written from here.
    public internal(set) var isOn = false
    /// Whether anything may be written now.
    public internal(set) var mayWrite = false
    /// Everyone's lines that are not ticked, in the order they were added.
    public internal(set) var everyones: [HouseholdGroceryLine] = []
    /// Everyone's basket: the ticked ones.
    public internal(set) var everyonesBasket: [HouseholdGroceryLine] = []
    /// Just you: the lines that are not ticked.
    public internal(set) var mine: [HouseholdGroceryLine] = []
    /// The basket of Just you.
    public internal(set) var mineBasket: [HouseholdGroceryLine] = []
    /// The household's basics, by name.
    public internal(set) var basics: [HouseholdGroceryBasic] = []
    /// The dinners on either list whose recipe this device knows.
    public internal(set) var dinners: [HouseholdGroceryDinner] = []
    /// How many rows of each list a newer Fernlet wrote: kept, never shown here, and never cleared.
    public internal(set) var newerRows: [HouseholdGroceryList: Int] = [:]

    /// How many more rows Just you takes on this device. None without the person's drawer (it could not be read), or with a full one.
    public internal(set) var justYouRoom = 0
    /// The lines of Just you while groceries are off here: still in the drawer, shown nowhere, and lost when the person leaves.
    public internal(set) var mineWhileOff: [HouseholdGroceryLine] = []

    /// No household.
    public init() {}

    /// A shelf made of lines, for tests and for the app's pictures of the page. Ticked lines go to their basket.
    public init(lines: [HouseholdGroceryLine], basics: [HouseholdGroceryBasic] = [], dinners: [HouseholdGroceryDinner] = [],
                mayWrite: Bool = true) {
        isRead = true
        isIn = true
        isOn = true
        justYouRoom = HouseholdDrawer.maxRows
        self.mayWrite = mayWrite
        self.basics = basics
        self.dinners = dinners
        take(lines)
    }

    /// Puts lines where they belong.
    mutating func take(_ lines: [HouseholdGroceryLine]) {
        let sorted = lines.sorted { $0.addedKey < $1.addedKey }
        func of(_ list: HouseholdGroceryList, ticked: Bool) -> [HouseholdGroceryLine] { sorted.filter { $0.list == list && $0.isTicked == ticked } }
        everyones = of(.everyones, ticked: false)
        everyonesBasket = of(.everyones, ticked: true)
        mine = of(.mine, ticked: false)
        mineBasket = of(.mine, ticked: true)
    }

    /// What is still to get on a list.
    public func open(_ list: HouseholdGroceryList) -> [HouseholdGroceryLine] { list == .everyones ? everyones : mine }

    /// What is in a list's basket.
    public func basket(_ list: HouseholdGroceryList) -> [HouseholdGroceryLine] { list == .everyones ? everyonesBasket : mineBasket }

    /// Whether a newer Fernlet wrote anything on either list: "Some things can't be changed on this iPhone until you update."
    public var hasNewerRows: Bool { newerRows.values.contains { $0 > 0 } }

    /// The dinner, when it is on a list: what the dinner sheet says "On the list" of, and asks about before adding it again.
    public func dinner(_ recipe: HouseholdItemID) -> HouseholdGroceryDinner? { dinners.first { $0.recipe == recipe } }
}
