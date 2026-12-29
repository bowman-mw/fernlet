import SwiftUI

/// The pixel icons the Food screens draw that the World's shared table (`WorldSprites`) doesn't hold:
/// the capture camera, the capture button's scan mark, Recent's clock, Import's link, the ⓘ, the macro tiles' drumstick, wheat and drop,
/// the label document, the camera-off sign, share, the open-page globe and the flash bolt.
///
/// Copied key for key from the approved kit's sprite table (World Review Batch 3, `kit.js` `SPR`), so the
/// app draws what the owner approved. One-colour icons use the design's ink alone, so `WorldSpriteView`
/// draws them in the ink token and they stay visible on dark paper.
public nonisolated enum FoodSprites {
    /// A one-colour icon's palette: the design's ink alone (`WorldSprite.isMonoInk`).
    private static let ink: [Character: UInt32] = ["k": WorldSprite.ink]

    /// A one-colour ink icon.
    private static func mono(_ rows: [String]) -> WorldSprite {
        WorldSprite(rows: rows, palette: ink)
    }

    /// The capture camera on the moss button (`SPR.camera`): paper body, blue lens.
    public static let camera = WorldSprite(
        rows: ["..kkk.....", "kkkkkkkkkk", "kwwwwwwwwk", "kwwkkkwwwk", "kwkbbbkwwk", "kwwkkkwwwk", "kwwwwwwwwk", "kkkkkkkkkk"],
        palette: ["k": WorldSprite.ink, "w": 0xFFF6E2, "b": 0x6F98B6])
    /// The scan mark on the moss capture button: corner brackets round barcode bars, so the button reads
    /// as a scanner (the paper camera read as a folder, owner 2026-11-29). Not from the approved kit.
    public static let scan = mono([
        "kkk.....kkk", "k.........k", "..k.kk.kk..", "..k.kk.kk..", "..k.kk.kk..",
        "..k.kk.kk..", "..k.kk.kk..", "k.........k", "kkk.....kkk"
    ])
    public static let clock = mono([".kkkkk.", "k..k..k", "k..k..k", "k..kk.k", "k.....k", "k.....k", ".kkkkk."])
    public static let link = mono(["....kkk", "...k..k", "..k.k.k", ".k.k.k.", "k.k.k..", "k..k...", "kkk...."])
    public static let info = mono([".kkkkk.", "k..k..k", "k.....k", "k..k..k", "k..k..k", "k..k..k", ".kkkkk."])
    public static let doc = mono(["kkkkk..", "k...kk.", "k.....k", "k.kkk.k", "k.....k", "k.kkk.k", "k.....k", "kkkkkkk"])
    public static let cameraOff = mono(["..kkk...k", "kkkkkk.k.", "k....kk.k", "k...kk..k", "k..kk...k", "k.kk....k", "kkk.....k", "kkkkkkkkk"])
    public static let share = mono(["....k....", "...kkk...", "..k.k.k..", "....k....", "....k....", "kk..k..kk", "k.......k", "k.......k", "kkkkkkkkk"])
    public static let globe = mono([".kkkkk.", "k..k..k", "kkkkkkk", "k..k..k", "kkkkkkk", "k..k..k", ".kkkkk."])
    public static let bolt = mono(["..kk.", ".kk..", "kkkkk", "..kk.", ".kk..", "kk...", "k...."])
    public static let barcode = mono(["k.kk.k.kk", "k.kk.k.kk", "k.kk.k.kk", "k.kk.k.kk", "k.kk.k.kk", "k.kk.k.kk"])
    /// The macro tiles' protein (`SPR.drumstick`).
    public static let drumstick = WorldSprite(
        rows: ["....kkk..", "...krrrk.", "..krrrrrk", "..krrrrk.", ".kkrrrk..", "kwk.kk...", "kwwk.....", ".kk......"],
        palette: ["k": WorldSprite.ink, "r": 0xB8543D, "w": 0xFFF6E2])
    /// The macro tiles' carbs (`SPR.wheat`).
    public static let wheat = WorldSprite(
        rows: ["...k...", "..kgk..", ".kgkgk.", "..kgk..", ".kgkgk.", "..kgk..", "...k...", "...k...", "...k..."],
        palette: ["k": WorldSprite.ink, "g": 0xD2973B])
    /// The macro tiles' fat (`SPR.fatdrop`).
    public static let fatDrop = WorldSprite(
        rows: ["...k...", "..kyk..", ".kyyyk.", "kyyhyyk", "kyyyyyk", "kyyyyyk", ".kyyyk.", "..kkk.."],
        palette: ["k": WorldSprite.ink, "y": 0xE8C35A, "h": 0xFFF2B0])
    /// The photo library (`SPR.photo2`): a framed picture with a green hill.
    public static let library = WorldSprite(
        rows: ["kkkkkkkk", "kwwwwwwk", "kwccccwk", "kwccccwk", "kwccccwk", "kwwwwwwk", "kwwwwwwk", "kkkkkkkk"],
        palette: ["k": WorldSprite.ink, "w": 0xFFFDF8, "c": 0x8DB879])
}
