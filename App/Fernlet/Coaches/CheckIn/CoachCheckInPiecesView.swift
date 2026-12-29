import FernletLook
import FernletUI
import SwiftUI

/// The icons of the approved drawings that only the check-in's pages use.
enum CoachCheckInSprites {
    /// A filled speech bubble. Always drawn in one tint.
    static let bubble = WorldSprite(rows: ["kkkkkkkkk", "kkkkkkkkk", "kkkkkkkkk", "kkkkkkkkk", "kkkkkkkkk", "..kk.....", "..k......"], palette: ["k": WorldSprite.ink])
    /// The lock's outline, for a button.
    static let lockOutline = WorldSprite(rows: WorldSprites.lock.rows.map { $0.replacingOccurrences(of: "G", with: ".") }, palette: ["k": WorldSprite.ink])
}

/// The frame of the pages where the person chooses and looks over: the page, a rule, and the button that stays put. At accessibility text sizes
/// the button scrolls with the page.
struct CoachCheckInFrame<Content: View, Footer: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let scrollsWhole = dynamicTypeSize.isAccessibilitySize
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    content
                    if scrollsWhole { footer.padding(.top, 8) }
                }
                .padding(18)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            if !scrollsWhole {
                WorldPalette.ink.frame(height: 2)
                footer.padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 14)
            }
        }
        .fernletPageBackground()
    }
}

/// An icon, a name and what is behind it, for the rows with a switch.
struct CoachCheckInRowWords: View {
    let sprite: WorldSprite
    var tint: Color? = CoachLinkPalette.icon
    let title: String
    let detail: String
    var isBold = false

    var body: some View {
        HStack(spacing: 14) {
            CoachMeetIcon(sprite: sprite, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(isBold ? FernletFramedFont.rowTitleBold : FernletFramedFont.rowTitle).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                Text(verbatim: detail).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
            }
        }
        .multilineTextAlignment(.leading)
    }
}

/// A box to tick for one injury note. The row around it is the button.
struct CoachCheckInTick: View {
    let isOn: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7)
        ZStack {
            shape.fill(isOn ? WorldPalette.accent : WorldPalette.paperLight)
            if isOn { WorldSpriteView(sprite: WorldSprites.check, scale: 2, tint: WorldPalette.onAccent) }
            shape.strokeBorder(WorldPalette.ink, lineWidth: 2)
        }
        .frame(width: 30, height: 30)
        .accessibilityHidden(true)
    }
}

/// The thin line between two rows of a card.
struct CoachCheckInRule: View {
    var body: some View { WorldPalette.rule.frame(height: 1).accessibilityHidden(true) }
}
