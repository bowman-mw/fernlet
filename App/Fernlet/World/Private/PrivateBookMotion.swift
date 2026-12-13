import SwiftUI

/// Where one of the Private hub's books is in a tab change (owner, 2026-12-02; made one slower, unbroken motion
/// 2026-12-12): the open book's cover swings shut; as it closes the book slides off to the left while the next
/// one, closed and in its own colour, slides in beside it; and that one opens as it arrives.
/// ``PrivateBookShelf`` drives it; ``PrivateBook`` reads it from the environment and draws it.
nonisolated struct PrivateBookMotion: Equatable, Sendable {
    /// The cover's swing, as the passport's: 0 closed over the page, -180 open and lying to the left of the spine.
    var cover: Double = -180
    /// How far the book has slid, in widths of the panel: -1 off the left edge, 0 in place, 1 off the right.
    var slide: CGFloat = 0
    /// How strongly the parts of an open, still book show: the paper lying on the open cover, and the bar.
    var settled: Double = 1
    /// Whether a tab change is under way. The values above are where the book is going, not where it is drawn,
    /// so they cannot say it.
    var isMoving = false

    /// The book open and still.
    static let open = PrivateBookMotion()
    /// The next book before it sets out: closed, off the right edge.
    static let waiting = PrivateBookMotion(cover: 0, slide: 1, settled: 0, isMoving: true)

    /// Whether the book is open and still (its page takes touches only then).
    var isOpen: Bool { self == .open }

    /// The cover's swing shut, and open again, in seconds: the passport's own swing.
    static let swing = 0.3
    /// Both books' slide, in seconds.
    static let slideTime = 0.42
    /// The paper and the bar going as the cover starts to shut, in seconds.
    static let lift = 0.12
    /// The paper and the bar coming back as the cover comes to rest, in seconds.
    static let land = 0.16
    /// When the slide starts: before the cover is quite shut, so there is no stop between the two.
    static let slideStart = 0.2
    /// When the next cover starts to open: as its book eases into place.
    static let openStart = 0.5
    /// When the paper and the bar start to come back.
    static let landStart = 0.72
    /// The wait for the next page's first drawn frame (two frames at 60 a second), before anything moves.
    static let firstFrames = Duration.milliseconds(34)
    /// The whole change, in seconds.
    static var total: Double { max(openStart + swing, landStart + land) }
    /// The cross-fade that stands in for all of it with Reduce Motion, and for a second tab change made during
    /// the first, in seconds.
    static let fade = 0.2
}

extension EnvironmentValues {
    /// The Private hub's tab-change motion; open and still outside the hub.
    @Entry var privateBookMotion = PrivateBookMotion.open
}

/// What ``PrivateBookShelf`` watches: the section picked, and the count that asks it to land with no motion.
nonisolated struct PrivateBookShelfInput<Section: Hashable>: Equatable {
    let section: Section
    let settles: Int
}

/// The Private hub's page under its tabs, changing books as the tab changes.
///
/// `section` is the tab picked; it changes at once, and the app drops the old section's decrypted data in that
/// same update. So the old section's page goes at that moment too, its loads cancelled with it: for the rest
/// of the change the shelf draws `closing`, the old book with nothing on its paper (``PrivateBookShell``).
/// The next book's page is made right then, closed and off the right edge, and only when it has been drawn does
/// anything move: the work of building it falls before the motion, not in the middle of it. Then every step is
/// set going together, each with its own delay (``PrivateBookMotion``), so one runs into the next without a stop.
/// Only one page exists at a time, and never one whose section is not the one picked.
///
/// With Reduce Motion there is no swing and no slide: the empty book fades to the next page
/// (``PrivateBookMotion/fade``). A second tab change during the motion fades to its page the same way.
///
/// A change of `settles` lands on `section` with no motion: the hub's first appearance (its DEBUG start
/// section), a section that stopped being available, and the hub locking. The shelf starts open and still.
struct PrivateBookShelf<Section: Hashable, Page: View, Closing: View>: View {
    private let section: Section
    private let settles: Int
    private let page: (Section) -> Page
    private let closing: (Section) -> Closing
    /// The section whose page is drawn. For the one update in which the tab changes it is still the old one.
    @State private var shown: Section
    /// The section whose empty book is on its way off.
    @State private var leaving: Section?
    /// Where the page's book is.
    @State private var motion = PrivateBookMotion.open
    /// Where the empty book is.
    @State private var leavingMotion = PrivateBookMotion.open
    /// Counts tab changes, so a step of an older change that finishes late does nothing.
    @State private var run = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(section: Section, settles: Int, @ViewBuilder page: @escaping (Section) -> Page,
         @ViewBuilder closing: @escaping (Section) -> Closing) {
        self.section = section
        self.settles = settles
        self.page = page
        self.closing = closing
        _shown = State(initialValue: section)
    }

    var body: some View {
        // One place for the empty book and the next page to lie over each other in the fade.
        ZStack {
            if let left = leaving ?? (shown == section ? nil : shown) {
                closing(left)
                    .environment(\.privateBookMotion, leaving == nil ? .open : leavingMotion)
                    .allowsHitTesting(false)
                    .id(left)
                    // Over the next page, whose own page background would hide it.
                    .zIndex(1)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
            if shown == section {
                page(shown)
                    .environment(\.privateBookMotion, motion)
                    // The page made for a change is drawn closed, off the right: only then does it all set out.
                    .task { await setOutOnceDrawn() }
                    .id(shown)
                    // Always gone at once, whatever animation the tab's own change carries.
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
        }
        .onChange(of: PrivateBookShelfInput(section: section, settles: settles)) { old, new in
            if old.settles != new.settles {
                settle(on: new.section)
            } else {
                change(to: new.section)
            }
        }
    }

    /// Makes `changes` with no animation, whatever the surrounding update carries.
    private func atOnce(_ changes: () -> Void) {
        var now = Transaction(animation: nil)
        now.disablesAnimations = true
        withTransaction(now, changes)
    }

    /// The shelf with `target`'s book open and still, and nothing leaving. (`leavingMotion` is left as it is: an
    /// empty book fading out must not swing back open as it goes.)
    private func land(on target: Section) {
        shown = target
        leaving = nil
        motion = .open
    }

    /// Lands on `target` with no motion: the book open and still.
    private func settle(on target: Section) {
        run &+= 1
        atOnce { land(on: target) }
    }

    /// The tab changed to `target`: puts the old book's empty twin in its place and the next book off the
    /// right, or, with Reduce Motion or during another change, fades to the next page.
    private func change(to target: Section) {
        guard target != shown else {
            settle(on: target)
            return
        }
        run &+= 1
        guard motion.isOpen, !reduceMotion else {
            withAnimation(.easeInOut(duration: PrivateBookMotion.fade)) { land(on: target) }
            return
        }
        atOnce {
            leaving = shown
            leavingMotion = .open
            motion = .waiting
            shown = target
        }
    }

    /// Sets the change going once the next page has been drawn in its starting place, closed and off the right.
    ///
    /// Not from `onAppear`: the book lays itself out inside a `GeometryReader`, which is built after `onAppear`
    /// runs, so a slide started there had no starting place and the next book popped into view where it ends.
    /// A new tab change, or the hub going away, cancels the wait with the page.
    private func setOutOnceDrawn() async {
        guard motion == .waiting else { return }
        do {
            try await Task.sleep(for: PrivateBookMotion.firstFrames)
        } catch {
            return
        }
        guard motion == .waiting else { return }
        setOut()
    }

    /// Starts every step of the change together, each with its own delay.
    private func setOut() {
        let id = run
        withAnimation(.easeOut(duration: PrivateBookMotion.lift)) { leavingMotion.settled = 0 }
        withAnimation(.easeInOut(duration: PrivateBookMotion.swing)) { leavingMotion.cover = 0 }
        withAnimation(.easeInOut(duration: PrivateBookMotion.slideTime).delay(PrivateBookMotion.slideStart)) {
            leavingMotion.slide = -1
            motion.slide = 0
        } completion: {
            guard id == run else { return }
            atOnce { leaving = nil }
        }
        withAnimation(.easeInOut(duration: PrivateBookMotion.swing).delay(PrivateBookMotion.openStart)) {
            motion.cover = -180
        }
        withAnimation(.easeOut(duration: PrivateBookMotion.land).delay(PrivateBookMotion.landStart)) {
            motion.settled = 1
        } completion: {
            guard id == run else { return }
            atOnce { motion = .open }
        }
    }
}
