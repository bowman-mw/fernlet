import SwiftUI
import WidgetKit

/// Next workout (picks D and E): the workout ready to start, the exercise under way, done for today, a rest day, or nothing
/// ready. It stays on show where private things are hidden.
struct WorkoutPieceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchPiece.workout.rawValue, provider: WatchPieceProvider(piece: .workout)) { entry in
            WorkoutPieceView(words: WatchWorkoutWords(entry.today?.workout))
                .staysOnShow()
                .widgetURL(WatchPiece.workout.door.url)
                .containerBackground(WatchPieceLook.card, for: .widget)
        }
        .configurationDisplayName("Next workout")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular])
    }
}

/// The piece in each of its shapes.
struct WorkoutPieceView: View {
    let words: WatchWorkoutWords
    @Environment(\.widgetFamily) private var family
    @Environment(\.showsWidgetContainerBackground) private var isCard
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(verbatim: words.line).readableStandIn()
        case .accessoryCorner:
            WatchFittedPixels(pixels: WatchPieceArt.dumbbell.width, share: 0.9) { dumbbell($0) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: words.spoken))
                .widgetLabel {
                    // The curve cuts what is too long and never draws it smaller.
                    ViewThatFits(in: .horizontal) {
                        Text(verbatim: words.line)
                        if let brief = words.brief { Text(verbatim: brief) }
                    }
                }
        case .accessoryRectangular:
            HStack(spacing: 6) {
                ViewThatFits(in: .vertical) {
                    lines(withTop: true)
                    // A long exercise matters more, while one is under way, than the name of its workout.
                    lines(withTop: !words.isRunning)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // At the largest text the words take its place.
                if isCard && !size.isAccessibilitySize { dumbbell(3) }
            }
            .frame(maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: words.spoken))
        default:
            WatchRoundPicture(sprite: WatchPieceArt.dumbbell, share: 0.74)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: words.spoken))
        }
    }

    private func lines(withTop: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if withTop, let top = words.top { small(top) }
            Text(verbatim: words.main).font(WatchPieceLook.title).foregroundStyle(WatchPieceLook.ink)
                .lineLimit(2).minimumScaleFactor(0.5)
            if let bottom = words.bottom { small(bottom) }
        }
    }

    private func small(_ text: String) -> some View {
        Text(verbatim: text).font(WatchPieceLook.line).foregroundStyle(WatchPieceLook.dim).lineLimit(1).minimumScaleFactor(0.5)
    }

    private func dumbbell(_ scale: CGFloat) -> some View {
        WidgetSpriteView(sprite: WatchPieceArt.dumbbell, scale: scale, paint: mode.isOneColour ? .solid(WidgetSpritePaint.white) : .plain)
    }
}
