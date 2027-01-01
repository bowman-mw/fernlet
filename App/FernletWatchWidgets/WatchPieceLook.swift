import SwiftUI
import WidgetKit

/// The body face's PostScript names in the watch's widgets. DM Sans lacks most Vietnamese letters, so
/// in Vietnamese they resolve to Plus Jakarta Sans of the same weight.
enum BodyFace {
    /// Whether the widgets' interface runs in Vietnamese.
    private static let isVietnamese = Bundle.main.preferredLocalizations.first?.hasPrefix("vi") == true
    /// The medium weight.
    static let medium = isVietnamese ? "PlusJakartaSans-Medium" : "DMSans-14ptMedium"
    /// The bold weight.
    static let bold = isVietnamese ? "PlusJakartaSans-Bold" : "DMSans-Bold"
}

/// The pieces' and cards' colours and letters: the watch app's (`WatchLook`) where the two share one, and its DM Sans.
enum WatchPieceLook {
    static let ink = Color(widgetRGB: 0xFBF1DE)
    static let dim = Color(widgetRGB: 0xCFC3B1)
    static let card = Color(widgetRGB: 0x26221C)
    static let water = Color(widgetRGB: 0x5FB8D9)
    static let moss = Color(widgetRGB: 0x4C7A40)
    static let mossLine = Color(widgetRGB: 0x86B673)

    static let title = Font.custom(BodyFace.bold, size: 16, relativeTo: .headline)
    static let line = Font.custom(BodyFace.medium, size: 13.5, relativeTo: .footnote)
}

extension WidgetRenderingMode {
    /// Whether the face draws everything in its own one or two colours, so only shape carries meaning.
    var isOneColour: Bool { self != .fullColor }
}

extension View {
    /// Keeps a piece that says nothing about the person on show where watchOS hides what is private ("Show Complication
    /// Data" and "Show Data When Locked", both the wearer's choice): there it swaps a piece with nothing marked private for
    /// its stand-in, whole. So one point that cannot be seen is marked, and the rest stays as it is (seen in the watch
    /// simulator, 2026-12-22; Apple does not write it down).
    func staysOnShow() -> some View {
        overlay(alignment: .topLeading) {
            Rectangle().fill(.black.opacity(0.01)).frame(width: 1, height: 1).privacySensitive().accessibilityHidden(true)
        }
    }

    /// The one line on a face's edge draws nothing but words, so no point can be marked in it and watchOS shows the stand-in
    /// there after all. This lets that say "Water" or "Breathe" where a grey bar would be; it never holds a number.
    func readableStandIn() -> some View { unredacted() }
}

/// Fits a pixel picture into the room there is, at whole or half points a pixel so its edges stay sharp.
struct WatchFittedPixels<Picture: View>: View {
    /// The picture's pixels along its longer side.
    let pixels: Int
    /// How much of the room it takes.
    var share = 1.0
    @ViewBuilder let picture: (CGFloat) -> Picture

    var body: some View {
        GeometryReader { room in
            picture(Self.scale(side: min(room.size.width, room.size.height) * share, pixels: pixels))
                .position(x: room.size.width / 2, y: room.size.height / 2)
        }
    }

    static func scale(side: CGFloat, pixels: Int) -> CGFloat {
        max(0.5, (side / CGFloat(max(pixels, 1)) * 2).rounded() / 2)
    }
}

/// A round piece's picture on Apple's dark disc.
struct WatchRoundPicture: View {
    let sprite: WidgetSprite
    var share = 0.68
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            WatchFittedPixels(pixels: max(sprite.width, sprite.height), share: share) { scale in
                WidgetSpriteView(sprite: sprite, scale: scale, paint: mode.isOneColour ? .solid(WidgetSpritePaint.white) : .plain)
            }
        }
    }
}
