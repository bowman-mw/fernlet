// HouseholdFridgeActions.swift
// Fernlet
//
// What the fridge's screens can do (household step 4d), as one value of closures the store makes and hands them
// (`household.fridgeActions`), like `HouseholdTableActions` for the table. Every closure is safe to call at any moment: in a
// decoy, while paused, with no household, or for a tub that is not there any more, it does nothing and answers `nil`, no or
// `.notNow`.

import FernletDomainModel
import FernletHousehold
import Foundation

/// Everything the fridge's screens can do. Made by the store; ``inert`` does nothing.
struct HouseholdFridgeActions {
    // MARK: Putting away

    /// Put away, on a dish of the table: it becomes a tub, or it was in already (one pot makes one tub).
    var putAway: @MainActor (HouseholdDishKey) async -> HouseholdFridgePut
    /// Leftovers on one of today's meals in the Food tray: how the button asks, read each time the tray draws; `nil` is no
    /// button (no household, a decoy, a meal past its 4 days, one that can't be a tub).
    var leftoversOffer: @MainActor (Meal) -> HouseholdLeftoversOffer?
    /// Leftovers, answered: the meal's dish goes in as Mine, or as anyone's.
    var leftovers: @MainActor (_ meal: UUID, _ isMine: Bool) async -> HouseholdFridgePut

    // MARK: A tub

    /// Gone: the tub leaves, for everyone, or from this person's own fridge where it is Mine.
    var gone: @MainActor (HouseholdDishKey) async -> Bool
    /// A strip's Undo.
    var undo: @MainActor (HouseholdFridgeUndo) async -> Bool
    /// Make it anyone's, on a Mine tub.
    var makeAnyones: @MainActor (HouseholdDishKey) async -> Bool
    /// Make it mine, on a tub of one's own that is anyone's.
    var makeMine: @MainActor (HouseholdDishKey) async -> Bool

    // MARK: Eating

    /// Adds what the person had of a tub to their day, as one log with one Undo, tells `reporter` which meal it is, and notes
    /// that they had some ("You had some"). Nobody else hears of the amount.
    var eat: @MainActor (_ helping: HouseholdTableHelping, _ reporter: MealLogReporter) -> Void
    /// Add its ingredients to the list, on a tub that came with a recipe.
    var addIngredients: @MainActor (HouseholdDishKey) -> Void

    // MARK: The page

    /// Turn it on: Catch up in person, on this device.
    var turnOnCatchUp: @MainActor () async -> Bool

    /// Actions that do nothing.
    static var inert: HouseholdFridgeActions {
        HouseholdFridgeActions(
            putAway: { _ in .notNow }, leftoversOffer: { _ in nil }, leftovers: { _, _ in .notNow }, gone: { _ in false }, undo: { _ in false },
            makeAnyones: { _ in false }, makeMine: { _ in false }, eat: { _, _ in }, addIngredients: { _ in }, turnOnCatchUp: { false })
    }
}
