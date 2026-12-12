import Foundation

// A dinner planned from a recipe this device does not have (household step 2d; household plan section 18, "What goes
// up, and when", rule 13). A day's plan holds recipe ids and syncs with the person's days, and a household recipe's
// id can be planned on the person's phone, which is in the household, and arrive on an iPad that is not. Until now
// an id nothing answered to was dropped without a word, because a recipe that was deleted leaves the same thing
// behind. The two are told apart by the deletion marks, which are kept for good.

/// One planned dinner as a device can show it.
public nonisolated struct PlannedDinner: Equatable, Sendable, Identifiable {
    /// The plan's entry.
    public let entry: PlannedMealEntry
    /// Whether a recipe answers to it here. `false`: one plain row that says it is not on this device.
    public let isOnThisDevice: Bool

    /// The recipe's id: a day holds one entry a recipe.
    public var id: UUID { entry.recipeID }

    /// Makes a dinner.
    public init(entry: PlannedMealEntry, isOnThisDevice: Bool) {
        self.entry = entry
        self.isOnThisDevice = isOnThisDevice
    }
}

/// Reads a plan whose recipes may not all be here.
public nonisolated enum PlannedDinners {
    /// The dinners of one day, in plan order.
    ///
    /// - Parameters:
    ///   - entries: The day's plan.
    ///   - isHere: Whether a recipe answers to an id on this device.
    ///   - deletedIDs: The recipe ids this device knows were deleted: their dinners are dropped, as before. `nil`
    ///     when this device keeps no marks (its storage syncs with nothing, so nothing can arrive that it has no
    ///     recipe for): every id nothing answers to is dropped.
    public static func dinners(_ entries: [PlannedMealEntry], isHere: (UUID) -> Bool, deletedIDs: Set<UUID>?) -> [PlannedDinner] {
        entries.compactMap { entry in
            if isHere(entry.recipeID) { return PlannedDinner(entry: entry, isOnThisDevice: true) }
            guard let deletedIDs, !deletedIDs.contains(entry.recipeID) else { return nil }
            return PlannedDinner(entry: entry, isOnThisDevice: false)
        }
    }

    /// How many different dinners of `recipeIDs` a shopping list made here leaves out: its text says so.
    public static func missingCount(_ recipeIDs: [UUID], isHere: (UUID) -> Bool, deletedIDs: Set<UUID>?) -> Int {
        guard let deletedIDs else { return 0 }
        return Set(recipeIDs).filter { !isHere($0) && !deletedIDs.contains($0) }.count
    }
}
