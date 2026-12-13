// HouseholdGroceryNotes.swift
// FernletHousehold
//
// What this device alone remembers about the grocery list (household step 3c): which recipe a dinner on Everyone's was, where
// the others are not told because that recipe isn't shared (the owner's pick of 2026-12-13). With it the dinner sheet can say
// "On the list", and the arrow to Just you gives a line its dinner back. It never syncs, it is in no row, and it goes with the
// household's folder: one small file beside the food ledger.

import Foundation

/// The dinners this device put on Everyone's without naming them. A plain value; ``HouseholdGroceryFiling`` writes it down.
public nonisolated struct HouseholdGroceryNotes: Codable, Equatable, Sendable {
    /// The most dinners remembered; the oldest go first.
    static let maxDinners = 200

    /// One dinner.
    struct Dinner: Codable, Equatable, Sendable {
        /// The recipe's own id, or its item while it was shared, as hex.
        var recipe: String
        /// Its name.
        var name: String
        /// How many servings it was added for.
        var cookFor: Int?
        /// When it was added, in minutes since 1970.
        var minute: Int64
    }

    /// The household this is about, as hex. One of another household is never used (``of(_:filing:)``).
    var household = ""
    /// The dinners, by the id their rows share (hex).
    private(set) var dinners: [String: Dinner] = [:]

    /// Nothing remembered.
    public init() {}

    /// The notes written down for `household`, or empty ones.
    @MainActor
    static func of(_ household: HouseholdID, filing: any HouseholdGroceryFiling) -> HouseholdGroceryNotes {
        if let kept = filing.loadGroceryNotes(), kept.household == household.hex { return kept }
        var fresh = HouseholdGroceryNotes()
        fresh.household = household.hex
        return fresh
    }

    /// The dinner the rows of `batch` are for.
    func dinner(of batch: HouseholdItemID) -> HouseholdGroceryFor? {
        guard let held = dinners[batch.hex], let recipe = HouseholdHex.bytes(held.recipe).flatMap({ HouseholdItemID($0) }) else { return nil }
        return HouseholdGroceryFor(recipe: recipe, name: held.name, cookFor: held.cookFor)
    }

    /// Remembers which dinner the rows of `batch` are for.
    mutating func note(_ dinner: HouseholdGroceryFor, batch: HouseholdItemID, minute: Int64) {
        dinners[batch.hex] = Dinner(recipe: dinner.recipe.hex, name: dinner.name, cookFor: dinner.cookFor, minute: minute)
        guard dinners.count > Self.maxDinners else { return }
        let oldest = dinners.min { ($0.value.minute, $0.key) < ($1.value.minute, $1.key) }
        if let oldest { dinners[oldest.key] = nil }
    }

    /// Forgets the dinners none of whose rows is on a list any more.
    mutating func keepOnly(_ batches: Set<HouseholdItemID>) {
        let kept = Set(batches.map(\.hex))
        dinners = dinners.filter { kept.contains($0.key) }
    }
}

/// Where the notes are written on this device. The app keeps them in the household's own folder (complete protection, out of
/// device backups, gone with Delete Everything).
@MainActor
public protocol HouseholdGroceryFiling: AnyObject {
    /// The notes as last written; `nil` when there are none or they can't be read.
    func loadGroceryNotes() -> HouseholdGroceryNotes?
    /// Writes the notes. Returns whether they are written.
    func saveGroceryNotes(_ notes: HouseholdGroceryNotes) -> Bool
}

/// The same in memory, for a household with no folder and for tests.
@MainActor
public final class HouseholdGroceryMemoryFiling: HouseholdGroceryFiling {
    private var notes: HouseholdGroceryNotes?

    /// An empty place.
    public init() {}

    /// The notes as last written.
    public func loadGroceryNotes() -> HouseholdGroceryNotes? { notes }

    /// Keeps the notes.
    public func saveGroceryNotes(_ notes: HouseholdGroceryNotes) -> Bool {
        self.notes = notes
        return true
    }
}
