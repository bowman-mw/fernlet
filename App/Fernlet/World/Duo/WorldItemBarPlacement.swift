import FernletUI
import SwiftUI

/// The item bar where this screen wants it: across the bottom on an iPhone; split between the two bottom corners, or
/// whole on one side, on the open iPhone Duo; a rail on the right on the closed one (approved `duo-home`,
/// `duo-home-side`, `duo-outer-home`).
struct WorldItemBarPlacement: View {
    /// The panel to open.
    let onOpen: (WorldPanel) -> Void
    @Environment(\.duoLayout) private var duo
    @AppStorage(DuoBarPlacement.storageKey) private var placement: DuoBarPlacement = .split

    var body: some View {
        switch duo.screen {
        case .phone:
            WorldItemBar(onOpen: onOpen)
                .padding(.horizontal, 9)
                .padding(.bottom, WorldItemBar.bottomGap)
        case .outer:
            WorldItemBar(onOpen: onOpen, isRail: true)
                .frame(width: DuoLayout.railWidth)
                .padding(.top, DuoLayout.railTop)
                .padding(.bottom, DuoLayout.railBottomGap)
                .padding(.trailing, DuoLayout.railTrailingGap)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .ignoresSafeArea()
        case .inner:
            openBar
                .padding(.horizontal, DuoLayout.sideGap)
                .padding(.bottom, DuoLayout.openBarBottomGap)
                .frame(maxWidth: .infinity)
                .ignoresSafeArea()
        }
    }

    /// The open screen's bar, in its corner or corners.
    @ViewBuilder
    private var openBar: some View {
        switch placement {
        case .split:
            HStack(spacing: 0) {
                WorldItemBar(onOpen: onOpen, panels: Array(WorldPanel.itemBar.prefix(3)))
                    .frame(width: DuoLayout.splitLeadingWidth)
                Spacer(minLength: 2 * DuoLayout.foldMargin)
                WorldItemBar(onOpen: onOpen, panels: Array(WorldPanel.itemBar.suffix(3)))
                    .frame(width: DuoLayout.splitTrailingWidth)
            }
        case .left:
            WorldItemBar(onOpen: onOpen)
                .frame(width: DuoLayout.sideBarWidth)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .right:
            WorldItemBar(onOpen: onOpen)
                .frame(width: DuoLayout.sideBarWidth)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}
