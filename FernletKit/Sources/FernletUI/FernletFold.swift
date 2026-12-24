import SwiftUI

/// Which screen of a folding iPhone the app is drawn on, for the pieces this module shares (sheets, focused flows, the
/// lock's pad). The app works it out and sets `\.fernletFold` at its root; on every other iPhone it stays ``none`` and
/// nothing here changes.
nonisolated public struct FernletFold: Equatable, Sendable {
    /// Where the fold stands across the open screen, in the window's coordinates; nil when closed or with no fold.
    public var foldX: CGFloat?
    /// Whether this is the closed phone's outer screen.
    public var isOuter: Bool
    /// The strip iOS keeps along the top for the clock, where a page's title row lies.
    public var stripHeight: CGFloat
    /// What the clock takes of that strip from the right.
    public var clockWidth: CGFloat

    /// A screen's shape. Everything defaults to an ordinary iPhone.
    public init(foldX: CGFloat? = nil, isOuter: Bool = false, stripHeight: CGFloat = 0, clockWidth: CGFloat = 0) {
        self.foldX = foldX
        self.isOuter = isOuter
        self.stripHeight = stripHeight
        self.clockWidth = clockWidth
    }

    /// An ordinary iPhone.
    public static let none = FernletFold()

    /// Whether the app is on a folding iPhone, open or closed.
    public var isFolding: Bool { isOuter || foldX != nil }
    /// Content stops this far from the fold on each side.
    public static let gap: CGFloat = 22
}

public extension EnvironmentValues {
    /// The folding iPhone's screen; ``FernletFold/none`` on every other iPhone.
    @Entry var fernletFold: FernletFold = .none
}

public extension View {
    #if os(iOS)
    /// Lets a full-screen page use a folding iPhone's whole width, its clock in a strip along the top. iOS otherwise keeps
    /// 84 pt down the right side for a vertical toolbar, which Fernlet has none of. Does nothing on other iPhones or
    /// before iOS 27.1.
    @ViewBuilder
    func fernletFullWidthOnFold() -> some View {
        if #available(iOS 27.1, *) {
            toolbarVerticalBehavior(.disabled)
        } else {
            self
        }
    }
    #else
    /// Does nothing on the Mac, which never folds.
    func fernletFullWidthOnFold() -> some View { self }
    #endif
}

public extension View {
    /// Lifts a page's 44-pt title row into the strip beside a folding iPhone's clock, level with it; the page then begins
    /// a little under the strip. Other iPhones keep the row where it is.
    ///
    /// - Parameters:
    ///   - clearsClock: Whether the clock is over this row (the right half, or the whole closed screen).
    ///   - trailingInset: How far the row's own container already stops from the screen's right edge.
    ///   - topInset: How far under the strip the container starts.
    func fernletTitleRowInStrip(clearsClock: Bool, trailingInset: CGFloat, topInset: CGFloat) -> some View {
        modifier(FernletStripRow(clearsClock: clearsClock, trailingInset: trailingInset, topInset: topInset))
    }
}

/// Implements ``SwiftUI/View/fernletTitleRowInStrip(clearsClock:trailingInset:topInset:)``.
private struct FernletStripRow: ViewModifier {
    let clearsClock: Bool
    let trailingInset: CGFloat
    let topInset: CGFloat
    @Environment(\.fernletFold) private var fold

    func body(content: Content) -> some View {
        let lifts = fold.isFolding
        content
            .padding(.trailing, lifts && clearsClock ? max(0, fold.clockWidth - trailingInset) : 0)
            .frame(height: lifts ? 44 : nil)
            // 23 pt down: level with the clock, as a panel's plate has it.
            .padding(.top, lifts ? 23 - fold.stripHeight - topInset : 0)
            .padding(.bottom, lifts ? 7 : 0)
    }
}
