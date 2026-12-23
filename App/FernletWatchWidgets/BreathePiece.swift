import SwiftUI
import WidgetKit

/// Breathe (pick E): opens slow breathing. In the half hour before bedtime it says "Winding down", and is the one card that
/// suggests itself. It stays on show where private things are hidden.
struct BreathePieceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchPiece.breathe.rawValue, provider: WatchPieceProvider(piece: .breathe)) { entry in
            BreathePieceView(isWindingDown: entry.isWindingDown)
                .staysOnShow()
                .widgetURL(WatchPiece.breathe.door.url)
                .containerBackground(WatchPieceLook.card, for: .widget)
        }
        .configurationDisplayName("Breathe")
        .description("Opens slow breathing on your watch.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular])
    }
}

/// The piece in each of its shapes.
struct BreathePieceView: View {
    let isWindingDown: Bool
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(verbatim: WatchPieceWords.breathe).readableStandIn()
        case .accessoryCorner:
            WatchFittedPixels(pixels: WatchPieceArt.leaf.width, share: 0.8) { leaf($0) }
                .modifier(spoken)
                .widgetLabel { Text(verbatim: isWindingDown ? WatchPieceWords.windingDown : WatchPieceWords.breathe) }
        case .accessoryRectangular:
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: WatchPieceWords.breathe).font(WatchPieceLook.title).foregroundStyle(WatchPieceLook.ink)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    if isWindingDown {
                        Text(verbatim: WatchPieceWords.windingDown).font(WatchPieceLook.line).foregroundStyle(WatchPieceLook.dim)
                            .lineLimit(2).minimumScaleFactor(0.7)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                leaf(5)
            }
            .frame(maxHeight: .infinity)
            .modifier(spoken)
        default:
            WatchRoundPicture(sprite: WatchPieceArt.leaf, share: 0.62).modifier(spoken)
        }
    }

    private var spoken: BreatheSpoken { BreatheSpoken(isWindingDown: isWindingDown) }

    private func leaf(_ scale: CGFloat) -> some View {
        WidgetSpriteView(sprite: WatchPieceArt.leaf, scale: scale, paint: mode.isOneColour ? .solid(WidgetSpritePaint.white) : .plain)
    }
}

/// "Breathe", and "Winding down" in the half hour before bedtime.
private struct BreatheSpoken: ViewModifier {
    let isWindingDown: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: WatchPieceWords.breathe))
            .accessibilityValue(Text(verbatim: isWindingDown ? WatchPieceWords.windingDown : ""))
    }
}
