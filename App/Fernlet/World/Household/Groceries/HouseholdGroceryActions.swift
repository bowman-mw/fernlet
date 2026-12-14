// HouseholdGroceryActions.swift
// Fernlet
//
// What the groceries screens of step 3c can do, as one value of closures the store makes and hands them
// (`household.groceryActions`), like `HouseholdFoodActions` for the products. Every closure is safe to call at any moment: in
// a decoy, while paused, with no household, or for a line that is not there any more, it does nothing and answers `nil`, no
// or done. What a list can't take is `.refused`, with nothing written: the screen keeps what was typed and says so. A line is handed over as the screen showed it: an act on it is on exactly the rows the person saw.

import FernletHousehold
import Foundation

/// Everything the groceries screens can do. Made by the store; ``inert`` does nothing.
struct HouseholdGroceryActions {
    // MARK: The page

    /// The Groceries page opened: the list is read more often while it shows.
    var pageOpened: @MainActor () -> Void
    /// It closed: what was carried in is let go of, and can't be put back any more.
    var pageClosed: @MainActor () -> Void
    /// The person pulled down. Returns when the refresh that answers it is over.
    var refresh: @MainActor () async -> Void

    // MARK: Adding

    /// What the person has planned in the planner's week with this day in it: in this week, also with `nil`, from today on.
    var week: @MainActor (_ day: Date?) -> HouseholdGroceryWeek
    /// Pick another recipe: every recipe of the book, by name.
    var recipes: @MainActor () -> [HouseholdGroceryChoice]
    /// Puts what these dinners need on the lists, as the household's setting says.
    var add: @MainActor (_ dinners: [HouseholdGroceryPick]) -> HouseholdGroceryChange
    /// Whether everything a recipe needs is known here: one it uses may not be on this device.
    var isWhole: @MainActor (_ recipe: UUID) -> Bool
    /// Puts one typed thing on a list.
    var addTyped: @MainActor (_ thing: HouseholdGroceryNew, _ list: HouseholdGroceryList) -> HouseholdGroceryChange
    /// Whether what is typed is one of the basics, under any of these names: the field then goes to Everyone's.
    var isBasic: @MainActor (_ names: [String]) -> Bool

    // MARK: A line

    /// Ticks a line: every row behind it goes into its list's basket.
    var tick: @MainActor (HouseholdGroceryLine) -> Void
    /// Puts a line back on its list, from the basket or from what was carried in.
    var putBack: @MainActor (HouseholdGroceryLine) -> Void
    /// Moves a line to the other list.
    var move: @MainActor (HouseholdGroceryLine) -> HouseholdGroceryChange
    /// Takes a line off the list, for everyone where it is everyone's.
    var remove: @MainActor (HouseholdGroceryLine) -> Void
    /// Saves a line's sheet over the line as it was when the sheet opened.
    var save: @MainActor (_ line: HouseholdGroceryLine, _ edit: HouseholdGroceryEdit) -> HouseholdGroceryChange
    /// Put it back with my change: the line goes back on its list, unticked, as the sheet says now.
    var putBackWithChange: @MainActor (_ line: HouseholdGroceryLine, _ edit: HouseholdGroceryEdit) -> HouseholdGroceryChange
    /// The note about sync that the arrow showed was closed: it doesn't show again here.
    var readSyncNote: @MainActor () -> Void

    // MARK: The basket

    /// Carry it in now: takes these lines of the basket, as the screen showed them, off the list for good.
    var carryIn: @MainActor (_ list: HouseholdGroceryList, _ lines: [HouseholdGroceryLine]) -> Void

    // MARK: The basics

    /// Adds a basic, for everyone.
    var addBasic: @MainActor (_ name: String) -> Void
    /// Takes a basic off, for everyone.
    var removeBasic: @MainActor (HouseholdGroceryBasic) -> Void

    /// Actions that do nothing.
    static var inert: HouseholdGroceryActions {
        HouseholdGroceryActions(
            pageOpened: {}, pageClosed: {}, refresh: {}, week: { _ in HouseholdGroceryWeek() }, recipes: { [] }, add: { _ in .done },
            isWhole: { _ in true }, addTyped: { _, _ in .done }, isBasic: { _ in false }, tick: { _ in }, putBack: { _ in }, move: { _ in .done }, remove: { _ in },
            save: { _, _ in .done }, putBackWithChange: { _, _ in .done }, readSyncNote: {}, carryIn: { _, _ in }, addBasic: { _ in },
            removeBasic: { _ in })
    }
}
