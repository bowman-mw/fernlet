import FernletLook
import SwiftUI
import FernletDomainModel
import FernletUI

/// A pixel icon in the framed look's icon tile (design language: every icon is pixel art, inside
/// panels too, and icon tiles share the frame).
struct WorldIconTile: View {
    let sprite: WorldSprite
    /// One-colour sprites draw in the look's text ink, never a fixed hex, so they read on dark paper
    /// (Batch 2 build note).
    var tinted = false
    let look: FernletFramedLook

    var body: some View {
        WorldPlaqueIcon(sprite: sprite, scale: 3, tint: tinted ? look.text : nil)
            .frame(width: 38, height: 38)
            // The frame rule (`ref-frames-today`): bare inside a card, framed on its own.
            .fernletFrameRulePiece(.iconSquare, fill: look.raised, cornerRadius: 9)
            .accessibilityHidden(true)
    }
}

/// The pixel chevron at the end of a card that opens something, in the look's ink.
struct WorldChevron: View {
    let look: FernletFramedLook

    var body: some View {
        WorldSpriteView(sprite: WorldSprites.chevR, scale: 2, tint: look.text)
            .accessibilityHidden(true)
    }
}

/// Which pixel icon each Home card shows in the framed look (nil keeps the card's own symbol).
nonisolated enum WorldCardIcons {
    /// A sprite and whether it is one colour (drawn in the ink token).
    struct Icon: Equatable, Sendable {
        let sprite: WorldSprite
        let tinted: Bool
    }

    /// The icon for a Home action card.
    static func icon(for widget: HomeWidget) -> Icon? {
        switch widget {
        case .trends: Icon(sprite: WorldSprites.chart, tinted: true)
        case .logFood: Icon(sprite: WorldSprites.onigiri, tinted: false)
        case .recipeBook: Icon(sprite: WorldSprites.bowl, tinted: true)
        case .newRecipe: Icon(sprite: WorldSprites.plus, tinted: true)
        case .workout: Icon(sprite: WorldSprites.dumbbell, tinted: true)
        case .journal: Icon(sprite: WorldSprites.diary, tinted: false)
        case .sleep: Icon(sprite: WorldSprites.moon, tinted: true)
        case .water: Icon(sprite: WorldSprites.drop, tinted: false)
        case .hygiene: Icon(sprite: WorldSprites.tub, tinted: false)
        case .companion, .todaySummary, .todayIntent, .quickLog, .macros, .ambient, .milestones, .firstAid, .mealPhotos, .sillyStats:
            nil
        }
    }

    /// The First aid card's chips, by their symbol name today.
    static func icon(forSymbol symbol: String) -> Icon? {
        switch symbol {
        case "wind": Icon(sprite: WorldSprites.breathe, tinted: true)
        case "scope": Icon(sprite: WorldSprites.target, tinted: true)
        case "archivebox": Icon(sprite: WorldSprites.box, tinted: false)
        default: nil
        }
    }

    /// The Today panel's ambient cards (gentle offers, reminders, weather, cycle outlook, nutrient
    /// nudges), by their symbol name today: First aid's chips first, then the ambient cards' own. Nil
    /// keeps the card's SF Symbol. White sprites (the runner, the bowl) are tinted, so they show on paper.
    static func ambientIcon(forSymbol symbol: String) -> Icon? {
        if let shared = icon(forSymbol: symbol) { return shared }
        return switch symbol {
        case "figure.walk": Icon(sprite: WorldSprites.shoe, tinted: false)
        case "figure.run": Icon(sprite: WorldSprites.runner, tinted: true)
        case "fork.knife": Icon(sprite: WorldSprites.onigiri, tinted: false)
        case "heart": Icon(sprite: WorldSprites.heartSm, tinted: false)
        case "book": Icon(sprite: WorldSprites.bowl, tinted: true)
        case "drop": Icon(sprite: WorldSprites.drop, tinted: false)
        case "mappin.and.ellipse": Icon(sprite: WorldSprites.pin, tinted: false)
        case "sun.horizon": Icon(sprite: WorldSprites.sun, tinted: false)
        case "cloud.rain": Icon(sprite: WorldSprites.rain, tinted: false)
        case "calendar": Icon(sprite: WorldSprites.calendar, tinted: false)
        case "leaf": Icon(sprite: WorldSprites.leaf, tinted: false)
        default: nil
        }
    }
}

/// A card's ✕ in the framed look: the pixel ✕ in the look's ink on a small paper square in a 2-pt ink
/// frame, the same 28-pt size as the disc it replaces. The caller's button keeps its 44-pt target and
/// its spoken name (the sprite itself is hidden from VoiceOver, as ``WorldSpriteView`` always is).
struct WorldDismissMark: View {
    let look: FernletFramedLook

    var body: some View {
        WorldSpriteView(sprite: WorldSprites.xx, scale: 2, tint: look.text)
            .frame(width: 28, height: 28)
            .background(look.paper, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth))
    }
}

/// A pixel icon standing in for an SF Symbol beside text: a whole number of points per sprite pixel
/// (crisp), scaled with the user's text size against `textStyle` as the symbol was. Decorative.
struct WorldInlineSprite: View {
    let sprite: WorldSprite
    /// One colour for a one-colour sprite (the text ink it sits beside); nil keeps the sprite's own.
    let tint: Color?
    @ScaledMetric private var scale: CGFloat

    /// A sprite drawn `baseScale` points per pixel at the default text size, growing with `textStyle`.
    init(sprite: WorldSprite, tint: Color? = nil, baseScale: CGFloat = 2, relativeTo textStyle: Font.TextStyle = .body) {
        self.sprite = sprite
        self.tint = tint
        _scale = ScaledMetric(wrappedValue: baseScale, relativeTo: textStyle)
    }

    var body: some View {
        WorldPlaqueIcon(sprite: sprite, scale: max(1, scale.rounded()), tint: tint)
            .accessibilityHidden(true)
    }
}
