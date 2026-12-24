// HouseholdCodePresenter.swift
// Fernlet
//
// How a run of the four device codes is put on screen (household step 2c): the store makes the run
// (`HouseholdActions.codes`), a host holds it as a ``HouseholdCodePresentation`` and shows ``HouseholdCodeSheet`` over
// it. The household page shows it for "I'm in one on another device", "Add another device", "Show the code" and
// "Scan the code"; the hangout for "Add my own device" and "Add this device to it". In DEBUG a code scene
// (`FERNLET_UI_TEST_HOUSEHOLD=c1a` …) is shown the same way, over a staged run.

import FernletDomainModel
import FernletLook
import SwiftUI

/// A run of the codes on screen.
struct HouseholdCodePresentation: Identifiable {
    /// The presentation's id: each run is its own sheet.
    let id = UUID()
    /// The run.
    let ceremony: HouseholdCodeCeremony
}

extension View {
    /// Shows the code sheet while `presented` holds a run; it goes when the run ends.
    ///
    /// - Parameters:
    ///   - presented: The run on screen, if any.
    ///   - look: The person's companion, for the stepping stones.
    ///   - onOpenHousehold: "Open Maple Street" on the new device's last screen.
    ///   - onOpenDevices: "Your devices" on `f_three`.
    func householdCodeSheet(_ presented: Binding<HouseholdCodePresentation?>, look: WorldCompanionLook,
                            onOpenHousehold: @escaping () -> Void = {}, onOpenDevices: @escaping () -> Void = {}) -> some View {
        sheet(item: presented) { shown in
            HouseholdCodeSheet(ceremony: shown.ceremony, look: look, onClose: { presented.wrappedValue = nil },
                               onOpenHousehold: onOpenHousehold, onOpenDevices: onOpenDevices)
        }
    }
}

#if DEBUG
/// A code test scene, shown as the real sheet is, over a plain page: nothing behind it reads, signs or keeps
/// anything (`HouseholdCodeTestScenes`).
struct HouseholdCodeTestSceneHost: View {
    /// The scene's name (`c1a` … `f_many`).
    let name: String
    @State private var shown: HouseholdCodePresentation?

    var body: some View {
        WorldPalette.paper
            .ignoresSafeArea()
            .householdCodeSheet($shown, look: WorldCompanionLook(appearance: .standard, state: .thriving, asleep: false))
            .onAppear {
                guard shown == nil, let ceremony = HouseholdCodeTestScenes.ceremony(named: name) else { return }
                shown = HouseholdCodePresentation(ceremony: ceremony)
            }
            .accessibilityIdentifier("household.code.testScene")
    }
}
#endif
