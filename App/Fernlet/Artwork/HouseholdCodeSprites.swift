import FernletHousehold
import FernletLook
import Foundation

/// The household code screens' sprites, key for key from the approved drawings.
nonisolated enum HouseholdCodeSprites {
    /// The design's ink.
    private static let ink = WorldSprite.ink

    /// A phone, face on (`phone2`).
    static let phone = WorldSprite(
        rows: [".kkkkkk.", "kcccccck", "kcccccck", "kcccccck", "kcccccck", "kcccccck", "kcccccck", "kkkkkkkk", "kkkwwkkk", ".kkkkkk."],
        palette: ["k": ink, "c": 0xCFE7F0, "w": 0xFFFDF8])
    /// A tablet, side on (`pad2`).
    static let pad = WorldSprite(
        rows: ["kkkkkkkkkkkk", "kcccccccccck", "kcccccccccck", "kcccccccccck", "kcccccccccck", "kcccccccccck", "kcccccccccck",
               "kcccccccccck", "kkkkkwwkkkkk"],
        palette: ["k": ink, "c": 0xCFE7F0, "w": 0xFFFDF8])
    /// Two people (`people`).
    static let people = WorldSprite(
        rows: [".kk...kk.", "kkkk.kkkk", ".kk...kk.", "kkkk.kkkk", "kkkkkkkkk", "kkkk.kkkk"],
        palette: ["k": ink])
    /// The household's cloud (`cloud`, the joining screens' own, not the weather's).
    static let cloud = WorldSprite(
        rows: ["....kkkk....", "..kkwwwwkk..", ".kwwwwwwwwk.", "kwwwwwwwwwwk", "kwwwwwwwwwwk", ".kkkkkkkkkk."],
        palette: ["k": ink, "w": 0xDCEBF2])
    /// The house (`house`, the household page's).
    static let house = WorldSprite(
        rows: [".....k.....", "....krk....", "...krrrk...", "..krrrrrk..", ".krrrrrrrk.", "kkkkkkkkkkk", ".kwwwwwwwk.",
               ".kwyywwddk.", ".kwyywwddk.", ".kkkkkkkkk."],
        palette: ["k": ink, "r": 0xB4573E, "w": 0xF2E3C2, "y": 0xF2D58A, "d": 0x7A4B2A])
    /// The household's key Sprout carries (`key`).
    static let key = WorldSprite(
        rows: [".kkk......", "ky.yk.....", "ky.ykkkkkk", "ky.yk.k.k.", ".kkk......"],
        palette: ["k": ink, "y": 0xF2C14E])

    /// The sprite for a device of this kind: a phone unless it is an iPad.
    static func device(_ kind: HouseholdDeviceKind) -> WorldSprite {
        kind == .iPad ? pad : phone
    }
}
