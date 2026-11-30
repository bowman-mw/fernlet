import Foundation

/// The drive card's white pixel icons (owner, 2026-11-30), drawn in the blue button's one-colour style beside the
/// dumbbell and the boot. New art, for the owner's look on the phone.
nonisolated enum WorldDriveSprites {
    /// A car from the side: roof, windows, body and two wheels (the button while riding along, and End ride).
    static let car = WorldSprite(
        rows: ["...wwwww...", "..w..w..w..", ".w...w...w.", "wwwwwwwwwww", "wwwwwwwwwww", "..ww...ww.."],
        palette: ["w": 0xFFFFFF])
}
