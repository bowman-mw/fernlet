import FernletLook
import SwiftUI
import FernletUI

// The trail lying on its side: the guided runner's pinned strip (the Move trail review, approved
// 2026-12-02). One small stop per exercise on the dotted line, a flag at the right end, and the
// person's Sprout standing on the stop the run is at. The standing trail is ``MoveTrailStack``.

/// Where everything on a ``MoveTrailStrip`` sits, in points from its left and bottom edges. Pure: the
/// strip's view only draws what this says.
nonisolated struct MoveTrailStripGeometry: Equatable, Sendable {
    /// A stop's round node.
    static let node: CGFloat = 14
    /// The flag's size at 2 pt a pixel (9 × 10 pixels).
    static let flagSize = CGSize(width: 18, height: 20)
    /// The least distance from one stop to the next; closer than this and the strip scrolls.
    static let minimumPitch: CGFloat = 22
    /// How far above the strip's bottom the flag, and Sprout beside it, stand.
    static let groundLift: CGFloat = 2
    /// How far left of the flag's pole Sprout's middle is once it has arrived: beside the flag, its
    /// side just over the pole, so the cloth stays in view.
    static let flagStandInset: CGFloat = 10

    /// The stops on the strip (never negative).
    let count: Int
    /// From one stop's centre to the next.
    let pitch: CGFloat
    /// The strip's whole width: the space it was given, or wider when it scrolls.
    let width: CGFloat
    /// Whether the stops do not fit at ``minimumPitch`` and the strip scrolls sideways.
    let scrolls: Bool

    /// The layout of `count` stops and the flag across `available` points: the first stop at the left
    /// edge, the flag at the right, the stops evenly spaced between.
    init(count: Int, available: CGFloat) {
        let stops = max(0, count)
        let natural = stops > 0 ? (available - Self.flagSize.width) / CGFloat(stops) : 0
        self.count = stops
        scrolls = stops > 0 && natural < Self.minimumPitch
        pitch = scrolls ? Self.minimumPitch : max(0, natural)
        width = scrolls ? CGFloat(stops) * Self.minimumPitch + Self.flagSize.width : max(0, available)
    }

    /// The flag's left edge (its pole).
    var flagLeft: CGFloat { width - Self.flagSize.width }

    /// The stop a touch at `x` (from the strip's left edge) is nearest to; nil with no stops. The flag's
    /// own width goes to the last stop, so the row has no dead end.
    func stop(at x: CGFloat) -> Int? {
        guard count > 0 else { return nil }
        guard pitch > 0 else { return 0 }
        let nearest = ((x - Self.node / 2) / pitch).rounded()
        return min(max(0, Int(nearest)), count - 1)
    }

    /// The centre of the stop at `index`.
    func nodeCentre(_ index: Int) -> CGFloat {
        Self.node / 2 + CGFloat(index) * pitch
    }

    /// The middle of Sprout at `position`: a stop's index, ``count`` for the flag, or a point between
    /// two of them mid-hop. Past the last stop it glides to its place beside the flag.
    func companionCentre(_ position: CGFloat) -> CGFloat {
        let flagStand = flagLeft - Self.flagStandInset
        guard count > 0 else { return flagStand }
        let last = CGFloat(count - 1)
        let clamped = min(max(0, position), CGFloat(count))
        guard clamped > last else { return Self.node / 2 + clamped * pitch }
        let lastCentre = Self.node / 2 + last * pitch
        return lastCentre + (flagStand - lastCentre) * (clamped - last)
    }

    /// How far above the strip's bottom Sprout's feet are at `position`: `onNode` on a stop, easing to
    /// the ground beside the flag past the last one.
    func standLift(_ position: CGFloat, onNode: CGFloat) -> CGFloat {
        guard count > 0 else { return Self.groundLift }
        let past = min(max(0, position - CGFloat(count - 1)), 1)
        return onNode + (Self.groundLift - onNode) * past
    }
}

/// The runner's trail strip: a row of 14-pt stops on the dotted line with the flag at the right end.
/// Stops behind the run are filled moss, the current one the blue button's teal, the ones ahead raised
/// paper. With ``Marker/companion`` the person's Sprout stands on the current stop (beside the flag
/// when `current == count`), eyes closed while `resting`; when `current` changes it hops to the new
/// stop in about 0.4 s, and with Reduce Motion on it is simply there. ``Marker/dot`` draws no Sprout
/// and a shorter strip.
///
/// The height is fixed (42 pt with Sprout, 22 pt without) and does not grow with Dynamic Type: the
/// strip is a picture, and VoiceOver reads it as one element, "Trail", with the value "Stop 3 of 9,
/// Goblet squat". When the stops do not fit 22 pt apart (more than about 15 on a phone) it scrolls
/// sideways and keeps the current stop in view.
///
/// With `onSelect` (the guided runner) a tap on a stop picks it: the picked stop wears an ink centre,
/// and the caller shows what it is. VoiceOver then moves the pick one stop at a time with a swipe up
/// or down, and reads the picked stop in place of the current one. Stops in `leftBehind` are drawn as
/// not walked.
struct MoveTrailStrip: View {
    /// What marks the current stop.
    nonisolated enum Marker: Equatable, Sendable {
        /// The person's Sprout stands on it.
        case companion
        /// Its teal fill alone.
        case dot
    }

    private let count: Int
    private let current: Int
    private let currentName: String?
    private let resting: Bool
    private let marker: Marker
    private let store: FernletStore?
    private let leftBehind: Set<Int>
    private let selected: Int?
    private let selectedName: String?
    private let onSelect: ((Int) -> Void)?
    /// The stop Sprout is drawn on; it follows `current`, animated unless Reduce Motion is on.
    @State private var shown: Int
    /// The stop Sprout left on its latest hop.
    @State private var cameFrom: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.fernletFramedLook) private var look

    /// Sprout's size on the strip, in points per sprite pixel.
    private static let pixelScale: CGFloat = 1.2
    /// How high a hop rises.
    private static let hopLift: CGFloat = 6
    /// A hop's length, in seconds.
    private static let hopSeconds = 0.4
    /// Room each side of a scrolling strip, so Sprout is whole on the first stop and at the flag.
    private static let scrollMargin: CGFloat = 8

    /// - Parameters:
    ///   - count: How many stops the run has.
    ///   - current: The stop the run is at, from 0; `count` means at the flag.
    ///   - currentName: The current stop's name, for VoiceOver; nil reads the number alone.
    ///   - resting: Sprout's eyes are closed.
    ///   - marker: Sprout, or the teal stop alone.
    ///   - store: Where Sprout's look is read; nil draws a teal dot in its place.
    ///   - leftBehind: Stops behind the run that were not finished; drawn as not walked.
    ///   - selected: The stop the person picked, if any.
    ///   - selectedName: The picked stop's name, for VoiceOver.
    ///   - onSelect: Called with the stop a tap, or a VoiceOver swipe up or down, picked. Nil: the strip
    ///     is a picture only.
    init(count: Int, current: Int, currentName: String?, resting: Bool = false, marker: Marker = .companion,
         store: FernletStore?, leftBehind: Set<Int> = [], selected: Int? = nil, selectedName: String? = nil,
         onSelect: ((Int) -> Void)? = nil) {
        let stops = max(0, count)
        let at = min(max(0, current), stops)
        self.count = stops
        self.current = at
        self.currentName = currentName
        self.resting = resting
        self.marker = marker
        self.store = store
        self.leftBehind = leftBehind
        self.selected = selected.flatMap { (0..<stops).contains($0) ? $0 : nil }
        self.selectedName = selectedName
        self.onSelect = onSelect
        _shown = State(initialValue: at)
        _cameFrom = State(initialValue: at)
    }

    /// The strip's fixed height.
    private var height: CGFloat { marker == .companion ? 42 : 22 }

    var body: some View {
        GeometryReader { proxy in
            let geometry = MoveTrailStripGeometry(count: count, available: proxy.size.width)
            ScrollViewReader { scroller in
                ScrollView(.horizontal) { trail(geometry) }
                    .scrollIndicators(.hidden)
                    .scrollDisabled(!geometry.scrolls)
                    // A strip that fits lets Sprout's sides and its hop reach past its edges.
                    .scrollClipDisabled(!geometry.scrolls)
                    .contentMargins(.horizontal, geometry.scrolls ? Self.scrollMargin : 0, for: .scrollContent)
                    // Reduce Motion: nothing here moves by animation, whatever changed `current`.
                    .transaction { transaction in
                        if reduceMotion { transaction.animation = nil }
                    }
                    .onAppear { scroller.scrollTo(current, anchor: .center) }
                    .onChange(of: current) { _, stop in walk(to: stop, scroller: scroller) }
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(MoveTrailCopy.stripLabel))
        .accessibilityValue(Text(spokenValue))
        .modifier(MoveTrailStripPicking(count: count, from: selected ?? current, onSelect: onSelect))
    }

    /// What VoiceOver reads as the strip's value: the picked stop, else the one the run is at.
    private var spokenValue: LocalizedStringResource {
        guard let selected else { return MoveTrailCopy.stripValue(stop: current + 1, of: count, name: currentName) }
        return MoveTrailCopy.stripValue(stop: selected + 1, of: count, name: selectedName)
    }

    /// Moves Sprout, and a scrolling strip, to `stop`: a hop, or at once under Reduce Motion.
    private func walk(to stop: Int, scroller: ScrollViewProxy) {
        cameFrom = shown
        guard !reduceMotion else {
            shown = stop
            scroller.scrollTo(stop, anchor: .center)
            return
        }
        withAnimation(.easeInOut(duration: Self.hopSeconds)) {
            shown = stop
            scroller.scrollTo(stop, anchor: .center)
        }
    }

    /// The strip itself at `geometry`'s width: the line and stops, the flag, Sprout, and (when it
    /// scrolls) a clear cell per stop for the scroll view to find.
    private func trail(_ geometry: MoveTrailStripGeometry) -> some View {
        ZStack(alignment: .bottomLeading) {
            MoveTrailStripStops(geometry: geometry, current: current, colours: MoveTrailColours(look),
                                leftBehind: leftBehind, selected: selected)
            MoveTrailPicture(sprite: WorldSprites.flag, scale: 2)
                .offset(x: geometry.flagLeft, y: -MoveTrailStripGeometry.groundLift)
            if marker == .companion { walker(geometry) }
            if geometry.scrolls { scrollCells(geometry) }
        }
        .frame(width: geometry.width, height: height, alignment: .bottomLeading)
        .modifier(MoveTrailStripTapping(geometry: geometry, onSelect: onSelect))
    }

    /// Sprout (or the dot, with no store) on the stop it is shown at, hopping when that changes.
    private func walker(_ geometry: MoveTrailStripGeometry) -> some View {
        let size = MoveTrailCompanion.size(pixelScale: Self.pixelScale, hasStore: store != nil)
        // Sprout's feet are on the stop's middle; the dot sits inside the stop.
        let onNode = store == nil ? (MoveTrailStripGeometry.node - size.height) / 2 : MoveTrailStripGeometry.node / 2
        return MoveTrailCompanion(store: store, resting: resting, pixelScale: Self.pixelScale)
            .modifier(MoveTrailHop(position: CGFloat(shown), from: CGFloat(cameFrom), to: CGFloat(shown),
                                   geometry: geometry, halfWidth: size.width / 2, onNode: onNode,
                                   lift: Self.hopLift))
    }

    /// One clear cell per stop and one for the flag, each carrying its index as its scroll id.
    private func scrollCells(_ geometry: MoveTrailStripGeometry) -> some View {
        HStack(spacing: 0) {
            ForEach(0...geometry.count, id: \.self) { index in
                Color.clear
                    .frame(width: index < geometry.count ? geometry.pitch : MoveTrailStripGeometry.flagSize.width, height: 1)
                    .id(index)
            }
        }
    }
}

/// The strip's dotted line and its stops, drawn in one pass. Decoration to VoiceOver.
struct MoveTrailStripStops: View {
    /// Where the stops and the flag sit.
    let geometry: MoveTrailStripGeometry
    /// The stop the run is at; `geometry.count` when every stop is behind.
    let current: Int
    /// The strip's colours.
    let colours: MoveTrailColours
    /// Stops behind the run that were not finished: drawn as the stops ahead are.
    var leftBehind: Set<Int> = []
    /// The stop the person picked: it wears an ink centre.
    var selected: Int?

    /// The picked stop's ink centre, across.
    private static let pick: CGFloat = 6

    var body: some View {
        Canvas { context, size in
            let side = MoveTrailStripGeometry.node
            let middle = size.height - side / 2
            if geometry.count > 0 {
                // The line runs from the first stop and stops short of the flag's pole.
                var line = Path()
                line.move(to: CGPoint(x: geometry.nodeCentre(0), y: middle))
                line.addLine(to: CGPoint(x: geometry.flagLeft - 3, y: middle))
                context.stroke(line, with: .color(colours.dots), style: MoveTrailColours.dotted)
            }
            for index in 0..<geometry.count {
                let frame = CGRect(x: geometry.nodeCentre(index) - side / 2, y: size.height - side, width: side, height: side)
                let walked = index < current && !leftBehind.contains(index)
                let fill = walked ? colours.walked : (index == current ? colours.here : colours.raised)
                context.fill(Path(ellipseIn: frame), with: .color(fill))
                context.stroke(Path(ellipseIn: frame.insetBy(dx: 1, dy: 1)), with: .color(colours.frame),
                               lineWidth: FernletFramedLook.frameWidth)
                if index == selected {
                    let inset = (side - Self.pick) / 2
                    context.fill(Path(ellipseIn: frame.insetBy(dx: inset, dy: inset)), with: .color(colours.frame))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Lets a tap pick the stop nearest to it. Nothing without `onSelect`, so a strip inside a button (the
/// Move page's resume card) leaves the tap to the button.
struct MoveTrailStripTapping: ViewModifier {
    /// Where the stops sit.
    let geometry: MoveTrailStripGeometry
    /// Called with the stop tapped; nil leaves the strip a picture.
    let onSelect: ((Int) -> Void)?

    /// `content`, tappable across its whole height when the strip can be picked from.
    func body(content: Content) -> some View {
        if let onSelect {
            content
                .contentShape(Rectangle())
                .onTapGesture { point in
                    guard let stop = geometry.stop(at: point.x) else { return }
                    onSelect(stop)
                }
        } else {
            content
        }
    }
}

/// Lets VoiceOver pick a stop on the strip: a swipe up picks the next stop, a swipe down the one
/// before, from the picked stop or the current one. Nothing without `onSelect`.
struct MoveTrailStripPicking: ViewModifier {
    /// How many stops the strip has.
    let count: Int
    /// The stop a swipe moves from.
    let from: Int
    /// Called with the stop picked; nil leaves the strip a picture.
    let onSelect: ((Int) -> Void)?

    /// `content`, adjustable when the strip can be picked from.
    func body(content: Content) -> some View {
        if let onSelect, count > 0 {
            content.accessibilityAdjustableAction { direction in
                let step = direction == .increment ? 1 : -1
                onSelect(min(max(0, from + step), count - 1))
            }
        } else {
            content
        }
    }
}

/// Places Sprout on the strip at `position` (a stop's index, or between two mid-hop) and lifts it in
/// one arc on the way from `from` to `to`. `position` is what animates.
struct MoveTrailHop: ViewModifier, Animatable {
    /// Where Sprout is: a stop's index, the stop count for the flag, or between two of them mid-hop.
    var position: CGFloat
    /// The stop the hop left.
    let from: CGFloat
    /// The stop the hop lands on.
    let to: CGFloat
    /// Where the stops and the flag sit.
    let geometry: MoveTrailStripGeometry
    /// Half of Sprout's width, so its middle sits on the stop's.
    let halfWidth: CGFloat
    /// How far above the strip's bottom its feet are while it stands on a stop.
    let onNode: CGFloat
    /// The arc's height.
    let lift: CGFloat

    /// ``position``, which SwiftUI interpolates over a hop.
    var animatableData: CGFloat {
        get { position }
        set { position = newValue }
    }

    /// The arc's height at `position`: nothing at either end, ``lift`` half-way.
    nonisolated static func arc(position: CGFloat, from: CGFloat, to: CGFloat, lift: CGFloat) -> CGFloat {
        guard to != from else { return 0 }
        let phase = min(max(0, (position - from) / (to - from)), 1)
        return lift * sin(.pi * phase)
    }

    /// `content` moved to its place on the strip, lifted by the arc.
    func body(content: Content) -> some View {
        content.offset(
            x: geometry.companionCentre(position) - halfWidth,
            y: -(geometry.standLift(position, onNode: onNode) + Self.arc(position: position, from: from, to: to, lift: lift)))
    }
}
