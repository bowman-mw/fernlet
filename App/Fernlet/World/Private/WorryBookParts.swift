import FernletLook
import FernletUI
import SwiftUI

/// The pixel art only the Worry box book draws (the approved drawing's `box` on a slip and its `up`). Both
/// are one colour, so the page gives them its own ink and they stay visible on dark paper.
nonisolated enum WorryBookSprites {
    /// The worry box as its outline alone: ``WorldSprites/box`` without the cream inside. On a slip's light
    /// paper it reads as the same box; on dark paper its lines take the page's text colour.
    static let box = WorldSprite(rows: ["kkkkkkkkk", "k.......k", "kkkkkkkkk", ".k.....k.", ".k.kkk.k.", ".k.....k.", ".kkkkkkk."],
                                 palette: ["k": WorldSprite.ink])
    /// An arrow pointing up ("Release this worry"): a shaft under an open head. The drawing's smaller arrow
    /// (a solid head five pixels wide on a one-pixel shaft) reads as a cross at this size, which is the wrong
    /// thing to put beside "release" on this page.
    static let up = WorldSprite(rows: ["...k...", "..kkk..", ".k.k.k.", "k..k..k", "...k...", "...k...", "...k..."],
                                palette: ["k": WorldSprite.ink])
}

/// Lays its pieces out on one row, the first at the leading edge and the rest at the trailing edge, when they
/// fit side by side at their full width; one under the other, each at the leading edge, when they do not
/// (large text, a long translation, a narrow page).
///
/// One copy of each piece is laid out either way, so nothing is rebuilt when the row changes shape, and a
/// piece that has to wrap is given the row's whole width to wrap in. The decision is ``WorryBookRowFit``'s.
struct WorryBookRowLayout: Layout {
    /// Between pieces on one row.
    var spacing: CGFloat = 8
    /// Between pieces stacked one under the other.
    var lineSpacing: CGFloat = 2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        if WorryBookRowFit.fitsOneRow(widths: ideal.map(\.width), spacing: spacing, in: proposal.width) {
            let natural = ideal.map(\.width).reduce(0, +) + spacing * CGFloat(max(ideal.count - 1, 0))
            return CGSize(width: Self.finite(proposal.width) ?? natural, height: ideal.map(\.height).max() ?? 0)
        }
        let wrapped = subviews.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }
        return CGSize(width: Self.finite(proposal.width) ?? (wrapped.map(\.width).max() ?? 0),
                      height: WorryBookRowFit.stackedHeight(heights: wrapped.map(\.height), spacing: lineSpacing))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        guard WorryBookRowFit.fitsOneRow(widths: ideal.map(\.width), spacing: spacing, in: bounds.width) else {
            placeStacked(in: bounds, subviews: subviews)
            return
        }
        var trailing = bounds.maxX
        // The first piece leads; the others are packed against the trailing edge, last piece outermost.
        for (index, subview) in subviews.enumerated().reversed() {
            let size = ideal[index]
            let offered = ProposedViewSize(width: size.width, height: size.height)
            if index == 0 {
                subview.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: offered)
            } else {
                subview.place(at: CGPoint(x: trailing, y: bounds.midY), anchor: .trailing, proposal: offered)
                trailing -= size.width + spacing
            }
        }
    }

    /// One under the other, each given the row's whole width.
    private func placeStacked(in bounds: CGRect, subviews: Subviews) {
        let offered = ProposedViewSize(width: bounds.width, height: nil)
        var top = bounds.minY
        for subview in subviews {
            subview.place(at: CGPoint(x: bounds.minX, y: top), anchor: .topLeading, proposal: offered)
            top += subview.sizeThatFits(offered).height + lineSpacing
        }
    }

    /// A proposed width that can be used as a size: nil when there is none, or none that ends.
    private static func finite(_ width: CGFloat?) -> CGFloat? {
        guard let width, width.isFinite else { return nil }
        return width
    }
}

/// Places the Worry box's writing field on the page's rules (``PrivateBookRuledLines``): its first line's
/// baseline ``PrivateBookRuling/lift(for:)`` above the first rule, in a height of whole pitches, as
/// ``PrivateBookRuledLayout`` places a block of words.
///
/// It takes two pieces: first the measure, one hidden line of text in the field's own face and line height,
/// then the field. The baseline is read from the measure, never from the field: an empty text field reports
/// no text baseline of its own (it reports its top), so a field placed by its own baseline sits 15 pt lower
/// while it shows its prompt than once a letter is typed, and jumps on the first keystroke.
struct WorryBookFieldLayout: Layout {
    /// The distance between the page's rules (``PrivateBookRuling/pitch(for:)``).
    let pitch: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let field = subviews.last, pitch > 0 else { return .zero }
        let size = field.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        let rows = WorryBookRowFit.ruledRows(height: size.height, pitch: pitch)
        return CGSize(width: size.width, height: CGFloat(rows) * pitch)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let measure = subviews.first else { return }
        let offered = ProposedViewSize(width: bounds.width, height: nil)
        let baseline = measure.dimensions(in: offered)[.firstTextBaseline]
        let top = bounds.minY + pitch - PrivateBookRuling.lift(for: pitch) - baseline
        for subview in subviews {
            subview.place(at: CGPoint(x: bounds.minX, y: top), anchor: .topLeading, proposal: offered)
        }
    }
}

/// Applies `focused(_:)` to the Worry box's writing field on the real page only. The copy of the page that a
/// turning leaf draws (`EnvironmentValues/passportPageIsLeafCopy`) is a picture: two fields bound to one
/// focus would leave the keyboard with no single owner.
struct WorryBookFieldFocus: ViewModifier {
    let focus: FocusState<Bool>.Binding
    @Environment(\.passportPageIsLeafCopy) private var isLeafCopy

    func body(content: Content) -> some View {
        if isLeafCopy {
            content
        } else {
            content.focused(focus)
        }
    }
}

/// Applies `accessibilityFocused(_:)` to "Keep it" on the real page only, for the reason
/// ``WorryBookFieldFocus`` gives: the turning leaf's copy of the page takes no part in VoiceOver.
struct WorryBookKeepItFocus: ViewModifier {
    let focus: AccessibilityFocusState<Bool>.Binding
    @Environment(\.passportPageIsLeafCopy) private var isLeafCopy

    func body(content: Content) -> some View {
        if isLeafCopy {
            content
        } else {
            content.accessibilityFocused(focus)
        }
    }
}
