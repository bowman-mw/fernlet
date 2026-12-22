import SwiftUI

/// Today (watch plan step 11, pick G): four buttons, each opening a page of its own. One swipe to the right of the map, and
/// not there during a workout.
struct WatchTodayPage: View {
    let open: (WatchTodayStep) -> Void
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.dynamicTypeSize) private var size
    /// The page's own room at the bottom, over the page dots.
    private static let bottom = 20.0, gap = 6.0

    var body: some View {
        let today = keeper.everyday.today(at: Date())
        VStack(spacing: Self.gap) {
            HStack(spacing: Self.gap) {
                tile(.water, Text("Water"), count: Text(WatchTodayWords.count(today.bottles, of: today.target))) {
                    WidgetSpriteView(sprite: WatchPieceArt.drop, scale: 3)
                }
                .accessibilityValue(Text(WatchTodayWords.progress(today.bottles, of: today.target)))
                tile(.feeling, Text(WatchTodayWords.feeling)) { WatchFeelingDot(colour: WatchFeelingLook.sun, side: 21, ring: 2) }
            }
            HStack(spacing: Self.gap) {
                tile(.breathe, Text("Breathe")) { WidgetSpriteView(sprite: WatchPieceArt.leaf, scale: 3) }
                tile(.grounding, Text("Grounding")) { WidgetSpriteView(sprite: WatchPieceArt.tree, scale: 2.5) }
            }
        }
        // Four words in four small boxes: past this size the longest would only be drawn smaller again.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 4)
        .padding(.top, 4)
        .padding(.bottom, Self.bottom)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    private func tile<Icon: View>(_ step: WatchTodayStep, _ name: Text, count: Text? = nil, @ViewBuilder icon: () -> Icon) -> some View {
        Button { open(step) } label: {
            VStack(spacing: size.isAccessibilitySize ? 2 : 4) {
                icon().accessibilityHidden(true)
                name.font(WatchLook.tag).foregroundStyle(WatchLook.ink)
                count?.font(WatchLook.small).foregroundStyle(WatchLook.dim).accessibilityHidden(true)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(WatchLook.card, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(WatchLook.cardLine, lineWidth: 1.5) }
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("watch.today.\(step.rawValue)")
    }
}

/// Water (pick C): today's bottles, one more with +, one back with −. It stays readable with the wrist down, as Water's piece
/// on a face does (pick B).
struct WatchWaterPage: View {
    let close: () -> Void
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.dynamicTypeSize) private var size
    /// Whether a bottle has waited long enough to say so.
    @State private var saysWaiting = false
    /// A bottle usually reaches the iPhone at once: the line would only flash.
    private static let patience = Duration.seconds(1)

    var body: some View {
        let today = keeper.everyday.today(at: Date())
        WatchPage {
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(today.bottles, format: .number).font(WatchLook.dial).foregroundStyle(WatchLook.ink)
                    Text(WatchTodayWords.ofTarget(today.target)).watchLine()
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                WatchDropRow(drops: WatchDrops(bottles: today.bottles, target: today.target, largestText: size.isAccessibilitySize))
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Water"))
            .accessibilityValue(Text(WatchTodayWords.progress(today.bottles, of: today.target)))
            .accessibilityIdentifier("watch.water.count")
            if saysWaiting && today.isWaitingForPhone { Text(WatchTodayWords.waiting).watchCentredLine() }
        } buttons: {
            HStack(spacing: 6) {
                Button { tap(-1) } label: { WidgetSpriteView(sprite: WatchPieceArt.minus, scale: 2.5) }
                    .buttonStyle(WatchButtonStyle(fills: true))
                    .frame(width: 46)
                    .disabled(today.bottles == 0)
                    .opacity(today.bottles == 0 ? 0.5 : 1)
                    .accessibilityLabel(Text(WatchTodayWords.removeBottle))
                    .accessibilityIdentifier("watch.water.remove")
                Button { tap(1) } label: { WidgetSpriteView(sprite: WidgetSprites.plus, scale: 3) }
                    .buttonStyle(WatchButtonStyle(kind: .main, fills: true))
                    .handGestureShortcut(.primaryAction)
                    .accessibilityLabel(Text(WatchTodayWords.addBottle))
                    .accessibilityIdentifier("watch.water.add")
            }
            .frame(height: 42)
        }
        .modifier(WatchTitle(title: Text("Water"), back: close))
        .task(id: today.isWaitingForPhone) {
            saysWaiting = false
            guard today.isWaitingForPhone else { return }
            do { try await Task.sleep(for: Self.patience) } catch { return }
            saysWaiting = true
        }
    }

    private func tap(_ change: Int) {
        if keeper.everyday.tapWater(change) { keeper.tapWrist() }
    }
}

/// A drop for each bottle of the target, or one and "9 / 12". VoiceOver hears the numbers from the element around it.
struct WatchDropRow: View {
    let drops: WatchDrops

    var body: some View {
        switch drops {
        case .row(let full, let target):
            HStack(spacing: target > 6 ? 4 : 7) {
                ForEach(0..<target, id: \.self) { place in
                    WidgetSpriteView(sprite: place < full ? WatchPieceArt.drop : WatchPieceArt.emptyDrop, scale: target > 6 ? 3 : 4)
                }
            }
        case .count(let bottles, let target):
            HStack(spacing: 7) {
                WidgetSpriteView(sprite: WatchPieceArt.drop, scale: 3)
                Text(WatchTodayWords.fraction(bottles, of: target)).font(WatchLook.lineBold).foregroundStyle(WatchLook.ink)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
        }
    }
}
