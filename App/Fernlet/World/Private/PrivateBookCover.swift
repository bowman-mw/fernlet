import FernletLook
import SwiftUI

/// The four Private books (owner, 2026-12-02): each tab of the Private area is the passport's book in its own
/// cover colour. The closed cover is plain: the colour and the gold stitching, no words and no emblem.
///
/// The dark covers are lighter and more saturated than the light ones on purpose (the owner asked for strong
/// colour contrast on the dark page).
nonisolated enum PrivateBookCover: CaseIterable, Sendable {
    /// Journal: a deep rose.
    case journal
    /// Cycle: teal.
    case cycle
    /// Worry box: violet.
    case worryBox
    /// Places: blue.
    case places

    /// The cover's colours for the passport's pieces (`EnvironmentValues/passportBookCover`).
    var colors: PassportBookCoverColors {
        switch self {
        case .journal: Self.journalColors
        case .cycle: Self.cycleColors
        case .worryBox: Self.worryBoxColors
        case .places: Self.placesColors
        }
    }

    /// Light `#8A4650` / `#A35C66` / `#6A323B`; dark `#B25A68` / `#C97080` / `#8E4452`.
    private static let journalColors = make(light: (0x8A4650, 0xA35C66, 0x6A323B), dark: (0xB25A68, 0xC97080, 0x8E4452))
    /// Light `#2C6166` / `#3F7A80` / `#1F474B`; dark `#3F8C93` / `#56A5AC` / `#2E6C72`.
    private static let cycleColors = make(light: (0x2C6166, 0x3F7A80, 0x1F474B), dark: (0x3F8C93, 0x56A5AC, 0x2E6C72))
    /// Light `#5B4B7A` / `#72619A` / `#43365C`; dark `#8470B8` / `#9A88CC` / `#655494`.
    private static let worryBoxColors = make(light: (0x5B4B7A, 0x72619A, 0x43365C), dark: (0x8470B8, 0x9A88CC, 0x655494))
    /// Light `#2F4F7A` / `#44679A` / `#223A5C`; dark `#4F7DBF` / `#6895D4` / `#3B6099`.
    private static let placesColors = make(light: (0x2F4F7A, 0x44679A, 0x223A5C), dark: (0x4F7DBF, 0x6895D4, 0x3B6099))

    /// A plain cover from its three tones (cover, top light, spine and bottom shade) for light and for dark.
    private static func make(light: (UInt32, UInt32, UInt32), dark: (UInt32, UInt32, UInt32)) -> PassportBookCoverColors {
        PassportBookCoverColors(cover: WorldPalette.adaptive(light: light.0, dark: dark.0),
                                high: WorldPalette.adaptive(light: light.1, dark: dark.1),
                                low: WorldPalette.adaptive(light: light.2, dark: dark.2), showsEmblem: false)
    }
}
