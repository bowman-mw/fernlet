//
//  WholeWordsLayout.swift
//  FernletUI
//
//  Words and what goes with them in one row until a word would break, then on lines of their own.
//

import CoreText
import SwiftUI

// A `Text` squeezed narrower than its longest word breaks inside the word ("Wednesda / y") and reports the
// squeezed width as a fit, so no layout can tell from the sizes alone. ``SwiftUICore/View/keepsWholeWords(_:font:beside:)``
// measures that word in the font the view is drawn in and hands the width over as a layout value: nothing
// extra is drawn or put in the accessibility tree.

/// Words and their controls in a row, the words taking what the controls leave, until a word of the words
/// would have to break; then the words take the whole width on a line of their own.
///
/// The words are the child that says how narrow it may get (``SwiftUICore/View/keepsWholeWords(_:font:beside:)``), or the
/// first child. Every other child keeps its ideal width. Stacked, the words' line comes first when the words
/// are the first child and last when they are not, and the controls share the other line: the first at the
/// leading edge and the rest at the trailing edge. A lone control keeps its side of the words: at the leading
/// edge if it came before them (an icon), else at the trailing edge.
///
/// It is one set of children either way, so the accessibility audit's text-size pass can follow them
/// (`FittingLayouts.swift`).
public struct WholeWordsLayout: Layout {
    /// The gap between two controls.
    var spacing: CGFloat
    /// The gap between the words and the control beside them.
    var wordsGap: CGFloat
    /// The vertical gap between the two lines, stacked.
    var stackSpacing: CGFloat
    /// Whether to stack even where the words fit beside the controls.
    var stacks: Bool

    /// - Parameter spacing: The gap between two controls.
    /// - Parameter wordsGap: The gap between the words and the control beside them; `spacing` by default.
    /// - Parameter stackSpacing: The vertical gap between the two lines, stacked.
    /// - Parameter stacks: Whether to stack even where the words fit beside the controls.
    public init(spacing: CGFloat = 8, wordsGap: CGFloat? = nil, stackSpacing: CGFloat = 8, stacks: Bool = false) {
        self.spacing = spacing
        self.wordsGap = wordsGap ?? spacing
        self.stackSpacing = stackSpacing
        self.stacks = stacks
    }

    /// Which child is the words.
    private func wordsIndex(in subviews: Subviews) -> Int {
        subviews.firstIndex { $0[NarrowestWordsKey.self] != nil } ?? 0
    }

    /// The gap before the child at `index` in the row: none before the first.
    private func gap(before index: Int, words: Int) -> CGFloat {
        guard index > 0 else { return 0 }
        return index == words || index == words + 1 ? wordsGap : spacing
    }

    /// What the row's controls and gaps take, all but the words.
    private func controlsWidth(_ subviews: Subviews, ideals: [CGSize], words: Int) -> CGFloat {
        ideals.indices.reduce(0) { $0 + gap(before: $1, words: words) + ($1 == words ? 0 : ideals[$1].width) }
    }

    /// The words' width in a row `width` wide, or nil when a word would break there (the stacked form).
    private func wordsRoom(in width: CGFloat, subviews: Subviews, ideals: [CGSize], words: Int) -> CGFloat? {
        guard !stacks, subviews.indices.contains(words) else { return nil }
        let room = width - controlsWidth(subviews, ideals: ideals, words: words)
        return room >= (subviews[words][NarrowestWordsKey.self] ?? 0) ? room : nil
    }

    /// The row's height at the proposed width, or the two lines' when a word would break in the row.
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
        let words = wordsIndex(in: subviews)
        guard let width = proposal.width, width.isFinite, subviews.indices.contains(words) else {
            let wordsWidth = ideals.indices.contains(words) ? ideals[words].width : 0
            return CGSize(width: controlsWidth(subviews, ideals: ideals, words: words) + wordsWidth,
                          height: ideals.map(\.height).max() ?? 0)
        }
        let controls = ideals.indices.filter { $0 != words }.map { ideals[$0].height }.max()
        let room = wordsRoom(in: width, subviews: subviews, ideals: ideals, words: words)
        let height = subviews[words].sizeThatFits(ProposedViewSize(width: room ?? width, height: nil)).height
        guard let controls else { return CGSize(width: width, height: height) }
        return CGSize(width: width, height: room == nil ? height + stackSpacing + controls : max(height, controls))
    }

    /// Places the row, every child centred on its height, or the two lines.
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
        let words = wordsIndex(in: subviews)
        guard subviews.indices.contains(words) else { return }
        guard let room = wordsRoom(in: bounds.width, subviews: subviews, ideals: ideals, words: words) else {
            placeLines(in: bounds, subviews: subviews, ideals: ideals, words: words)
            return
        }
        var x = bounds.minX
        for index in subviews.indices {
            x += gap(before: index, words: words)
            let width = index == words ? room : ideals[index].width
            let offered = index == words ? ProposedViewSize(width: room, height: nil) : ProposedViewSize(ideals[index])
            subviews[index].place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: offered)
            x += width
        }
    }

    /// The words on their own line at the whole width, the controls on the other.
    private func placeLines(in bounds: CGRect, subviews: Subviews, ideals: [CGSize], words: Int) {
        let wholeWidth = ProposedViewSize(width: bounds.width, height: nil)
        let wordsHeight = subviews[words].sizeThatFits(wholeWidth).height
        let controls = subviews.indices.filter { $0 != words }
        let controlsHeight = controls.map { ideals[$0].height }.max() ?? 0
        let wordsY = words == 0 || controls.isEmpty ? bounds.minY : bounds.minY + controlsHeight + stackSpacing
        subviews[words].place(at: CGPoint(x: bounds.minX, y: wordsY), anchor: .topLeading, proposal: wholeWidth)
        let midY = (words == 0 ? bounds.minY + wordsHeight + stackSpacing : bounds.minY) + controlsHeight / 2
        var x = bounds.maxX
        for index in controls.reversed() {
            let leads = index == controls.first && (controls.count > 1 || index < words)
            subviews[index].place(at: CGPoint(x: leads ? bounds.minX : x, y: midY), anchor: leads ? .leading : .trailing,
                                  proposal: ProposedViewSize(ideals[index]))
            x -= ideals[index].width + spacing
        }
    }
}

/// Words and a value that goes with them (an ingredient's name and its amount) side by side, exactly as an
/// `HStack` draws them, until a word of the words would have to break beside the values' ideal widths; then one
/// under another, exactly as a leading `VStack` draws them.
///
/// The words are the child that says how narrow it may get (``SwiftUICore/View/keepsWholeWords(_:font:beside:)``), or the
/// first child. Give a value that must not wrap in the row a higher `layoutPriority(_:)` rather than a fixed
/// size, so it may still wrap under the words. It is one set of children either way, so the accessibility
/// audit's text-size pass can follow them (`FittingLayouts.swift`).
public struct WholeWordsStack: Layout {
    /// The gap between the words and a value, side by side.
    var spacing: CGFloat
    /// How the row lines its children up.
    var alignment: VerticalAlignment
    /// The vertical gap between two lines, stacked.
    var stackSpacing: CGFloat
    /// Whether to stack even where the words fit beside the values.
    var stacks: Bool

    /// - Parameter alignment: How the row lines its children up.
    /// - Parameter spacing: The gap between the words and a value, side by side.
    /// - Parameter stackSpacing: The vertical gap between two lines, stacked.
    /// - Parameter stacks: Whether to stack even where the words fit beside the values.
    public init(alignment: VerticalAlignment = .center, spacing: CGFloat = 8, stackSpacing: CGFloat = 8, stacks: Bool = false) {
        self.alignment = alignment
        self.spacing = spacing
        self.stackSpacing = stackSpacing
        self.stacks = stacks
    }

    private var row: AnyLayout { AnyLayout(HStackLayout(alignment: alignment, spacing: spacing)) }
    private var column: AnyLayout { AnyLayout(VStackLayout(alignment: .leading, spacing: stackSpacing)) }

    /// Whether every word fits whole beside the values in `width` (nil or infinite: always, in the row).
    private func keepsRow(in width: CGFloat?, subviews: Subviews) -> Bool {
        guard !stacks else { return false }
        guard let width, width.isFinite else { return true }
        let words = subviews.firstIndex { $0[NarrowestWordsKey.self] != nil } ?? 0
        guard subviews.indices.contains(words) else { return true }
        let gaps = spacing * CGFloat(max(subviews.count - 1, 0))
        let values = subviews.indices.filter { $0 != words }.reduce(gaps) { $0 + subviews[$1].sizeThatFits(.unspecified).width }
        return width - values >= (subviews[words][NarrowestWordsKey.self] ?? 0)
    }

    /// The row's size at the proposed width, or the stack's when a word would break in the row.
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        if keepsRow(in: proposal.width, subviews: subviews) {
            var rowCache = row.makeCache(subviews: subviews)
            return row.sizeThatFits(proposal: proposal, subviews: subviews, cache: &rowCache)
        }
        var columnCache = column.makeCache(subviews: subviews)
        return column.sizeThatFits(proposal: proposal, subviews: subviews, cache: &columnCache)
    }

    /// Places the row or the stack.
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        if keepsRow(in: bounds.width, subviews: subviews) {
            var rowCache = row.makeCache(subviews: subviews)
            row.placeSubviews(in: bounds, proposal: proposal, subviews: subviews, cache: &rowCache)
        } else {
            var columnCache = column.makeCache(subviews: subviews)
            column.placeSubviews(in: bounds, proposal: proposal, subviews: subviews, cache: &columnCache)
        }
    }
}

public extension View {
    /// Marks this view as the words of a ``WholeWordsLayout``, ``WholeWordsStack`` or ``EqualColumnGrid`` and
    /// tells it how narrow they may get: the widest piece of `words` that text can't break, drawn in `font`.
    ///
    /// Apply it where the view's own text size applies (inside a `dynamicTypeSize(_:)` cap, if it has one).
    /// - Parameter words: The text the view draws.
    /// - Parameter font: The font it draws it in.
    /// - Parameter extra: What the view takes beside the text (an icon and its gap).
    func keepsWholeWords(_ words: String, font: Font, beside extra: CGFloat = 0) -> some View {
        keepsWholeWords([(words: words, font: font)], beside: extra)
    }

    /// ``keepsWholeWords(_:font:beside:)`` for a view that draws more than one text (a name over its amount).
    /// - Parameter texts: The texts the view draws, one under another, each with the font it is drawn in.
    /// - Parameter extra: What the view takes beside the texts (an icon and its gap, or its own margins).
    func keepsWholeWords(_ texts: [(words: String, font: Font)], beside extra: CGFloat = 0) -> some View {
        modifier(WholeWordsModifier(texts: texts, extra: extra))
    }

    /// Draws this view's text in `font`, and smaller only where a word of `words` is wider than all the room there
    /// is ("entrenamiento" at the largest text size), so the word shrinks rather than breaks. It takes the whole
    /// width it is offered, which is how it knows the room.
    ///
    /// For a line with nothing beside it left to move out of the way; with something beside it, stack first
    /// (``WholeWordsStack``).
    /// - Parameter words: The text the view draws; nil draws it in `font` at its own width, as if this were not here.
    /// - Parameter font: The font it draws it in where its words fit.
    /// - Parameter extra: What the view takes beside the text (an icon and its gap).
    /// - Parameter alignment: Where the view stands in the width.
    func shrinksToWholeWords(_ words: String?, font: Font, beside extra: CGFloat = 0,
                             alignment: Alignment = .leading) -> some View {
        modifier(ShrinkToWholeWordsModifier(words: words, font: font, extra: extra, alignment: alignment))
    }
}

public extension Font {
    /// How wide `text` draws on one line in this font, rounded up to a whole point: for a view that chooses what
    /// to draw by the room it has, before it draws it.
    /// - Parameter text: The text, as it will be drawn.
    /// - Parameter context: The text size it will be drawn at (`fontResolutionContext`).
    nonisolated func lineWidth(of text: String, in context: Font.Context) -> CGFloat {
        WholeWords.width(of: text, in: resolve(in: context).ctFont).rounded(.up)
    }

    /// How narrow `text` may get in this font before one of its words has to break.
    /// - Parameter text: The text, as it will be drawn.
    /// - Parameter context: The text size it will be drawn at (`fontResolutionContext`).
    nonisolated func narrowestWidth(of text: String, in context: Font.Context) -> CGFloat {
        WholeWords.narrowestWidth(of: text, in: resolve(in: context).ctFont)
    }

    /// This font, or where a word of `text` is wider than `width` in it, this font just small enough for that word.
    /// - Parameter text: The text, as it will be drawn.
    /// - Parameter width: The room it has.
    /// - Parameter context: The text size it will be drawn at (`fontResolutionContext`).
    nonisolated func shrunk(toKeepWhole text: String, in width: CGFloat, context: Font.Context) -> Font {
        let widest = narrowestWidth(of: text, in: context)
        guard width > 0, widest > width else { return self }
        // A whole percent, rounded down: letters do not scale exactly, and a hair too wide still breaks the word.
        return scaled(by: max((width / widest * 100).rounded(.down) / 100, 0.5))
    }
}

/// How narrow a child may get before one of its words breaks; nil on a child that has not said.
nonisolated struct NarrowestWordsKey: LayoutValueKey {
    static let defaultValue: CGFloat? = nil
}

/// Implements ``SwiftUICore/View/keepsWholeWords(_:font:beside:)``.
private struct WholeWordsModifier: ViewModifier {
    let texts: [(words: String, font: Font)]
    let extra: CGFloat
    @Environment(\.fontResolutionContext) private var fontContext

    func body(content: Content) -> some View {
        let widest = texts.map { WholeWords.narrowestWidth(of: $0.words, in: $0.font.resolve(in: fontContext).ctFont) }.max()
        content.layoutValue(key: NarrowestWordsKey.self, value: (widest ?? 0) + extra)
    }
}

/// Implements ``SwiftUICore/View/shrinksToWholeWords(_:font:beside:alignment:)``.
private struct ShrinkToWholeWordsModifier: ViewModifier {
    let words: String?
    let font: Font
    let extra: CGFloat
    let alignment: Alignment
    /// The width the view is given; nil until it has been laid out once.
    @State private var room: CGFloat?
    @Environment(\.fontResolutionContext) private var fontContext

    private var fittingFont: Font {
        guard let words, let room else { return font }
        return font.shrunk(toKeepWhole: words, in: room - extra, context: fontContext)
    }

    func body(content: Content) -> some View {
        content
            .font(fittingFont)
            .frame(maxWidth: words == nil ? nil : .infinity, alignment: alignment)
            .onGeometryChange(for: CGFloat?.self) { [words] in words == nil ? nil : $0.size.width } action: { room = $0 }
    }
}

/// The measuring behind ``WholeWordsLayout``.
nonisolated enum WholeWords {
    /// The width of the widest piece of `words` that can't break across lines, rounded up to a whole point.
    /// Pieces are the system's line-break units: between spaces, and after a hyphen.
    static func narrowestWidth(of words: String, in font: CTFont) -> CGFloat {
        let text = words as NSString
        let whole = CFRange(location: 0, length: text.length)
        guard let pieces = CFStringTokenizerCreate(kCFAllocatorDefault, text, whole, kCFStringTokenizerUnitLineBreak,
                                                   CFLocaleCopyCurrent()) else { return 0 }
        var widest: CGFloat = 0
        // A piece is at least one character long, so there are at most as many pieces as characters.
        for _ in 0..<text.length {
            guard CFStringTokenizerAdvanceToNextToken(pieces) != [] else { break }
            let range = CFStringTokenizerGetCurrentTokenRange(pieces)
            let piece = text.substring(with: NSRange(location: range.location, length: range.length))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            widest = max(widest, width(of: piece, in: font))
        }
        return widest.rounded(.up)
    }

    /// The width of `piece` on one line.
    static func width(of piece: String, in font: CTFont) -> CGFloat {
        let key = NSAttributedString.Key(kCTFontAttributeName as String)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: piece, attributes: [key: font]))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }
}
