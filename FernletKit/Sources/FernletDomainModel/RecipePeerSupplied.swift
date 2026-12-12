import Foundation

// Whether somebody else wrote a recipe's words. A recipe of the person's own can hold them: one a friend sent, a copy kept
// from a household, My version of somebody's. The mark says so for AI and for screening, and is never taken off by a copy.

nonisolated extension RecipeDefinition {
    /// The `source` of a recipe a friend sent: FROZEN, it is stored and shared.
    public static let peerSuppliedSource = "imported"
    /// The `source` of one of a household's that somebody else wrote, and of a copy or a version of it: FROZEN likewise.
    public static let householdSource = "household"

    /// Whether somebody else wrote its words: one a friend sent or a household shared, or a web page whose link they chose.
    public var isPeerSupplied: Bool {
        source == Self.peerSuppliedSource || isFromAHousehold || webImport?.sourceIsPeerSupplied == true
    }

    /// Whether somebody of a household the person is or was in wrote its words.
    public var isFromAHousehold: Bool { source == Self.householdSource }

    /// Marks its words as those of somebody in a household, and a web recipe's link as theirs.
    public mutating func markFromAHousehold() {
        source = Self.householdSource
        if webImport != nil { webImport?.sourceIsPeerSupplied = true }
    }
}
