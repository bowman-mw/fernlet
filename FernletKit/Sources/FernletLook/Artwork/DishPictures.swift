import Foundation

/// The pictures ``DishArt`` draws that the app shares: four food pictures the silly-stat stamps also show
/// (`WorldStampArt`), and four roof-sign emblems the place buildings also wear (`WorldPlaceBuildingArt`).
///
/// They are drawn once, here, and the app's stamp and building art read them from here, so a dish and its
/// stamp or building can never drift apart. This module knows nothing of the buildings or the places they
/// stand for, which live beside the location history.
public nonisolated enum DishPictures {
    /// A steaming cup: a drink.
    public static let cup = WorldSprite(rows: [".s.s....", "s.s.....", "kkkkkk..", "kwwwwkkk", "kwwwwk.k", "kwwwwkkk", ".kkkk..."],
                                        palette: ["k": 0x4A2E1C, "s": 0x9FB6C4, "w": 0xFFF1D6])
    /// A pizza slice.
    public static let pizza = WorldSprite(rows: ["kkkkkkkk", "kyryyyrk", ".kyyryk.", ".kyyyyk.", "..kryk..", "..kyyk..", "...kk..."],
                                          palette: ["k": 0x4A2E1C, "r": 0xC8553D, "y": 0xF2C14E])
    /// A steaming bowl: a soup or stew.
    public static let bowl = WorldSprite(rows: ["..s.s.s.", ".s.s.s..", "kkkkkkkk", "kffgfffk", ".kbbbbk.", "..kkkk.."],
                                         palette: ["b": 0xC8553D, "f": 0xE6B566, "g": 0x7FA545, "k": 0x4A2E1C, "s": 0x9FB6C4])
    /// A banana.
    public static let banana = WorldSprite(rows: ["......kk", ".....kyk", "....kyyk", "k..kyyk.", "kkkyyyk.", ".kyyyk..", "..kkk..."],
                                           palette: ["k": 0x4A2E1C, "y": 0xF2C14E])

    /// A steaming noodle bowl, as rows of ink (k) on clear.
    public static let noodlesEmblem: [String] = ["..k..k..k..", ".k..k..k...", "..k..k..k..", "kkkkkkkkkkk", "k.k.k.k.k.k", ".k.......k.", "..kkkkkkk.."]
    /// A loaf, as rows of ink (k) on clear.
    public static let bakeryEmblem: [String] = ["...kkkkk...", ".kk..k..kk.", "k...k..k..k", "k..k..k...k", "k.........k", "kkkkkkkkkkk"]
    /// A tankard, as rows of ink (k) on clear.
    public static let barEmblem: [String] = [".kkkkk....", "k.k.k.k...", "kkkkkkkkk.", "k.....k.k.", "k.k...k.k.", "k.....k.k.", "k...k.kkk.", "k.....k...",
                                             "kkkkkkk..."]
    /// An ice cream cone, as rows of ink (k) on clear.
    public static let iceCreamEmblem: [String] = ["..kkk..", ".k...k.", "k.....k", "kkkkkkk", ".k.k.k.", ".kk.kk.", "..k.k..", "..kkk..", "...k..."]
}
