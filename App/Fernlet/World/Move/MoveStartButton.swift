import FernletLook
import SwiftUI
import FernletDomainModel
import FernletUI

// The blue Start (the Move trail review, approved 2026-12-02): "Start now" on the plan sheet and
// "Start" in the runner take the blue of the map's blue button, since both begin what that button
// begins. Kept in the app target; FernletUI's shared controls belong to another lane.

/// The blue Start button: `ActionPillButtonStyle`'s primary pill (its size, 10-pt corners,
/// 2-pt ink frame, solid shadow, font, and pressed and disabled behaviour) filled with the blue
/// button's teal (``WorldQuickStartPalette``), a 2-pt light strip inside its top edge and a 2-pt dark
/// strip inside its bottom edge, its label in the teal's own ink.
///
/// ```swift
/// Button(action: start) { MoveStartLabel("Start now") }
///     .buttonStyle(MoveStartButtonStyle())
/// ```
struct MoveStartButtonStyle: ButtonStyle {
    /// The pill round the button's label.
    func makeBody(configuration: Configuration) -> some View {
        Pill(configuration: configuration)
    }

    /// Nested so the style can read the environment: a `ButtonStyle` itself has none.
    private struct Pill: View {
        /// The button's label and whether it is pressed.
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.fernletFramedLook) private var look

        /// The strips' height, and how far inside the pill's edge they sit (the frame's width).
        private static let strip: CGFloat = 2

        var body: some View {
            if let look {
                framed(look)
            } else {
                standard
            }
        }

        /// The teal plate with its two strips, faded as one while the button is disabled (the primary
        /// pill fades its fill and keeps its label's ink, which says "off" without hiding the word).
        private var plate: some View {
            WorldQuickStartPalette.teal
                .overlay(alignment: .top) {
                    WorldQuickStartPalette.tealHigh.frame(height: Self.strip).padding(.top, FernletFramedLook.frameWidth)
                }
                .overlay(alignment: .bottom) {
                    WorldQuickStartPalette.tealLow.frame(height: Self.strip).padding(.bottom, FernletFramedLook.frameWidth)
                }
                .opacity(isEnabled ? 1 : 0.55)
        }

        /// The framed look's button (`.pxbtn`), as `ActionPillButtonStyle` draws its primary.
        private func framed(_ look: FernletFramedLook) -> some View {
            let shape = RoundedRectangle(cornerRadius: 10)
            return configuration.label
                .font(FernletFramedFont.button)
                .multilineTextAlignment(.center)
                .foregroundStyle(WorldQuickStartPalette.onTeal)
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
                .frame(minHeight: 44)
                .background { plate }
                .clipShape(shape)
                .overlay(shape.strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth))
                .background { shape.fill(look.ink.opacity(0.3)).offset(y: 3) }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .opacity(configuration.isPressed ? 0.78 : 1.0)
        }

        /// Without the framed look: today's capsule, in the teal.
        private var standard: some View {
            let shape = Capsule(style: .continuous)
            return configuration.label
                .font(.fernlet(.label))
                .multilineTextAlignment(.center)
                .foregroundStyle(WorldQuickStartPalette.onTeal)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .frame(minHeight: 44)
                .background(WorldQuickStartPalette.teal.opacity(isEnabled ? 1 : 0.55), in: shape)
                .contentShape(shape)
                .opacity(configuration.isPressed ? 0.78 : 1.0)
        }
    }
}

/// The blue Start's label: the pixel flag in the teal's ink, then the title, filling the button's width.
struct MoveStartLabel: View {
    private let title: String
    @Environment(\.fernletFramedLook) private var look

    /// - Parameter title: The button's word ("Start", "Start now"), from the app's string catalog.
    init(_ title: LocalizedStringResource) {
        self.title = AddressedCopy.plain(title)
    }

    var body: some View {
        HStack(spacing: 8) {
            WorldSpriteView(sprite: MoveSprites.flag, scale: 2, tint: WorldQuickStartPalette.onTeal)
            Text(title)
        }
        // A word too wide for the button at the largest text sizes ("entrenamiento") draws smaller, not broken.
        .shrinksToWholeWords(title, font: look == nil ? .fernlet(.label) : FernletFramedFont.button,
                             beside: CGFloat(MoveSprites.flag.width * 2 + 8), alignment: .center)
    }
}
