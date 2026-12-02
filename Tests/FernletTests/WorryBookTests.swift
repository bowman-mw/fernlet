import Foundation
import Testing
@testable import Fernlet

/// The Worry box book's pages (owner, 2026-12-02): the page to write on is page 1 and the book opens there,
/// the kept worries are page 2, a number past either end still names a page, the arrows and swipes stop at the
/// ends; and the arithmetic of its two layouts (a row that stacks when its pieces do not fit, a field that
/// takes whole ruled lines).
@MainActor
struct WorryBookTests {

    // MARK: The pages

    @Test func theBookHasTwoPagesNumberedFromOne() {
        #expect(WorryBookLeaf.count == 2)
        #expect(WorryBookLeaf.allCases.map(\.number) == [1, 2])
        #expect(WorryBookLeaf.write.number == 1, "the page to write on is where the book opens")
        #expect(WorryBookLeaf.box.number == 2)
    }

    /// The book asks for the page it just left during a turn, and may ask for any number: every number
    /// names a page, the nearest one.
    @Test func everyNumberNamesAPage() {
        #expect(WorryBookLeaf(number: 1) == .write)
        #expect(WorryBookLeaf(number: 2) == .box)
        #expect(WorryBookLeaf(number: 0) == .write)
        #expect(WorryBookLeaf(number: -40) == .write)
        #expect(WorryBookLeaf(number: 3) == .box)
        #expect(WorryBookLeaf(number: 900_000) == .box)
        for leaf in WorryBookLeaf.allCases {
            #expect(WorryBookLeaf(number: leaf.number) == leaf)
        }
    }

    /// The bar's ‹ is off on the first page and its › on the last.
    @Test func theArrowsStopAtTheEnds() {
        #expect(WorryBookLeaf.write.previous == nil)
        #expect(WorryBookLeaf.write.next == .box)
        #expect(WorryBookLeaf.box.previous == .write)
        #expect(WorryBookLeaf.box.next == nil)
    }

    /// A swipe toward a page that is not there turns nothing.
    @Test func aSwipeTurnsOnlyTowardAPage() {
        #expect(WorryBookLeaf.write.turned(by: .next) == .box)
        #expect(WorryBookLeaf.write.turned(by: .previous) == nil)
        #expect(WorryBookLeaf.box.turned(by: .previous) == .write)
        #expect(WorryBookLeaf.box.turned(by: .next) == nil)
    }

    /// Each page has its own name, the approved words.
    @Test func thePagesAreNamedAsApproved() {
        #expect(WorryBookLeaf.write.name.key == WorryBookCopy.setOneDown.key)
        #expect(WorryBookLeaf.box.name.key == WorryBookCopy.inTheBox.key)
        #expect(WorryBookCopy.setOneDown.key == "Set one down")
        #expect(WorryBookCopy.inTheBox.key == "In the box")
        #expect(WorryBookCopy.emptyDetail.key == "That's a good thing. Write one whenever something feels heavy.")
        #expect(WorryBookCopy.keepIt.key == "worryBox.undo.keep", "the undo's key moved: its translations are filed under it")
    }

    // MARK: A row that stacks

    @Test func piecesShareARowOnlyWhenTheyFitWithTheirGaps() {
        #expect(WorryBookRowFit.fitsOneRow(widths: [120, 130], spacing: 8, in: 258))
        #expect(WorryBookRowFit.fitsOneRow(widths: [120, 130], spacing: 8, in: 276))
        #expect(!WorryBookRowFit.fitsOneRow(widths: [120, 130], spacing: 8, in: 257))
        #expect(!WorryBookRowFit.fitsOneRow(widths: [150, 130], spacing: 8, in: 276))
        #expect(!WorryBookRowFit.fitsOneRow(widths: [100, 100, 100], spacing: 8, in: 310), "two gaps count")
        #expect(WorryBookRowFit.fitsOneRow(widths: [100, 100, 100], spacing: 8, in: 316))
    }

    /// Asked for its ideal size (no width, or one without end), a row is one row.
    @Test func withNoWidthToFitARowIsOneRow() {
        #expect(WorryBookRowFit.fitsOneRow(widths: [4_000, 4_000], spacing: 8, in: nil))
        #expect(WorryBookRowFit.fitsOneRow(widths: [4_000, 4_000], spacing: 8, in: .infinity))
        #expect(WorryBookRowFit.fitsOneRow(widths: [], spacing: 8, in: 0))
    }

    @Test func stackedPiecesAddUpWithOneGapBetweenEachPair() {
        #expect(WorryBookRowFit.stackedHeight(heights: [], spacing: 2) == 0)
        #expect(WorryBookRowFit.stackedHeight(heights: [16], spacing: 2) == 16)
        #expect(WorryBookRowFit.stackedHeight(heights: [16, 28], spacing: 2) == 46)
        #expect(WorryBookRowFit.stackedHeight(heights: [16, 28, 10], spacing: 2) == 58)
    }

    // MARK: The field on the rules

    /// The field takes whole ruled lines: n lines of words are n pitches, an empty field is one line, and a
    /// measure a hair over or under a whole line (rounding) is still that line.
    @Test func theFieldTakesWholeRuledLines() {
        #expect(WorryBookRowFit.ruledRows(height: 27, pitch: 27) == 1)
        #expect(WorryBookRowFit.ruledRows(height: 81, pitch: 27) == 3)
        #expect(WorryBookRowFit.ruledRows(height: 81.4, pitch: 27) == 3)
        #expect(WorryBookRowFit.ruledRows(height: 80.7, pitch: 27) == 3)
        #expect(WorryBookRowFit.ruledRows(height: 82, pitch: 27) == 4)
        #expect(WorryBookRowFit.ruledRows(height: 0, pitch: 27) == 1)
        #expect(WorryBookRowFit.ruledRows(height: 19.5, pitch: 27) == 1, "a field that ignored the line height still gets a line")
        #expect(WorryBookRowFit.ruledRows(height: 300, pitch: 0) == 1, "no pitch, no division")
    }

    /// "Keep it" is the only way back from a permanent delete and its strip is on the box's page only, so
    /// while a release can still be undone the book does not turn away from that page: not by a swipe, not by
    /// ‹, and not by Private locking. Pins the source of the three ways off the page.
    @Test func theBookStaysOnTheBoxWhileAReleaseCanBeUndone() throws {
        let view = try RepoRoot.source("App/Fernlet/WorryBoxView.swift")
        #expect(view.contains("private var holdsBoxPage: Bool { releasingWorry != nil || pendingRelease != nil }"))
        #expect(view.contains("guard !isComposeFocused, !holdsBoxPage, let target = leaf.turned(by: swipe) else { return }"))
        #expect(view.contains("onPrevious: holdsBoxPage ? nil : leaf.previous.map"))
        #expect(view.contains("if !holdsBoxPage { leaf = .write }"))
        #expect(view.components(separatedBy: "leaf = .write").count == 3, "the lock, and the window ending under it")
    }
}
