import FernletUI
import SwiftUI
import UIKit

/// The ruled lines of a Private book's page, and the measures that keep words on them at every text size.
///
/// The arithmetic. One number, the pitch, is the distance from one rule to the next: 27 pt at the standard
/// text size, scaled with the `.subheadline` style (as the 15 pt text on the lines is) and rounded to a whole
/// point so the rules stay crisp. Rules are drawn at 1, 2, 3… pitches below the top of a container
/// (``PrivateBookRuledLines``). Everything stacked in that container with no spacing is a whole number of
/// pitches tall, so the rules and the words cannot drift apart however long an entry runs:
///
/// - A block of words (``PrivateBookRuledText``) is set with a line height of exactly one pitch, so its
///   baselines are one pitch apart and n lines are n pitches tall.
/// - A row (``PrivateBookRuledRow``) is exactly one pitch tall.
/// - Both are placed by ``PrivateBookRuledLayout``, which reads the content's first text baseline and puts it
///   ``lift(for:)`` above the first rule. The words then sit just above each rule, wherever the text engine
///   puts a baseline inside a line.
nonisolated enum PrivateBookRuling {
    /// The distance between rules at the standard text size.
    static let basePitch: CGFloat = 27
    /// The words on the lines: DM Sans 15, scaling with `.subheadline`.
    static let font = Font.custom(FernletFontName.dmSans, size: 15, relativeTo: .subheadline)
    /// The smaller words of a row on the lines (a time, a feeling's name): DM Sans 12.5, scaling the same way.
    static let rowFont = Font.custom(FernletFontName.dmSansMedium, size: 12.5, relativeTo: .subheadline)

    /// The distance between rules at `size`, a whole number of points.
    static func pitch(for size: DynamicTypeSize) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
        let scaled = UIFontMetrics(forTextStyle: .subheadline).scaledValue(for: basePitch, compatibleWith: traits)
        return max(scaled.rounded(), 1)
    }

    /// How far above its rule a line's baseline sits: about a quarter of the pitch (7 pt of 27), which clears
    /// the descenders.
    static func lift(for pitch: CGFloat) -> CGFloat {
        (pitch * 0.26).rounded()
    }
}

/// The rules themselves: a hairline at every pitch from the top of the space it is given down to its bottom, in
/// the passport's rule colour. Decoration. Use it through `privateBookRuled()`.
struct PrivateBookRuledLines: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The most rules drawn (a page is far shorter).
    private static let maxLines = 400

    var body: some View {
        let pitch = PrivateBookRuling.pitch(for: typeSize)
        Canvas { context, size in
            let count = min(Int(size.height / pitch), Self.maxLines)
            guard count > 0 else { return }
            var rules = Path()
            for line in 1 ... count {
                rules.addRect(CGRect(x: 0, y: CGFloat(line) * pitch - 1, width: size.width, height: 1))
            }
            context.fill(rules, with: .color(PassportBookPalette.rule))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Places one piece of content on the rules: its first text baseline ``PrivateBookRuling/lift(for:)`` above the
/// first rule, in a height that is a whole number of pitches (`rows`, or as many as the content needs).
struct PrivateBookRuledLayout: Layout {
    let pitch: CGFloat
    /// The height in pitches, or nil to take as many as the content is tall.
    let rows: Int?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first, pitch > 0 else { return .zero }
        let size = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        // Half a point of slack: a block of n lines measures n pitches, give or take rounding.
        let count = rows ?? max(Int(((size.height - 0.5) / pitch).rounded(.up)), 1)
        return CGSize(width: size.width, height: CGFloat(count) * pitch)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        let offered = ProposedViewSize(width: bounds.width, height: nil)
        let baseline = child.dimensions(in: offered)[.firstTextBaseline]
        let top = bounds.minY + pitch - PrivateBookRuling.lift(for: pitch) - baseline
        child.place(at: CGPoint(x: bounds.minX, y: top), anchor: .topLeading, proposal: offered)
    }
}

/// A block of words on the rules: each line of `text` takes exactly one pitch, so an entry of any length stays
/// on the lines. DM Sans 15 in the page's text colour unless `text` carries its own colour.
struct PrivateBookRuledText: View {
    let text: Text
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ text: Text) {
        self.text = text
    }

    var body: some View {
        let pitch = PrivateBookRuling.pitch(for: typeSize)
        PrivateBookRuledLayout(pitch: pitch, rows: nil) {
            text
                .font(PrivateBookRuling.font)
                .lineHeight(.exact(points: pitch))
                .foregroundStyle(PassportBookPalette.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One row on the rules, exactly one pitch tall: `content` side by side on a shared baseline, which sits on
/// the row's rule as a line of ``PrivateBookRuledText`` does. One line; in the quiet colour and the row's
/// smaller face unless the content sets its own.
struct PrivateBookRuledRow<Content: View>: View {
    private let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        PrivateBookRuledLayout(pitch: PrivateBookRuling.pitch(for: typeSize), rows: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 6) { content }
                .font(PrivateBookRuling.rowFont)
                .foregroundStyle(PassportBookPalette.dim)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension View {
    /// Draws the page's rules behind this container, from its top to its bottom (``PrivateBookRuledLines``).
    /// Stack ``PrivateBookRuledText`` and ``PrivateBookRuledRow`` inside it with no spacing and they sit on them.
    func privateBookRuled() -> some View {
        background { PrivateBookRuledLines() }
    }
}
