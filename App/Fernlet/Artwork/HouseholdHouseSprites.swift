// HouseholdHouseSprites.swift
// Fernlet
//
// The household's house in pixels (step 4a), key for key from the approved drawings' `SPR` table (`sprites_built.js`,
// `s4_common.js`): the bigger house on the map (`house2`), the room's furniture and plants, and the tiles' icons. The lamp and
// the picture are the shared table's own (`HouseholdTableSprites`), the basket and Sprout's house the map's.

import FernletHousehold
import FernletLook
import SwiftUI

/// The house's pixel art.
nonisolated enum HouseholdHouseSprites {
    private static let ink = WorldSprite.ink

    /// The bigger house the household's home draws on the map (`house2`, the owner's pick of 2026-12-14): a chimney, two lit
    /// windows and a door. 14 by 13.
    static let house2 = WorldSprite(
        rows: ["..........kk..", ".....k....kk..", "....krk...kk..", "...krrrk..kk..", "..krrrrrk.kk..", ".krrrrrrrkkk..", "krrrrrrrrrrrk.",
               "kkkkkkkkkkkkkk", ".kwwwwwwwwwwk.", ".kwyywwwwyywk.", ".kwyywddwyywk.", ".kwwwwddwwwwk.", ".kkkkkkkkkkkk."],
        palette: ["k": ink, "r": 0xB4573E, "w": 0xF2E3C2, "y": 0xF2D58A, "d": 0x7A4B2A])

    /// A sofa.
    static let sofa = WorldSprite(rows: [".kkkkkkkkkk.", ".kRRRRRRRRk.", ".kRRRRRRRRk.", "kkRRRRRRRRkk", "kRkkkkkkkkRk", "kRRRRRRRRRRk", "kkkkkkkkkkkk", ".kk......kk."],
                                  palette: ["k": ink, "R": 0x7E9CC4])
    /// A bench.
    static let bench = WorldSprite(rows: ["kkkkkkkkkkkk", "kRRRRRRRRRRk", "kkkkkkkkkkkk", "..k......k..", "..k......k..", ".kkk....kkk."],
                                   palette: ["k": ink, "R": 0xB4573E])
    /// A rug.
    static let rug = WorldSprite(rows: [".kkkkkkkkkk.", "kRRwRRRRwRRk", "kRwRRwwRRwRk", "kRRwRRRRwRRk", ".kkkkkkkkkk."],
                                 palette: ["k": ink, "R": 0xB67073, "w": 0xFFF1D6])
    /// A shelf of books.
    static let shelf = WorldSprite(rows: ["kkkkkkkkk", "kBrRgbBBk", "kkkkkkkkk", "kBBgyRrBk", "kkkkkkkkk", "kBrBBgyBk", "kkkkkkkkk"],
                                   palette: ["k": ink, "B": 0xA86A34, "r": 0xC8553D, "R": 0xB67073, "g": 0x72A364, "b": 0x7E9CC4, "y": 0xF2C14E])
    /// A pot of basil.
    static let basil = WorldSprite(rows: ["..gg.gg...", ".gGgggGg..", "ggggGgggg.", ".gGggggGgg", "..ggGggg..", "...gggg...", ".kkkkkkk..", ".kOOOOOk..",
                                          "..kOOOk...", "..kkkkk..."],
                                   palette: ["k": ink, "g": 0x5E844D, "G": 0x8DB050, "O": 0xC77B4A])
    /// A monstera.
    static let monstera = WorldSprite(rows: ["..ggg..gg.", ".ggdggggdg", "gggggdgggg", "gdgg.ggdg.", ".gg.g.gg..", "...ggg....", "....g.....", "..kkkkkk..",
                                             "..kBBBBk..", "...kBBk...", "...kkkk..."],
                                      palette: ["k": ink, "g": 0x3F6B45, "d": 0x6E9A55, "B": 0x7E9CC4])
    /// A cactus.
    static let cactus = WorldSprite(rows: ["....kk....", "...kggk...", ".k.kgGk.k.", "kgkkgGkkgk", "kggggGgggk", ".kkkgGkkk.", "...kgGk...", "..kkkkkk..",
                                           "..kYYYYk..", "...kYYk...", "...kkkk..."],
                                    palette: ["k": ink, "g": 0x5E844D, "G": 0x8DB050, "Y": 0xE8B83A])
    /// A daisy.
    static let daisy = WorldSprite(rows: [".w.w.", "wwyww", ".wyw.", "..g..", ".gg..", "..g..", "kkkkk", "kOOOk", ".kkk."],
                                   palette: ["k": ink, "w": 0xFFFDF8, "y": 0xF2C14E, "g": 0x5E844D, "O": 0xC77B4A])
    /// A sprig (`plant0`).
    static let sprig = WorldSprite(rows: ["..g..", ".gg..", "..gg.", "..g..", "kkkkk", "kOOOk", ".kOk.", ".kkk."],
                                   palette: ["k": ink, "g": 0x5E844D, "O": 0xC77B4A])
    /// The Gym tile's dumbbell, in ink.
    static let dumbbell = WorldSprite(rows: [".kk.....kk.", "kkk.....kkk", "kkkkkkkkkkk", "kkk.....kkk", ".kk.....kk."], palette: ["k": ink])
    /// The Pets tile's paw.
    static let paw = WorldSprite(rows: [".k...k.", "kk.k.kk", "...k...", ".kkkkk.", "kkkkkkk", "kkkkkkk", ".kk.kk."], palette: ["k": ink])

    /// What `thing` looks like.
    static func sprite(_ thing: HouseholdHouseThing) -> WorldSprite {
        switch thing {
        case .sofa: sofa
        case .bench: bench
        case .lamp: HouseholdTableSprites.lamp
        case .rug: rug
        case .picture: HouseholdTableSprites.picture
        case .shelf: shelf
        case .basil: basil
        case .monstera: monstera
        case .cactus: cactus
        case .daisy: daisy
        case .sprig: sprig
        }
    }

    /// Decorate's list, in the drawing's order (`ITEMS`).
    static let listOrder: [HouseholdHouseThing] = [.sofa, .lamp, .rug, .picture, .shelf, .basil, .monstera, .cactus, .bench, .daisy, .sprig]
}
