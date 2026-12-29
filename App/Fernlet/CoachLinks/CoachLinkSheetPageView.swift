import FernletLook
import FernletUI
import SwiftUI

/// The frame of every coach link sheet: a title that stays put, the page under it, and its buttons at the
/// bottom. At accessibility text sizes the title and the buttons scroll with the page, so they never leave
/// it too little room.
struct CoachLinkSheetPage<Content: View, Footer: View>: View {
    /// The title at the top; nil for a page that has its own in the middle.
    let title: String?
    /// Whether a rule marks where the page goes on behind the buttons.
    var hasRule = false
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let scrollsWhole = dynamicTypeSize.isAccessibilitySize
        VStack(spacing: 0) {
            if !scrollsWhole { heading.padding(.horizontal, 18).padding(.bottom, 10) }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if scrollsWhole { heading }
                    content
                    if scrollsWhole { buttons.padding(.top, 8) }
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)
                .padding(.bottom, 18)
            }
            .scrollBounceBehavior(.basedOnSize)
            if !scrollsWhole {
                if hasRule { WorldPalette.ink.frame(height: 2) }
                buttons.padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 14)
            }
        }
        .background(WorldPalette.paper.ignoresSafeArea())
    }

    @ViewBuilder private var heading: some View {
        if let title {
            Text(verbatim: title)
                .shrinksToWholeWords(title, font: FernletFramedFont.sheetTitle)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var buttons: some View {
        VStack(spacing: 12) { footer }.frame(maxWidth: .infinity)
    }
}

/// A full-width button of these pages.
struct CoachLinkButton: View {
    let title: String
    var kind: FernletActionPillKind = .primary
    /// A pixel icon before the words.
    var sprite: WorldSprite?
    /// The test token.
    let identifier: String
    let action: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let sprite { WorldSpriteView(sprite: sprite, scale: 2, tint: look?.onAccent ?? WorldPalette.onAccent) }
                Text(verbatim: title)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(kind))
        .accessibilityIdentifier(identifier)
    }
}

/// The quiet way out under a page's main button: green words, 44 pt tall.
struct CoachLinkTextButton: View {
    let title: String
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(FernletFramedFont.button)
                .foregroundStyle(WorldPalette.mossInk)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}
