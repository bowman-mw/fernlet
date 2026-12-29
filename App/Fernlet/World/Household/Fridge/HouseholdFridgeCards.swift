// HouseholdFridgeCards.swift
// Fernlet
//
// One tub of the household's fridge (step 4d) as a row and as a card: its picture, its name, its age (red, and said in words,
// on its last day), who cooked it, and its tag (Mine, or You had some); on the page, Eat and Gone under it.
//
// A tub is one stop for VoiceOver: its name, age and who cooked it, with Eat and Gone as its actions. It never says who else had
// some.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// A tub on the fridge's own blue-grey, 52 points, 72 at accessibility sizes; or the size it is given.
struct HouseholdTubPicture: View {
    let kind: TubArt.Kind
    var lid: UInt32?
    var size: CGFloat?
    var scale: CGFloat?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let shape = RoundedRectangle(cornerRadius: 9)
        WorldSpriteView(sprite: TubArt.sprite(kind, lid: lid), scale: scale ?? (isLarge ? 2.6 : 1.9))
            .frame(width: size ?? (isLarge ? 72 : 52), height: size ?? (isLarge ? 72 : 52))
            .background(WorldPalette.rgb(0xDDE9E7), in: shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .modifier(HouseholdJoinNightDim())
            .clipShape(shape)
            .accessibilityHidden(true)
    }
}

/// A tub's words beside its picture: the name, its age, who cooked it, and its tags. At accessibility sizes the picture stands
/// over them.
struct HouseholdTubRow: View {
    let tub: HouseholdFridgeTub
    let board: HouseholdFridgeBoard
    let now: Date
    /// Whether it ends in a chevron: it opens the tub's page.
    var opens = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        picture
                        if opens { chevron }
                    }
                    words
                }
            } else {
                HStack(alignment: .top, spacing: 12) {
                    picture
                    words
                    if opens { chevron.frame(maxHeight: .infinity) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var picture: some View { HouseholdTubPicture(kind: TubArt.kind(of: tub.content), lid: board.lid(of: tub)) }
    private var chevron: some View { FernletIcon(.chevron, scale: 2).accessibilityHidden(true) }

    private var words: some View {
        let days = HouseholdFridgeWording.age(tub.cookedAt, now: now)
        let isLast = days >= HouseholdFridgeBoard.lastDay
        return VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: tub.name)
                .font(FernletFramedFont.rowTitleBold)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
            Text(HouseholdFridgeWording.age(words: days))
                .font(isLast ? FernletFramedFont.rowDetailBold : FernletFramedFont.rowDetail)
                .foregroundStyle(isLast ? Color.terracottaInk : WorldPalette.dim)
                .fernletWrappingText()
                .accessibilityIdentifier(isLast ? "fridge.tub.lastDay" : "fridge.tub.age")
            HStack(spacing: 5) {
                HouseholdFace(look: tub.cook.look, isMe: tub.cook.isMe, scale: dynamicTypeSize.isAccessibilitySize ? 1.8 : 1.15)
                Text(verbatim: HouseholdFridgeWording.cook(tub))
                    .font(FernletFramedFont.rowDetail)
                    .foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
            }
            let tags = HouseholdFridgeWording.tags(tub)
            if !tags.isEmpty {
                FlowLayout(spacing: 6) {
                    // R2: two tags at most.
                    ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in HouseholdTableTag(text: Text(tag)) }
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What the buttons of a tub do.
struct HouseholdTubHandlers {
    /// Opens the sheet for how much.
    var eat: (HouseholdFridgeTub) -> Void
    /// Gone.
    var gone: (HouseholdFridgeTub) -> Void
    /// Opens the tub's page.
    var open: (HouseholdFridgeTub) -> Void
}

/// One tub on the fridge's page: its row, which opens its page, then Eat and Gone.
struct HouseholdTubCard: View {
    let tub: HouseholdFridgeTub
    let board: HouseholdFridgeBoard
    let now: Date
    /// Whether Eat and Gone are under it; without them a tap opens the sheet for how much (Log meal's list).
    var hasButtons = true
    let handlers: HouseholdTubHandlers

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 12) {
                Button { hasButtons ? handlers.open(tub) : handlers.eat(tub) } label: {
                    HouseholdTubRow(tub: tub, board: board, now: now, opens: hasButtons).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: HouseholdFridgeWording.spoken(tub, now: now)))
                .accessibilityInputLabels([Text(verbatim: tub.name)])
                .accessibilityActions {
                    if hasButtons {
                        Button { handlers.eat(tub) } label: { Text(HouseholdFridgeCopy.eat) }
                        Button { handlers.gone(tub) } label: { Text(HouseholdFridgeCopy.gone) }
                    }
                }
                .accessibilityIdentifier("fridge.tub")
                if hasButtons {
                    EqualColumnsOrStackLayout(spacing: 10) {
                        HouseholdSmallButton(title: Text(HouseholdFridgeCopy.eat)) { handlers.eat(tub) }.accessibilityIdentifier("fridge.tub.eat")
                        HouseholdSmallButton(title: Text(HouseholdFridgeCopy.gone)) { handlers.gone(tub) }.accessibilityIdentifier("fridge.tub.gone")
                    }
                    // Eat and Gone are the tub's own actions to VoiceOver: one stop, not three.
                    .accessibilityHidden(true)
                }
            }
        }
    }
}

/// Put away's button (`btn(…, "wood2")`): the framed pill on wood, in the wood App colors chose, with its words in the ink for
/// wood. Small on a card, full size on a dish's page.
struct HouseholdWoodButtonStyle: ButtonStyle {
    /// The small pill of a card.
    var isSmall = true

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        configuration.label
            .font(isSmall ? FernletFramedFont.buttonSmall : FernletFramedFont.button)
            .multilineTextAlignment(.center)
            .foregroundStyle(WorldPalette.onWood)
            .padding(.horizontal, isSmall ? 13 : 22)
            .padding(.vertical, isSmall ? 8 : 12)
            .frame(minHeight: isSmall ? 36 : 44)
            .background(WorldPalette.wood, in: shape)
            .overlay(alignment: .bottom) { WorldPalette.woodLow.frame(height: 3) }
            .clipShape(shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .background { shape.fill(WorldPalette.ink.opacity(0.3)).offset(y: 3) }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.78 : 1.0)
    }
}

/// "Put away" on a dish of the table, in wood.
struct HouseholdPutAwayButton: View {
    /// Whether it is on the dish's own page: the full-size button.
    var isOnPage = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(HouseholdFridgeCopy.putAway).frame(maxWidth: .infinity).fernletWrappingText()
        }
        .buttonStyle(HouseholdWoodButtonStyle(isSmall: !isOnPage))
        .accessibilityIdentifier("table.dish.putAway")
    }
}
