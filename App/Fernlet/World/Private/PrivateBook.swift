import SwiftUI

/// Which way a sideways swipe on a Private book's page asks to go. The book only reports it; the page that
/// draws the book decides what it does (a day back, a month on, nothing at the end).
nonisolated enum PrivateBookSwipe: Sendable {
    /// Toward the page before (a drag to the right; VoiceOver's scroll to the leading edge).
    case previous
    /// Toward the page after (a drag to the left; VoiceOver's scroll to the trailing edge).
    case next
}

/// One of the Private area's four books (owner, 2026-12-02): the passport's book in the tab's own cover colour,
/// filling the panel from the tabs down, with a bar under it.
///
/// It is ``PassportBookStage`` itself: the facing page's paper on the left running off the screen's edge, the
/// cover showing as a thin frame, one full page on the right. No ribbon, no page number, no security print.
/// `page` is any number the caller chooses (a day offset, a month offset, a page number; it may be negative).
/// When it changes, the book turns a leaf from the old page to the new one (forward when the new number is the
/// larger), or swaps at once with Reduce Motion; a change during a turn swings a fresh leaf and ends on the
/// newest page. `content` draws a page by its number and is asked for both pages during a turn.
///
/// A mostly sideways drag on the page reports ``PrivateBookSwipe`` and leaves the page's own scrolling alone.
/// The cover's swing and the book's slide during a tab change come from the environment
/// (`EnvironmentValues/privateBookMotion`, set by ``PrivateBookShelf``); outside the hub the book lies open.
struct PrivateBook<Page: View, Bar: View>: View {
    private let cover: PrivateBookCover
    private let page: Int
    private let onSwipe: (PrivateBookSwipe) -> Void
    private let bar: Bar
    private let content: (Int) -> Page
    /// The turn in progress, once it has been taken up (`takeUpTurn()`).
    @State private var turn: PassportTurn?
    /// The page the book last came to rest on, or last set out for: where the next turn starts.
    @State private var lastPage: Int
    /// Counts turns, so each leaf has its own identity and a late one ends nothing.
    @State private var turnCount = 0
    /// What the left page shows beside a page, on the open iPhone Duo's spread.
    private let leadingPage: ((Int) -> AnyView)?
    /// What stands at the foot of the left page: the arrows that turn the calendar on it (owner, 2026-12-14). It stays still
    /// while a page turns.
    private let leadingFoot: AnyView?
    /// Whether the arrows go with that foot, and not in the row over the book.
    private var barIsOnPage: Bool { isSpread && footHoldsBar }
    private let footHoldsBar: Bool
    @Environment(\.privateBookMotion) private var motion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Which iPhone Duo screen this is; the iPhone layout everywhere else.
    @Environment(\.duoLayout) private var duo

    /// Added to `page` for the stage, which shows the facing page's paper only past its page 1: every Private
    /// page, whatever its number, lies well past it.
    private static var stageOffset: Int { 1_000_000 }
    /// Around the book: the passport's, but the trailing edge on the panel's 16 pt gutter.
    /// Whether the book lies open as a spread: the iPhone Duo unfolded, its spine on the fold.
    private var isSpread: Bool { duo.foldX != nil }

    /// The page's shape in a spread: a little taller than wide, so the open book looks like a book and not a long board.
    private static var spreadPageRatio: CGFloat { 0.84 }
    /// The row over the spread: the area tabs on its left, the book's arrows on its right.
    static var spreadBarHeight: CGFloat { 52 }

    /// The stage's margins: the iPhone's, or on the open Duo what centres a book-shaped spread on the fold. Its width
    /// comes from the screen's height, not from the room left now, so the keyboard shortens the book and never narrows it.
    private func stageMargins(_ proxy: GeometryProxy) -> EdgeInsets {
        guard let foldX = duo.foldX else { return Self.stagePadding }
        let board = PassportBookStage<Page>.pageInsets
        let spine = foldX - proxy.frame(in: .global).minX - board.leading
        let pageHeight = duo.size.height - DuoLayout.plateHeight - Self.spreadBarHeight - 34 - board.top - board.bottom - 16
        let width = min(pageHeight * Self.spreadPageRatio + board.leading + board.trailing, proxy.size.width - spine - 12)
        return EdgeInsets(top: 0, leading: spine, bottom: 16, trailing: max(12, proxy.size.width - spine - width))
    }

    private static var stagePadding: EdgeInsets { EdgeInsets(top: 6, leading: 30, bottom: 16, trailing: 16) }

    init(cover: PrivateBookCover, page: Int, onSwipe: @escaping (PrivateBookSwipe) -> Void = { _ in },
         leadingPage: ((Int) -> AnyView)? = nil, leadingFoot: AnyView? = nil, footHoldsBar: Bool = false,
         @ViewBuilder bar: () -> Bar, @ViewBuilder content: @escaping (Int) -> Page) {
        self.cover = cover
        self.page = page
        self.onSwipe = onSwipe
        self.leadingPage = leadingPage
        self.leadingFoot = leadingFoot
        self.footHoldsBar = footHoldsBar
        self.bar = bar()
        self.content = content
        _lastPage = State(initialValue: page)
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                if isSpread {
                    // Beside the area tabs, so the book has the height.
                    // The row keeps its height with no arrows in it (the Worry box shows both its pages), or the tabs would lie
                    // on the book.
                    ZStack(alignment: .trailing) {
                        Color.clear.allowsHitTesting(false)
                        if !barIsOnPage {
                            bar
                                .opacity(motion.settled)
                                .padding(.trailing, 16)
                        }
                    }
                    .frame(height: Self.spreadBarHeight)
                }
                stage
                    .overlay(alignment: .topLeading) { if isSpread { leftPage } }
                    .padding(stageMargins(proxy))
                    .offset(x: motion.slide * proxy.size.width)
                if !isSpread {
                    bar
                        .opacity(motion.settled)
                        .padding(.bottom, 8)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        // Nothing on the page is pressed through a closed or moving cover.
        .allowsHitTesting(motion.isOpen)
        .onChange(of: page) { _, _ in takeUpTurn() }
    }

    /// The passport's stage in this book's colour, on plain paper.
    /// The spread's left page, on the turned pages' paper. It steps aside while a page turns over it.
    private var leftPage: some View {
        GeometryReader { proxy in
            let board = PassportBookStage<Page>.pageInsets
            let width = max(0, proxy.size.width - board.leading - board.trailing)
            let height = max(0, proxy.size.height - board.top - board.bottom)
            let footHeight: CGFloat = leadingFoot == nil ? 0 : 58
            if let leadingPage {
                leadingPage(page)
                    .environment(\.privateBookPageIsLeft, true)
                    .frame(width: width, height: max(0, height - footHeight))
                    .id(page)
                    .offset(x: board.leading - width, y: board.top)
                    .opacity(activeTurn == nil ? motion.settled : 0)
            }
            if let leadingFoot {
                // Centred between the page's margins, off the spine.
                leadingFoot
                    .padding(EdgeInsets(top: 0, leading: 14, bottom: 8, trailing: 23))
                    .frame(width: width, height: footHeight)
                    .offset(x: board.leading - width, y: board.top + height - footHeight)
                    .opacity(motion.settled)
            }
        }
    }

    private var stage: some View {
        PassportBookStage(shown: page + Self.stageOffset, turn: activeTurn, ribbonPage: nil, coverAngle: motion.cover,
                          turnedPages: motion.settled, onRibbon: { _ in }, onTurnDone: { finishTurn($0) }) { number in
            // Its own identity per page: a page turned to starts at its top, not where the last one was scrolled.
            content(number - Self.stageOffset).id(number)
        }
        .environment(\.passportBookCover, cover.colors)
        .environment(\.passportPagePrint, .none)
        .accessibilityElement(children: .contain)
        .accessibilityScrollAction { edge in
            switch edge {
            case .trailing: onSwipe(.next)
            case .leading: onSwipe(.previous)
            default: break
            }
        }
        .simultaneousGesture(swipe)
    }

    /// Sideways, and more sideways than up or down: the page's own scrolling keeps the rest.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24).onEnded { value in
            let across = value.translation.width
            guard abs(across) > 60, abs(across) > abs(value.translation.height) else { return }
            onSwipe(across < 0 ? .next : .previous)
        }
    }

    /// The turn the stage draws. It is worked out from `page` itself, in the very update that brings a new
    /// page number, so the stage never draws the new page without its leaf first (which would rebuild the page
    /// under the leaf): a leaf swings from the last page to the new one. With Reduce Motion, or under a cover
    /// that is not lying open, there is none and the page is simply the new one.
    private var activeTurn: PassportTurn? {
        let target = page + Self.stageOffset
        if let turn, turn.to == target { return turn }
        guard lastPage != page, !reduceMotion, motion.isOpen else { return nil }
        return PassportTurn(from: lastPage + Self.stageOffset, to: target, id: turnCount &+ 1)
    }

    /// `page` changed: keeps the turn the stage is already drawing, under the same identity, and notes where
    /// the next one starts.
    private func takeUpTurn() {
        let next = activeTurn
        if let next { turnCount = next.id }
        turn = next
        lastPage = page
    }

    /// Ends the turn `id` once its leaf has swung away (a newer turn that replaced it carries on).
    private func finishTurn(_ id: Int) {
        guard turn?.id == id else { return }
        turn = nil
    }
}

/// A Private book with nothing on its paper and no bar: what ``PrivateBookShelf`` draws for the book being
/// left, from the moment its tab is left until it has slid away. The section's own page is gone by then (its
/// decrypted data is dropped the instant the tab changes), so this shows only the cover and blank paper, in
/// the same place and size as the page's book. Hidden from assistive technology.
struct PrivateBookShell: View {
    let cover: PrivateBookCover

    var body: some View {
        PrivateBook(cover: cover, page: 0) {
            // Holds the bar's height, so the book does not grow as its page goes.
            PrivateBookBar(title: Text(verbatim: " "), previousLabel: PrivateBookCopy.pages, onPrevious: nil,
                           nextLabel: PrivateBookCopy.pages, onNext: nil)
                .hidden()
        } content: { _ in
            Color.clear
        }
        .accessibilityHidden(true)
    }
}

extension EnvironmentValues {
    /// Whether a page lies left of the spine, on the open iPhone Duo's spread: its wide margin goes to the spine's side.
    @Entry var privateBookPageIsLeft = false
}
