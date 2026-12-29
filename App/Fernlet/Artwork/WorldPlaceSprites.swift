import FernletLook
import Foundation

/// Round 6's pixel art on the map (owner-approved 2026-10-25), key for key from the design page's own
/// tables (`ref.js`: HOUSE, HOTEL, CASE, ZEE): Sprout's house (`ref-home-arrive`), the hotel and Sprout's
/// suitcase (`ref-hotel`), and the night's z's (`ref-home-night`). Kept places stand as buildings
/// (``WorldPlaceBuildingArt``, draft 3).
nonisolated enum WorldPlaceSprites {
    /// The design's palette for homes and hotels.
    private static let palette: [Character: UInt32] = ["k": 0x4A2E1C, "r": 0xB4573E, "w": 0xF2E3C2, "y": 0xF2D58A,
                                                       "d": 0x7A4B2A, "b": 0x7E9CC4, "g": 0x5E844D]
    static let house = WorldSprite(rows: [".....kkk.....", "....krrrk....", "...krrrrrk...", "..krrrrrrrk..", ".krrrrrrrrrk.",
                                          "kkkkkkkkkkkkk", ".kwwwwwwwwwk.", ".kwyywwwyywk.", ".kwyywwwyywk.", ".kwwwwddwwwk.",
                                          ".kwwwwddwwwk.", ".kkkkkkkkkkk."], palette: palette)
    static let hotel = WorldSprite(rows: ["..kkkkkkkkk..", "..kgggggggk..", "..kkkkkkkkk..", "..kbbbbbbbk..", "..kbyybyybk..",
                                          "..kbbbbbbbk..", "..kbyybyybk..", "..kbbbbbbbk..", "..kbyybyybk..", "..kbbbbbbbk..",
                                          "..kbbbddbbk..", "..kbbbddbbk..", "..kkkkkkkkk.."], palette: palette)
    static let suitcase = WorldSprite(rows: [".kkk.", "k...k", "kdddk", "kdydk", "kdddk", "kkkkk"], palette: palette)
    static let zee = WorldSprite(rows: ["kkkk", "..k.", ".k..", "kkkk"], palette: ["k": 0xFFF6E2])

    /// Where a home's or hotel's sprite stands: its bottom right just left of the spot, so Sprout standing
    /// on the spot stands at its door.
    static func baseOffset(scale: CGFloat) -> CGSize {
        CGSize(width: -(13 * scale) / 2 - 16, height: -(12 * scale) / 2)
    }
}
