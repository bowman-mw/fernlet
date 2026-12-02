import Foundation
import SwiftUI
import Testing
@testable import Fernlet

/// Sheets as tall as their content (owner, 2026-12-02): the height a fitted sheet needs, the detents it
/// offers, and that the five sheets the owner named are the ones fitted.
///
/// The arithmetic is pure, so it is tested as values; what the sheet then does with a detent is the
/// system's, and is checked in the simulator. The last two tests are source pins: a call site that lost
/// its option, or a sheet that lost its measuring line, compiles and opens (full or half height), so
/// only a scan sees it.
@MainActor
struct LogSheetFitHeightTests {

    // MARK: The measure

    /// Heights are whole points, the content's rounded up so it is never cut; content with no height
    /// yet reports nothing.
    @Test func aMeasureIsWholePoints() {
        #expect(LogSheetFit.measure(content: 300.2, viewport: 500.4) == LogSheetFitMeasure(content: 301, viewport: 500))
        #expect(LogSheetFit.measure(content: 300, viewport: nil) == LogSheetFitMeasure(content: 300, viewport: nil))
        #expect(LogSheetFit.measure(content: 300, viewport: 0) == LogSheetFitMeasure(content: 300, viewport: nil))
        #expect(LogSheetFit.measure(content: 300, viewport: .infinity) == LogSheetFitMeasure(content: 300, viewport: nil))
        #expect(LogSheetFit.measure(content: 0, viewport: 500) == nil)
        #expect(LogSheetFit.measure(content: -4, viewport: 500) == nil)
        #expect(LogSheetFit.measure(content: .nan, viewport: 500) == nil)
    }

    // MARK: The height

    /// The sheet needs its content plus everything that does not scroll: its own height less the scroll
    /// view's. The answer is the same whatever height the sheet is at when it is read.
    @Test func theHeightIsContentPlusWhatDoesNotScroll() {
        let short = LogSheetFitMeasure(content: 320, viewport: 250)
        #expect(LogSheetFit.height(measure: short, sheetHeight: 400) == 470)
        // The same sheet pulled to full height: 150 pt of chrome either way.
        let pulled = LogSheetFitMeasure(content: 320, viewport: 650)
        #expect(LogSheetFit.height(measure: pulled, sheetHeight: 800) == 470)
        // Taller content (Review goals, "Today's session") asks for a taller sheet.
        #expect(LogSheetFit.height(measure: LogSheetFitMeasure(content: 540, viewport: 250), sheetHeight: 400) == 690)
    }

    /// Nothing is decided until both halves have reported, nor from a reading in which the scroll view
    /// is taller than its sheet (one half of a resize).
    @Test func aHalfReadingDecidesNothing() {
        let measure = LogSheetFitMeasure(content: 320, viewport: 250)
        #expect(LogSheetFit.height(measure: nil, sheetHeight: 400) == nil)
        #expect(LogSheetFit.height(measure: measure, sheetHeight: nil) == nil)
        #expect(LogSheetFit.height(measure: measure, sheetHeight: 0) == nil)
        #expect(LogSheetFit.height(measure: measure, sheetHeight: 200) == nil)
    }

    /// Content that found no scroll view is given a stand-in for the header and Save bar.
    @Test func contentWithNoScrollViewGetsAStandIn() {
        let measure = LogSheetFitMeasure(content: 320, viewport: nil)
        #expect(LogSheetFit.height(measure: measure, sheetHeight: 400) == 320 + LogSheetFit.fallbackChrome)
        #expect(LogSheetFit.fallbackChrome > 0)
    }

    // MARK: The detents

    /// The fitted height and full height; the sheet rests at the fitted one until it is pulled up or
    /// the keyboard comes up.
    @Test func aFittedSheetOffersItsHeightAndFullHeight() {
        let resting = LogSheetFit.plan(fitHeight: 470, isExpanded: false, isAccessibilitySize: false)
        #expect(resting.detents == [.height(470), .large])
        #expect(resting.selection == .height(470))
        let pulled = LogSheetFit.plan(fitHeight: 470, isExpanded: true, isAccessibilitySize: false)
        #expect(pulled.detents == [.height(470), .large])
        #expect(pulled.selection == .large)
    }

    /// The selection is always one of the detents, whatever the state.
    @Test func theSelectionIsAlwaysOffered() {
        for fit in [nil, 200, 470, 5_000] as [CGFloat?] {
            for expanded in [false, true] {
                for large in [false, true] {
                    let plan = LogSheetFit.plan(fitHeight: fit, isExpanded: expanded, isAccessibilitySize: large)
                    #expect(plan.detents.contains(plan.selection))
                    #expect(plan.detents.contains(.large), "the person can no longer pull the sheet to full height")
                }
            }
        }
    }

    /// Before the first measure the sheet waits at the half sheet, never at full height.
    @Test func anUnmeasuredSheetWaitsAtHalfHeight() {
        let plan = LogSheetFit.plan(fitHeight: nil, isExpanded: false, isAccessibilitySize: false)
        #expect(plan.detents == [.medium, .large])
        #expect(plan.selection == .medium)
    }

    /// At the accessibility text sizes a sheet is full height, as every sheet was.
    @Test func largeTextKeepsTheSheetFullHeight() {
        for expanded in [false, true] {
            let plan = LogSheetFit.plan(fitHeight: 470, isExpanded: expanded, isAccessibilitySize: true)
            #expect(plan.detents == [.large])
            #expect(plan.selection == .large)
        }
    }

    /// Content that fills the screen, or comes within a target's height of it, opens at full height: a fitted
    /// detent there stops just short of it, inset, and cannot be pulled up.
    @Test func contentThatFillsTheScreenIsFullHeight() {
        for fit in [5_000, 778, 740] as [CGFloat] {
            let plan = LogSheetFit.plan(fitHeight: fit, isExpanded: false, isAccessibilitySize: false, fullHeight: 778)
            #expect(plan.detents == [.large])
            #expect(plan.selection == .large)
        }
        let fitted = LogSheetFit.plan(fitHeight: 700, isExpanded: false, isAccessibilitySize: false, fullHeight: 778)
        #expect(fitted.detents == [.height(700), .large])
        #expect(!LogSheetFit.fillsScreen(fitHeight: nil, fullHeight: 778))
        #expect(!LogSheetFit.fillsScreen(fitHeight: 900, fullHeight: nil))
    }

    /// A new height has to hold a moment, but not so long the sheet lags its content.
    @Test func theSettleTimeIsShort() {
        #expect((50...250).contains(LogSheetFit.settleMilliseconds))
    }

    // MARK: Source pins

    /// The five sheets the owner named are fitted from the root router; no other routed sheet is.
    @Test func theFiveNamedSheetsAreFitted() throws {
        let content = try RepoRoot.source("App/Fernlet/ContentView.swift")
        #expect(content.components(separatedBy: "fitsContent: true").count - 1 == 5)
        for anchor in ["sheet.meal", "sheet.sleep", "sheet.goals", "sheet.hygiene"] {
            let line = try #require(content.components(separatedBy: "\n").first { $0.contains(".fernletSheetChrome(anchor: \"\(anchor)\"") })
            #expect(line.contains("fitsContent: true"), "\(anchor) is full height again")
        }
        let suggest = try #require(content.range(of: "anchor: \"sheet.workoutSuggestion\","))
        #expect(content[suggest.lowerBound...].prefix(300).contains("fitsContent: true"), "Suggest workout is full height again")
        #expect(content.contains("func fernletSheetChrome(anchor: String, detents _: Set<PresentationDetent>, fitsContent: Bool = false) -> some View {"))
        // Outside `fernletSheet()`, whose own full-height detent the outer line replaces.
        #expect(content.contains("            .fernletSheet()\n            .logSheetFitsContent(fitsContent)\n"))
    }

    /// Sleep, Plan goals and Personal care each measure the content inside their scroll view, after its padding.
    @Test func theSharedSheetsMeasureTheirScrollContent() throws {
        let sheets = try RepoRoot.source("App/Fernlet/SharedSheets.swift")
        let measured = "                .padding(20)\n                .padding(.bottom, 10)\n                .logSheetFitHeight()\n            }"
        #expect(sheets.components(separatedBy: measured).count - 1 == 3)
        #expect(sheets.components(separatedBy: ".logSheetFitHeight()").count - 1 == 3)
    }
}
