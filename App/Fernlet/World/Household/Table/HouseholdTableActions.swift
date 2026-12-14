// HouseholdTableActions.swift
// Fernlet
//
// What the screens of the shared table (step 3b) can do, as one value of closures the store makes and hands them
// (`household.tableActions`), like `HouseholdGroceryActions` for the groceries. Every closure is safe to call at any moment: in
// a decoy, while paused, with no household, or for a dish that is not there any more, it does nothing and answers `nil` or no.

import FernletDomainModel
import FernletHousehold
import Foundation

/// Everything the table's screens can do. Made by the store; ``inert`` does nothing.
struct HouseholdTableActions {
    // MARK: The line on the strip

    /// The line about the table for a meal that was just logged, read again each time the strip draws; `nil` for a meal that has
    /// nothing to do with it, and the strip is then today's.
    var line: @MainActor (_ meal: UUID, _ type: MealType?) -> HouseholdTableLine?
    /// The line for the cook of this recipe that is finished and not answered yet: on All done once it has been up for a minute,
    /// and on the card on Food. `nil` until then, and for every other recipe.
    var cookLine: @MainActor (_ recipe: UUID) -> HouseholdTableLine?
    /// Take off, or Put on the table. Returns whether that is written down; ``line`` says afterwards where the dish stands.
    var turn: @MainActor (HouseholdTableLine) async -> Bool

    // MARK: A dish

    /// Takes a dish of the person's own off.
    var takeOff: @MainActor (HouseholdDishKey) async -> Bool
    /// Says that a dish is all eaten.
    var allEaten: @MainActor (HouseholdDishKey) async -> Bool
    /// Undo of either.
    var putBack: @MainActor (HouseholdDishKey) async -> Bool
    /// Yes, keep both: the person did have it twice.
    var keepBoth: @MainActor (HouseholdDishKey) -> Void
    /// Takes one of the two meals out of the person's day.
    var removeMeal: @MainActor (HouseholdTableMeal) -> Void
    /// Reports a dish: it stops showing here, and its cook is blocked. Returns whether that is done.
    var report: @MainActor (HouseholdDishKey) async -> Bool

    // MARK: Having some

    /// Adds these to the person's day, as one log with one Undo, and tells `reporter` which meals they are.
    var add: @MainActor (_ helpings: [HouseholdTableHelping], _ reporter: MealLogReporter) -> Void
    /// Done with these on None: they aren't asked about again.
    var hadNone: @MainActor ([HouseholdDishKey]) -> Void
    /// Not now, on the card.
    var notNow: @MainActor () -> Void

    // MARK: The page

    /// The table's page came on screen.
    var pageOpened: @MainActor () -> Void
    /// Turn it on: Catch up in person, on this device.
    var turnOnCatchUp: @MainActor () async -> Bool

    /// Actions that do nothing.
    static var inert: HouseholdTableActions {
        HouseholdTableActions(
            line: { _, _ in nil }, cookLine: { _ in nil }, turn: { _ in false }, takeOff: { _ in false }, allEaten: { _ in false }, putBack: { _ in false },
            keepBoth: { _ in }, removeMeal: { _ in }, report: { _ in false }, add: { _, _ in }, hadNone: { _ in }, notNow: {}, pageOpened: {},
            turnOnCatchUp: { false })
    }
}
