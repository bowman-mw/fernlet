//
//  FernletLoadingMark.swift
//  FernletUI
//
//  The World build's loading mark (Game feel item 2, approved 2026-12-02, pick L1): three leaves that
//  light up in turn for everyday waiting, and the ring of eight squares (the approved `b3-deleting`
//  spinner) for serious work: deleting, storage, iCloud, the lock and recovery. Without the framed
//  look it is today's system spinner.
//

import SwiftUI

/// Which loading mark to draw.
nonisolated public enum FernletLoadingStyle: Sendable {
    /// Three leaves lighting up left to right: everyday waiting (reading a label, building a workout).
    case leaves
    /// The ring of eight squares: serious work (deleting, storage, iCloud, the lock, recovery).
    case ring
}

/// How big a ``FernletLoadingMark`` draws.
nonisolated public enum FernletLoadingSize: Sendable {
    /// Inside a button, beside its word.
    case small
    /// Beside a line of words.
    case regular
    /// Over a sentence, or alone on a page.
    case large

    /// Points per leaf pixel (the leaf is 7 × 6 pixels).
    var leafScale: CGFloat {
        switch self {
        case .small: 4.0 / 3.0
        case .regular: 2
        case .large: 3
        }
    }

    /// One ring square's side and the distance from one square's edge to the next square's edge.
    var ringCell: (side: CGFloat, pitch: CGFloat) {
        switch self {
        case .small: (4, 5)
        case .regular: (7, 9)
        case .large: (10, 13)
        }
    }
}

/// The pure timing and inking of the loading marks, apart from their views so they can be tested.
nonisolated public enum FernletLoadingMath {
    /// Seconds one leaf stays the brightest.
    public static let leafStep: TimeInterval = 0.4
    /// Seconds the ring's head stays on one square.
    public static let ringStep: TimeInterval = 0.12
    /// The ring's eight cells, clockwise from the top left, as (column, row) in a 3 × 3 grid.
    public static let ring: [(Int, Int)] = [(0, 0), (1, 0), (2, 0), (2, 1), (2, 2), (1, 2), (0, 2), (0, 1)]
    /// The leaf sprite: `g` is the blade, `d` its vein and stem.
    public static let leaf = ["....ggg", "..ggggg", ".gggdgg", ".ggdggg", "gdggg..", "d......"]

    /// How strongly leaf `index` (0…2) is inked when leaf `phase` is the brightest: 1 for that leaf,
    /// then 0.55 and 0.22 for the leaves lit one and two steps ago.
    public static func leafOpacity(leaf index: Int, phase: Int) -> Double {
        let behind = ((phase - index) % 3 + 3) % 3
        return [1, 0.55, 0.22][behind]
    }

    /// How strongly ring cell `index` is inked when the head is at `head`: 1 at the head, fading over
    /// the three cells behind it, a faint floor elsewhere.
    public static func ringOpacity(cell index: Int, head: Int) -> Double {
        let behind = ((head - index) % ring.count + ring.count) % ring.count
        return behind < 4 ? 1 - Double(behind) * 0.25 : 0.15
    }

    /// The step a mark is on at `date`; a still mark (Reduce Motion) stays on step 0.
    public static func step(at date: Date, every seconds: TimeInterval, count: Int, isStill: Bool) -> Int {
        guard !isStill, seconds > 0, count > 0 else { return 0 }
        return Int(date.timeIntervalSinceReferenceDate / seconds) % count
    }
}

/// The World loading mark, in place of the system spinner.
///
/// ```swift
/// HStack { FernletLoadingMark(); Text("Reading label...") }
/// FernletLoadingMark(.ring, label: Text("Checking your passcode"))
/// ```
///
/// Decorative by default: the words beside it are the label, and a doubled utterance helps nobody.
/// A mark that stands alone passes `label`, which VoiceOver then reads. Reduce Motion holds it still
/// (one leaf full and two faded; the ring's head at the top left). Without the framed look it draws
/// the system spinner in `tint`.
public struct FernletLoadingMark: View {
    let style: FernletLoadingStyle
    let size: FernletLoadingSize
    let tint: Color?
    let label: Text?
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    /// - Parameters:
    ///   - style: Leaves for everyday waiting, the ring for serious work.
    ///   - size: Small in a button, regular beside words, large over a sentence or alone.
    ///   - tint: One colour for the whole mark (cream on an accent button); nil keeps the mark's own.
    ///   - label: What VoiceOver reads when the mark stands alone; nil hides the mark from it.
    public init(_ style: FernletLoadingStyle = .leaves, size: FernletLoadingSize = .regular, tint: Color? = nil,
                label: Text? = nil) {
        self.style = style
        self.size = size
        self.tint = tint
        self.label = label
    }

    public var body: some View {
        Group {
            if let look {
                switch style {
                case .leaves: leaves
                case .ring: ring(ink: tint ?? look.text)
                }
            } else {
                ProgressView()
                    .controlSize(size == .small ? .small : .regular)
                    .tint(tint)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label ?? Self.noName)
        .accessibilityHidden(label == nil)
    }

    /// A mark with no label is hidden from VoiceOver, so its name is never read: no words at all.
    private static let noName = Text(verbatim: String())

    /// The leaves' two greens: the mark's own in each mode, or the tint and a softer tint.
    private var leafInks: (blade: Color, vein: Color) {
        if let tint { return (tint, tint.opacity(0.7)) }
        return colorScheme == .dark
            ? (Color(red: 0.561, green: 0.761, blue: 0.486), Color(red: 0.369, green: 0.604, blue: 0.322))
            : (Color(red: 0.447, green: 0.639, blue: 0.392), Color(red: 0.306, green: 0.478, blue: 0.282))
    }

    private var leaves: some View {
        let scale = size.leafScale
        let gap = scale * 2
        let inks = leafInks
        return TimelineView(.periodic(from: .now, by: FernletLoadingMath.leafStep)) { context in
            let phase = FernletLoadingMath.step(at: context.date, every: FernletLoadingMath.leafStep, count: 3,
                                                isStill: reduceMotion)
            Canvas { canvas, _ in
                for leaf in 0..<3 {
                    let opacity = FernletLoadingMath.leafOpacity(leaf: leaf, phase: phase)
                    let left = CGFloat(leaf) * (7 * scale + gap)
                    for (row, line) in FernletLoadingMath.leaf.enumerated() {
                        for (column, pixel) in line.enumerated() where pixel != "." {
                            let rect = CGRect(x: left + CGFloat(column) * scale, y: CGFloat(row) * scale,
                                              width: scale, height: scale)
                            canvas.fill(Path(rect), with: .color((pixel == "g" ? inks.blade : inks.vein).opacity(opacity)))
                        }
                    }
                }
            }
        }
        .frame(width: 21 * scale + 2 * gap, height: 6 * scale)
    }

    private func ring(ink: Color) -> some View {
        let cell = size.ringCell
        return TimelineView(.periodic(from: .now, by: FernletLoadingMath.ringStep)) { context in
            let head = FernletLoadingMath.step(at: context.date, every: FernletLoadingMath.ringStep,
                                               count: FernletLoadingMath.ring.count, isStill: reduceMotion)
            Canvas { canvas, _ in
                for (index, place) in FernletLoadingMath.ring.enumerated() {
                    let rect = CGRect(x: CGFloat(place.0) * cell.pitch, y: CGFloat(place.1) * cell.pitch,
                                      width: cell.side, height: cell.side)
                    canvas.fill(Path(rect), with: .color(ink.opacity(FernletLoadingMath.ringOpacity(cell: index, head: head))))
                }
            }
        }
        .frame(width: cell.pitch * 2 + cell.side, height: cell.pitch * 2 + cell.side)
    }
}
