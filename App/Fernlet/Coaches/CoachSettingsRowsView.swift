import FernletLook
import FernletUI
import SwiftUI

/// Settings' rows about coaches: "Your coach" once there is one, and "Connect to a coach". There are none where
/// nothing about a coach may be shown.
struct CoachSettingsRows: View {
    let store: FernletStore
    /// Whether the rows are tiles, or rows of today's Form.
    let isTiles: Bool
    @Binding var path: NavigationPath
    @Binding var isConnecting: Bool

    var body: some View {
        if store.mayShowCoaches {
            let count = store.coachesInSettings.count
            if count > 0 {
                let title = count > 1 ? CoachMeetCopy.yourCoaches : CoachMeetCopy.yourCoach
                if isTiles {
                    SettingsTileLayout(columns: 1) {
                        SettingsListLink(route: .coaches, path: $path) { tile(title) }
                            .buttonStyle(SettingsTileButtonStyle())
                            .accessibilityLabel(Text(verbatim: title))
                            .accessibilityIdentifier("settings.row.coaches")
                    }
                } else {
                    NavigationLink(value: SettingsRoute.coaches) { row(title) }.accessibilityIdentifier("settings.row.coaches")
                }
            }
            connect
        }
    }

    @ViewBuilder private var connect: some View {
        let title = CoachMeetCopy.connect
        if isTiles {
            SettingsTileLayout(columns: 1) {
                Button { isConnecting = true } label: { tile(title) }
                    .buttonStyle(SettingsTileButtonStyle())
                    .accessibilityLabel(Text(verbatim: title))
                    .accessibilityIdentifier("settings.row.connectToCoach")
            }
        } else {
            Button { isConnecting = true } label: { row(title) }.accessibilityIdentifier("settings.row.connectToCoach")
        }
    }

    private func tile(_ title: String) -> some View {
        SettingsTileFace(sprite: SettingsTileArt.sprite(for: .coaches), title: Text(verbatim: title), value: nil, wide: true)
    }

    private func row(_ title: String) -> some View {
        SettingsIconRowLabel(sprite: SettingsTileArt.sprite(for: .coaches), title: Text(verbatim: title))
    }
}
