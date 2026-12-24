import FernletLook
import Foundation
import WorldMapStore

/// The drive card's white pixel icons (owner, 2026-11-30), drawn in the blue button's one-colour style beside the
/// dumbbell and the boot. New art, for the owner's look on the phone.
nonisolated enum WorldDriveSprites {
    /// A car from the side: roof, windows, body and two wheels (the button while riding along, and End ride).
    static let car = WorldSprite(
        rows: ["...wwwww...", "..w..w..w..", ".w...w...w.", "wwwwwwwwwww", "wwwwwwwwwww", "..ww...ww.."],
        palette: ["w": 0xFFFFFF])

    /// A train from the front: the windscreen, the lamps and the rails.
    static let train = WorldSprite(
        rows: [".wwwwwww.", "ww.....ww", "w.......w", "w.......w", "wwwwwwwww", "wwwwwwwww", "w.wwwww.w", "wwwwwwwww",
               ".w.....w.", "w.......w"],
        palette: ["w": 0xFFFFFF])

    /// A bus from the side: a row of windows, the door and two wheels.
    static let bus = WorldSprite(
        rows: ["wwwwwwwwwwww", "w..w..w..w.w", "w..w..w..w.w", "wwwwwwwwwwww", "wwwwwwwwwwww", ".www....www.", "..w......w.."],
        palette: ["w": 0xFFFFFF])

    /// A boat: a flag on its mast over the hull.
    static let boat = WorldSprite(
        rows: [".....w......", ".....ww.....", ".....www....", ".....wwww...", ".....w......", "wwwwwwwwwwww", ".wwwwwwwwww.",
               "..wwwwwwww.."],
        palette: ["w": 0xFFFFFF])

    /// The icon for what the drive is: the train, the bus or the boat.
    static func sprite(for label: WornRideLabel) -> WorldSprite {
        switch label {
        case .train: train
        case .bus: bus
        case .boat: boat
        }
    }
}
