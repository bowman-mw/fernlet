import FernletLook
import Foundation

/// The pixel pictures on Your spaces' preset cards (`comp-space-add`, approved 2026-10-25): the hotel,
/// the apartment block and the house, copied key for key from the design session's table, and the ink
/// dumbbell for Full gym (the blue button's dumbbell in the design's ink).
nonisolated enum YourSpacesSprites {
    /// The design's palette for the buildings.
    private static let palette: [Character: UInt32] = [
        "k": WorldSprite.ink, "r": 0xB4573E, "w": 0xF2E3C2, "y": 0xF2D58A, "d": 0x7A4B2A, "b": 0x7E9CC4,
        "g": 0x5E844D, "s": 0xA9B4BE,
    ]
    static let hotel = WorldSprite(rows: ["kkkkkkkkk", "kgggggggk", "kkkkkkkkk", "kbbbbbbbk", "kbybyybbk", "kbbbbbbbk",
                                          "kbybbybbk", "kbbbddbbk", "kkkkkkkkk"], palette: palette)
    static let flats = WorldSprite(rows: ["..kkkkk..", "..ksssk..", "kkksssskk", "ksksysksk", "ksksssksk", "ksksysksk",
                                          "ksksssksk", "kssksdksk", "kkkkkkkkk"], palette: palette)
    static let house = WorldSprite(rows: ["....k....", "...krk...", "..krrrk..", ".krrrrrk.", "kkkkkkkkk", ".kwwwwwk.",
                                          ".kywwdwk.", ".kwwwdwk.", ".kkkkkkk."], palette: palette)
    static let dumbbell = WorldSprite(rows: WorldSprites.dumbbell.rows, palette: ["w": WorldSprite.ink])

    /// A preset's picture, by its frozen id.
    static func sprite(forTemplate id: String) -> WorldSprite {
        switch id {
        case "hotel-gym": hotel
        case "apartment-gym": flats
        case "home-setup": house
        default: dumbbell
        }
    }
}
