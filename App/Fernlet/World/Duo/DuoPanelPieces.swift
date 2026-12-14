import FernletUI
import SwiftUI

// How panels use the iPhone Duo's screens (`duo-prop-panels`, `duo-outer-panel`). An ordinary iPhone is untouched.

extension View {
    /// Gives a panel the Duo's whole width. iOS otherwise keeps an 84-pt strip on the right for a vertical toolbar, which
    /// Fernlet has none of; without it the clock goes into a strip along the top, over the wooden plate, as drawn.
    @ViewBuilder
    func duoFullWidth() -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            toolbarVerticalBehavior(.disabled)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Puts this card in the right-hand column of a ``DuoColumns`` page. Cards without it go left.
    func duoTrailingColumn(_ isTrailing: Bool = true) -> some View {
        layoutValue(key: DuoTrailingColumnKey.self, value: isTrailing)
    }
}

/// Whether a card stands right of the fold.
private nonisolated struct DuoTrailingColumnKey: LayoutValueKey {
    static let defaultValue = false
}

/// A panel's cards: one column on an iPhone and on the closed Duo, two on the open one, a column in each half with the gap
/// on the fold (`duo-prop-panels`). The cards keep their identity when the phone folds, so nothing typed or open is lost.
struct DuoColumns<Content: View>: View {
    var alignment: HorizontalAlignment = .center
    let spacing: CGFloat
    /// The page's own side margin: how far this stack starts from the screen's left edge.
    let margin: CGFloat
    @ViewBuilder let content: Content
    @Environment(\.duoLayout) private var duo

    var body: some View {
        let layout = duo.foldX.map { AnyLayout(DuoColumnsLayout(foldX: $0 - margin, gutter: DuoLayout.panelFoldGap, spacing: spacing)) }
            ?? AnyLayout(VStackLayout(alignment: alignment, spacing: spacing))
        layout { content }
    }
}

extension DuoLayout {
    /// A panel's cards stop this far from the fold on each side (`duo-prop-panels`: a 44-pt gutter).
    static let panelFoldGap: CGFloat = 22
}

/// The two columns: each half's width, the cards stacked in order, the page as tall as the taller column.
private struct DuoColumnsLayout: Layout {
    /// The fold, from this layout's left edge.
    let foldX: CGFloat
    let gutter: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? foldX * 2
        let heights = [false, true].map { trailing in
            column(trailing, subviews).reduce(CGFloat(0)) { $0 + height(of: $1, trailing: trailing, width: width) + spacing }
        }
        return CGSize(width: width, height: max(0, (heights.max() ?? 0) - spacing))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for trailing in [false, true] {
            let x = bounds.minX + (trailing ? foldX + gutter : 0)
            var y = bounds.minY
            for card in column(trailing, subviews) {
                let cardHeight = height(of: card, trailing: trailing, width: bounds.width)
                card.place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                           proposal: ProposedViewSize(width: columnWidth(trailing, in: bounds.width), height: cardHeight))
                y += cardHeight + spacing
            }
        }
    }

    private func column(_ trailing: Bool, _ subviews: Subviews) -> [LayoutSubview] {
        subviews.filter { $0[DuoTrailingColumnKey.self] == trailing }
    }

    private func columnWidth(_ trailing: Bool, in width: CGFloat) -> CGFloat {
        max(0, trailing ? width - foldX - gutter : foldX - gutter)
    }

    private func height(of card: LayoutSubview, trailing: Bool, width: CGFloat) -> CGFloat {
        card.sizeThatFits(ProposedViewSize(width: columnWidth(trailing, in: width), height: nil)).height
    }
}
