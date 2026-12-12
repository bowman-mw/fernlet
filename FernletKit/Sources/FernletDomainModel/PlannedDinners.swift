import Foundation

// Dinners planned from a recipe this device may not have (household step 2d; household plan section 18, rule 13; spec
// section 16). A day's plan holds recipe ids and syncs with the person's days, so a household recipe planned on the
// phone, which is in the household, arrives on an iPad that is not. Until now an id nothing answered to was dropped
// without a word, because a recipe that was deleted leaves the same thing behind. The two are told apart by the name a
// household recipe's entry carries, and by the deletion marks, which are kept for good.

/// One planned dinner as a device can show it.
public nonisolated struct PlannedDinner: Equatable, Sendable, Identifiable {
    /// Where its recipe is.
    public enum Place: Equatable, Sendable {
        /// On this device: a recipe like any other.
        case here
        /// In a household this device is not in, or does not show: "A household recipe, so it isn't on this iPad."
        case householdElsewhere
        /// It was in the household this device is in, and is not any more: "It isn't shared anymore."
        case notSharedAnymore
        /// Not said: a decoy session shows the name and nothing else.
        case unsaid
    }

    /// The plan's entry.
    public let entry: PlannedMealEntry
    /// Where its recipe is.
    public let place: Place

    /// The recipe's id: a day holds one entry a recipe.
    public var id: UUID { entry.recipeID }
    /// The name to show when no recipe answers; `nil` when the entry has none (an older build wrote the day).
    public var name: String? { entry.householdRecipeName }
    /// Whether a recipe answers to it here.
    public var isOnThisDevice: Bool { place == .here }

    /// Makes a dinner.
    public init(entry: PlannedMealEntry, place: Place) {
        self.entry = entry
        self.place = place
    }
}

/// Reads a plan whose recipes may not all be here.
public nonisolated struct PlannedDinners {
    /// Whether a recipe answers to an id on this device.
    private let isHere: (UUID) -> Bool
    /// The recipe ids this device knows were deleted: their dinners are dropped, as before. `nil` when this device keeps
    /// no marks (its storage syncs with nothing): an id nothing answers to is then dropped unless its entry has a name.
    /// Asked only about an entry with no name that nothing answers to, as ``knowsAHousehold`` is: most plans have none, and
    /// to answer takes a look in the store.
    private let deletedIDs: () -> Set<UUID>?
    /// What to say of a dinner that is not here.
    private let elsewhere: PlannedDinner.Place
    /// Whether this device knows that the person is, or was, in a household. Only then may an entry with no name be one of a
    /// household's recipes: most people never had one, and an id nothing answers to is then an old deletion.
    private let knowsAHousehold: () -> Bool

    /// Makes a reading.
    public init(isHere: @escaping (UUID) -> Bool, deletedIDs: @escaping @autoclosure () -> Set<UUID>?, elsewhere: PlannedDinner.Place = .householdElsewhere,
                knowsAHousehold: @escaping @autoclosure () -> Bool) {
        self.knowsAHousehold = knowsAHousehold
        self.isHere = isHere
        self.deletedIDs = deletedIDs
        self.elsewhere = elsewhere
    }

    /// The dinners of one day, in plan order: one not on this device is one plain row, and counts.
    public func dinners(_ entries: [PlannedMealEntry]) -> [PlannedDinner] {
        entries.compactMap { entry in
            if isHere(entry.recipeID) { return PlannedDinner(entry: entry, place: .here) }
            return isMissing(entry) ? PlannedDinner(entry: entry, place: elsewhere) : nil
        }
    }

    /// How many different dinners of `entries` a shopping list made here leaves out: its text says so.
    public func missingCount(_ entries: [PlannedMealEntry]) -> Int {
        Set(entries.filter { !isHere($0.recipeID) && isMissing($0) }.map(\.recipeID)).count
    }

    private func isMissing(_ entry: PlannedMealEntry) -> Bool {
        if entry.householdRecipeName != nil { return true }
        guard knowsAHousehold(), let deletedIDs = deletedIDs() else { return false }
        return !deletedIDs.contains(entry.recipeID)
    }
}
