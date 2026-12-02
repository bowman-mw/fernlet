import SwiftUI

/// Where the Private hub's book is in a tab change (owner, 2026-12-02): the open book's cover swings shut, the
/// closed book slides off to the left, the next book slides in closed from the right in its own colour, and it
/// opens. ``PrivateBookShelf`` drives it; ``PrivateBook`` reads it from the environment and draws it.
nonisolated struct PrivateBookMotion: Equatable, Sendable {
    /// The cover's swing, as the passport's: 0 closed over the page, -180 open and lying to the left of the spine.
    var cover: Double = -180
    /// How far the book has slid, in widths of the panel: -1 off the left edge, 0 in place, 1 off the right.
    var slide: CGFloat = 0
    /// How strongly the parts of an open, still book show: the paper lying on the open cover, and the bar.
    var settled: Double = 1

    /// The book open and still.
    static let open = PrivateBookMotion()

    /// Whether the book is open and still (its page takes touches only then).
    var isOpen: Bool { self == .open }

    /// The cover's swing shut, and open again, in seconds (the passport's swing, shortened).
    static let swing = 0.14
    /// Each half of the slide, off the left and in from the right, in seconds.
    static let slideHalf = 0.1
    /// The paper and the bar going as the cover starts to shut, in seconds.
    static let lift = 0.06
    /// The paper and the bar coming back once the cover lies open, in seconds.
    static let land = 0.08
    /// The cross-fade that stands in for all of it with Reduce Motion, in seconds.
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
/// `section` is the tab picked; it changes at once. The page drawn is the shelf's own `shown`, which follows it
/// through the tab change: the cover swings shut (``PrivateBookMotion/swing``), the closed book slides off the
/// left, the page is swapped while nothing of it shows, the next book slides in from the right and opens. Only
/// one page exists at a time, as before. A second tab change during the motion jumps straight to the end. With
/// Reduce Motion there is no swing and no slide: the pages cross-fade (``PrivateBookMotion/fade``; both exist
/// for that long).
///
/// A change of `settles` lands on `section` with no motion: the hub's first appearance (its DEBUG start
/// section), a section that stopped being available, and the hub locking. The shelf starts open and still.
struct PrivateBookShelf<Section: Hashable, Page: View>: View {
    private let section: Section
    private let settles: Int
    private let page: (Section) -> Page
    /// The section whose page is drawn.
    @State private var shown: Section
    @State private var motion = PrivateBookMotion.open
    /// Counts tab changes, so a step of an older change that finishes late does nothing.
    @State private var run = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(section: Section, settles: Int, @ViewBuilder page: @escaping (Section) -> Page) {
        self.section = section
        self.settles = settles
        self.page = page
        _shown = State(initialValue: section)
    }

    var body: some View {
        // One place for the two pages of a cross-fade to lie over each other.
        ZStack {
            page(shown)
                // The page swapped in mid-change appears closed, off the right: its first frame starts the way in.
                .onAppear { arrive() }
                .id(shown)
                .transition(reduceMotion ? .opacity : .identity)
        }
        .environment(\.privateBookMotion, motion)
        .onChange(of: PrivateBookShelfInput(section: section, settles: settles)) { old, new in
            if old.settles != new.settles {
                settle(on: new.section)
            } else {
                change(to: new.section)
            }
        }
    }

    /// Lands on `target` with no motion: the book open and still.
    private func settle(on target: Section) {
        run &+= 1
        var now = Transaction(animation: nil)
        now.disablesAnimations = true
        withTransaction(now) {
            shown = target
            motion = .open
        }
    }

    /// The tab changed to `target`: starts the change, or, during one, jumps to its end.
    private func change(to target: Section) {
        guard motion.isOpen, target != shown else {
            settle(on: target)
            return
        }
        let id = run &+ 1
        run = id
        guard !reduceMotion else {
            withAnimation(.easeInOut(duration: PrivateBookMotion.fade)) { shown = target }
            return
        }
        withAnimation(.easeIn(duration: PrivateBookMotion.lift)) { motion.settled = 0 }
        withAnimation(.easeInOut(duration: PrivateBookMotion.swing)) { motion.cover = 0 } completion: {
            slideAway(id, to: target)
        }
    }

    /// The cover is shut: the closed book slides off the left, then the page is swapped off the right.
    private func slideAway(_ id: Int, to target: Section) {
        guard id == run else { return }
        withAnimation(.easeIn(duration: PrivateBookMotion.slideHalf)) { motion.slide = -1 } completion: {
            guard id == run else { return }
            var now = Transaction(animation: nil)
            now.disablesAnimations = true
            withTransaction(now) {
                shown = target
                motion.slide = 1
            }
        }
    }

    /// A page appeared. One swapped in mid-change is closed and off the right: it slides in, then opens. Driven
    /// by the new page's own first frame, because a slide started in the same update as the swap would have no
    /// starting place to move from.
    private func arrive() {
        guard motion.slide != 0 else { return }
        let id = run
        withAnimation(.easeOut(duration: PrivateBookMotion.slideHalf)) { motion.slide = 0 } completion: {
            guard id == run else { return }
            withAnimation(.easeInOut(duration: PrivateBookMotion.swing)) { motion.cover = -180 } completion: {
                guard id == run else { return }
                withAnimation(.easeOut(duration: PrivateBookMotion.land)) { motion.settled = 1 }
            }
        }
    }
}
