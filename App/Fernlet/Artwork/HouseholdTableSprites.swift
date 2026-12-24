import FernletLook
import Foundation

/// The table's own pixel art, key for key from the drawings' `SPR` table.
nonisolated enum HouseholdTableSprites {
    private static let ink = WorldSprite.ink
    /// A loaf of bread.
    static let bread = WorldSprite(rows: ["...kkkkk...", ".kkbbkbbkk.", "kbbbkbbkbbk", "kbbkbbkbbbk", "kcccccccccK", "kkkkkkkkkkk"],
                                   palette: ["k": ink, "K": ink, "b": 0xD9964A, "c": 0xF0D6A4])
    /// The lamp over the table.
    static let lamp = WorldSprite(rows: ["..kkkk..", ".kyyyyk.", "kyyyyyyk", "kkkkkkkk", "...kk...", "...kk...", "...kk...", "..kkkk.."],
                                  palette: ["k": ink, "y": 0xF2D58A])
    /// The picture on the wall.
    static let picture = WorldSprite(rows: ["kkkkkkkkk", "kYYYYYYYk", "kYccccgYk", "kYccgggYk", "kYgggggYk", "kYYYYYYYk", "kkkkkkkkk"],
                                     palette: ["k": ink, "Y": 0xE8B83A, "c": 0xBFD9E8, "g": 0x72A364])

    /// What stands on the table for a dish.
    @MainActor static func dish(_ icon: DishArt.Icon) -> WorldSprite { icon == .bakery ? bread : HouseholdJoinSprites.pot }
}
