import AppIntents
import SwiftUI
import WidgetKit

/// Water (picks C and E): the ring that fills to the target, the line, and the Smart Stack's card with +. It stays on show
/// where private things are hidden.
struct WaterPieceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchPiece.water.rawValue, provider: WatchPieceProvider(piece: .water)) { entry in
            WaterPieceView(today: entry.today)
                .staysOnShow()
                .widgetURL(WatchPiece.water.door.url)
                .containerBackground(WatchPieceLook.card, for: .widget)
        }
        .configurationDisplayName("Water")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular])
    }
}

/// The piece in each of its shapes. Without `today` there is no number in it anywhere.
struct WaterPieceView: View {
    let today: WatchToday?
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let count = today.map { WatchPieceWords.bottles($0.bottles, of: $0.target) }
        switch family {
        case .accessoryInline:
            if let today, let count {
                ViewThatFits(in: .horizontal) {
                    Text(verbatim: count)
                    Text(verbatim: WatchPieceWords.short(today.bottles, of: today.target))
                }
            } else {
                Text(verbatim: WatchPieceWords.water).readableStandIn()
            }
        case .accessoryCorner:
            WatchFittedPixels(pixels: WatchPieceArt.drop.height, share: 0.8) { drop($0) }
                .modifier(WaterSpoken(count: count))
                .widgetLabel {
                    if let today, let count {
                        ViewThatFits(in: .horizontal) {
                            Text(verbatim: count)
                            Text(verbatim: WatchPieceWords.short(today.bottles, of: today.target))
                        }
                    }
                }
        case .accessoryRectangular:
            WaterCardView(today: today)
        default:
            ring.modifier(WaterSpoken(count: count))
        }
    }

    private func drop(_ scale: CGFloat) -> some View {
        WidgetSpriteView(sprite: WatchPieceArt.drop, scale: scale, paint: mode.isOneColour ? .solid(WidgetSpritePaint.white) : .plain)
    }

    private var ring: some View {
        let share = today.map { WatchDrops.share(bottles: $0.bottles, target: $0.target) } ?? 0
        let colour = mode.isOneColour ? Color.white : WatchPieceLook.water
        return ZStack {
            Circle().stroke(colour.opacity(0.28), lineWidth: 4.5)
            Circle().trim(from: 0, to: share).stroke(colour, lineWidth: 4.5).rotationEffect(.degrees(-90))
            WatchFittedPixels(pixels: WatchPieceArt.drop.height, share: 0.5) { drop($0) }
        }
        .padding(2.5)
    }
}

/// "Water", "2 of 4 bottles".
private struct WaterSpoken: ViewModifier {
    let count: String?

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: WatchPieceWords.water))
            .accessibilityValue(Text(verbatim: count ?? ""))
    }
}

/// The card, and a wide place on a face, which has no +: a tap there opens the Water page.
struct WaterCardView: View {
    let today: WatchToday?
    @Environment(\.showsWidgetContainerBackground) private var isCard
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        HStack(spacing: 6) {
            ViewThatFits(in: .vertical) {
                words(line: true, drops: true)
                // One drop and "9 / 12" say as much as the line does, where both have no room.
                if case .count = drops { words(line: false, drops: true) }
                words(line: true, drops: false)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(WaterSpoken(count: today.map { WatchPieceWords.bottles($0.bottles, of: $0.target) }))
            if isCard { WaterAddButton(isOneColour: mode.isOneColour) }
        }
        .frame(maxHeight: .infinity)
    }

    private var drops: WatchDrops? {
        today.map { WatchDrops(bottles: $0.bottles, target: $0.target, largestText: size.isAccessibilitySize) }
    }

    private func words(line: Bool, drops isShown: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: WatchPieceWords.water).font(WatchPieceLook.title).foregroundStyle(WatchPieceLook.ink)
            if line, let today {
                Text(verbatim: WatchPieceWords.bottles(today.bottles, of: today.target))
                    .font(WatchPieceLook.line).foregroundStyle(WatchPieceLook.dim)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            if isShown, let drops { WaterDropsView(drops: drops, isOneColour: mode.isOneColour).padding(.top, 3) }
        }
    }
}

/// The drops, or one drop and "9 / 12".
private struct WaterDropsView: View {
    let drops: WatchDrops
    let isOneColour: Bool

    var body: some View {
        switch drops {
        case .row(let full, let total):
            HStack(spacing: total > 5 ? 2.5 : 5) {
                ForEach(0..<total, id: \.self) { drop($0 < full ? WatchPieceArt.drop : WatchPieceArt.emptyDrop) }
            }
        case .count(let bottles, let target):
            HStack(spacing: 5) {
                drop(WatchPieceArt.drop)
                Text(verbatim: WatchPieceWords.fraction(bottles, of: target))
                    .font(WatchPieceLook.title).foregroundStyle(WatchPieceLook.ink).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
    }

    private func drop(_ sprite: WidgetSprite) -> some View {
        WidgetSpriteView(sprite: sprite, scale: 2, paint: isOneColour ? .solid(WidgetSpritePaint.white) : .plain)
    }
}

/// The moss +. Fernlet does not open.
private struct WaterAddButton: View {
    let isOneColour: Bool

    var body: some View {
        Button(intent: WatchAddBottleIntent()) {
            WidgetSpriteView(sprite: WidgetSprites.plus, scale: 3, paint: .solid(WidgetSpritePaint.white))
                .frame(width: 42, height: 42)
                .background(isOneColour ? Color.white.opacity(0.22) : WatchPieceLook.moss, in: .rect(cornerRadius: 11))
                .overlay {
                    RoundedRectangle(cornerRadius: 11)
                        .strokeBorder(isOneColour ? Color.white.opacity(0.5) : WatchPieceLook.mossLine, lineWidth: 1.5)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: WatchPieceWords.addBottle))
    }
}
