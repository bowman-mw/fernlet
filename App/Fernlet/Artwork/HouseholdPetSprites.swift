// HouseholdPetSprites.swift
// Fernlet
//
// The household's pets in pixels (step 4b), from the drawings of 3 December (`pets.js`, the same table in `sprites_built.js`): each
// kind is half a sitting pet, mirrored into a whole one. Its keys: `k` ink, `b` the coat's main colour, `p` its second, `w` the light
// parts, `E` the ears (a bird's wing), `e` the eyes, `n` the nose, `c` the collar, `y` a bird's beak. The coat puts `p` on some of
// the `b` keys. A dog's ears are the drawings' floppy and pointy pets; a cat's floppy ears fold their tips, a rabbit's hang down
// its sides (both drawn here from the half rows, NEW). The colours each look number picks, and the names VoiceOver reads, are below.

import FernletHousehold
import FernletLook
import SwiftUI

/// One colour a look can pick, with its name.
nonisolated struct HouseholdPetSwatch: Equatable, Sendable {
    /// `0xRRGGBB`.
    let colour: UInt32
    /// What VoiceOver reads.
    let name: LocalizedStringResource

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.colour == rhs.colour }
}

/// The pets' pixel art.
nonisolated enum HouseholdPetSprites {
    private typealias Names = HouseholdPetColourName

    /// The half rows of each shape, left half; the right is its mirror.
    static let half: [String: [String]] = [
        "dogFloppy": ["....kkkk", "..kkbbbb", ".kEkbbbb", "kEEkbbbb", "kEEkbebb", "kEEkbbbb", ".kEkbwww", "..kkbwwn", "...kbwwn", "...kkwww",
                      "....kccc", "...kbbbb", "..kbbbbw", "..kbbbww", "..kbbbww", "..kbbbkw", "..kwwwkw", "..kkkkkk"],
        "dogPointy": ["..kk....", "..kEk...", "..kEEkkk", "..kbbbbb", "..kbbebb", "..kbbbbb", "..kbbwww", "...kbwwn", "...kbwwn", "...kkwww",
                      "....kccc", "...kbbbb", "..kbbbbw", "..kbbbww", "..kbbbww", "..kbbbkw", "..kwwwkw", "..kkkkkk"],
        "cat": ["..k.....", "..kkk...", "..kEbkkk", "..kEbbbb", "..kbbbbb", "..kbebbb", "..kbebbb", "..kbbwwn", "..kkbwww", "....kccc",
                "....kbbb", "...kbbbw", "...kbbww", "..kbbbww", "..kbbbkw", "..kwwwkw", "..kkkkkk"],
        "catFolded": ["........", "...kkk..", "..kEEkkk", "..kEbbbb", "..kbbbbb", "..kbebbb", "..kbebbb", "..kbbwwn", "..kkbwww", "....kccc",
                      "....kbbb", "...kbbbw", "...kbbww", "..kbbbww", "..kbbbkw", "..kwwwkw", "..kkkkkk"],
        "rabbit": ["...kk...", "..kbEk..", "..kbEk..", "..kbEk..", "..kbbkkk", "..kbbbbb", "..kbebbb", "..kbbbbn", "...kbbww", "....kccc",
                   "...kbbbb", "..kbbbbw", "..kbbbww", "..kwwbww", "...kkkkk"],
        "rabbitLop": ["........", "........", "....kkkk", "...kbbbb", ".kkkbbbb", "kEEkbbbb", "kEEkbebb", "kEEkbbbn", ".kEkbbww", "..kkkccc",
                      "...kbbbb", "..kbbbbw", "..kbbbww", "..kwwbww", "...kkkkk"],
        "bird": ["....kkkk", "...kbbbb", "..kbbbbb", "..kbebbb", "..kbbbyy", "..kbbbby", ".kkbbwww", "kEkbwwww", "kEkbwwww", ".kkbwwww",
                 "..kkbwww", "....kkkk", ".....ky."],
    ]

    /// The coat's main colours for a dog, a cat or a rabbit, by number (`q3`'s swatches).
    static let coatMain = [swatch(0xE2C08E, .sand), swatch(0x8A5A34, .brown), swatch(0x33302E, .black), swatch(0xF6F1E4, .white),
                           swatch(0xC98E54, .caramel), swatch(0x9C9A92, .gray)]
    /// Their second colours (`q3`'s swatches).
    static let coatSecond = [swatch(0x8A5A34, .brown), swatch(0x3A2A20, .darkBrown), swatch(0xFFF6E2, .cream), swatch(0xE0954A, .orange),
                             swatch(0x5E5A54, .darkGray), swatch(0xB86A2A, .rust)]
    /// A bird's main colours (NEW: the drawn bird is sky blue, which a coat has not).
    static let birdMain = [swatch(0x5FB8C9, .skyBlue), swatch(0x8DB050, .green), swatch(0xF2C14E, .yellow), swatch(0xC8553D, .red),
                           swatch(0x9C9A92, .gray), swatch(0xF6F1E4, .white)]
    /// A bird's second colours, its wing's (NEW).
    static let birdSecond = [swatch(0x3F7FB3, .blue), swatch(0x5E844D, .darkGreen), swatch(0xE0954A, .orange), swatch(0x8A5A34, .brown),
                             swatch(0x5E5A54, .darkGray), swatch(0x2F8F8F, .teal)]
    /// The eyes' colours, by number; 0 is the drawings' own.
    static let eyes = [HouseholdPetSwatch(colour: 0x2A1A10, name: HouseholdPetEyeName.dark.words),
                       HouseholdPetSwatch(colour: 0x6E4A2E, name: HouseholdPetEyeName.brown.words),
                       HouseholdPetSwatch(colour: 0x4E7A48, name: HouseholdPetEyeName.green.words),
                       HouseholdPetSwatch(colour: 0x3F7FB3, name: HouseholdPetEyeName.blue.words),
                       HouseholdPetSwatch(colour: 0xC98A2A, name: HouseholdPetEyeName.amber.words)]
    /// The collars' colours, numbers 1 to 5 (0 is none): the drawings' red (Biscuit) and blue (Mochi) first.
    static let collars = [swatch(0xB4573E, .red), swatch(0x7E9CC4, .blue), swatch(0x5E844D, .green), swatch(0x5FB8C9, .teal),
                          swatch(0xE8B83A, .yellow)]

    private static func swatch(_ colour: UInt32, _ name: HouseholdPetColourName) -> HouseholdPetSwatch {
        HouseholdPetSwatch(colour: colour, name: name.words)
    }

    /// The main colours `kind` picks from.
    static func mainSwatches(_ kind: HouseholdPetKind) -> [HouseholdPetSwatch] { kind == .bird ? birdMain : coatMain }
    /// The second colours `kind` picks from.
    static func secondSwatches(_ kind: HouseholdPetKind) -> [HouseholdPetSwatch] { kind == .bird ? birdSecond : coatSecond }

    /// How big a pet is drawn, as a share of the drawings' (medium).
    static func scale(_ size: HouseholdPetSize) -> CGFloat {
        switch size {
        case .small: 0.75
        case .medium: 1
        case .large: 1.25
        }
    }

    /// The shape of `look`: its kind and ears.
    static func shape(_ look: HouseholdPetLook) -> String {
        switch (look.kind, look.ears) {
        case (.dog, .pointy): "dogPointy"
        case (.dog, _): "dogFloppy"
        case (.cat, .floppy): "catFolded"
        case (.cat, _): "cat"
        case (.rabbit, .floppy): "rabbitLop"
        case (.rabbit, _): "rabbit"
        case (.bird, _): "bird"
        }
    }

    /// The pet `look` draws, at the drawings' size (16 wide).
    static func sprite(_ look: HouseholdPetLook) -> WorldSprite {
        let rows = (half[shape(look)] ?? []).enumerated().map { y, row in
            let whole = Array(row + String(row.reversed()))
            // R2: sixteen keys a row.
            return String(whole.indices.map { x in whole[x] == "b" && isSecond(look.coat, x: x, y: y) ? "p" : whole[x] })
        }
        return WorldSprite(rows: rows, palette: palette(look))
    }

    /// Whether the coat puts its second colour on the key at `x`, `y` (`petRows` in the drawings).
    static func isSecond(_ coat: HouseholdPetCoat, x: Int, y: Int) -> Bool {
        switch coat {
        case .plain, .tuxedo: false
        case .patches, .calico: (x >= 9 && y <= 6) || (x < 6 && y >= 11 && y < 14)
        case .tabby: y % 3 == 0 && (x < 6 || x > 9)
        case .ginger: y % 4 == 1 && (x < 5 || x > 10)
        case .spots: (x * 5 + y * 7) % 9 == 0
        case .saddle: y >= 11 && y <= 13
        }
    }

    /// The colours of `look`'s keys.
    static func palette(_ look: HouseholdPetLook) -> [Character: UInt32] {
        let main = pick(mainSwatches(look.kind), look.main), second = pick(secondSwatches(look.kind), look.second)
        let light: UInt32 = switch look.kind {
        case .dog: 0xFFF6E2
        case .cat: 0xF6F1E4
        case .rabbit: 0xFFFFFF
        case .bird: 0xF6E3A8
        }
        let ear: UInt32 = look.kind == .cat || look.kind == .rabbit ? 0xE8A3A0 : second
        let collar = look.collar > 0 ? pick(collars, look.collar - 1) : main
        return ["k": WorldSprite.ink, "b": main, "p": second, "w": light, "E": ear, "e": pick(eyes, look.eyes), "n": 0x2A1A10,
                "c": collar, "y": 0xE8A33A]
    }

    /// The colour numbered `index`, or the first when the number is out of range.
    private static func pick(_ swatches: [HouseholdPetSwatch], _ index: Int) -> UInt32 {
        swatches.indices.contains(index) ? swatches[index].colour : (swatches.first?.colour ?? WorldSprite.ink)
    }
}

/// A pet, drawn at its size: `scale` points a pixel at medium.
struct HouseholdPetSpriteView: View {
    let look: HouseholdPetLook
    /// Points per pixel at medium.
    var scale: CGFloat = 2
    /// Whether the size changes how big it is drawn (in the room and on the look page) or not (in a row's tile).
    var followsSize = true

    var body: some View {
        WorldSpriteView(sprite: HouseholdPetSprites.sprite(look),
                        scale: scale * (followsSize ? HouseholdPetSprites.scale(look.size) : 1))
            .accessibilityHidden(true)
    }
}
