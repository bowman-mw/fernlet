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
}
