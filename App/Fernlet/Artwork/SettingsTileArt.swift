import FernletLook
import SwiftUI

/// The pixel icon of every Settings section (game feel, item 3, approved by the owner 2026-12-02: "Approve,
/// my picks"): the tile on Settings' first page and every search result that opens that section draw the
/// same sprite, so the menu and its search read as one set.
///
/// Every icon is a sprite the app already draws, except the two ``cloud`` and ``key`` below. Changing one
/// here changes the tile and its search results together.
enum SettingsTileArt {
    /// An ink-framed cloud for "Sync to iCloud": the World's own cloud is white and vanishes on paper.
    static let cloud = WorldSprite(rows: ["...kkk....", "..kwwwkkk.", ".kwwwwwwwk", "kwwwwwwwwk", "kwwwwwwwwk", ".kkkkkkkk."],
                                   palette: ["k": WorldSprite.ink, "w": 0xFFFDF8])
    /// A key for the recovery code (drawn on the game-feel review page).
    static let key = WorldSprite(rows: [".kkk......", "ky.yk.....", "ky.ykkkkkk", "ky.yk.k.k.", ".kkk......"],
                                 palette: ["k": WorldSprite.ink, "y": 0xF2C14E])
    /// Move's wand in ink: Move draws it white on a moss button, which would vanish on paper.
    static let wand = WorldSprite(rows: MoveSprites.wand.rows, palette: ["k": WorldSprite.ink])
    /// The World dumbbell in ink (the World one is white, for wood and moss).
    static let dumbbell = WorldSprite(rows: WorldSprites.dumbbell.rows, palette: ["w": WorldSprite.ink])

    /// The section a route opens, drawn as its sprite.
    static func sprite(for route: SettingsRoute) -> WorldSprite {
        switch route {
        case .appearance: WorldSprites.sun
        case .goalNutrition: WorldSprites.target
        case .reminders: OnboardingArt.bell
        case .personalCare: WorldSprites.tub
        case .layoutShortcuts: WorldSprites.basket
        case .soundsHaptics: WorldStampArt.note
        case .homeMap: WorldSprites.pin
        case .aiDataSources: wand
        case .health: WorldSprites.heart
        case .coreMemory: WorldSprites.pen
        case .signals, .debug, .connectionInspector, .connectionHistory: WorldSprites.chart
        case .privacyData: WorldSprites.box
        case .aiAuditLog: WorldSprites.eye
        case .privacyPolicy: WorldSprites.doc
        case .acknowledgments: FoodSprites.library
        case .safetyReporting: FriendsSprites.heartMoss
        case .appLock: WorldSprites.lock
        case .sharing: WorldSprites.share
        case .nearbyFriends, .nearbyCheck: WorldSprites.waves
        case .friendsBlocks: FriendsSprites.people
        case .household: YourSpacesSprites.house
        case .coaches, .connectToCoach: FriendsSprites.people
        case .periodSensitive: WorldSprites.diary
        }
    }
}
