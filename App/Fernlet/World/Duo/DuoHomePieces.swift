import FernletUI
import SwiftUI

// How Home's pieces take their approved places on the iPhone Duo (`duo-home`, `duo-home-side`, `duo-outer-home`). Each
// piece here leaves an ordinary iPhone exactly as it was: it reads `\.duoLayout` and adds nothing for `.phone`.

/// Where the map's two credit lines stand, so the Duo's bars never cover them.
nonisolated struct WorldMapCreditPlace: Equatable, Sendable {
    /// Apple's credit's distance from the map's left edge.
    var leading: CGFloat = 8
    /// What to add to Fernlet's own credit's distance from the map's right edge.
    var extraTrailing: CGFloat = 0
}

extension EnvironmentValues {
    /// Where Home's map puts its credits; every other map keeps the default.
    @Entry var worldMapCreditPlace = WorldMapCreditPlace()
    /// The bottom corner the session and shop buttons take: the left one, except with the open Duo's bar on the left.
    @Entry var worldCornerEdge: HorizontalEdge = .leading
}

extension DuoLayout {
    /// How far the map reaches past the open screen's right edge, so the person it centres on stands in the middle of the
    /// right half and never on the fold. Nothing away from the open screen.
    var mapReach: CGFloat { foldX ?? 0 }

    /// How far the closed screen's map starts left of it, so the person stands in the middle of what the rail leaves free.
    var mapLead: CGFloat { isOuter ? Self.railWidth + Self.railTrailingGap : 0 }

    /// Where the credits go: between the bar and the fold with the bar split, in the free corner with it on one side.
    /// `hasCornerButton`: whether the session or shop button stands bottom left, which the outer screen's credit clears.
    func creditPlace(_ placement: DuoBarPlacement, hasCornerButton: Bool) -> WorldMapCreditPlace {
        switch screen {
        case .phone:
            return WorldMapCreditPlace()
        case .outer:
            return WorldMapCreditPlace(leading: mapLead + (hasCornerButton ? 84 : 14), extraTrailing: 88)
        case .inner(let foldX):
            switch placement {
            case .split: return WorldMapCreditPlace(leading: 236, extraTrailing: mapReach + Self.splitTrailingWidth + 12)
            case .left: return WorldMapCreditPlace(leading: foldX + Self.foldMargin, extraTrailing: mapReach)
            case .right: return WorldMapCreditPlace(leading: 14, extraTrailing: mapReach + Self.sideBarWidth + 12)
            }
        }
    }

    /// Apple's credit off the bottom of Home's map: level with the bar on the open screen, which leaves room beside it.
    var homeCreditInset: CGFloat { foldX == nil ? creditInset : 22 }
}

/// Lays its one view out wider than the space it takes, past the right edge (`extra`) or the left one (`lead`).
struct DuoMapReach: Layout {
    /// How much wider; 0 changes nothing.
    var extra: CGFloat
    /// How far left of the space it starts; 0 changes nothing.
    var lead: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.minX - lead, y: bounds.minY), anchor: .topLeading,
                              proposal: ProposedViewSize(width: bounds.width + extra + lead, height: bounds.height))
    }
}

/// Puts the session or shop button in its bottom corner, at this screen's height.
struct DuoCornerButtonPlace: ViewModifier {
    @Environment(\.duoLayout) private var duo
    @AppStorage(DuoBarPlacement.storageKey) private var placement: DuoBarPlacement = .split

    func body(content: Content) -> some View {
        content
            .environment(\.worldCornerEdge, duo.foldX != nil && placement == .left ? .trailing : .leading)
            .padding(.bottom, duo.cornerLift)
            .ignoresSafeArea(edges: duo.isPhone ? [] : .trailing)
    }
}

/// Keeps a piece that floats over the app inside one half of the open Duo, so it never lies on the fold.
struct DuoHalfPlace: ViewModifier {
    /// The half it keeps to.
    let half: HorizontalEdge
    @Environment(\.duoLayout) private var duo

    func body(content: Content) -> some View {
        content
            .padding(.leading, half == .trailing && duo.foldX != nil ? duo.trailingHalf.lowerBound : 0)
            .padding(.trailing, half == .leading && duo.foldX != nil
                     ? max(0, duo.size.width - DuoLayout.statusCorner.width - duo.leadingHalf.upperBound) : 0)
    }
}
