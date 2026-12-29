import FernletLook
import Foundation

/// One thing a finished onboarding step leaves on the map, behind its stone (the review page's props).
nonisolated enum OnboardingMapPropKind: Int, CaseIterable, Sendable {
    /// Stone 1 ("Make Sprout yours"): three flowers in Sprout's body colour.
    case flowers
    /// Stone 0 (Sprout's hello): a notice board.
    case board
    /// Stone 2 with a passcode: the gate shut, a gold lock on it.
    case gateShut
    /// Stone 2 without a passcode: the gate standing open.
    case gateOpen
    /// Stone 3: the house the logs live in.
    case house
    /// Stone 3 with iCloud: a cloud over the house.
    case cloud
    /// Stone 4: a signpost.
    case sign
    /// Stone 5: a mailbox.
    case mailbox
    /// Stone 6: a basket.
    case basket
    /// Stone 7: the flag at the end of the walk.
    case flag
}

/// The onboarding map's own pixel art (design review "Fernlet Onboarding Walk", 2026-12-02): the props the steps
/// leave behind and the stepping stones, copied key for key from that page's drawing code, as ``WorldSprites`` is
/// from its page. Drawn at ``OnboardingMapLayout/art`` points a pixel.
nonisolated enum OnboardingMapArt {
    /// The design's ink, every prop's outline.
    static let ink: UInt32 = 0x4A2E1C

    /// The flowers by stone 1, their petals in `body` (Sprout's body colour, `0xRRGGBB`).
    static func flowers(body: UInt32) -> WorldSprite {
        WorldSprite(rows: [".C...C...C.", "CyC.CyC.CyC", ".C...C...C.", ".g...g...g.", ".g...g...g."],
                    palette: ["C": body, "g": 0x3D6B39, "y": 0xF2C14E])
    }

    /// The notice board by stone 1.
    static let board = WorldSprite(rows: [".kkkkkkkkk.", "kbbbbbbbbbk", "kbwwbwwbwwk", "kbwwbwwbwwk", "kbbbbbbbbbk", ".kkkkkkkkk.", "..k.....k..", "..k.....k.."],
                                   palette: ["b": 0xC98E54, "k": ink, "w": 0xFFF6E2])
    /// The gate by stone 2, shut, with its gold lock.
    static let gateShut = WorldSprite(rows: ["k.........k", "kkkkkkkkkkk", "kwkwkwkwkwk", "kkkkYYYkkkk", "kwkwYkYwkwk", "kkkkkkkkkkk", "k.........k", "k.........k"],
                                      palette: ["Y": 0xF2C14E, "k": ink, "w": 0xE0AE74])
    /// The gate by stone 2, standing open.
    static let gateOpen = WorldSprite(rows: ["k.........k", "kkk.......k", "kwk.......k", "kkk.......k", "kwk.......k", "kkk.......k", "k.........k", "k.........k"],
                                      palette: ["k": ink, "w": 0xE0AE74])
    /// The house by stone 3.
    static let house = WorldSprite(rows: [".....k.....", "....krk....", "...krrrk...", "..krrrrrk..", ".krrrrrrrk.", "kkkkkkkkkkk", ".kwwwwwwwk.", ".kwyywwddk.", ".kwyywwddk.", ".kkkkkkkkk."],
                                   palette: ["d": 0x7A4B2A, "k": ink, "r": 0xB4573E, "w": 0xF2E3C2, "y": 0xF2D58A])
    /// The cloud over the house when the logs sync to iCloud.
    static let cloud = WorldSprite(rows: ["...cc......", "..cccc.cc..", ".ccccccccc.", "..sssssss.."],
                                   palette: ["c": 0xFFFFFF, "s": 0xD7E6EF])
    /// The signpost by stone 4.
    static let sign = WorldSprite(rows: ["..kkkkkk.", ".kwwwwwwk", "..kkkkkk.", "....k....", "kkkkkkk..", "kwwwwwk..", "kkkkkkk..", "....k....", "....k...."],
                                  palette: ["k": ink, "w": 0xE0AE74])
    /// The mailbox by stone 5.
    static let mailbox = WorldSprite(rows: [".kkkkk..", "kBBBBBkR", "kBBwBBkR", "kkkkkkk.", "...k....", "...k....", "...k...."],
                                     palette: ["B": 0x7E9CC4, "R": 0xB4573E, "k": ink, "w": 0xFFFDF8])
    /// The basket by stone 6.
    static let basket = WorldSprite(rows: ["..kkkkk..", ".k.r.g.k.", "kkkkkkkkk", "kbBbBbBbk", "kBbBbBbBk", ".kbBbBbk.", "..kkkkk.."],
                                    palette: ["B": 0xA86A34, "b": 0xC98A4A, "g": 0x8DB050, "k": ink, "r": 0xD9532F])
    /// The flag by stone 7, at the end of the walk.
    static let flag = WorldSprite(rows: ["kk.......", "kTTTTTT..", "kTTwwTTT.", "kTTTTTTT.", "kTTTTT...", "k........", "k........", "k........", "k........", "kk......."],
                                  palette: ["T": 0x5FB8C9, "k": ink, "w": 0xFFFFFF])

    /// The sprite for `kind`; the flowers take `body`, Sprout's body colour.
    static func sprite(_ kind: OnboardingMapPropKind, body: UInt32 = WorldCompanionLook.leaf) -> WorldSprite {
        switch kind {
        case .flowers: flowers(body: body)
        case .board: board
        case .gateShut: gateShut
        case .gateOpen: gateOpen
        case .house: house
        case .cloud: cloud
        case .sign: sign
        case .mailbox: mailbox
        case .basket: basket
        case .flag: flag
        }
    }

    /// A stepping stone's rows: two rows of its top, one of its shaded edge.
    static let stoneRows = [".sss.", "sssss", "ddddd"]

    /// A stone Sprout has reached: light cream. At night its colours sink toward the night ground as the meadow's do.
    static func reachedStone(dark: Bool) -> WorldSprite {
        stone(top: 0xFFF1CF, edge: 0xB59A6A, nightfall: dark)
    }

    /// A stone still ahead, as it lies on the meadow under the mist: grey.
    static func waitingStone(dark: Bool) -> WorldSprite {
        stone(top: 0xD9D4C4, edge: 0x9E9886, nightfall: dark)
    }

    /// A stone still ahead as it shows through the mist: pale grey by day, slate at night.
    static func mistedStone(dark: Bool) -> WorldSprite {
        dark ? stone(top: 0x8E94A0, edge: 0x5E6470, nightfall: false) : stone(top: 0xCFCABA, edge: 0xA19B8A, nightfall: false)
    }

    /// How far a night colour is mixed toward the night ground (the page's `N`: 58 %).
    static let nightShare = 0.58

    /// A stone in `top` and `edge`, mixed toward the night ground when `nightfall`.
    private static func stone(top: UInt32, edge: UInt32, nightfall: Bool) -> WorldSprite {
        let tone = { (value: UInt32) in nightfall ? NatureFogPalette.mix(value, toward: NatureFogPalette.night, by: nightShare) : value }
        return WorldSprite(rows: stoneRows, palette: ["d": tone(edge), "s": tone(top)])
    }

    /// The mist's two tones (`0xRRGGBB`) and its strength: pale by day, deep blue-grey at night.
    static func mist(dark: Bool) -> (tones: [UInt32], opacity: Double) {
        dark ? ([0x262E3A, 0x1E2632], 0.86) : ([0xE9F1EC, 0xD8E4DF], 0.82)
    }
}
