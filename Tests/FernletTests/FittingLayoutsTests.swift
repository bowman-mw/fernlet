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

    /// The leftmost and rightmost column of `view` (200 × 20) drawn in blue, or nil when there is none.
    private func blueColumns(of view: some View) -> ClosedRange<Int>? {
        let renderer = ImageRenderer(content: view.frame(width: 200, height: 20))
        renderer.scale = 1
        guard let image = renderer.cgImage, image.width == 200 else { return nil }
        var pixels = [UInt8](repeating: 0, count: 200 * 4)
        guard let context = CGContext(data: &pixels, width: 200, height: 1, bitsPerComponent: 8, bytesPerRow: 800,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: -10, width: 200, height: 20))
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
}
