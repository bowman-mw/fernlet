import Foundation

/// A page of the Worry box book (owner, 2026-12-02): the page a worry is written on, then the page that lists the
/// worries the box is keeping. The book opens on the first.
nonisolated enum WorryBookLeaf: Int, CaseIterable, Sendable {
    /// Page 1, "Set one down".
    case write = 1
    /// Page 2, "In the box".
    case box = 2

    /// How many pages the book has.
    static var count: Int { allCases.count }

    /// The page a number names. A number before the first page is the first and one after the last is the
    /// last, so the book can ask for any page (it draws the page just left during a turn) and always gets one.
    init(number: Int) {
        self = WorryBookLeaf(rawValue: number) ?? (number < WorryBookLeaf.write.rawValue ? .write : .box)
    }

    /// The page's number, from 1: what the book turns by and what the bar shows.
    var number: Int { rawValue }

    /// The page's name, in its header and in the bar ("Set one down", "In the box").
    var name: LocalizedStringResource {
        switch self {
        case .write: WorryBookCopy.setOneDown
        case .box: WorryBookCopy.inTheBox
        }
    }

    /// The page before this one, or nil on the first (the bar's ‹ is off there).
    var previous: WorryBookLeaf? { WorryBookLeaf(rawValue: rawValue - 1) }

    /// The page after this one, or nil on the last (the bar's › is off there).
    var next: WorryBookLeaf? { WorryBookLeaf(rawValue: rawValue + 1) }

    /// Where a sideways swipe on this page leads, or nil when there is no page that way.
    func turned(by swipe: PrivateBookSwipe) -> WorryBookLeaf? {
        switch swipe {
        case .previous: previous
        case .next: next
        }
    }
}

/// The arithmetic of a row that holds two pieces side by side when they fit and one under the other when they
/// do not (``WorryBookRowLayout``): a kept worry's "Set down 2 days ago" and "Release this worry", the
/// "Released." strip's word and its "Keep it".
nonisolated enum WorryBookRowFit {
    /// Whether pieces of these widths fit on one row of `width` with `spacing` between each pair. With no
    /// width to fit (the row is asked for its ideal size) they always do.
    static func fitsOneRow(widths: [CGFloat], spacing: CGFloat, in width: CGFloat?) -> Bool {
        guard let width, width.isFinite else { return true }
        let gaps = spacing * CGFloat(max(widths.count - 1, 0))
        // Half a point of slack: a width that was itself measured and rounded still fits.
        return widths.reduce(0, +) + gaps <= width + 0.5
    }

    /// The height of pieces of these heights stacked one under the other, `spacing` between each pair.
    static func stackedHeight(heights: [CGFloat], spacing: CGFloat) -> CGFloat {
        heights.reduce(0, +) + spacing * CGFloat(max(heights.count - 1, 0))
    }

    /// How many of the page's ruled lines a field `height` points tall takes: whole lines, never fewer than
    /// one, so the rules and the words cannot drift apart (``WorryBookFieldLayout``).
    static func ruledRows(height: CGFloat, pitch: CGFloat) -> Int {
        guard pitch > 0 else { return 1 }
        // Half a point of slack: a block of n lines measures n pitches, give or take rounding.
        return max(Int(((height - 0.5) / pitch).rounded(.up)), 1)
    }
}
