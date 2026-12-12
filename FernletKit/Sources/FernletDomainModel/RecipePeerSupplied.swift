import Foundation

// Whether somebody else wrote a recipe's words. A recipe of the person's own can hold them: one a friend sent, a copy kept
// from a household, My version of somebody's. The mark says so for AI and for screening, and is never taken off by a copy.

nonisolated extension RecipeDefinition {
    /// The `source` of a recipe somebody else sent: FROZEN, it is stored and shared.
    public static let peerSuppliedSource = "imported"

    /// Whether somebody else wrote its words: one a friend sent or a household shared, or a web page whose link they chose.
    public var isPeerSupplied: Bool {
        source == Self.peerSuppliedSource || webImport?.sourceIsPeerSupplied == true
    }

    /// Marks its words as somebody else's. A web recipe keeps saying it came from the web, with the mark on its link.
    public mutating func markPeerSupplied() {
        if webImport == nil { source = Self.peerSuppliedSource } else { webImport?.sourceIsPeerSupplied = true }
    }
}
