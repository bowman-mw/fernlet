//
//  FittingLayouts.swift
//  FernletUI
//
//  Measured "side by side while it fits, else stacked" layouts that keep their children's identity.
//

import SwiftUI

// What `ViewThatFits { HStack { … }; VStack { … } }` draws, as ONE layout over ONE set of children.
// `ViewThatFits` builds each branch as its own views, so the text size that moves a row across the line
// swaps every child for a new one. The accessibility audit re-lays an open screen out at the other text
// sizes and follows each element it measured; a swapped child is gone, and the audit reports its text
// as clipped or as not tracking Dynamic Type (2026-11-30: the Log period sheet's "Date", the recipe
// page's Ingredients header and its Log it · Share · Edit row). ``AdaptiveStack`` keeps identity by
// switching on the text size alone; these measure, so a long word in another language stacks too.

/// Two or more views in a row while their ideal widths fit, the first at the leading edge and the rest
/// at the trailing edge; otherwise one under another at the leading edge, each as wide as the proposal.
///
/// ```swift
/// SpreadOrStackLayout(spacing: 8) {
///     SectionLabel("Ingredients")
///     cookForStepper
/// }
/// ```
public struct SpreadOrStackLayout: Layout {
    /// The vertical gap between stacked children.
    var spacing: CGFloat
    /// The least horizontal gap between children in the row.
    var minimumGap: CGFloat

    /// - Parameter spacing: The vertical gap between stacked children.
    /// - Parameter minimumGap: The least horizontal gap the row needs between children.
    public init(spacing: CGFloat = 8, minimumGap: CGFloat = 8) {
        self.spacing = spacing
        self.minimumGap = minimumGap
    }

    /// The row's height at the proposed width, or the stack's summed heights when the row does not fit.
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
        let rowWidth = ideals.reduce(0) { $0 + $1.width } + minimumGap * CGFloat(max(subviews.count - 1, 0))
        guard let width = proposal.width, rowWidth > width else {
            return CGSize(width: proposal.width ?? rowWidth, height: ideals.map(\.height).max() ?? 0)
        }
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        let gaps = spacing * CGFloat(max(subviews.count - 1, 0))
        return CGSize(width: width, height: heights.reduce(0, +) + gaps)
    }

    /// Places the row (first leading, the rest packed at the trailing edge, centred on the row's height)
    /// or the stack.
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
        let rowWidth = ideals.reduce(0) { $0 + $1.width } + minimumGap * CGFloat(max(subviews.count - 1, 0))
        guard rowWidth > bounds.width else {
            placeRow(in: bounds, subviews: subviews, ideals: ideals)
            return
        }
        var y = bounds.minY
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            subview.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading,
                          proposal: ProposedViewSize(width: bounds.width, height: size.height))
            y += size.height + spacing
        }
    }

    private func placeRow(in bounds: CGRect, subviews: Subviews, ideals: [CGSize]) {
        guard let first = subviews.first, let firstSize = ideals.first else { return }
        first.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(firstSize))
        var x = bounds.maxX
        for index in subviews.indices.dropFirst().reversed() {
            subviews[index].place(at: CGPoint(x: x, y: bounds.midY), anchor: .trailing,
                                  proposal: ProposedViewSize(ideals[index]))
            x -= ideals[index].width + minimumGap
        }
    }
}

/// Equal columns, one child each, while every child fits a column; otherwise one under another, each as
/// wide as the proposal.
///
/// A child may give back `shrinkableWidth` to fit a column: the recipe page's buttons drop their pixel
/// icons in a narrow column (a longer language), so a column only has to hold the word.
public struct EqualColumnsOrStackLayout: Layout {
    /// The gap between columns, and between stacked children.
    var spacing: CGFloat
    /// How much narrower than its ideal width a child can draw in a column.
    var shrinkableWidth: CGFloat

    /// - Parameter spacing: The gap between columns, and between stacked children.
    /// - Parameter shrinkableWidth: How much narrower than its ideal a child can draw (a droppable icon).
    public init(spacing: CGFloat = 8, shrinkableWidth: CGFloat = 0) {
        self.spacing = spacing
        self.shrinkableWidth = shrinkableWidth
    }

    /// One column's width in `width`, or nil when a child does not fit one (the stacked form).
    private func columnWidth(in width: CGFloat?, subviews: Subviews) -> CGFloat? {
        guard let width, !subviews.isEmpty else { return nil }
        let column = (width - spacing * CGFloat(subviews.count - 1)) / CGFloat(subviews.count)
        let fits = subviews.allSatisfy { $0.sizeThatFits(.unspecified).width - shrinkableWidth <= column }
        return fits ? column : nil
    }

    /// The tallest child at a column's width, or the stack's summed heights.
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let width = proposal.width else {
            let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
            let widest = ideals.map(\.width).max() ?? 0
            let gaps = spacing * CGFloat(max(subviews.count - 1, 0))
            return CGSize(width: widest * CGFloat(subviews.count) + gaps, height: ideals.map(\.height).max() ?? 0)
        }
        if let column = columnWidth(in: width, subviews: subviews) {
            let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max()
            return CGSize(width: width, height: height ?? 0)
        }
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(subviews.count - 1, 0)))
    }

    /// Places the columns, each child stretched to its column and the row's height, or the stack.
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        if let column = columnWidth(in: bounds.width, subviews: subviews) {
            for (index, subview) in subviews.enumerated() {
                let x = bounds.minX + CGFloat(index) * (column + spacing)
                subview.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                              proposal: ProposedViewSize(width: column, height: bounds.height))
            }
            return
        }
        var y = bounds.minY
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            subview.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading,
                          proposal: ProposedViewSize(width: bounds.width, height: size.height))
            y += size.height + spacing
        }
    }
}
