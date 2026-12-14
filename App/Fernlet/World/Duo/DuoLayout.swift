import FernletUI
import SwiftUI

/// Where the item bar goes on the open iPhone Duo (Settings › Appearance › "Item bar when open", approved
/// `duo-settings-bar`). Closed, the bar is always a rail on the right.
nonisolated enum DuoBarPlacement: String, CaseIterable, Identifiable, Sendable {
    /// Food, Move and Log bottom left; Album, Private and Settings bottom right.
    case split
    /// The whole bar bottom left.
    case left
    /// The whole bar bottom right.
    case right

    /// The FROZEN `@AppStorage` key. A choice about this iPhone, so it never syncs.
    static let storageKey = "fernlet.duo.itemBarPlacement"

    var id: String { rawValue }
}

/// Which of the iPhone Duo's screens Fernlet is on, and where things may go there (approved 2026-10-24, roadmap N16).
///
/// Pure rules with no UI reads, so they are unit-tested (`DuoLayoutTests`). ``DuoLayoutReader`` works the value out
/// from what iOS reports and publishes it as `\.duoLayout`. An ordinary iPhone is always ``phone``, and every Duo
/// branch in the app asks ``isPhone`` first, so nothing changes there.
///
/// Measured on the iPhone Duo simulator (iOS 27.2): the outer screen is 466 × 678 pt; the inner one 951 × 669 pt with
/// the fold at x = 475.5. Both keep the clock and battery in the top-right corner, inside an 84-pt trailing safe area.
nonisolated struct DuoLayout: Equatable, Sendable {
    /// The screen Fernlet is drawn on.
    enum Screen: Equatable, Sendable {
        /// Not a Duo, or a shape the Duo screens were not drawn for: today's iPhone layout.
        case phone
        /// The Duo closed: the outer screen.
        case outer
        /// The Duo open, the fold standing at `foldX` in the screen's own coordinates.
        case inner(foldX: CGFloat)
    }

    /// The screen.
    var screen: Screen = .phone
    /// The whole screen's size, safe areas included (zero on an ordinary iPhone: nothing there reads it).
    var size: CGSize = .zero

    /// An ordinary iPhone, the default everywhere.
    static let phone = DuoLayout()

    /// Whether today's iPhone layout applies.
    var isPhone: Bool { screen == .phone }
    /// Whether this is the closed Duo's outer screen.
    var isOuter: Bool { screen == .outer }
    /// Where the fold is on the open Duo; nil anywhere else.
    var foldX: CGFloat? {
        if case .inner(let foldX) = screen { foldX } else { nil }
    }

    // MARK: Fixed distances, from the approved drawings

    /// Nothing tappable comes nearer the fold than this, on either side. Apple reserves the same 20 pt.
    static let foldMargin: CGFloat = 20
    /// The bar's and the corner buttons' distance from the open screen's side edges.
    static let sideGap: CGFloat = 14
    /// The bar's distance from the open screen's bottom.
    static let openBarBottomGap: CGFloat = 14
    /// The left part of the split bar (Food, Move, Log).
    static let splitLeadingWidth: CGFloat = 206
    /// The right part of the split bar (Album, Private, Settings).
    static let splitTrailingWidth: CGFloat = 196
    /// The whole bar on one side.
    static let sideBarWidth: CGFloat = 384
    /// The outer rail's width and its distance from the right edge.
    static let railWidth: CGFloat = 82, railTrailingGap: CGFloat = 10
    /// The top of the outer rail. Drawn at 132; the real clock and battery reach to about 150 pt.
    static let railTop: CGFloat = 158
    /// The rail's distance from the bottom.
    static let railBottomGap: CGFloat = 12
    /// The top-right corner iOS keeps for the camera, clock and battery: nothing tappable goes in it.
    static let statusCorner = CGSize(width: 84, height: 150)

    /// The strip iOS keeps along the top of a panel for the clock: the wooden plate lies in it, not under it (owner,
    /// 2026-12-14: the header bars were too big).
    static let plateHeight: CGFloat = 82

    /// What the clock, the battery and (closed) the camera take of that strip from the right: measured, with a gap.
    var clockWidth: CGFloat { isOuter ? 184 : 132 }

    // MARK: Working it out

    /// The layout for what iOS reports.
    ///
    /// - Parameters:
    ///   - size: The whole window's size, safe areas included.
    ///   - fold: The fold's reserved region in the window's coordinates, whether or not it is active; nil if none.
    ///   - hasHinge: Whether the device has a hinge.
    /// A fold that lies across (the open Duo turned upright) was never drawn: it keeps the iPhone layout. So does a
    /// window that is only part of the open screen, which has no fold in it and is not the outer screen's shape.
    static func make(size: CGSize, fold: CGRect?, hasHinge: Bool) -> DuoLayout {
        if let fold {
            let standsUp = fold.height > fold.width
            let splitsTheWindow = fold.minX > foldMargin && fold.maxX < size.width - foldMargin
            guard standsUp, splitsTheWindow else { return .phone }
            return DuoLayout(screen: .inner(foldX: fold.midX), size: size)
        }
        // The outer screen is 466 × 678: far squatter than any iPhone, whose sides are about 1 to 2.
        let isOuterShape = size.width > 0 && size.width < 600 && size.height > size.width && size.height / size.width < 1.6
        return hasHinge && isOuterShape ? DuoLayout(screen: .outer, size: size) : .phone
    }

    // MARK: The halves and the bar

    /// What lies left of the fold, its margin kept clear; the whole width away from the open screen.
    var leadingHalf: ClosedRange<CGFloat> { 0...((foldX.map { $0 - Self.foldMargin }) ?? size.width) }

    /// What lies right of the fold, its margin kept clear; the whole width away from the open screen.
    var trailingHalf: ClosedRange<CGFloat> { ((foldX.map { $0 + Self.foldMargin }) ?? 0)...size.width }

    /// Where the bar's parts stand along the open screen, left to right; empty away from it.
    func openBarSpans(_ placement: DuoBarPlacement) -> [ClosedRange<CGFloat>] {
        guard foldX != nil else { return [] }
        let left = Self.sideGap, right = size.width - Self.sideGap
        switch placement {
        case .split: return [left...(left + Self.splitLeadingWidth), (right - Self.splitTrailingWidth)...right]
        case .left: return [left...(left + Self.sideBarWidth)]
        case .right: return [(right - Self.sideBarWidth)...right]
        }
    }

    /// The gap under the item bar: 26 pt on an iPhone, 14 on the open Duo.
    var barBottomGap: CGFloat { foldX == nil ? WorldItemBar.bottomGap : Self.openBarBottomGap }

    /// How far the corner buttons sit off the bottom: above the bar, or beside the rail on the outer screen.
    var cornerLift: CGFloat { isOuter ? 22 : WorldItemBar.height + barBottomGap + 22 }

    /// How far the corner buttons sit off the right edge: clear of the rail on the outer screen.
    var cornerTrailing: CGFloat {
        switch screen {
        case .phone: 12
        case .outer: 100
        case .inner: Self.sideGap
        }
    }

    /// Where Apple's "Maps" credit sits off the bottom: above the bar, or low on the outer screen, which has none there.
    var creditInset: CGFloat { isOuter ? 26 : WorldItemBar.height + barBottomGap + 2 }
}

extension EnvironmentValues {
    /// The iPhone Duo screen Fernlet is on; ``DuoLayout/phone`` on every other iPhone.
    @Entry var duoLayout: DuoLayout = .phone
}
