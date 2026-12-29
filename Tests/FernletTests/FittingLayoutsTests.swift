import SwiftUI
import Testing
import UIKit
import FernletUI

/// The measured layouts behind the rows that stack at large text sizes (`FittingLayouts.swift`): which form
/// a width gets, and where the row puts its children.
@MainActor
struct FittingLayoutsTests {
    /// The height `view` takes at `width`.
    private func height(of view: some View, at width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 1000)).height
    }

    /// The leftmost and rightmost column of `view` (200 × 20) drawn in blue on its `row`th row of pixels, or nil
    /// when there is none.
    private func blueColumns(of view: some View, row: Int = 9) -> ClosedRange<Int>? {
        let renderer = ImageRenderer(content: view.frame(width: 200, height: 20))
        renderer.scale = 1
        guard let image = renderer.cgImage, image.width == 200 else { return nil }
        var pixels = [UInt8](repeating: 0, count: 200 * 4)
        guard let context = CGContext(data: &pixels, width: 200, height: 1, bitsPerComponent: 8, bytesPerRow: 800,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: row - 19, width: 200, height: 20))
        let blue = (0..<200).filter { pixels[$0 * 4 + 2] > 200 && pixels[$0 * 4] < 100 }
        guard let first = blue.first, let last = blue.last else { return nil }
        return first...last
    }

    private func pair(followsFirst: Bool) -> some View {
        SpreadOrStackLayout(spacing: 8, minimumGap: 8, followsFirst: followsFirst) {
            Color(.sRGB, red: 1, green: 0, blue: 0).frame(width: 60, height: 20)
            Color(.sRGB, red: 0, green: 0, blue: 1).frame(width: 40, height: 20)
        }
    }

    @Test func spreadPutsTheSecondChildAtTheTrailingEdge() {
        #expect(blueColumns(of: pair(followsFirst: false)) == 160...199)
    }

    @Test func followsFirstPutsTheSecondChildRightAfterTheFirst() {
        #expect(blueColumns(of: pair(followsFirst: true)) == 68...107)
    }

    @Test(arguments: [false, true]) func spreadStacksWhereTheRowIsTooNarrow(followsFirst: Bool) {
        #expect(height(of: pair(followsFirst: followsFirst), at: 108) == 20)
        #expect(height(of: pair(followsFirst: followsFirst), at: 107) == 48)
    }

    /// Words that wrap onto two lines stay beside the controls; a third line puts them over the controls.
    @Test func wordsStandOverTheControlsRatherThanTakeAThirdLine() {
        let words = Text(verbatim: "Probably not what you meant").font(.system(size: 14))
        let view = WrapOrStackLayout(spacing: 12) {
            words.fixedSize(horizontal: false, vertical: true)
            Color.blue.frame(width: 120, height: 10)
        }
        let line = height(of: words.lineLimit(1), at: 400)
        let twoLines = height(of: words, at: 144)
        #expect(height(of: view, at: 500) == line)
        #expect(height(of: view, at: 300) == twoLines)
        // 220 leaves the words 88 pt, where they would take three lines: over the controls, at the whole
        // width, they take one.
        #expect(height(of: view, at: 220) == line + 12 + 10)
    }

    // MARK: FlowLayout

    /// A child wider than a whole row wraps its words at the row's width; one that fits keeps its ideal size.
    @Test func aFlowedChildWiderThanTheRowWraps() {
        func flow(_ words: String) -> some View {
            FlowLayout(spacing: 6) { Text(verbatim: words).font(.system(size: 30)) }
        }
        let ideal = width(of: "Push / Pull / Legs", size: 30)
        let line = height(of: flow("Push / Pull / Legs"), at: ideal + 1)
        #expect(height(of: flow("Push / Pull / Legs"), at: ideal - 20) > line * 1.5)
        #expect(height(of: flow("Push"), at: ideal - 20) == line)
    }

    // MARK: WholeWordsLayout

    /// A planner day's heading: the weekday and date beside a 44-pt button.
    private func dayHeading(stacks: Bool = false) -> some View {
        let font = Font.system(.title3, weight: .semibold)
        return WholeWordsLayout(spacing: 8, stackSpacing: 4, stacks: stacks) {
            Text(verbatim: "Wednesday, Dec 2").font(font)
                .fixedSize(horizontal: false, vertical: true)
                .keepsWholeWords("Wednesday, Dec 2", font: font)
            Color.blue.frame(width: 44, height: 44)
        }
    }

    /// The words keep the row down to the width of their longest word at that text size, and not a point less:
    /// at that width they still wrap after "Wednesday," and narrower they would break inside it.
    @Test(arguments: [DynamicTypeSize.large, .accessibility2, .accessibility5])
    func aRowLastsUntilAWordWouldBreak(size: DynamicTypeSize) {
        let font = Font.system(.title3, weight: .semibold)
        let word = UIHostingController(rootView: Text(verbatim: "Wednesday,").font(font).dynamicTypeSize(size))
            .sizeThatFits(in: CGSize(width: 1000, height: 1000)).width.rounded(.up)
        let heading = dayHeading().dynamicTypeSize(size)
        let row = height(of: heading, at: word + 1 + 8 + 44)
        let stacked = height(of: heading, at: word - 2 + 8 + 44)
        let words = height(of: Text(verbatim: "Wednesday, Dec 2").font(font).dynamicTypeSize(size), at: word + 1)
        #expect(row == max(words, 44))
        // Stacked, the words have the button's 52 pt too, so they take no more lines than in the row.
        #expect(stacked > 44 + 4 && stacked <= words + 4 + 44)
        #expect(stacked != row)
    }

    @Test func stackingCanBeAskedForWhereTheRowWouldFit() {
        #expect(height(of: dayHeading(), at: 600) == 44)
        #expect(height(of: dayHeading(stacks: true), at: 600) > 44 + 4)
    }

    private var red: Color { Color(.sRGB, red: 1, green: 0, blue: 0) }
    private var blue: Color { Color(.sRGB, red: 0, green: 0, blue: 1) }

    @Test func stackedALoneControlSitsAtTheTrailingEdge() {
        let view = WholeWordsLayout(spacing: 12, stackSpacing: 0, stacks: true) {
            red.frame(height: 10)
            blue.frame(width: 40, height: 10)
        }
        #expect(blueColumns(of: view, row: 4) == nil)
        #expect(blueColumns(of: view, row: 14) == 160...199)
    }

    @Test func stackedTheFirstOfSeveralControlsLeads() {
        let view = WholeWordsLayout(spacing: 12, stackSpacing: 0, stacks: true) {
            red.frame(height: 10)
            blue.frame(width: 40, height: 10)
            red.frame(width: 30, height: 10)
        }
        #expect(blueColumns(of: view, row: 14) == 0...39)
    }

    /// A title between its Back and its ✕ goes under their line, not over it.
    @Test func wordsBetweenControlsGoUnderThem() {
        let view = WholeWordsLayout(spacing: 12, stackSpacing: 0, stacks: true) {
            red.frame(width: 30, height: 10)
            blue.frame(height: 10).keepsWholeWords("Acknowledgments", font: .body)
            red.frame(width: 30, height: 10)
        }
        #expect(blueColumns(of: view, row: 4) == nil)
        #expect(blueColumns(of: view, row: 14) == 0...199)
    }

    /// In the row the words take all that the controls and the gaps leave.
    @Test func inTheRowTheWordsTakeWhatTheControlsLeave() {
        let view = WholeWordsLayout(spacing: 12, wordsGap: 24) {
            blue.frame(height: 20).frame(maxWidth: .infinity)
            red.frame(width: 40, height: 20)
            red.frame(width: 30, height: 20)
        }
        #expect(blueColumns(of: view) == 0...(200 - 30 - 12 - 40 - 24 - 1))
    }

    /// An icon alone before its words keeps the leading edge when the words go under it.
    @Test func stackedALoneControlBeforeTheWordsLeads() {
        let view = WholeWordsLayout(spacing: 12, stackSpacing: 0, stacks: true) {
            blue.frame(width: 40, height: 10)
            red.frame(height: 10).keepsWholeWords("Blueberries", font: .body)
        }
        #expect(blueColumns(of: view, row: 4) == 0...39)
        #expect(blueColumns(of: view, row: 14) == nil)
    }

    /// Words drawn over a second text in another font need room for the wider of the two.
    @Test func severalTextsKeepTheWidestWordWhole() {
        func row(_ texts: [(words: String, font: Font)]) -> some View {
            WholeWordsLayout(spacing: 8, stackSpacing: 4) {
                red.frame(height: 10).keepsWholeWords(texts)
                blue.frame(width: 44, height: 44)
            }
        }
        let big = Font.system(size: 30), small = Font.system(size: 10)
        let word = UIHostingController(rootView: Text(verbatim: "Blueberries").font(big))
            .sizeThatFits(in: CGSize(width: 1000, height: 1000)).width.rounded(.up)
        for texts in [[(words: "Blueberries", font: big)], [(words: "1 cup", font: small), (words: "Blueberries", font: big)]] {
            #expect(height(of: row(texts), at: word + 1 + 8 + 44) == 44)
            #expect(height(of: row(texts), at: word - 2 + 8 + 44) == 58)
        }
        // The same words in the small font fit there.
        #expect(height(of: row([(words: "Blueberries", font: small)]), at: word - 2 + 8 + 44) == 44)
    }

    // MARK: WholeWordsStack

    /// An ingredient's name beside its amount, as the recipe page draws them.
    private func nameAndAmount(_ amount: String, stacks: Bool = false) -> some View {
        let font = Font.system(size: 15, weight: .bold)
        return WholeWordsStack(alignment: .firstTextBaseline, spacing: 8, stackSpacing: 2, stacks: stacks) {
            Text(verbatim: "Roasted Mayonnaise").font(font)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .keepsWholeWords("Roasted Mayonnaise", font: font)
            Text(verbatim: amount).font(.system(size: 14)).layoutPriority(1)
        }
    }

    private func width(of text: String, size: CGFloat, weight: Font.Weight = .regular) -> CGFloat {
        UIHostingController(rootView: Text(verbatim: text).font(.system(size: size, weight: weight)))
            .sizeThatFits(in: CGSize(width: 1000, height: 1000)).width.rounded(.up)
    }

    /// The name wraps between its words beside the amount, and the amount goes under it only where
    /// "Mayonnaise" would break.
    @Test func theAmountGoesUnderTheNameWhereAWordWouldBreak() {
        let amount = width(of: "2 tablespoon (28 g)", size: 14), word = width(of: "Mayonnaise", size: 15, weight: .bold)
        let twoLines = height(of: Text(verbatim: "A\nA").font(.system(size: 15, weight: .bold)), at: 300)
        let row = height(of: nameAndAmount("2 tablespoon (28 g)"), at: amount + 8 + word + 2)
        #expect(abs(row - twoLines) <= 1)
        let stacked = height(of: nameAndAmount("2 tablespoon (28 g)"), at: amount + 8 + word - 2)
        let amountLine = height(of: Text(verbatim: "2").font(.system(size: 14)), at: 300)
        // "Roasted Mayonnaise" takes one line at the whole width.
        #expect(abs(stacked - (height(of: Text(verbatim: "A").font(.system(size: 15, weight: .bold)), at: 300) + 2 + amountLine)) <= 1)
    }

    /// Side by side it is the `HStack` it stands for, and stacked the `VStack`.
    @Test func itDrawsTheStacksItStandsFor() {
        let pieces = Group {
            red.frame(maxWidth: .infinity).frame(height: 10)
            blue.frame(width: 40, height: 10)
        }
        #expect(blueColumns(of: WholeWordsStack(spacing: 8) { pieces }) == blueColumns(of: HStack(spacing: 8) { pieces }))
        #expect(blueColumns(of: WholeWordsStack(spacing: 8, stackSpacing: 0, stacks: true) { pieces }, row: 14)
                == blueColumns(of: VStack(alignment: .leading, spacing: 0) { pieces }, row: 14))
    }

    // MARK: shrinksToWholeWords

    /// The font context of a view at `size`, as the modifier reads it.
    private func fontContext(at size: DynamicTypeSize) -> Font.Context {
        var values = EnvironmentValues()
        values.dynamicTypeSize = size
        return values.fontResolutionContext
    }

    /// A word wider than its room is drawn small enough to stay whole, and no smaller than it has to be.
    @Test(arguments: [FernletFramedFont.sheetTitle, FernletFramedFont.cardTitle, FernletFramedFont.button, FernletFramedFont.rowTitle])
    func aWordWiderThanItsRoomIsDrawnSmaller(font: Font) {
        let context = fontContext(at: .accessibility5), words = "Empezar entrenamiento"
        let whole = font.narrowestWidth(of: words, in: context)
        let room = (whole * 0.8).rounded()
        let shrunk = font.shrunk(toKeepWhole: words, in: room, context: context).narrowestWidth(of: words, in: context)
        #expect(shrunk <= room && shrunk >= room * 0.95)
        #expect(font.shrunk(toKeepWhole: words, in: whole, context: context) == font)
        #expect(font.shrunk(toKeepWhole: words, in: 0, context: context) == font)
    }

    /// Where every word fits, and for words that were not given, the text is drawn as it would be without it.
    @Test func wordsThatFitAreDrawnAsTheyAre() {
        let font = Font.system(size: 30)
        let plain = Text(verbatim: "Empezar entrenamiento").fixedSize(horizontal: false, vertical: true)
        let room = width(of: "entrenamiento", size: 30) + 1
        #expect(height(of: plain.shrinksToWholeWords("Empezar entrenamiento", font: font), at: room)
                == height(of: plain.font(font), at: room))
        let alone = UIHostingController(rootView: plain.shrinksToWholeWords(nil, font: font))
            .sizeThatFits(in: CGSize(width: 1000, height: 1000))
        #expect(alone == UIHostingController(rootView: plain.font(font)).sizeThatFits(in: CGSize(width: 1000, height: 1000)))
    }

    // MARK: EqualColumnGrid

    /// Macro tiles: as many columns as keep every name whole and leave no row short.
    private func tiles(_ count: Int, columns: Int, words: String) -> some View {
        EqualColumnGrid(columns: columns, horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(0..<count, id: \.self) { _ in
                red.frame(height: 20).keepsWholeWords(words, font: .system(size: 15))
            }
        }
    }

    @Test func aGridTakesFewerColumnsWhereAWordWouldBreak() {
        let word = width(of: "Carbohidratos", size: 15)
        let three = word * 3 + 16 + 3, four = word * 4 + 24 + 4
        #expect(height(of: tiles(3, columns: 3, words: "Carbohidratos"), at: three) == 20)
        // Two columns would hold the word, but leave the second row short.
        #expect(height(of: tiles(3, columns: 3, words: "Carbohidratos"), at: three - 10) == 76)
        #expect(height(of: tiles(4, columns: 4, words: "Carbohidratos"), at: four) == 20)
        #expect(height(of: tiles(4, columns: 4, words: "Carbohidratos"), at: four - 10) == 48)
        // A word too long for any column leaves one.
        #expect(height(of: tiles(4, columns: 4, words: "Carbohidratos"), at: word - 10) == 104)
    }

    @Test func aGridWhoseCellsSayNothingKeepsItsColumns() {
        let cells = EqualColumnGrid(columns: 7, horizontalSpacing: 5, verticalSpacing: 3) {
            ForEach(0..<30, id: \.self) { _ in Color.red.frame(height: 20) }
        }
        #expect(height(of: cells, at: 60) == 112)
        #expect(height(of: tiles(3, columns: 3, words: ""), at: 30) == 20)
    }
}
