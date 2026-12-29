import FernletLook
import FernletUI
import SwiftUI

/// A row or tile of Settings' first page. It pushes its page, as ever; on the open iPhone Duo, where the list stands
/// beside the page (`duo-settings-bar`), it puts its page there in place of the one open, and wears the selected mark.
struct SettingsListLink<Label: View>: View {
    let route: SettingsRoute
    @Binding var path: NavigationPath
    @ViewBuilder let label: Label
    @Environment(\.duoLayout) private var duo
    /// The page open beside the list, for the mark.
    @Environment(\.settingsOpenRoute) private var openRoute: SettingsRoute?

    var body: some View {
        if duo.foldX == nil {
            NavigationLink(value: route) { label }
        } else {
            Button {
                path = NavigationPath([route])
            } label: {
                label
            }
            // Round the styled tile or row, so the mark never lies on its words.
            .overlay {
                if isOpen {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(WorldPalette.moss, lineWidth: 4).allowsHitTesting(false)
                }
            }
            .accessibilityAddTraits(isOpen ? .isSelected : [])
        }
    }

    private var isOpen: Bool { openRoute == route }
}

extension EnvironmentValues {
    /// Which Settings page is open beside the list on the open iPhone Duo.
    @Entry var settingsOpenRoute: SettingsRoute?
}
