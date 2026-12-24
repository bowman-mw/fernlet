import FernletLook
import SwiftUI
import FernletDomainModel
import FernletUI

/// The Keepsakes card on the World Today panel (game feel item 8, owner-approved 2026-12-02): the Stamp
/// book's own medals shrunk to 40 pt, its dashed slot for the next kind, the pixel coin in a framed tag
/// and the pixel chevron, over today's summary sentence.
///
/// Only the face: ``HomeView`` wraps it in the button that opens the Stamp book and owns its VoiceOver
/// label, so every piece here is decorative. The slots come from ``StampBookShelfSlot/slots(rows:)``,
/// the same call the Stamp book's shelf makes, so the card and the book always agree on what is kept
/// and what comes next. No counts and no gift tags here; those stay in the book.
struct TodayKeepsakesFace: View {
    /// Every kept kind in the Stamp book's order, then the next one (none once all are kept).
    let slots: [StampBookShelfSlot]
    /// The coins milestone gifts have added; the tag shows only above zero.
    let coins: Int
    /// Today's summary sentence (``HomeCopy/milestonesSummary(keptKinds:coins:)``).
    let summary: String
    let look: FernletFramedLook

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("Keepsakes", comment: "World Today panel: the title of the card showing the kinds of care kept, the Stamp book's word for them.")
                        .font(.fernlet(.headerMedium))
                        .foregroundStyle(look.text)
                    Spacer(minLength: 8)
                    if coins > 0 { TodayKeepsakesCoinTag(coins: coins, look: look) }
                    WorldChevron(look: look)
                }
                // Six medals and their gaps take 280 pt, so all fit on one line on every iPhone; at the
                // accessibility text sizes the wider card padding lets them wrap instead of clipping.
                FlowLayout(spacing: 8) {
                    ForEach(slots, id: \.self) { slot in
                        TodayKeepsakeMedal(slot: slot)
                    }
                }
                .accessibilityHidden(true)
                Text(verbatim: summary)
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(look.dim)
                    .fernletWrappingText()
            }
        }
    }
}

/// One medal on the Today card: the Stamp book's disc and art at 40 pt, or its dashed slot for the next
/// kind with the art faded.
private struct TodayKeepsakeMedal: View {
    let slot: StampBookShelfSlot

    /// The disc's diameter; the art draws at scale 2 inside it.
    static let diameter: CGFloat = 40

    var body: some View {
        let art = StampBookArt.keepsake(for: slot.kind)
        switch slot {
        case .medal:
            StampBookDisc(fill: WorldPalette.rgb(art.fill), diameter: Self.diameter) {
                WorldSpriteView(sprite: art.sprite, scale: 2, tint: StampBookArt.discTint(for: art.sprite))
            }
            .padding(.bottom, 3)
        case .next:
            Circle()
                .strokeBorder(WorldPalette.ink.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
                .frame(width: Self.diameter, height: Self.diameter)
                .overlay { WorldSpriteView(sprite: art.sprite, scale: 2).opacity(0.75) }
                .padding(.bottom, 3)
        }
    }
}

/// The coins tag beside the title: the pixel coin and "20 gifted" in a framed tag, in place of the old
/// star capsule. Ink text on the light tag fill in both appearances, like the Stamp book's gift tag.
private struct TodayKeepsakesCoinTag: View {
    let coins: Int
    let look: FernletFramedLook

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        HStack(spacing: 4) {
            WorldSpriteView(sprite: WorldSprites.coin, scale: 2)
            Text(verbatim: HomeCopy.coinsGiftedPill(coins))
        }
        .font(FernletFramedFont.tag)
        .foregroundStyle(WorldPalette.rgb(0x3A2414))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(WorldPalette.gameCream, in: shape)
        .overlay { shape.strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth) }
    }
}
