import FernletLook
import Foundation
import Testing
@testable import FernletUI
import SwiftUI
@testable import Fernlet

/// The World build's foundation (lane "foundation"): the plate that pushed pages hand their title and
/// Back to, the Back's long-title rule, the stepper's arithmetic, the tile grid's columns, the pixel
/// icons behind FernletUI's framed primitives, the one-colour icons that take the ink token in dark
/// mode, and the pure rules of the shared pieces (Game feel item 2): where the paper menu opens, how a
/// framed prompt orders its buttons, how the loading marks step, and what the logged strip keeps.
@MainActor
struct WorldFoundationTests {

    /// A clock the tests move by hand.
    final class Clock {
        var now = Date(timeIntervalSince1970: 1_000)
    }

    private func plate(_ clock: Clock) -> FernletPlateNavigation {
        FernletPlateNavigation(rootTitle: "Settings", now: { clock.now })
    }

    @Test func aPushedPageShowsItsTitleAndBacksToThePanel() {
        let clock = Clock()
        let nav = plate(clock)
        #expect(nav.top == nil, "the panel's own page shows the panel's title")
        var popped = 0
        nav.show(id: UUID(), title: "Appearance", pop: { popped += 1 })
        #expect(nav.top?.title == "Appearance")
        #expect(nav.topBackTitle == "Settings")
        // The plate's Back pops it, and a bottom page goes at once.
        nav.popTop()
        #expect(popped == 1)
        #expect(nav.top == nil && nav.pages.isEmpty)
    }

    /// A push reports the new page's appearance and the covered page's disappearance in either order;
    /// a pop reports the popped page's disappearance and the revealed page's appearance in either order.
    @Test func pushAndPopHoldWhicheverEventComesFirst() {
        let clock = Clock()
        for (coverFirst, revealFirst) in [(false, false), (false, true), (true, false), (true, true)] {
            let nav = plate(clock)
            let first = UUID(), second = UUID()
            nav.show(id: first, title: "Privacy & Data", pop: {})
            if coverFirst { nav.hide(id: first) }
            nav.show(id: second, title: "Export", pop: {})
            if !coverFirst { nav.hide(id: first) }
            #expect(nav.top?.title == "Export")
            #expect(nav.topBackTitle == "Privacy & Data", "Back names the page under it")
            if revealFirst {
                nav.show(id: first, title: "Privacy & Data", pop: {})
                nav.hide(id: second)
            } else {
                nav.hide(id: second)
                nav.show(id: first, title: "Privacy & Data", pop: {})
            }
            #expect(nav.top?.title == "Privacy & Data")
            #expect(nav.topBackTitle == "Settings")
            #expect(nav.pages.count == 1, "the popped page is gone")
        }
    }

    /// An edge swipe let go halfway reveals the page under for a moment and hides it again: the plate
    /// keeps the page that stayed.
    @Test func aCancelledSwipeKeepsThePageShowing() {
        let clock = Clock()
        let nav = plate(clock)
        let first = UUID(), second = UUID()
        nav.show(id: first, title: "Appearance", pop: {})
        nav.show(id: second, title: "App colors", pop: {})
        nav.hide(id: first)
        nav.show(id: first, title: "Appearance", pop: {})
        #expect(nav.top?.title == "App colors", "the page on top is still showing")
        nav.hide(id: first)
        #expect(nav.top?.title == "App colors" && nav.topBackTitle == "Appearance")
    }

    @Test func aCoverHidesThePageWithoutForgettingIt() {
        let clock = Clock()
        let nav = plate(clock)
        let first = UUID(), second = UUID()
        nav.show(id: first, title: "Appearance", pop: {})
        nav.show(id: second, title: "App colors", pop: {})
        nav.hide(id: first)
        nav.hide(id: second)
        #expect(nav.top == nil, "nothing on the plate while a full-screen cover hides the page")
        clock.now += 30
        nav.show(id: second, title: "App colors", pop: {})
        #expect(nav.top?.title == "App colors" && nav.topBackTitle == "Appearance")
    }

    /// A stack opened two deep at once records only the page that shows; the plate's own Back drops it
    /// at once, so the page revealed under it backs to the panel.
    @Test func backFromAStackOpenedDeepLandsOnAPageThatBacksToThePanel() {
        let clock = Clock()
        let nav = plate(clock)
        nav.show(id: UUID(), title: "App colors", pop: {})
        #expect(nav.topBackTitle == "Settings", "the page under it never showed")
        nav.popTop()
        nav.show(id: UUID(), title: "Appearance", pop: {})
        #expect(nav.top?.title == "Appearance" && nav.topBackTitle == "Settings")
    }

    @Test func pagesLeftBehindByAPopToRootAreDroppedOnTheNextPush() {
        let clock = Clock()
        let nav = plate(clock)
        let first = UUID(), second = UUID()
        nav.show(id: first, title: "Appearance", pop: {})
        nav.show(id: second, title: "App colors", pop: {})
        nav.hide(id: first)
        nav.hide(id: second)
        #expect(nav.top == nil, "the panel's page shows after a pop to the root")
        clock.now += FernletPlateNavigation.staleAfter + 1
        nav.show(id: UUID(), title: "Health", pop: {})
        #expect(nav.pages.count == 1)
        #expect(nav.topBackTitle == "Settings", "a stale page never becomes a Back")
    }

    @Test func thePlateKeepsABoundedRecordAndBackPopsTheTop() {
        let clock = Clock()
        let nav = plate(clock)
        var popped = 0
        for index in 0..<(FernletPlateNavigation.capacity + 5) {
            nav.show(id: UUID(), title: "Page \(index)", pop: { popped += 1 })
        }
        #expect(nav.pages.count == FernletPlateNavigation.capacity)
        #expect(nav.topBackTitle == "Page \(FernletPlateNavigation.capacity + 3)")
        nav.popTop()
        #expect(popped == 1)
        #expect(nav.pages.count == FernletPlateNavigation.capacity, "a page above another waits for its own pop")
    }

    /// The panel's ✕ asks the page showing when it holds unsaved work (the Creation Studio's paint):
    /// a guard that says no keeps the panel open; a covered page is not asked; a popped page's guard
    /// goes with it.
    @Test func thePanelCloseAsksAGuardedPageShowing() {
        let clock = Clock()
        let nav = plate(clock)
        #expect(nav.allowsClose(), "no pushed page: ✕ closes")
        let studio = UUID()
        nav.show(id: studio, title: "New item", pop: {})
        let paint = StudioPaint()
        nav.setCloseGuard(id: studio) { [paint] in
            guard paint.unsaved else { return true }
            paint.asked += 1
            return false
        }
        #expect(!nav.allowsClose() && paint.asked == 1, "unsaved paint: the studio asks and the panel stays")
        paint.unsaved = false
        #expect(nav.allowsClose(), "a blank canvas lets ✕ close")
        paint.unsaved = true
        // Save item pushed over the studio: the covered studio is not asked.
        let save = UUID()
        nav.hide(id: studio)
        nav.show(id: save, title: "Save item", pop: {})
        #expect(nav.allowsClose() && paint.asked == 1)
        // Back to the studio, then the studio popped: its guard goes with it.
        nav.hide(id: save)
        nav.show(id: studio, title: "New item", pop: {})
        #expect(!nav.allowsClose() && paint.asked == 2)
        nav.popTop()
        nav.setCloseGuard(id: UUID(), nil)
        #expect(nav.allowsClose() && paint.asked == 2)
    }

    /// A held plate (Delete everything's wipe running on Settings or Privacy & Data): Back pops nothing
    /// and ✕ may not close; released, both work again.
    @Test func aHeldPlateKeepsItsPageAndThePanel() {
        let clock = Clock()
        let nav = plate(clock)
        var popped = 0
        nav.show(id: UUID(), title: "Privacy & Data", pop: { popped += 1 })
        nav.isHeld = true
        nav.popTop()
        #expect(popped == 0 && nav.top?.title == "Privacy & Data", "held: Back does nothing")
        #expect(!nav.allowsClose(), "held: the panel's ✕ stays shut")
        nav.isHeld = false
        #expect(nav.allowsClose())
        nav.popTop()
        #expect(popped == 1)
    }

    /// The studio's unsaved paint and how often its close guard asked, for the test above.
    @MainActor final class StudioPaint {
        var unsaved = true
        var asked = 0
    }

    @Test func backShowsItsArrowAloneForALongTitle() {
        #expect(!FernletBackButton.isCompact(title: "Appearance"))
        #expect(!FernletBackButton.isCompact(title: "Thirteen char"))
        #expect(FernletBackButton.isCompact(title: "App colors and backgrounds"), "the kit's 13-letter rule")
    }

    /// Back keeps its word while the word and the title fit, the title at 70 % or more; else the arrow alone.
    @Test func backKeepsItsWordWhileBothFit() {
        func fit(_ room: CGFloat, title: CGFloat, word: WorldPlateFit.BackWord = .whereItFits) -> WorldPlateFit {
            WorldPlateFit(room: room, back: 100, arrow: 30, title: title, titleWord: title, backWord: word)
        }
        #expect(fit(200, title: 100).showsBackWord)
        #expect(fit(170, title: 100).showsBackWord, "the title shrinks to 70 % first")
        #expect(!fit(169, title: 100).showsBackWord)
        #expect(!fit(200, title: 100, word: .never).showsBackWord)
        #expect(fit(120, title: 100, word: .always).showsBackWord)
        #expect(!fit(-180, title: 100).showsBackWord, "before the plate is measured")
    }

    /// A title too long for one line at 70 % takes two, unless one of its words would break.
    @Test func aTitleTooLongForOneLineTakesTwo() {
        func lines(_ room: CGFloat, title: CGFloat, word: CGFloat, back: WorldPlateFit.BackWord = .whereItFits) -> Int {
            WorldPlateFit(room: room, back: 100, arrow: 30, title: title, titleWord: word, backWord: back).titleLines
        }
        #expect(lines(200, title: 200, word: 120) == 1, "beside the arrow, 140 of 170 pt")
        #expect(lines(200, title: 270, word: 150) == 2)
        #expect(lines(200, title: 270, word: 270) == 1, "one word")
        #expect(lines(100, title: 270, word: 150) == 1, "a word that would break at 70 %")
        #expect(lines(200, title: 160, word: 100, back: .always) == 2, "beside Back's word, 112 of 100 pt")
        #expect(lines(-180, title: 270, word: 150) == 1, "before the plate is measured")
    }

    /// The width the plate reckons with is the width Back draws at.
    @Test func backDrawsAsWideAsThePlateReckons() {
        let context = EnvironmentValues().fontResolutionContext
        for (destination, compact) in [("Recipe book", false), ("Ajustes", false), ("Recipe book", true)] {
            // With the app's pixel arrow: without a renderer the icon falls back to a wider system symbol.
            let button = FernletBackButton(verbatim: destination, compact: compact) {}
                .environment(\.fernletIconRenderer, WorldTheme.iconRenderer)
            let drawn = UIHostingController(rootView: button)
                .sizeThatFits(in: CGSize(width: 1000, height: 1000)).width
            let reckoned = FernletBackButton.width(verbatim: destination, compact: compact, in: context)
            #expect(abs(drawn - reckoned) <= 1, "\(destination): drawn \(drawn), reckoned \(reckoned)")
        }
    }

    @Test func theStepperStaysInsideItsRange() {
        #expect(FernletStepperMath.stepped(3, by: 1, in: 1...5) == 4)
        #expect(FernletStepperMath.stepped(5, by: 1, in: 1...5) == 5)
        #expect(FernletStepperMath.stepped(1, by: -1, in: 1...5) == 1)
        #expect(FernletStepperMath.stepped(2.5, by: 2.5, in: 0.0...4.0) == 4.0)
        #expect(!FernletStepperMath.canStep(5, by: 1, in: 1...5))
        #expect(FernletStepperMath.canStep(5, by: -1, in: 1...5))
    }

    /// The size `view` takes in `width`, under the World look at the largest text size.
    @MainActor private func largestTextSize(of view: some View, in width: CGFloat) -> CGSize {
        UIHostingController(rootView: view.environment(\.fernletFramedLook, WorldTheme.framedLook).dynamicTypeSize(.accessibility5))
            .sizeThatFits(in: CGSize(width: width, height: 4000))
    }

    /// A value wider than the screen wraps inside its stepper, so the stepper is never wider than the room it
    /// is given. At its ideal width it drew the whole Workout setup sheet off both edges (2026-12-19).
    @MainActor @Test(arguments: ["3 days a week", "3 días a la semana"])
    func aStepperIsNoWiderThanItsRoom(value: String) {
        let stepper = FernletStepper("Days per week", value: Text(verbatim: value), onDecrement: {}, onIncrement: {})
        let ideal = largestTextSize(of: stepper, in: 4000)
        #expect(ideal.width > 402)
        let fitted = largestTextSize(of: stepper, in: 330)
        #expect(fitted.width <= 330)
        #expect(fitted.height > ideal.height)
    }

    /// Where the room is there, the stepper keeps its ideal width and the words beside it are what wraps.
    @MainActor @Test func aStepperKeepsItsIdealWidthBesideWordsThatWrap() {
        let stepper = FernletStepper("Intensity", value: Text(verbatim: "Intensity 5"), onDecrement: {}, onIncrement: {})
        let ideal = largestTextSize(of: stepper, in: 4000)
        let row = HStack(spacing: 8) {
            Text(verbatim: "How strong it is today, from one to ten")
            stepper
        }
        let fitted = largestTextSize(of: row, in: ideal.width + 200)
        #expect(fitted.height > ideal.height)
        #expect(largestTextSize(of: stepper, in: ideal.width).height == ideal.height)
        let titled = largestTextSize(of: stepper.titled(Text(verbatim: "How strong it is today")), in: ideal.width + 200)
        #expect(titled.width <= ideal.width + 200)
    }

    @Test func theTileGridIsTwoWideUntilTheLargestTextSizes() {
        #expect(FernletTileGrid<EmptyView>.columnCount(accessibilitySize: false) == 2)
        #expect(FernletTileGrid<EmptyView>.columnCount(accessibilitySize: true) == 1)
    }

    /// Every framed icon has a pixel sprite, and the one-colour ones (all of them but the lock) take
    /// the ink token in dark mode.
    @Test func everyFramedIconIsAPixelSpriteAndTheInkOnesFollowDarkMode() {
        for icon in FernletFramedIcon.allCases {
            let sprite = WorldSprites.sprite(for: icon)
            #expect(sprite.width > 0 && sprite.rows.allSatisfy { $0.count == sprite.width }, "\(icon)")
            let keys = Set(sprite.rows.joined()).subtracting(["."])
            #expect(keys.isSubset(of: Set(sprite.palette.keys)), "\(icon)")
            #expect(sprite.isMonoInk == (icon != .lock), "\(icon)")
        }
        #expect(!WorldSprites.heart.isMonoInk && !WorldSprites.onigiri.isMonoInk, "art keeps its own colours")
        #expect(WorldSprites.grip.isMonoInk && WorldSprites.chart.isMonoInk)
    }

    /// The root's one design language carries the Form style and the pixel icon renderer, so every
    /// Form and every framed icon below it inherits them.
    @Test func theDesignLanguageSetsTheFormStyleAndTheIcons() throws {
        let theme = try RepoRoot.source("App/Fernlet/World/Theme/WorldTheme.swift")
        #expect(theme.contains(".formStyle(FernletFormStyle())"))
        #expect(theme.contains(".environment(\\.fernletIconRenderer, WorldTheme.iconRenderer)"))
        let frame = try RepoRoot.source("App/Fernlet/World/Shell/WorldPanelFrame.swift")
        #expect(frame.contains(".environment(\\.fernletPlateNavigation, showsPlate ? navigation : nil)"))
    }

    // MARK: Shared pieces (Game feel item 2)

    /// The paper menu opens under its button, above it when only that fits, and stays whole in the room.
    @Test func thePaperMenuOpensUnderItsButtonOrAboveWhenThereIsNoRoom() {
        let room = CGRect(x: 8, y: 8, width: 377, height: 800)
        let size = CGSize(width: 200, height: 264)
        let high = FernletMenuPlacement.frame(anchor: CGRect(x: 300, y: 100, width: 70, height: 44), size: size, in: room)
        #expect(high.minY == 144 + FernletMenuPlacement.gap, "under the button")
        #expect(high.maxX == 370, "a button in the trailing half lines up trailing edges")
        let low = FernletMenuPlacement.frame(anchor: CGRect(x: 20, y: 720, width: 350, height: 48), size: size, in: room)
        #expect(low.maxY == 720 - FernletMenuPlacement.gap, "above the button when below does not fit")
        #expect(low.minX == 20, "a wide button lines up leading edges")
        let tall = CGSize(width: 377, height: 800)
        let squeezed = FernletMenuPlacement.frame(anchor: CGRect(x: 20, y: 400, width: 100, height: 44), size: tall, in: room)
        #expect(squeezed == room, "a menu as big as the room fills it")
        let edge = FernletMenuPlacement.frame(anchor: CGRect(x: 0, y: 100, width: 40, height: 44), size: size, in: room)
        #expect(edge.minX == room.minX, "never off the leading edge")
    }

    /// A section opens with its rule and its heading; an empty section draws nothing.
    @Test func aMenuSectionBringsItsRuleAndHeading() {
        @FernletMenuRows func rows(showsSizes: Bool) -> [FernletMenuRow] {
            FernletMenuButton(Text(verbatim: "Grams"), isSelected: true) {}
            FernletMenuSection(Text(verbatim: "Your size")) {
                if showsSizes { FernletMenuButton(Text(verbatim: "1 lunchbox")) {} }
            }
            for unit in ["Cups", "Ounces"] { FernletMenuButton(Text(verbatim: unit)) {} }
        }
        #expect(rows(showsSizes: true).count == 6, "a choice, the rule, the heading, the size, two units")
        #expect(rows(showsSizes: false).count == 3, "an empty section leaves no rule and no heading")
        #expect(rows(showsSizes: true).first?.button?.isSelected == true)
    }

    /// A rule divides; it never opens or closes a menu. So a control that is the whole menu (the recipe book's
    /// filter) has none, and one above choices keeps its own.
    @Test func aMenuNeverOpensOrEndsWithARule() {
        @FernletMenuRows func alone() -> [FernletMenuRow] { FernletMenuControl { _ in Color.clear } }
        @FernletMenuRows func aboveAChoice() -> [FernletMenuRow] {
            FernletMenuControl { _ in Color.clear }
            FernletMenuButton(Text(verbatim: "Dinner")) {}
        }
        @FernletMenuRows func section() -> [FernletMenuRow] {
            FernletMenuSection(Text(verbatim: "Show again")) { FernletMenuButton(Text(verbatim: "Ramen")) {} }
        }
        #expect(FernletMenuPanel.shown(alone()).count == 1, "the control alone")
        #expect(FernletMenuPanel.shown(aboveAChoice()).count == 3, "the control, its rule, the choice")
        #expect(FernletMenuPanel.shown(section()).count == 2, "the heading and its row")
        #expect(FernletMenuPanel.shown([]).isEmpty)
    }

    /// Side by side the way out is on the left; stacked it is last; a serious prompt always stacks and
    /// closes only by a button.
    @Test func aPromptOrdersItsButtonsAndKnowsItsWayOut() {
        let pair: [FernletPromptRole] = [.destructive, .cancel]
        #expect(FernletPromptArrangement.isSideBySide(count: 2, tone: .ask, isAccessibilitySize: false))
        #expect(!FernletPromptArrangement.isSideBySide(count: 2, tone: .serious, isAccessibilitySize: false))
        #expect(!FernletPromptArrangement.isSideBySide(count: 2, tone: .ask, isAccessibilitySize: true))
        #expect(!FernletPromptArrangement.isSideBySide(count: 3, tone: .ask, isAccessibilitySize: false))
        #expect(FernletPromptArrangement.order(pair, sideBySide: true) == [1, 0])
        #expect(FernletPromptArrangement.order([.cancel, .destructive, .destructive], sideBySide: false) == [1, 2, 0])
        #expect(FernletPromptArrangement.outsideTap(pair, tone: .ask) == 1)
        #expect(FernletPromptArrangement.outsideTap(pair, tone: .serious) == nil, "a serious prompt needs a button")
        #expect(FernletPromptArrangement.wayOut(pair) == 1, "the scrub is the way out even on a serious prompt")
        #expect(FernletPromptArrangement.wayOut([.plain]) == 0, "a note's only button")
        #expect(FernletPromptArrangement.wayOut([.plain, .destructive]) == nil)
        #expect(FernletPromptArrangement.isMain(0, in: [.plain, .cancel]), "a lone answer is the main one")
        #expect(!FernletPromptArrangement.isMain(0, in: [.plain, .plain, .cancel]), "choices of equal weight are paper")
        #expect(FernletPromptArrangement.isMain(0, in: [.main, .plain, .cancel]))
        #expect(!FernletPromptArrangement.isMain(1, in: [.plain, .cancel]))
    }

    /// The leaves light left to right and the ring's tail fades behind its head; Reduce Motion holds both.
    @Test func theLoadingMarksStepAndHoldStill() {
        #expect(FernletLoadingMath.leafOpacity(leaf: 0, phase: 0) == 1)
        #expect(FernletLoadingMath.leafOpacity(leaf: 2, phase: 0) == 0.55, "the leaf lit one step ago")
        #expect(FernletLoadingMath.leafOpacity(leaf: 1, phase: 0) == 0.22)
        #expect(FernletLoadingMath.leafOpacity(leaf: 1, phase: 1) == 1)
        #expect(FernletLoadingMath.ring.count == 8)
        #expect(FernletLoadingMath.ringOpacity(cell: 3, head: 3) == 1)
        #expect(FernletLoadingMath.ringOpacity(cell: 7, head: 0) == 0.75, "the tail wraps from the first cell to the last")
        #expect(FernletLoadingMath.ringOpacity(cell: 4, head: 3) == 0.15)
        let later = Date(timeIntervalSinceReferenceDate: 10.5)
        #expect(FernletLoadingMath.step(at: later, every: 0.4, count: 3, isStill: false) == 26 % 3)
        #expect(FernletLoadingMath.step(at: later, every: 0.4, count: 3, isStill: true) == 0)
        #expect(FernletLoadingMath.leaf.allSatisfy { $0.count == 7 } && FernletLoadingMath.leaf.count == 6)
    }

    /// The logged strip draws at most three chips, a tap needs a name, and a presenter shows one strip at a time.
    @Test func theLoggedStripKeepsThreeChipsAndOneStripAtATime() {
        let chips = (1...5).map { FernletToastChip(Text(verbatim: "+\($0)")) }
        var taps = 0
        let named = FernletToastItem(title: Text(verbatim: "Snack logged"), chips: chips, landing: nil,
                                     tapLabel: Text(verbatim: "Adjust"), onTap: { taps += 1 }, icon: { EmptyView() })
        let unnamed = FernletToastItem(title: Text(verbatim: "Snack logged"), landing: nil, onTap: { taps += 1 },
                                       icon: { EmptyView() })
        #expect(named.chips.count == 3)
        #expect(named.onTap != nil && unnamed.onTap == nil, "a tap nobody can name is not offered")
        var closed = 0
        named.closing { closed += 1 }.onTap?()
        #expect(closed == 1 && taps == 1, "a hosted strip leaves before its tap runs")
        let presenter = FernletToastPresenter()
        var cleared = 0
        presenter.onShow = { cleared += 1 }
        presenter.show(named)
        presenter.show(unnamed)
        #expect(presenter.current?.id == unnamed.id && cleared == 2)
        presenter.dismiss(named.id)
        #expect(presenter.current?.id == unnamed.id, "an older strip's timer cannot take a newer strip down")
        presenter.dismiss()
        #expect(presenter.current == nil)
    }
}
