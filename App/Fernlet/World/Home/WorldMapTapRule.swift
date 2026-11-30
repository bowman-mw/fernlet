import Foundation

/// What a tap on Home's map may open while the person rides along (owner, 2026-11-30: "you should be able to click on a
/// plane and see the information while driving"): a live plane's card always, as on foot; a worn way's sheet or a subway
/// hop only on foot, as since the ferry and train paths (they are about rides already kept, never the one under way).
nonisolated enum WorldMapTapRule {
    /// Whether a tap may open a plane's card: riding along or not.
    static func opensPlanes(isRiding: Bool) -> Bool { true }

    /// Whether a tap may open a worn way's sheet or a subway hop: only on foot.
    static func opensWays(isRiding: Bool) -> Bool { !isRiding }
}
