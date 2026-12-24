import FernletDomainModel
import FernletLook
import SwiftUI
import FernletUI

extension View {
    /// The Wardrobe's and the Creation Studio's page chrome (game feel item 4, approved 2026-12-02): the
    /// wooden plate with a pixel Back, the title and an optional trailing piece (the coin pouch), in place
    /// of the round iOS back button the passport's own navigation stack drew.
    ///
    /// Under a World plate (the Today panel's Customize) the page hands that plate its title and Back as every
    /// pushed page does, guarded while `isGuarded`. Where no plate manages the stack (the passport book), the
    /// page draws ``ClosetPlate`` itself, hides the system bar and keeps the edge swipe, off while guarded.
    func closetPage(_ title: LocalizedStringResource, back backTitle: LocalizedStringResource, isGuarded: Bool = false,
                    onBlockedBack: @escaping () -> Void = {},
                    @ViewBuilder trailing: @escaping () -> some View = { EmptyView() }) -> some View {
        modifier(ClosetPageModifier(title: title, backTitle: backTitle, isGuarded: isGuarded,
                                    onBlockedBack: onBlockedBack, trailing: { AnyView(trailing()) }))
    }
}

/// Implements ``SwiftUI/View/closetPage(_:back:isGuarded:onBlockedBack:trailing:)``.
private struct ClosetPageModifier: ViewModifier {
    let title: LocalizedStringResource
    let backTitle: LocalizedStringResource
    let isGuarded: Bool
    let onBlockedBack: () -> Void
    let trailing: () -> AnyView
    @Environment(\.fernletPlateNavigation) private var plate
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        if plate != nil {
            content.fernletGuardedPushedPage(title, isGuarded: isGuarded, onBlockedBack: onBlockedBack)
        } else {
            content
                .navigationTitle(Text(title))
                .toolbar(.hidden, for: .navigationBar)
                .safeAreaInset(edge: .top, spacing: 0) {
                    ClosetPlate(backTitle: AddressedCopy.plain(backTitle), title: AddressedCopy.plain(title),
                                onBack: { if isGuarded { onBlockedBack() } else { dismiss() } },
                                trailing: trailing)
                }
                .fernletEdgeSwipeBack()
                .background {
                    EdgeSwipeGate(isEnabled: !isGuarded).frame(width: 0, height: 0).accessibilityHidden(true)
                }
        }
    }
}

/// The wooden title plate for a page with no World plate above it: pixel Back, the page's title, then an
/// optional trailing piece. Drawn like ``WorldPanelFrame``'s plate (App colors' wood, Fraunces 25, the
/// 4-pt dark band and 3-pt ink edge), so the closet reads as part of the World.
struct ClosetPlate: View {
    let backTitle: String
    let title: String
    let onBack: () -> Void
    var trailing: () -> AnyView = { AnyView(EmptyView()) }
    @Environment(\.worldAppColors) private var appColors
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 10) {
            FernletBackButton(verbatim: backTitle, compact: FernletBackButton.isCompact(title: title), action: onBack)
                .padding(.trailing, 6)
            Text(verbatim: title)
                .font(WorldType.plateTitle)
                .foregroundStyle(appColors.wood.tones.label)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.7)
                .dynamicTypeSize(...WorldType.plateTitleCap)
                .accessibilityShowsLargeContentViewer()
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(WorldPlateTitle.identifier)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(EdgeInsets(top: 4, leading: 16, bottom: 13, trailing: 12))
        .background {
            appColors.wood.tones.wood
                .overlay(alignment: .bottom) { appColors.wood.tones.low.frame(height: 4).padding(.bottom, 3) }
                .overlay(alignment: .bottom) { WorldPalette.ink.frame(height: 3) }
                .ignoresSafeArea(edges: .top)
        }
    }
}
