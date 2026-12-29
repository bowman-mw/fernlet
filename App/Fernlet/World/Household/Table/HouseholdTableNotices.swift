// HouseholdTableNotices.swift
// Fernlet
//
// Why dishes don't pass from device to device (step 3b), on the table's page: one notice at a time, gone by itself once it
// works. The switch is turned on here; Local Network is iOS's own, so its button opens Settings.

import FernletLook
import FernletUI
import SwiftUI

/// The page's one notice.
struct HouseholdTableNoticeCard: View {
    let notice: HouseholdTableNotice
    /// This device's word ("iPhone").
    let device: String
    /// Turn it on.
    let turnOn: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            switch notice {
            case .switchIsOff:
                HouseholdNoticeCard(sprite: WorldSprites.waves, title: Text(HouseholdTableCopy.switchOffTitle), detail: Text(HouseholdTableCopy.switchOffLine(device)), buttons: {
                    HouseholdSmallButton(title: Text(HouseholdTableCopy.turnItOn), action: turnOn).accessibilityIdentifier("table.notice.turnOn")
                })
            case .localNetworkIsOff:
                HouseholdNoticeCard(sprite: WorldSprites.waves, title: Text(HouseholdTableCopy.localNetworkTitle), detail: Text(HouseholdTableCopy.localNetworkLine), buttons: {
                    HouseholdSmallButton(title: Text("Open Settings"), action: openSettings).accessibilityIdentifier("table.notice.openSettings")
                })
            case .wifiIsOff:
                HouseholdNoticeCard(sprite: WorldSprites.waves, title: Text(HouseholdTableCopy.wifiTitle), detail: Text(HouseholdTableCopy.wifiLine))
            case .cantCatchUp(let name):
                HouseholdNoticeCard(sprite: WorldSprites.clock, title: Text(HouseholdTableCopy.clocksTitle(name)), detail: Text(HouseholdTableCopy.clocksLine(name)))
            }
        }
        .accessibilityIdentifier("table.notice")
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}
