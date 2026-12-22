import SwiftUI
import WidgetKit

/// Sprout on a face (pick B): round, in a corner with one word, and as a line. The Lock Screen's rule: the day's state, or
/// asleep, and nothing else. Everything about it is marked private, so the wearer's own settings decide whether it shows
/// on a locked watch or with the wrist down.
struct SproutPieceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchPiece.sprout.rawValue, provider: WatchPieceProvider(piece: .sprout)) { entry in
            SproutPieceView(today: entry.today)
                .widgetURL(WatchPiece.sprout.door.url)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName(Text(verbatim: WatchPieceWords.sprout))
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}

/// The piece in each of its shapes.
struct SproutPieceView: View {
    let today: WatchToday?
    @Environment(\.widgetFamily) private var family
    @Environment(\.redactionReasons) private var redaction

    var body: some View {
        let word = today.map(WatchSproutWord.init) ?? .nameOnly
        let line = WatchPieceWords.line(word, name: today?.name)
        switch family {
        case .accessoryInline:
            ViewThatFits(in: .horizontal) {
                Text(verbatim: line)
                Text(verbatim: today?.name ?? WatchPieceWords.sprout)
            }
            .privacySensitive()
        case .accessoryCorner:
            picture(line)
                .widgetLabel { if let corner = WatchPieceWords.corner(word) { Text(verbatim: corner).privacySensitive() } }
        default:
            ZStack {
                AccessoryWidgetBackground()
                picture(line)
            }
        }
    }

    private func picture(_ line: String) -> some View {
        SproutPicture(today: today)
            .accessibilityElement(children: .ignore)
            // VoiceOver says no more than the eye sees.
            .accessibilityLabel(Text(verbatim: redaction.contains(.privacy) ? WatchPieceWords.sprout : line))
            .accessibilityAddTraits(.isImage)
    }
}

/// Sprout itself, by the iPhone widget's own painter: in its colours, or on a face with one colour as the Lock Screen draws
/// it. Hidden, or with nothing known, a plain disc: never a face that would say how the day goes.
struct SproutPicture: View {
    let today: WatchToday?
    @Environment(\.widgetFamily) private var family
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        // The marked picture stays in place, unseen, and the disc goes over it: watchOS puts the whole piece's stand-in there
        // when the marked view is gone.
        let isHidden = redaction.contains(.privacy)
        ZStack {
            SproutPixels(grid: grid, isOneColour: mode.isOneColour, isShape: today == nil, isRound: family != .accessoryCorner)
                .opacity(isHidden ? 0 : 1)
                .privacySensitive()
            if isHidden { Circle().fill(.tertiary).padding(8) }
        }
    }

    private var grid: WidgetCompanionGrid {
        let state = today?.state.map(WidgetCompanionState.init), asleep = today?.isAsleep ?? false
        let look = WidgetPixelLook(look: today?.look ?? .plain, state: state, asleep: asleep)
        return WidgetCompanionPainter.paint(state: state, look: look, asleep: asleep)
    }
}

/// One frame of the painter's, cell by cell, as large as the room takes at whole or half points a cell, so its edges stay
/// sharp. In a round piece everything Sprout wears stays inside the circle, so a hat makes it a little smaller.
private struct SproutPixels: View {
    let grid: WidgetCompanionGrid
    let isOneColour: Bool
    /// The outline filled in, without a face: nothing is known.
    let isShape: Bool
    let isRound: Bool

    var body: some View {
        Canvas { context, room in
            let cells = painted, box = cells.reduce(CGRect.null) { $0.union($1.place) }
            guard !box.isNull else { return }
            let scale = scale(of: cells.map(\.place), in: box, side: min(room.width, room.height))
            for cell in cells {
                let corner = CGPoint(x: room.width / 2 + (cell.place.minX - box.midX) * scale,
                                     y: room.height / 2 + (cell.place.minY - box.midY) * scale)
                context.fill(Path(CGRect(origin: Self.sharp(corner), size: CGSize(width: scale, height: scale))),
                             with: .color(Color(widgetRGB: cell.hex)))
            }
        }
    }

    /// The half points a cell: the farthest corner of any cell reaches the edge of the circle, or the longer side the room's.
    private func scale(of cells: [CGRect], in box: CGRect, side: CGFloat) -> CGFloat {
        let farthest = cells.map { hypot(max(abs($0.minX - box.midX), abs($0.maxX - box.midX)),
                                         max(abs($0.minY - box.midY), abs($0.maxY - box.midY))) }.max() ?? 1
        // A little air at the edge of the circle, as on the approved drawing.
        let reach = isRound ? farthest * 2 / 0.94 : max(box.width, box.height)
        return max(0.5, (side / max(reach, 1) * 2).rounded(.down) / 2)
    }

    /// On a pixel of the watch's screen, two to a point.
    private static func sharp(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x * 2).rounded() / 2, y: (point.y * 2).rounded() / 2)
    }

    private var painted: [(place: CGRect, hex: UInt32)] {
        (0..<WidgetCompanionGrid.frameHeight).flatMap { y in
            (0..<WidgetCompanionGrid.frameWidth).compactMap { x in
                colour(x: x, y: y).map { (CGRect(x: x, y: y, width: 1, height: 1), $0) }
            }
        }
    }

    private func colour(x: Int, y: Int) -> UInt32? {
        guard let cell = grid.frameColor(x: x, y: y) else { return nil }
        if isShape { return isOneColour ? WidgetSpritePaint.white : Self.unknown }
        guard isOneColour else { return cell }
        return grid.takesOneColour(frameX: x, y: y) ? WidgetSpritePaint.white : nil
    }

    private static let unknown: UInt32 = 0x6F6557
}

// MARK: - What the painter asks for

/// The painter's name for the day's five states (`CompanionState`); the iPhone's widgets have their own copy.
enum WidgetCompanionState: CaseIterable {
    case thriving, okay, tired, resting, sick
}

/// The painter's name for how the companion looks: the one the iPhone sent, with the widget's own keys.
typealias WidgetCompanionLook = WatchSproutLook

extension WatchSproutLook {
    typealias ItemArt = Item
    /// The plain companion, before the iPhone sent a look (the iPhone widget's `standard`).
    static let plain = WatchSproutLook(bodyStyleRaw: "circle", accessoryRaw: "sprout", accessoryColorHex: "#72A364")
}
