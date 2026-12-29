import FernletLook
import SwiftUI
import FernletUI

// Today's workout as a trail (the Move trail review, "Fernlet Move Trail", approved 2026-12-02): the
// plan's rows stand on a dotted line, a round stop before each, the person's own Sprout on the first
// stop not yet done and a flag at the end. The runner lays the same trail on its side (``MoveTrailStrip``).

extension ContainerValues {
    /// The kind of trail stop a row is (`moveTrailStop(_:)`), read by
    /// ``MoveTrailStack`` for the picture in the row's node; nil draws a plain node.
    @Entry var moveTrailKind: MoveTrailStopKind? = nil
}

extension View {
    /// Tags a row of a ``MoveTrailStack`` with the kind of stop it is, which picks the picture in its
    /// node: the sun for the warm-up, the dumbbell for sets, the hourglass for a hold, the runner for
    /// cardio, the leaf for the cool-down.
    func moveTrailStop(_ kind: MoveTrailStopKind) -> some View {
        containerValue(\.moveTrailKind, kind)
    }
}

/// The standing trail's fixed sizes, in points (the review page's 300-px phone at 1.34 pt a pixel).
nonisolated enum MoveTrailMetrics {
    /// A stop's round node. It does not grow with Dynamic Type.
    static let node: CGFloat = 28
    /// Between a node and its row.
    static let gap: CGFloat = 11
    /// A row's least height.
    static let rowHeight: CGFloat = 40
    /// Above and below a row at the accessibility text sizes, where the node sits at the row's top.
    static let largeTextPadding: CGFloat = 8
    /// How far above its node's bottom edge Sprout's feet stand.
    static let companionLift: CGFloat = 7
    /// Points per pixel of the end flag: five device pixels on a 3× screen, so it fits inside a node.
    static let flagScale: CGFloat = 5.0 / 3.0
}

/// The centre of every node of one ``MoveTrailStack``, top to bottom, for the dotted line behind them.
nonisolated struct MoveTrailNodeCentres: PreferenceKey {
    /// No nodes.
    static var defaultValue: [Anchor<CGPoint>] { [] }

    /// Appends the next nodes' centres, keeping the rows' order.
    static func reduce(value: inout [Anchor<CGPoint>], nextValue: () -> [Anchor<CGPoint>]) {
        value.append(contentsOf: nextValue())
    }
}

/// A list of plan rows drawn as a standing trail: each direct child of `content` is one stop, with a
/// 28-pt round node before it, a dotted line joining the nodes, and an end row holding the flag and
/// "Finish". Tag a row with `moveTrailStop(_:)` to give its node a picture.
///
/// - Stops before `current` are done (sage, a tick) unless their index is in `skipped`, which keeps
///   its picture. The stop at `current` holds Sprout. `current` equal to the number of rows means the
///   trail is walked: Sprout stands on the end node and the flag moves beside it.
/// - `allDone` ticks every stop, whatever `skipped` says, and puts Sprout at the end.
/// - `showsCompanion` off draws no Sprout: the current stop keeps its picture, the end node its flag.
/// - A nil `current` draws the plan untouched: no Sprout, nothing ticked.
///
/// The nodes, pictures, line and Sprout are decoration to VoiceOver; each row reads as the caller
/// built it, and the end row is one text, "Finish". At the accessibility text sizes a node stays 28 pt
/// and sits at the top of its row, beside the first line. No rules are drawn between rows.
struct MoveTrailStack<Content: View>: View {
    private let current: Int?
    private let allDone: Bool
    private let skipped: Set<Int>
    private let showsCompanion: Bool
    private let store: FernletStore?
    private let content: Content
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// - Parameters:
    ///   - current: The index of the stop Sprout is on; the row count for "at the flag"; nil for none.
    ///   - allDone: Every stop is done and Sprout is at the flag.
    ///   - skipped: Stops before `current` that were skipped: no tick.
    ///   - showsCompanion: Whether Sprout is drawn at all.
    ///   - store: Where Sprout's look is read; nil draws a teal dot in its place.
    ///   - content: The rows, one stop each.
    init(current: Int?, allDone: Bool = false, skipped: Set<Int> = [], showsCompanion: Bool = true,
         store: FernletStore?, @ViewBuilder content: () -> Content) {
        self.current = current
        self.allDone = allDone
        self.skipped = skipped
        self.showsCompanion = showsCompanion
        self.store = store
        self.content = content()
    }

    var body: some View {
        Group(subviews: content) { rows in
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    trailRow(node: stopNode(at: index, kind: row.containerValues.moveTrailKind)) { row }
                }
                endRow(arrived: allDone || (current ?? -1) >= rows.count)
            }
            .backgroundPreferenceValue(MoveTrailNodeCentres.self) { centres in
                MoveTrailLine(centres: centres, colour: MoveTrailColours(look).dots)
            }
        }
    }

    /// Whether the stop at `index` is behind Sprout and was not skipped.
    private func isDone(_ index: Int) -> Bool {
        if allDone { return true }
        guard let current else { return false }
        return index < current && !skipped.contains(index)
    }

    /// The node for the stop at `index`: a tick when done, Sprout when it is the current one, else its
    /// kind's picture (or nothing for an untagged row).
    private func stopNode(at index: Int, kind: MoveTrailStopKind?) -> MoveTrailNode {
        let done = isDone(index)
        let mark: MoveTrailNode.Mark
        if done {
            mark = .picture(WorldSprites.check, scale: 2)
        } else if showsCompanion, current == index {
            mark = .companion
        } else {
            mark = kind.map { .picture($0.sprite, scale: 2) } ?? .plain
        }
        return MoveTrailNode(mark: mark, filled: done, store: store)
    }

    /// One row of the trail: its node, then the row itself, filling the width.
    private func trailRow<Row: View>(node: MoveTrailNode, @ViewBuilder row: () -> Row) -> some View {
        let large = dynamicTypeSize.isAccessibilitySize
        return HStack(alignment: large ? .top : .center, spacing: MoveTrailMetrics.gap) {
            node
            row().frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, large ? MoveTrailMetrics.largeTextPadding : 0)
        .frame(minHeight: MoveTrailMetrics.rowHeight)
    }

    /// The end of the trail: the flag in its node and "Finish"; once `arrived`, Sprout on the node with
    /// the flag just right of it, before the word.
    private func endRow(arrived: Bool) -> some View {
        let standing = arrived && showsCompanion
        let flag = MoveTrailNode.Mark.picture(WorldSprites.flag, scale: MoveTrailMetrics.flagScale)
        return trailRow(node: MoveTrailNode(mark: standing ? .companion : flag, filled: arrived, store: store)) {
            HStack(spacing: 6) {
                if standing { MoveTrailPicture(sprite: WorldSprites.flag, scale: MoveTrailMetrics.flagScale) }
                Text(MoveTrailCopy.finish)
                    .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                    .foregroundStyle(MoveTrailColours(look).text)
                    .fernletWrappingText()
            }
        }
    }
}

/// One stop's round node: raised paper (sage once `filled`) in a 2-pt ink frame, holding a picture,
/// Sprout standing on it, or nothing. Decoration to VoiceOver.
struct MoveTrailNode: View {
    /// What a node holds.
    nonisolated enum Mark: Equatable, Sendable {
        /// An untagged row's empty node.
        case plain
        /// A sprite at `scale` points a pixel: a kind's picture, the tick, the flag.
        case picture(WorldSprite, scale: CGFloat)
        /// The person's Sprout, standing on the node.
        case companion
    }

    /// What the node holds.
    let mark: Mark
    /// The sage fill of a stop that is done.
    var filled = false
    /// Where Sprout's look is read; nil draws a teal dot in the node instead.
    var store: FernletStore?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let colours = MoveTrailColours(look)
        Circle()
            .fill(filled ? colours.sage : colours.raised)
            .overlay(Circle().strokeBorder(colours.frame, lineWidth: FernletFramedLook.frameWidth))
            .overlay { picture }
            .overlay(alignment: store == nil ? .center : .bottom) { companion }
            .frame(width: MoveTrailMetrics.node, height: MoveTrailMetrics.node)
            .anchorPreference(key: MoveTrailNodeCentres.self, value: .center) { [$0] }
            .accessibilityHidden(true)
    }

    /// The node's sprite, when it holds one.
    @ViewBuilder private var picture: some View {
        if case .picture(let sprite, let scale) = mark {
            MoveTrailPicture(sprite: sprite, scale: scale)
        }
    }

    /// Sprout, its feet a little above the node's bottom edge so it stands on the stop and its head
    /// rises over the frame; without a store, the dot in the node's middle.
    @ViewBuilder private var companion: some View {
        if mark == .companion {
            MoveTrailCompanion(store: store)
                .offset(y: store == nil ? 0 : -MoveTrailMetrics.companionLift)
        }
    }
}

/// The dotted line through a trail's node centres, drawn behind the nodes: the map's walked line.
/// Decoration to VoiceOver, and it takes no touches.
struct MoveTrailLine: View {
    /// The nodes' centres, top to bottom.
    let centres: [Anchor<CGPoint>]
    /// The dots' colour.
    let colour: Color

    var body: some View {
        GeometryReader { proxy in
            Path { path in path.addLines(centres.map { proxy[$0] }) }
                .stroke(colour, style: MoveTrailColours.dotted)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
