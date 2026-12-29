import FernletLook
import SwiftUI
import FernletDomainModel
import FernletUI

/// The coin balance in Customize's framed pill (design `b2-customize`): the pixel coin and the number.
/// At accessibility text sizes the coin steps aside and the number stays.
struct CustomizeCoinPill: View {
    let balance: Int
    /// Whether the count counts up from the count last shown (``CoinCount``); off in a duress session.
    var countsUp = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        HStack(spacing: 6) {
            if !dynamicTypeSize.isAccessibilitySize {
                WorldSpriteView(sprite: WorldSprites.coin, scale: 3)
            }
            CoinCount(balance: balance, countsUp: countsUp)
                .font(FernletFramedFont.button)
                .foregroundStyle(look?.text ?? Color.bark)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(look?.raised ?? Color.cream, in: shape)
        .overlay { if let look { shape.strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth) } }
        .background { if let look { shape.fill(look.shadow).offset(y: 3) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: FernletUICopy.coinBalance(balance)))
        .accessibilityIdentifier("customize.coinBalance")
    }
}

/// A framed link card (Wardrobe, Creation Studio, “Design a new item”, “Design & recolor in Wardrobe”):
/// a framed icon tile, a title and an optional second line, then the pixel chevron.
struct CustomizeLinkCard: View {
    let sprite: WorldSprite
    let title: Text
    var detail: Text? = nil
    /// A one-word title (Wardrobe) in a narrow two-up card: it shrinks to stay on one line rather than
    /// break in half, since the bold title type went in (it broke as "Wardrob / e" on an iPhone 17).
    var keepsTitleOnOneLine = false
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        FernletCard {
            HStack(spacing: 8) {
                FernletIconTile(size: 40) { WorldPlaqueIcon(sprite: sprite, scale: 2) }
                VStack(alignment: .leading, spacing: 2) {
                    title
                        .font(FernletFramedFont.rowTitleBold)
                        .foregroundStyle(look?.text ?? Color.bark)
                        .lineLimit(keepsTitleOnOneLine && !dynamicTypeSize.isAccessibilitySize ? 1 : nil)
                        .minimumScaleFactor(keepsTitleOnOneLine ? 0.7 : 1)
                    if let detail {
                        detail
                            .font(FernletFramedFont.rowDetail)
                            .foregroundStyle(look?.dim ?? Color.slate)
                    }
                }
                .fernletWrappingText()
                // The words take every point the tile and chevron leave, so a word ("Wardrobe") never
                // breaks in half in the narrow two-up cards.
                .frame(maxWidth: .infinity, alignment: .leading)
                FernletIcon(.chevron, scale: 2)
            }
        }
        .contentShape(Rectangle())
    }
}

/// The App colors row on Customize (design `b2-customize`, redrawn for the owner's colour note): the
/// name, “Paper, wood and accent”, and the three colours in use as framed swatches.
struct CustomizeAppColorsCard: View {
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        FernletCard {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("App colors")
                        .font(FernletFramedFont.rowTitleBold)
                        .foregroundStyle(look?.text ?? Color.bark)
                    Text("Paper, wood and accent")
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(look?.dim ?? Color.slate)
                }
                .fernletWrappingText()
                Spacer(minLength: 4)
                HStack(spacing: 5) {
                    ForEach(Array(swatches.enumerated()), id: \.offset) { _, colour in
                        AppColorSwatchChip(colour: colour, size: 22)
                    }
                }
                .accessibilityHidden(true)
                FernletIcon(.chevron, scale: 2)
            }
        }
        .contentShape(Rectangle())
    }

    /// Paper, wood and accent as the app draws them now.
    private var swatches: [Color] {
        [look?.paper ?? Color.cream, look?.wood ?? WorldPalette.wood, look?.accent ?? Color.moss]
    }
}

/// A small colour square in a 2-pt ink frame (App colors' swatches).
struct AppColorSwatchChip: View {
    let colour: Color
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(colour)
            .frame(width: size, height: size)
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(WorldPalette.ink, lineWidth: 2))
    }
}

/// One slot row's words on Customize (design `b2-customize`): a framed tile with the slot's piece, the
/// slot's name in the section-label style, and what is worn there, before the row's chevron.
struct CustomizeSlotRowLabel<Icon: View>: View {
    let slot: Text
    let value: String
    let isEmpty: Bool
    @ViewBuilder let icon: Icon
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 12) {
                FernletIconTile(size: 40) { icon }
                SectionLabel(slot)
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
            Text(verbatim: value)
                .font(FernletFramedFont.rowValueBold)
                .foregroundStyle(isEmpty ? (look?.dim ?? Color.slate) : (look?.text ?? Color.bark))
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(slot): \(value)"))
    }
}

/// The pixel piece for each built-in item on Customize's slot rows and the slot pickers' chips; nil
/// where no pixel piece is drawn yet (the row shows the item's symbol in ink instead).
enum CustomizeSlotArt {
    static func sprite(for accessory: CompanionAccessory) -> WorldSprite? {
        switch accessory {
        case .none: WorldSprites.xx
        case .sprout: WorldSprites.leaf
        case .flower: WorldSprites.star
        case .glasses: WorldSprites.face
        }
    }

    static func sprite(for face: CompanionFaceAccessory) -> WorldSprite? {
        switch face {
        case .none: WorldSprites.xx
        case .glasses: WorldSprites.face
        }
    }

    static func sprite(for clothing: CompanionClothing) -> WorldSprite? {
        switch clothing {
        case .none: WorldSprites.xx
        case .scarf: nil
        case .sleepCap: WorldSprites.moon
        }
    }

    static func sprite(for item: CompanionSideItem) -> WorldSprite? {
        switch item {
        case .none: WorldSprites.xx
        case .waterBottle: WorldSprites.drop
        case .mug: WorldStampArt.cup
        case .book: WorldSprites.diary
        case .dumbbell: nil
        }
    }
}

/// A slot's piece in a framed tile or chip: its pixel art, or its SF Symbol in ink where none is drawn.
struct CustomizePieceIcon: View {
    let sprite: WorldSprite?
    let systemImage: String
    var scale: CGFloat = 2

    var body: some View {
        if let sprite {
            WorldSpriteView(sprite: sprite, scale: scale)
        } else {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(WorldPalette.iconInk)
                .accessibilityHidden(true)
        }
    }
}
