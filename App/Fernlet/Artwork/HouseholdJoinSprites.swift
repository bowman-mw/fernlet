import FernletLook
import Foundation

/// The joining screens' icons the app had no sprite for, key for key from the drawings' `SPR` table
/// (`household-joining-2c/sprites2.js` and the game-feel kit).
nonisolated enum HouseholdJoinSprites {
    private static let ink = WorldSprite.ink
    /// The pot: We share most meals, Only when you're together.
    static let pot = WorldSprite(rows: ["....kk....", "..kkkkkk..", ".kRRRRRRk.", "kkkkkkkkkk", "kRRrRRRRRk", "kRRrRRRRRk",
                                        "kRRRRRRRRk", ".kRRRRRRk.", "..kkkkkk.."], palette: ["k": ink, "R": 0xB4573E, "r": 0xE09A80])
    /// The door: You can leave any time.
    static let door = WorldSprite(rows: ["kkkkkkk", "kBBBBBk", "kBBBBBk", "kBBBByk", "kBBBBBk", "kBBBBBk", "kkkkkkk"],
                                  palette: ["k": ink, "B": 0xA86A34, "y": 0xF2C14E])
    /// A phone, as a device: another device leaves.
    static let phone = WorldSprite(rows: [".kkkkkk.", "kcccccck", "kcccccck", "kcccccck", "kcccccck", "kcccccck", "kcccccck",
                                          "kkkkkkkk", "kkkwwkkk", ".kkkkkk."], palette: ["k": ink, "c": 0xCFE7F0, "w": 0xFFFDF8])
    /// An iPad: "Does Sam still have one that's in?".
    static let pad = WorldSprite(rows: ["kkkkkkkkkkkk", "kcccccccccck", "kcccccccccck", "kcccccccccck", "kcccccccccck",
                                        "kcccccccccck", "kcccccccccck", "kcccccccccck", "kkkkkwwkkkkk"],
                                 palette: ["k": ink, "c": 0xCFE7F0, "w": 0xFFFDF8])
    /// A pine on the grass around the house.
    static let pine = WorldSprite(rows: ["...k...", "..kgk..", ".kgggk.", "..kgk..", ".kgggk.", "kgggggk", "kkkdkkk", "...d..."],
                                  palette: ["k": 0x2F4A2A, "g": 0x4E7A48, "d": 0x6B4A2E])
    /// A flower on the grass.
    static let flower = WorldSprite(rows: [".p.", "pyp", ".p."], palette: ["p": 0xE49AAE, "y": 0xF2D58A])
    /// A window in the room.
    static let window = WorldSprite(rows: ["kkkkkkkkk", "kbbbkbbbk", "kbbbkbbbk", "kkkkkkkkk", "kgggkgggk", "kgggkgggk",
                                           "kkkkkkkkk"], palette: ["k": 0x5A3A22, "b": 0xBFD9E8, "g": 0x9CC47E])
    /// A potted plant in the room.
    static let plant = WorldSprite(rows: [".g.g.", "ggggg", ".ggg.", "..k..", ".rrr.", ".rrr."],
                                   palette: ["g": 0x5E844D, "k": 0x4A2E1C, "r": 0xB4573E])
}
