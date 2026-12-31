// WalkLiveActivity.swift
// FernletWidgets (widget target only — renders the activity the app requests).
//
// The Lock Screen card and Dynamic Island for a walk started on the World map (hike Live Activity step 3,
// approved drawings 1 to 7, 9 left and 10, 2026-12-30): how far, how much climbed, the time, the descent small,
// and the hill so far with Sprout standing where the walker is. In the World look of the workout and cooking
// cards (`LiveActivityLook`): paper in an ink frame on the Lock Screen, pixel art in leaf green on the island's
// black. No button: a tap opens Fernlet.
//
// What the card may show: numbers and the hill's shape, never a place, a name or a piece of the map. Sprout is
// drawn in the standard look with one fixed face, so the card says nothing of the person's day either.
//
// CRASH RULE (inherited from WorkoutLiveActivity): the ticking time is drawn from the FIXED window
// `started...WalkCardRule.clockEnd(started:)`, never from `Date()`.

import ActivityKit
import SwiftUI
import WidgetKit

/// The walk's Live Activity: the Lock Screen card plus every Dynamic Island presentation.
///
/// Registered in ``FernletWidgetsBundle``. Renders the ``WalkActivityAttributes`` content the app publishes.
/// A walking card with no news for 30 minutes (Fernlet was closed, or the iPhone stopped it) turns to
/// "Paused / Open Fernlet"; a "done" card never does.
struct WalkLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WalkActivityAttributes.self) { context in
            LiveActivityCard {
                WalkLockScreenView(walk: WalkCardFacts(context: context))
            }
        } dynamicIsland: { context in
            let walk = WalkCardFacts(context: context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    WalkTitle(walk: walk, paint: .island).padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WalkClock(walk: walk, paint: .island).padding(.trailing, 8)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    WalkIslandBottom(walk: walk)
                }
            } compactLeading: {
                WalkCompactDistance(walk: walk)
            } compactTrailing: {
                WalkCompactClimb(walk: walk)
            } minimal: {
                WalkMinimal(walk: walk)
            }
            .keylineTint(LiveActivityIslandLook.leaf)
        }
    }
}

// MARK: - What every view reads

/// One snapshot of the walk as the views read it: the fixed part, the state, and whether the card is paused.
struct WalkCardFacts {
    let attributes: WalkActivityAttributes
    let state: WalkActivityAttributes.ContentState
    /// No news for 30 minutes while walking. A done card is never paused: its totals stay true.
    let isPaused: Bool

    init(attributes: WalkActivityAttributes, state: WalkActivityAttributes.ContentState, isStale: Bool) {
        self.attributes = attributes
        self.state = state
        isPaused = isStale && state.phase == .walking
    }

    /// The system's own context.
    init(context: ActivityViewContext<WalkActivityAttributes>) {
        self.init(attributes: context.attributes, state: context.state, isStale: context.isStale)
    }

    var isDone: Bool { state.phase == .done }

    /// "2.4 mi".
    func distance(_ locale: Locale, wide: Bool = false) -> String {
        WalkCardText.distance(metres: state.metres, imperial: attributes.imperial, locale: locale, wide: wide)
    }

    /// "840 ft"; nil before the heights can be trusted.
    func up(_ locale: Locale, wide: Bool = false) -> String? {
        WalkCardText.height(metres: state.up, imperial: attributes.imperial, locale: locale, wide: wide)
    }

    /// "120 ft"; nil before the heights can be trusted.
    func down(_ locale: Locale, wide: Bool = false) -> String? {
        WalkCardText.height(metres: state.down, imperial: attributes.imperial, locale: locale, wide: wide)
    }

    /// "Walk", "Run", "Walk done" or "Run done".
    var title: Text {
        switch (state.kind, isDone) {
        case (.walk, false): Text("Walk", comment: "Live Activity header while a walk records. A noun: the outing.")
        case (.run, false): Text("Run", comment: "Live Activity header while a run records. A noun: the outing.")
        case (.walk, true): Text("Walk done", comment: "Live Activity header once a walk is over, above its totals.")
        case (.run, true): Text("Run done", comment: "Live Activity header once a run is over, above its totals.")
        }
    }

    /// What VoiceOver says for the numbers: "2.4 miles, up 840 feet, down 120 feet", or the distance alone
    /// before there is a climb.
    func spoken(_ locale: Locale) -> Text {
        let far = distance(locale, wide: true)
        guard let higher = up(locale, wide: true), let lower = down(locale, wide: true) else { return Text(verbatim: far) }
        return Text("\(far), up \(higher), down \(lower)",
                    comment: "VoiceOver, the walk Live Activity's numbers, as in '2.4 miles, up 840 feet, down 120 feet'. The arguments are the distance, the climb and the descent, each with its unit spelled out.")
    }

    /// What VoiceOver says for the climb alone: "up 840 feet".
    func spokenClimb(_ locale: Locale) -> Text? {
        guard let higher = up(locale, wide: true) else { return nil }
        return Text("up \(higher)",
                    comment: "VoiceOver, the climb in the walk Live Activity's compact Dynamic Island, as in 'up 840 feet'. The argument is the height with its unit spelled out.")
    }
}

/// The colours one surface draws the walk in: the Lock Screen card's look, or the island's fixed ones.
struct WalkPaint {
    /// Titles, the time and the distance.
    let ink: Color
    /// The climb's arrow and number, and the hill.
    let climb: Color
    /// Secondary words: the descent, "Paused", the hint.
    let soft: Color
    /// The header's icon.
    let icon: Color
    /// The ground line under the hill.
    let ground: Color
    /// Whether the climb's number takes ``climb`` too (the island), or stays in ``ink`` (the card).
    let tintsClimb: Bool

    /// The island's black.
    static let island = WalkPaint(ink: LiveActivityIslandLook.text, climb: LiveActivityIslandLook.leaf,
                                  soft: LiveActivityIslandLook.soft, icon: LiveActivityIslandLook.text,
                                  ground: Color(laHex: 0x4A2E1C), tintsClimb: true)

    /// The Lock Screen card in `look`.
    static func card(_ look: LiveActivityLook) -> WalkPaint {
        WalkPaint(ink: look.ink, climb: look.moss, soft: look.soft, icon: look.icon, ground: look.icon, tintsClimb: false)
    }
}

// MARK: - Shared pieces

/// The header's left: the pixel hill (a check once done) and "Walk".
private struct WalkTitle: View {
    let walk: WalkCardFacts
    let paint: WalkPaint

    var body: some View {
        HStack(spacing: 7) {
            LiveActivitySpriteView(sprite: walk.isDone ? LiveActivitySprites.check : LiveActivitySprites.hill, scale: 2,
                                   tint: paint.icon)
                .opacity(walk.isPaused ? 0.5 : 1)
            walk.title
                .font(LiveActivityFont.header)
                .foregroundStyle(paint.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

/// The header's right: the ticking time while walking, the walk's length once done, "Paused" when stale.
private struct WalkClock: View {
    let walk: WalkCardFacts
    let paint: WalkPaint
    @Environment(\.locale) private var locale

    var body: some View {
        if walk.isPaused {
            Text("Paused")
                .font(LiveActivityFont.header)
                .foregroundStyle(paint.soft)
                .lineLimit(1)
        } else if let ended = walk.state.ended, walk.isDone {
            Text(verbatim: WalkCardText.elapsed(from: walk.attributes.started, to: ended, locale: locale))
                .font(LiveActivityFont.header)
                .monospacedDigit()
                .foregroundStyle(paint.ink)
                .lineLimit(1)
        } else if !walk.isDone {
            Text(timerInterval: walk.attributes.started...WalkCardRule.clockEnd(started: walk.attributes.started),
                 countsDown: false)
                .font(LiveActivityFont.header)
                .monospacedDigit()
                .foregroundStyle(paint.ink)
                .accessibilityAddTraits(.updatesFrequently)
                .countdownSlot(width: 70, alignment: .trailing)
        }
    }
}

/// One big number with its small unit: "2.4" in Fraunces, "mi" in DM Sans.
private struct WalkNumber: View {
    /// The whole text, as "2.4 mi"; nil draws a dash for a number not known yet.
    let text: String?
    let color: Color
    let soft: Color

    var body: some View {
        if let text {
            let parts = WalkCardText.parts(text)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: parts.number).font(LiveActivityFont.walkNumber).monospacedDigit()
                Text(verbatim: parts.unit).font(LiveActivityFont.walkUnit)
            }
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        } else {
            Text(verbatim: "–").font(LiveActivityFont.walkNumber).foregroundStyle(soft)
        }
    }
}

/// The two big numbers: the distance, then the up arrow and the climb. One element to VoiceOver, with the
/// descent, so the numbers are heard with their units spelled out.
private struct WalkNumbers: View {
    let walk: WalkCardFacts
    let paint: WalkPaint
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            WalkNumber(text: walk.distance(locale), color: paint.ink, soft: paint.soft)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                LiveActivitySpriteView(sprite: LiveActivitySprites.arrowUp, scale: 3, tint: paint.climb)
                WalkNumber(text: walk.up(locale), color: paint.tintsClimb ? paint.climb : paint.ink, soft: paint.soft)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(walk.spoken(locale))
    }
}

/// The hill so far with the descent beside it: columns in the climb's colour on a ground line, Sprout standing
/// on the last one while the walk records. Hidden from VoiceOver (the numbers' line says the descent).
private struct WalkHillRow: View {
    let walk: WalkCardFacts
    let paint: WalkPaint
    /// The tallest column, in points.
    var height: CGFloat = 30
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            WalkHill(profile: walk.state.profile, showsSprout: !walk.isDone, height: height, color: paint.climb,
                     ground: paint.ground)
            if let down = walk.down(locale) {
                HStack(spacing: 5) {
                    LiveActivitySpriteView(sprite: LiveActivitySprites.arrowDown, scale: 2, tint: paint.soft)
                    Text(verbatim: down)
                        .font(LiveActivityFont.detailBold)
                        .foregroundStyle(paint.soft)
                        .lineLimit(1)
                }
                .padding(.bottom, 2)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The hill's columns, one per number of the profile, and Sprout on the last.
private struct WalkHill: View {
    let profile: [UInt8]
    let showsSprout: Bool
    let height: CGFloat
    let color: Color
    let ground: Color

    /// Sprout in the standard look with one fixed, friendly face: the card never shows the day's state.
    private static let sprout = WidgetCompanionPainter.paint(
        state: .thriving, look: WidgetPixelLook(look: .standard, state: .thriving, asleep: false), asleep: false)
    /// Points per Sprout pixel: 4 device pixels on a 3x screen, so it stays crisp at 32 points.
    private static let sproutScale: CGFloat = 4.0 / 3.0
    /// How far Sprout stands past the hill's right end, and how deep its feet sink into the last column.
    private static let overhang: CGFloat = 8
    private static let sink: CGFloat = 4
    private static let groundLine: CGFloat = 2

    var body: some View {
        let sprite = WidgetCompanionSprite.size(scale: Self.sproutScale)
        let last = Self.columnHeight(profile.last ?? 0, of: height)
        ZStack(alignment: .bottomTrailing) {
            columns
                .frame(height: height + Self.groundLine)
                .padding(.trailing, showsSprout ? sprite.width - Self.overhang - 6 : 0)
            if showsSprout {
                WidgetCompanionSprite(grid: Self.sprout, scale: Self.sproutScale)
                    .padding(.bottom, last + Self.groundLine - Self.sink)
            }
        }
        .frame(maxWidth: .infinity, alignment: .bottomLeading)
    }

    /// A column's height for its number: 2 points at the lowest, `full` at the highest.
    static func columnHeight(_ value: UInt8, of full: CGFloat) -> CGFloat {
        max(2, (CGFloat(value) / 255 * full).rounded())
    }

    private var columns: some View {
        Canvas { context, size in
            let count = min(profile.count, WalkCardState.maxColumns)
            guard count > 0 else { return }
            let step = size.width / CGFloat(count)
            let floor = size.height - Self.groundLine
            for (index, value) in profile.prefix(count).enumerated() {
                let tall = Self.columnHeight(value, of: floor)
                let rect = CGRect(x: (CGFloat(index) * step).rounded(), y: floor - tall, width: max(1, step.rounded(.down) - 1),
                                  height: tall)
                context.fill(Path(rect), with: .color(color))
            }
            context.fill(Path(CGRect(x: 0, y: floor, width: size.width, height: Self.groundLine)), with: .color(ground))
        }
    }
}

// MARK: - Lock Screen card

/// The Lock Screen / banner card, inside ``LiveActivityCard``: the header, the two numbers, then the hill with
/// the descent, the first minutes' line about height, or "Open Fernlet" when paused.
private struct WalkLockScreenView: View {
    let walk: WalkCardFacts
    @Environment(\.liveActivityLook) private var look
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let paint = WalkPaint.card(look)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                WalkTitle(walk: walk, paint: paint)
                Spacer(minLength: 8)
                WalkClock(walk: walk, paint: paint)
            }
            WalkNumbers(walk: walk, paint: paint)
            if walk.isPaused {
                // The whole card opens Fernlet; the face says so, as drawing 6 has it.
                LiveActivityButtonFace(title: Text("Open Fernlet"))
            } else if walk.state.up == nil, !walk.isDone {
                Text("Height comes in once the iPhone has a steady reading.",
                     comment: "Walk Live Activity, the first minutes: why there is no climb number yet.")
                    .font(LiveActivityFont.line)
                    .foregroundStyle(paint.soft)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            } else if !walk.state.profile.isEmpty, !textSize.isAccessibilitySize {
                WalkHillRow(walk: walk, paint: paint)
            } else {
                WalkDescentLine(walk: walk, paint: paint)
            }
        }
    }
}

/// The descent alone, where the hill has no room (the largest text sizes) or there is none to draw.
private struct WalkDescentLine: View {
    let walk: WalkCardFacts
    let paint: WalkPaint
    @Environment(\.locale) private var locale

    var body: some View {
        if let down = walk.down(locale) {
            HStack(spacing: 5) {
                LiveActivitySpriteView(sprite: LiveActivitySprites.arrowDown, scale: 2, tint: paint.soft)
                Text(verbatim: down)
                    .font(LiveActivityFont.detailBold)
                    .foregroundStyle(paint.soft)
                    .lineLimit(1)
            }
            .accessibilityHidden(true)
        }
    }
}

// MARK: - Dynamic Island

/// Expanded island, under the header: the two numbers and the hill, or the paused line.
private struct WalkIslandBottom: View {
    let walk: WalkCardFacts

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WalkNumbers(walk: walk, paint: .island)
            if walk.isPaused {
                Text("Open Fernlet to pick it back up")
                    .font(.footnote)
                    .foregroundStyle(LiveActivityIslandLook.soft)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else if !walk.state.profile.isEmpty {
                WalkHillRow(walk: walk, paint: .island, height: 18)
            } else {
                WalkDescentLine(walk: walk, paint: .island)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Compact island, left of the camera: the distance.
private struct WalkCompactDistance: View {
    let walk: WalkCardFacts
    @Environment(\.locale) private var locale

    var body: some View {
        Text(verbatim: walk.distance(locale))
            .font(LiveActivityFont.walkUnit)
            .monospacedDigit()
            .foregroundStyle(LiveActivityIslandLook.text)
            .opacity(walk.isPaused ? 0.6 : 1)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityLabel(Text(verbatim: walk.distance(locale, wide: true)))
    }
}

/// Compact island, right of the camera: the up arrow and the climb in leaf green; pause bars when stale.
private struct WalkCompactClimb: View {
    let walk: WalkCardFacts
    @Environment(\.locale) private var locale

    var body: some View {
        if walk.isPaused {
            LiveActivitySpriteView(sprite: LiveActivitySprites.pause, scale: 2, tint: LiveActivityIslandLook.text,
                                   label: Text("Paused"))
        } else if let up = walk.up(locale), let spoken = walk.spokenClimb(locale) {
            HStack(spacing: 5) {
                LiveActivitySpriteView(sprite: LiveActivitySprites.arrowUp, scale: 2, tint: LiveActivityIslandLook.leaf)
                Text(verbatim: up)
                    .font(LiveActivityFont.walkUnit)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(LiveActivityIslandLook.leaf)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
        } else {
            // No climb yet: the arrow alone, silent (the left slot says the distance).
            LiveActivitySpriteView(sprite: LiveActivitySprites.arrowUp, scale: 2, tint: LiveActivityIslandLook.leaf)
                .opacity(0.5)
        }
    }
}

/// Minimal island: the distance's number alone ("2.4"), spoken with its unit.
private struct WalkMinimal: View {
    let walk: WalkCardFacts
    @Environment(\.locale) private var locale

    var body: some View {
        Text(verbatim: WalkCardText.parts(walk.distance(locale)).number)
            .font(LiveActivityFont.walkUnit)
            .monospacedDigit()
            .foregroundStyle(LiveActivityIslandLook.text)
            .opacity(walk.isPaused ? 0.6 : 1)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityLabel(Text(verbatim: walk.distance(locale, wide: true)))
    }
}
