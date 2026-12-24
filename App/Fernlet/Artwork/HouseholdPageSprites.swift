// HouseholdPageSprites.swift
// Fernlet
//
// The household page's pixel icons. Three are new, copied key for key from the approved drawings' table
// (`household-joining-2c/sprites2.js`: `phone2`, `pad2`, `cloudOff`); every other one is a sprite the app
// already draws. Decorative: the row or notice that carries one says what it means.

import FernletHousehold
import FernletLook
import SwiftUI

/// The household page's pixel icons.
enum HouseholdPageSprites {
    /// The ink of the drawings.
    private static let ink = WorldSprite.ink

    /// A phone (`phone2`).
    static let phone = WorldSprite(rows: [".kkkkkk.", "kcccccck", "kcccccck", "kcccccck", "kcccccck", "kcccccck",
                                          "kcccccck", "kkkkkkkk", "kkkwwkkk", ".kkkkkk."],
                                   palette: ["k": ink, "c": 0xCFE7F0, "w": 0xFFFDF8])
    /// A tablet (`pad2`).
    static let pad = WorldSprite(rows: ["kkkkkkkkkkkk", "kcccccccccck", "kcccccccccck", "kcccccccccck", "kcccccccccck",
                                        "kcccccccccck", "kcccccccccck", "kcccccccccck", "kkkkkwwkkkkk"],
                                 palette: ["k": ink, "c": 0xCFE7F0, "w": 0xFFFDF8])
    /// A cloud struck through (`cloudOff`): no iCloud, or things gone from it.
    static let cloudOff = WorldSprite(rows: ["....kkkk..k.", "..kkwwwwkk..", ".kwwwwwwkwk.", "kwwwwwwkwwwk", "kwwwwwkwwwwk",
                                             ".kkkkkkkkkk.", "...k........"],
                                      palette: ["k": ink, "w": 0xDCEBF2])

    /// A device of `kind`.
    static func device(_ kind: HouseholdDeviceKind) -> WorldSprite {
        kind == .iPad ? pad : phone
    }

    /// The icon of one shared part's switch.
    static func part(_ part: HouseholdPart) -> WorldSprite {
        switch part {
        case .recipes: WorldSprites.diary
        case .products: WorldSprites.barcode
        case .groceries: WorldSprites.basket
        case .homeGym: SettingsTileArt.dumbbell
        case .house: YourSpacesSprites.house
        }
    }
}
