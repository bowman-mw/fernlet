import FernletLook
import SwiftUI
import FernletDomainModel

/// The closet's and the Creation Studio's pixel icons (game feel item 4, review page "Sprout's Closet",
/// approved 2026-12-02), copied key for key from that page's sprite table. One-colour icons use the World
/// ink, so ``WorldSpriteView`` draws them cream on dark paper.
nonisolated enum ClosetSprites {
    private static let ink = WorldSprite.ink

    // Tab and Studio-chip icons, one per wearable type.
    static let cap = WorldSprite(rows: ["..kkkkk...", ".kRRRRRk..", "kRRRRRRRk.", "kRRRRRRRkk", "kkkkkkkkkk"],
                                 palette: ["k": ink, "R": 0xB4573E])
    static let glasses = WorldSprite(rows: [".kkk...kkk.", "k...kkk...k", "k...k.k...k", ".kkk...kkk."],
                                     palette: ["k": ink])
    static let scarf = WorldSprite(rows: [".kkkkkk.", "kBBBBBBk", ".kkkkBBk", "....kBBk", "....kBBk", "....kkkk"],
                                   palette: ["k": ink, "B": 0x7E9CC4])
    static let flower = WorldSprite(rows: ["..kPk..", ".kPPPk.", "kPPyPPk", ".kPPPk.", "..kPk..", "...g...", "..gg...", "...g..."],
                                    palette: ["k": ink, "P": 0xD98AA0, "y": 0xF2C14E, "g": 0x4E7A48])

    // Controls.
    static let sort = WorldSprite(rows: [".k...kkkk", "kkk......", ".k...kkk.", ".k.......", ".k...kk..", "kkk......", ".k...k..."],
                                  palette: ["k": ink])
    static let palette = WorldSprite(rows: [".kkkkk.", "kRk.Gk.", "k.....k", "kBk.Yk.", "k....kk", ".kkkkk."],
                                     palette: ["k": ink, "R": 0xC46B5A, "G": 0x5E844D, "B": 0x5B7C99, "Y": 0xE0A458])
    static let tag = WorldSprite(rows: ["..kkkkk", ".k....k", "k..k..k", "k.....k", ".k....k", "..kkkkk"],
                                 palette: ["k": ink])
    static let undo = WorldSprite(rows: ["..k......", ".kk......", "kkkkkkk..", ".kk....k.", "..k.....k", "........k", "......kk."],
                                  palette: ["k": ink])
    static let mirror = WorldSprite(rows: ["kkkk.kkkk", "k..k.kGGk", "k..k.kGGk", "k..k.kGGk", "kkkk.kkkk"],
                                    palette: ["k": ink, "G": 0x5E844D])

    // Starter pieces (owner's pick Q1 A).
    static let sproutLeaf = WorldSprite(rows: ["....kk.", "..kkGGk", ".kGGhGk", ".kGhGGk", "kGGGk..", "kk....."],
                                        palette: ["k": 0x2F4A2A, "G": 0x72A364, "h": 0xA9C990])
    static let flowerHat = WorldSprite(rows: [".kPk.kPk.", "kPPPkPPPk", ".kPkykPk.", "..kyyyk..", ".kPkykPk.", "kPPPkPPPk", ".kPk.kPk."],
                                       palette: ["k": ink, "P": 0xF2CFC0, "y": 0xE0A458])
    static let sleepCap = WorldSprite(rows: [".......kk", ".....kkwk", "...kkMMk.", "..kMMMMk.", ".kMMMMMk.", "kwwwwwwwk", "kkkkkkkkk"],
                                      palette: ["k": ink, "M": 0x6E5A8A, "w": 0xFFF1D6])
    static let mug = WorldSprite(rows: ["kkkkkk...", "kTTTTkkk.", "kTTTTk.k.", "kTTTTkkk.", "kTTTTk...", ".kkkk...."],
                                 palette: ["k": ink, "T": 0xE0A458])
    static let book = WorldSprite(rows: ["kkkkkkk", "kGGGGwk", "kGyyGwk", "kGGGGwk", "kGGGGwk", "kkkkkkk"],
                                  palette: ["k": ink, "G": 0x4C6B3C, "y": 0xF2C14E, "w": 0xFFF1D6])
    static let weight = WorldSprite(rows: [".kk.....kk.", "kSk.....kSk", "kSkkkkkkkSk", "kSk.....kSk", ".kk.....kk."],
                                    palette: ["k": ink, "S": 0x9C9A92])
    static let bottle = WorldSprite(rows: ["..kk..", ".kwwk.", ".kkkk.", "kBBBBk", "kBhBBk", "kBBBBk", "kBBBBk", ".kkkk."],
                                    palette: ["k": ink, "B": 0x5FB8D9, "h": 0xD8F2FF, "w": 0xFFF1D6])

    /// The icon on a tab, a Studio chip and an empty slot beside Sprout.
    static func icon(for slot: ItemSlot) -> WorldSprite {
        switch slot {
        case .hat: cap
        case .face: glasses
        case .body: scarf
        case .heldItem: flower
        }
    }

    /// A starter piece's tile art.
    static func art(for starter: ClosetStarter) -> WorldSprite {
        switch starter {
        case .sproutLeaf: sproutLeaf
        case .flower: flowerHat
        case .glasses: glasses
        case .scarf: scarf
        case .sleepCap: sleepCap
        case .mug: mug
        case .book: book
        case .dumbbell: weight
        case .waterBottle: bottle
        }
    }
}
